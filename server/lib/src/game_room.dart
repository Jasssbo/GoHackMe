import 'dart:async';
import 'dart:math';

import 'package:go_engine/go_engine.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

typedef OnEmpty = void Function();

void _log(String tag, String msg) {
  final ts = DateTime.now().toUtc().toIso8601String();
  print('[$ts][$tag] $msg');
}

/// A single game room managing up to 4 connected players.
///
/// [GameRoom] holds the authoritative [GameState] and fans out every state
/// update to all connected clients.
class GameRoom {
  final String id;
  final int boardSize;
  final OnEmpty onEmpty;

  GameState? _state;
  final _connections = <String, WebSocketChannel>{}; // playerId → channel
  final _players = <Player>[];

  /// The player who created the room (first to join).
  /// Only the host may trigger a force-start before the room fills.
  String? _hostPlayerId;

  /// Players that disconnected mid-game and are waiting within the 30-second
  /// reconnect window.  The room stays alive until their timers expire.
  final _disconnectedPlayerIds = <String>{};
  final _reconnectTimers = <String, Timer>{};
  final _reconnectTokens = <String, String>{};
  static const _kReconnectGrace = Duration(seconds: 30);
  static final _rng = Random.secure();

  static String _generateReconnectToken() => List<int>.generate(
        16,
        (_) => _rng.nextInt(256),
      ).map((b) => b.toRadixString(16).padLeft(2, '0')).join();

  // ── Turn timer ────────────────────────────────────────────────────────────
  Timer? _turnTimer;
  DateTime? _turnStartedAt; // wall-clock time when the current turn began
  static const _kTurnTimeout = Duration(seconds: 15);
  static const _kPsycheTurnTimeout = Duration(seconds: 5);

  final Duration _turnTimeout;
  final Duration _psycheTurnTimeout;
  final Duration _reconnectGrace;

  // Configurable – host sets this when creating the room
  int maxPlayers;

  // Country-centroid pin — populated asynchronously after the first player joins.
  // Stores the geographic centre of the host's country, not their real location.
  double? hostLat;
  double? hostLon;
  String? hostCountry;

  GameRoom({
    required this.id,
    required this.boardSize,
    required this.onEmpty,
    this.maxPlayers = 2,
    Duration turnTimeout = _kTurnTimeout,
    Duration psycheTurnTimeout = _kPsycheTurnTimeout,
    Duration reconnectGrace = _kReconnectGrace,
  })  : _turnTimeout = turnTimeout,
        _psycheTurnTimeout = psycheTurnTimeout,
        _reconnectGrace = reconnectGrace;

  bool get isEmpty => _connections.isEmpty && _reconnectTimers.isEmpty;
  bool get isFull => _players.length >= maxPlayers;
  bool get isStarted => _state != null;
  bool get hasReconnectSlots => _reconnectTimers.isNotEmpty;
  int get playerCount => _players.length;
  List<Player> get players => List.unmodifiable(_players);

  // ── Restore-from-save state ───────────────────────────────────────────────

  /// Non-null when this room was created via [restoreFromSave].
  GameState? _savedState;

  /// maps new playerId → slot index in the saved state.
  final Map<String, int> _claimedSlots = {};

  // ── Join / leave ──────────────────────────────────────────────────────────

  /// Adds [player] to the room and registers their [channel].
  ///
  /// Returns an error string if the room is full or already started.
  String? addPlayer(
    Player player,
    WebSocketChannel channel, {
    String? reconnectToken,
  }) {
    // Reconnect: player was in the game but temporarily disconnected.
    if (_disconnectedPlayerIds.contains(player.id)) {
      final expectedToken = _reconnectTokens[player.id];
      if (expectedToken != null && reconnectToken != expectedToken) {
        _log('room:$id', 'rejected reconnect for ${player.id}: INVALID_RECONNECT_TOKEN');
        return 'INVALID_RECONNECT_TOKEN';
      }
      _disconnectedPlayerIds.remove(player.id);
      _reconnectTimers[player.id]?.cancel();
      _reconnectTimers.remove(player.id);
      _connections[player.id] = channel;
      _log('room:$id', 'player RECONNECTED: ${player.id} (${player.displayName})');
      // Immediately sync the returning player (including current turn clock).
      channel.sink.add(GameMessage.gameStateUpdate(
        roomId: id,
        state: _state!,
        logMessage: 'RECONNECTED',
        turnStartedAt: _turnStartedAt,
      ).toJsonString());
      _broadcast(GameMessage(
        type: MessageType.playerJoined,
        roomId: id,
        payload: {'player': player.toJson()},
      ));
      return null;
    }

    if (isFull) return 'ROOM_FULL';
    if (_players.any((p) => p.id == player.id)) return 'ALREADY_IN_ROOM';

    _players.add(player);
    _connections[player.id] = channel;
    final token = _generateReconnectToken();
    _reconnectTokens[player.id] = token;
    // First to join is the room host.
    _hostPlayerId ??= player.id;
    _log('room:$id', 'player joined: ${player.id} (${player.displayName}) [${_players.length}/$maxPlayers]');

    // Send the secret reconnectToken privately to the joining socket only.
    channel.sink.add(GameMessage(
      type: MessageType.playerJoined,
      roomId: id,
      payload: {
        'player': player.toJson(),
        'playerCount': _players.length,
        'reconnectToken': token,
      },
    ).toJsonString());

    final publicJoinMsg = GameMessage(
      type: MessageType.playerJoined,
      roomId: id,
      payload: {'player': player.toJson(), 'playerCount': _players.length},
    ).toJsonString();
    for (final entry in _connections.entries) {
      if (entry.key == player.id) continue;
      try {
        entry.value.sink.add(publicJoinMsg);
      } catch (_) {}
    }

    // Auto-start when room is full
    if (isFull && !isStarted) {
      if (_savedState != null) {
        // Restore mode: for 2-player games auto-assign the second joiner to
        // the only remaining unclaimed slot, then start.  For ≥3 players each
        // joiner must explicitly claim their slot via [claimSlot].
        if (_savedState!.players.length == 2) {
          // Find the one slot the host didn't claim.
          final unclaimedSlot = List.generate(_savedState!.players.length, (i) => i)
              .firstWhere((i) => !_claimedSlots.containsValue(i), orElse: () => -1);
          if (unclaimedSlot >= 0) {
            _claimedSlots[player.id] = unclaimedSlot;
          }
          _tryStartRestored();
        }
        // ≥3 players: do nothing — wait for explicit claimSlot messages.
      } else {
        _startGame();
      }
    }

    return null;
  }

  /// Host-triggered early start.  Requires ≥ 2 players.
  /// Only the room host (first joiner) is authorised to call this.
  /// Returns an error string on failure, null on success.
  String? forceStart({required String requesterId}) {
    if (requesterId != _hostPlayerId) return 'NOT_HOST';
    if (_state != null) return 'GAME_ALREADY_STARTED';
    if (_players.length < 2) return 'NOT_ENOUGH_PLAYERS';
    _startGame();
    return null;
  }

  void removePlayer(String playerId) {
    _connections.remove(playerId);

    // Mid-game disconnect: keep slot alive for the reconnect grace period.
    if (_state != null && _players.any((p) => p.id == playerId)) {
      _log('room:$id', 'player DISCONNECTED (mid-game): $playerId — grace ${_reconnectGrace.inSeconds}s');
      _disconnectedPlayerIds.add(playerId);
      _reconnectTimers[playerId]?.cancel();
      _reconnectTimers[playerId] = Timer(_reconnectGrace, () {
        _disconnectedPlayerIds.remove(playerId);
        _reconnectTimers.remove(playerId);
        _reconnectTokens.remove(playerId);
        _players.removeWhere((p) => p.id == playerId);
        // Also remove the timed-out player from the live GameState so their
        // turn slot does not become an infinitely-stalling ghost.
        // Adjust currentPlayerIndex if the removed player was earlier in the
        // list — otherwise every remaining player's index shifts by -1 and
        // the wrong player gets the next turn.
        if (_state != null) {
          final removedIdx =
              _state!.players.indexWhere((p) => p.id == playerId);
          final newPlayers =
              _state!.players.where((p) => p.id != playerId).toList();
          int newCurrentIdx = _state!.currentPlayerIndex;
          if (removedIdx != -1 && removedIdx < newCurrentIdx) {
            newCurrentIdx--;
          }
          if (newPlayers.isNotEmpty) {
            newCurrentIdx = newCurrentIdx.clamp(0, newPlayers.length - 1);
          }
          _state = _state!.copyWith(
            players: newPlayers,
            currentPlayerIndex: newCurrentIdx,
          );
        }
        _log('room:$id', 'player TIMED OUT after ${_reconnectGrace.inSeconds}s: $playerId');
        _broadcast(GameMessage(
          type: MessageType.playerLeft,
          roomId: id,
          payload: {'playerId': playerId, 'reason': 'TIMED_OUT'},
        ));
        // Forfeit only after the grace period expires without reconnection.
        final activeCount = _players.length - _disconnectedPlayerIds.length;
        if (_state != null &&
            _state!.phase != GamePhase.scoring &&
            _players.isNotEmpty &&
            activeCount <= 1) {
          _log('room:$id',
              'LAST_ENTITY_STANDING (after grace expiry) — game ends by forfeit');
          _turnTimer?.cancel();
          _broadcastGameOver();
        }
        if (isEmpty) onEmpty();
      });
      _broadcast(GameMessage(
        type: MessageType.playerLeft,
        roomId: id,
        payload: {'playerId': playerId},
      ));
      return;
    }

    // Pre-game: if the room host leaves before the game starts, dissolve the room
    // immediately to prevent hostless ghost lobbies in the Wired browser.
    if (_state == null && playerId == _hostPlayerId) {
      _log('room:$id', 'host left pre-game: $playerId — closing room');
      _broadcast(GameMessage.error(reason: 'ROOM_CLOSED', roomId: id));
      for (final ch in _connections.values) {
        try {
          ch.sink.close();
        } catch (_) {}
      }
      _connections.clear();
      _players.clear();
      _claimedSlots.clear();
      _reconnectTokens.clear();
      for (final t in _reconnectTimers.values) {
        t.cancel();
      }
      _reconnectTimers.clear();
      _disconnectedPlayerIds.clear();
      onEmpty();
      return;
    }

    // Pre-game guest or player not found: immediate removal.
    _log('room:$id', 'player left (pre-game): $playerId');
    _players.removeWhere((p) => p.id == playerId);
    _claimedSlots.remove(playerId);
    _reconnectTokens.remove(playerId);
    _broadcast(GameMessage(
      type: MessageType.playerLeft,
      roomId: id,
      payload: {'playerId': playerId},
    ));
    if (isEmpty) onEmpty();
  }

  // ── Game actions ──────────────────────────────────────────────────────────

  void handleAction(GameMessage message, {required String verifiedPlayerId}) {
    if (_state == null) {
      _sendError(verifiedPlayerId, 'GAME_NOT_STARTED');
      return;
    }

    ActionResult result;

    switch (message.type) {
      case MessageType.placeStone:
        // Reject non-integer or out-of-range coordinates before passing to engine.
        final x = message.payload['x'];
        final y = message.payload['y'];
        if (x is! int || y is! int) {
          _sendError(verifiedPlayerId, 'INVALID_COORDINATES');
          return;
        }
        if (!_state!.board.isInBounds(Position(x, y))) {
          _sendError(verifiedPlayerId, 'POSITION_OUT_OF_BOUNDS');
          return;
        }
        _log('room:$id', 'placeStone: player=$verifiedPlayerId pos=($x,$y)');
        result = GameEngine.placeStone(
          _state!,
          verifiedPlayerId, // use server-verified id, not client-supplied
          Position(x, y),
        );

      case MessageType.pass:
        _log('room:$id', 'pass: player=$verifiedPlayerId');
        result = GameEngine.pass(_state!, verifiedPlayerId);

      case MessageType.endAttackPhase:
        _log('room:$id', 'endAttackPhase: player=$verifiedPlayerId');
        result = GameEngine.endAttackPhase(_state!, verifiedPlayerId);

      case MessageType.performAttack:
        // Enforce server-side attacker id
        final rawAction = Map<String, dynamic>.from(message.payload)
          ..['attackerPlayerId'] = verifiedPlayerId;
        // AttackAction.fromJson throws on unknown enum names or malformed
        // targetPosition — catch to avoid crashing the whole room.
        AttackAction action;
        try {
          action = AttackAction.fromJson(rawAction);
        } catch (_) {
          _sendError(verifiedPlayerId, 'INVALID_ATTACK_PAYLOAD');
          return;
        }
        _log('room:$id', 'attack: player=$verifiedPlayerId type=${action.type.name} target=${action.targetPlayerId}');
        result = GameEngine.launchAttack(_state!, action);

      default:
        _sendError(verifiedPlayerId, 'UNKNOWN_ACTION: ${message.type.name}');
        return;
    }

    if (result is ActionSuccess) {
      _state = result.newState;
      if (GameEngine.isGameOver(_state!)) {
        _turnTimer?.cancel();
        _turnStartedAt = null;
        _broadcastState(logMessage: result.logMessage);
        _broadcastGameOver();
      } else {
        _resetTurnTimer();
        _broadcastState(logMessage: result.logMessage);
      }
    } else if (result is ActionFailure) {
      _log('room:$id', 'action rejected: player=$verifiedPlayerId reason=${(result).reason}');
      _sendError(verifiedPlayerId, (result).reason);
    }
  }

  // ── Internals ─────────────────────────────────────────────────────────────

  /// Resets (or starts) the turn clock for the current player (15 s default,
  /// 5 s when afflicted by [AttackType.psyche]).
  /// When it fires the server auto-passes on behalf of the inactive player so
  /// consecutive AFK timeouts still resolve cleanly into scoring.
  void _resetTurnTimer() {
    _turnTimer?.cancel();
    _turnStartedAt = DateTime.now().toUtc();
    if (_state == null || _state!.phase == GamePhase.scoring) return;
    final playerId = _state!.currentPlayerId;
    final isPsyche = _state!.hasEffect(playerId, AttackType.psyche);
    final timeout = isPsyche ? _psycheTurnTimeout : _turnTimeout;
    _turnTimer = Timer(timeout, () {
      if (_state == null) return;
      if (_state!.currentPlayerId != playerId) return; // already advanced
      _log('room:$id', 'TURN_TIMEOUT (${timeout.inSeconds}s): auto-passing for player=$playerId phase=${_state!.phase.name}');
      final ActionResult result;
      if (_state!.phase == GamePhase.attack) {
        result = GameEngine.pass(_state!, playerId);
      } else {
        // hijackedVictimPlacement: pass is invalid; auto-place the hijacked
        // stone (or cancel the hijack) so the room never stalls.
        result = GameEngine.autoResolveHijackedPlacement(_state!);
      }
      if (result is ActionSuccess) {
        _state = result.newState;
        if (GameEngine.isGameOver(_state!)) {
          _turnTimer?.cancel();
          _turnStartedAt = null;
          _broadcastGameOver();
          return;
        }
        _broadcastState(logMessage: 'TURN_TIMEOUT');
        // If only one entity remains connected, award them the win.
        final activeCount = _players.length - _disconnectedPlayerIds.length;
        if (activeCount <= 1 && _players.length > 1) {
          _log('room:$id', 'LAST_ENTITY_STANDING — game ends by forfeit');
          _broadcastGameOver();
          _turnTimer?.cancel();
          return;
        }
        _resetTurnTimer();
      } else {
        // Never leave the clock dead if auto-resolution unexpectedly failed.
        _log('room:$id', 'TURN_TIMEOUT: auto-resolve failed for player=$playerId');
        _resetTurnTimer();
      }
    });
  }

  // ── Restore-from-save API ─────────────────────────────────────────────────

  /// Seeds this room with [savedState] from a previously saved game.
  ///
  /// Must be called by the host (first joiner) before the game starts.
  /// [hostSlotIndex] is the 0-based slot the host occupied in the original game.
  /// Returns an error string on failure, null on success.
  String? restoreFromSave({
    required GameState savedState,
    required int hostSlotIndex,
    required String hostPlayerId,
  }) {
    if (hostPlayerId != _hostPlayerId) return 'NOT_HOST';
    if (_state != null) return 'GAME_ALREADY_STARTED';
    if (_savedState != null) return 'RESTORE_ALREADY_SEEDED';
    if (!SaveRestore.isValid(savedState)) return 'INVALID_RESTORE_STATE';
    if (hostSlotIndex < 0 || hostSlotIndex >= savedState.players.length) {
      return 'INVALID_HOST_SLOT';
    }
    _savedState = savedState;
    maxPlayers = savedState.players.length;
    _claimedSlots[hostPlayerId] = hostSlotIndex;
    _log('room:$id',
        'restore seeded: host=$hostPlayerId slot=$hostSlotIndex players=${savedState.players.length}');
    return null;
  }

  /// Assigns [playerId] to a slot in the saved game.
  ///
  /// For 2-player restores the second slot is auto-assigned when the room
  /// fills; this method is only needed for ≥ 3-player saves.
  /// Returns an error string on failure, null on success.
  String? claimSlot({
    required String playerId,
    required int slotIndex,
  }) {
    final saved = _savedState;
    if (saved == null) return 'NOT_A_RESTORE_ROOM';
    if (slotIndex < 0 || slotIndex >= saved.players.length) return 'INVALID_SLOT';
    if (_claimedSlots.containsValue(slotIndex)) return 'SLOT_ALREADY_CLAIMED';
    if (_claimedSlots.containsKey(playerId)) return 'ALREADY_CLAIMED_SLOT';
    _claimedSlots[playerId] = slotIndex;
    _log('room:$id', 'slot claimed: player=$playerId slot=$slotIndex');
    _tryStartRestored();
    return null;
  }

  /// Starts the restored game if every slot has been claimed.
  void _tryStartRestored() {
    final saved = _savedState;
    if (saved == null) return;
    if (_claimedSlots.length < saved.players.length) return;
    _startRestored(saved);
  }

  /// Builds a remapped [GameState] using the new player IDs and broadcasts it.
  void _startRestored(GameState saved) {
    _state = SaveRestore.remap(saved, _claimedSlots);
    final newPlayers = _state!.players;

    _log('room:$id', 'game RESTORED — ${newPlayers.length} players from save');
    _resetTurnTimer();
    _broadcastState(logMessage: 'GAME_RESTORED');
  }

  // ── Normal game start ─────────────────────────────────────────────────────

  void _startGame() {
    _state = GameState.newGame(players: _players, boardSize: boardSize);
    _log('room:$id', 'game STARTED — ${_players.length} players, ${boardSize}x$boardSize board');
    _resetTurnTimer();
    _broadcastState(logMessage: 'GAME_START');
  }

  void _broadcastState({String? logMessage}) {
    _broadcast(GameMessage.gameStateUpdate(
      roomId: id,
      state: _state!,
      logMessage: logMessage,
      turnStartedAt: _turnStartedAt,
    ));
  }

  void _broadcastGameOver() {
    final scores = Scorer.areaScore(_state!.board);
    _log('room:$id', 'game OVER — scores: ${scores.map((k, v) => MapEntry(k.name, v))}');
    // Force the state to the scoring phase so clients whose game-over detection
    // relies on GamePhase (wired_game_provider._onGameState) correctly
    // transition their UI to the game-over screen.
    _state = _state!.copyWith(phase: GamePhase.scoring);
    _broadcastState(logMessage: 'GAME_OVER');
    _broadcast(GameMessage(
      type: MessageType.gameOver,
      roomId: id,
      payload: {
        'scores': scores.map((k, v) => MapEntry(k.name, v)),
      },
    ));
  }

  void _broadcast(GameMessage message) {
    final json = message.toJsonString();
    for (final channel in _connections.values) {
      try {
        channel.sink.add(json);
      } catch (e) {
        _log('room:$id', 'broadcast error (stale sink): $e');
      }
    }
  }

  /// Returns the display name of [playerId], or '?' if not found.
  String playerDisplayName(String playerId) {
    return _players
        .firstWhere(
          (p) => p.id == playerId,
          orElse: () => Player(id: '', displayName: '?'),
        )
        .displayName;
  }

  /// Broadcasts a chat message from [senderId] to all currently-connected
  /// players.  Only active connections receive it — late joiners see nothing.
  void broadcastChat(String senderId, String senderName, String text) {
    // Strip '>' from senderName so the CHAT> log format stays unambiguous.
    final safeName = senderName.replaceAll('>', '');
    _broadcast(GameMessage(
      type: MessageType.chat,
      roomId: id,
      payload: {'senderId': senderId, 'senderName': safeName, 'text': text},
    ));
  }

  /// Cancels all pending timers.  Called by [RoomManager] when the room is reaped.
  void dispose() {
    _turnTimer?.cancel();
    for (final t in _reconnectTimers.values) {
      t.cancel();
    }
    _reconnectTimers.clear();
    _disconnectedPlayerIds.clear();
    _claimedSlots.clear();
    _reconnectTokens.clear();
  }

  void _sendError(String? playerId, String reason) {
    if (playerId == null) return;
    final channel = _connections[playerId];
    channel?.sink.add(
      GameMessage.error(reason: reason, roomId: id, playerId: playerId)
          .toJsonString(),
    );
  }
}
