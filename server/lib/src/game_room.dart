import 'dart:async';
import 'dart:math';

import 'package:go_engine/go_engine.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'server_support.dart';

typedef OnEmpty = void Function();

/// A single game room managing up to 4 connected players.
///
/// [GameRoom] holds the authoritative [GameState] and fans out every state
/// update to all connected clients.
class GameRoom {
  final String id;
  final int boardSize;
  final OnEmpty onEmpty;

  /// Shared turn / timeout / forfeit authority (null until the game starts).
  RoomTurnController? _game;
  GameState? get _state => _game?.state;
  final _connections = <String, WebSocketChannel>{}; // playerId → channel
  final _players = <Player>[];

  /// The player who created the room (first to join).
  /// Only the host may trigger a force-start before the room fills.
  String? _hostPlayerId;

  /// Players that disconnected mid-game and are waiting within the reconnect
  /// grace window ([_reconnectGrace]).  The room stays alive until their timers expire.
  final _disconnectedPlayerIds = <String>{};
  final _eliminatedPlayerIds = <String>{};
  final _reconnectTimers = <String, Timer>{};
  final _reconnectTokens = <String, String>{};
  static const _kReconnectGrace = RoomTurnController.defaultReconnectGrace;
  static final _rng = Random.secure();

  static String _generateReconnectToken() => List<int>.generate(
        16,
        (_) => _rng.nextInt(256),
      ).map((b) => b.toRadixString(16).padLeft(2, '0')).join();

  // ── Turn clock (enforced by [RoomTurnController]) ─────────────────────────
  static const _kTurnTimeout = RoomTurnController.defaultTurnTimeout;
  static const _kPsycheTurnTimeout =
      RoomTurnController.defaultPsycheTurnTimeout;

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
    DateTime Function()? clock,
  })  : _turnTimeout = turnTimeout,
        _psycheTurnTimeout = psycheTurnTimeout,
        _reconnectGrace = reconnectGrace,
        _clock = clock ?? DateTime.now {
    _lastActivityAt = _clock();
  }

  // ── Inactivity tracking ───────────────────────────────────────────────────

  final DateTime Function() _clock;
  late DateTime _lastActivityAt;

  /// Wall-clock time of the last player-initiated action (join, game action,
  /// chat, force-start, restore). Server-driven auto-passes do not count, so
  /// [RoomManager] can reap rooms that players have abandoned.
  DateTime get lastActivityAt => _lastActivityAt;

  void _touch() => _lastActivityAt = _clock();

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
    _touch();
    if (_closed) return 'ROOM_CLOSED';
    if (_eliminatedPlayerIds.contains(player.id)) {
      return 'PLAYER_ELIMINATED';
    }

    // Reconnect: player was in the game but temporarily disconnected.
    if (_disconnectedPlayerIds.contains(player.id)) {
      final expectedToken = _reconnectTokens[player.id];
      if (expectedToken != null && reconnectToken != expectedToken) {
        serverLog('room:$id', 'rejected reconnect for ${player.id}: INVALID_RECONNECT_TOKEN');
        return 'INVALID_RECONNECT_TOKEN';
      }
      _disconnectedPlayerIds.remove(player.id);
      _game?.markReconnected(player.id);
      _reconnectTimers[player.id]?.cancel();
      _reconnectTimers.remove(player.id);
      _connections[player.id] = channel;
      serverLog('room:$id', 'player RECONNECTED: ${player.id} (${player.displayName})');
      // Immediately sync the returning player (including current turn clock).
      channel.sink.add(GameMessage.gameStateUpdate(
        roomId: id,
        state: _state!,
        logMessage: 'RECONNECTED',
        turnStartedAt: _game?.turnStartedAt,
      ).toJsonString());
      _broadcast(GameMessage(
        type: MessageType.playerJoined,
        roomId: id,
        payload: {'player': player.toJson()},
      ));
      return null;
    }

    if (isStarted) return 'GAME_ALREADY_STARTED';
    if (isFull) return 'ROOM_FULL';
    if (_players.any((p) => p.id == player.id)) return 'ALREADY_IN_ROOM';

    _players.add(player);
    _connections[player.id] = channel;
    final token = _generateReconnectToken();
    _reconnectTokens[player.id] = token;
    // First to join is the room host.
    _hostPlayerId ??= player.id;
    serverLog('room:$id', 'player joined: ${player.id} (${player.displayName}) [${_players.length}/$maxPlayers]');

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
    _touch();
    if (requesterId != _hostPlayerId) return 'NOT_HOST';
    if (_state != null) return 'GAME_ALREADY_STARTED';
    if (_players.length < 2) return 'NOT_ENOUGH_PLAYERS';
    _startGame();
    return null;
  }

  void removePlayer(String playerId) {
    if (_closed) return;
    _connections.remove(playerId);

    // Mid-game disconnect: keep slot alive for the reconnect grace period.
    if (_state != null && _players.any((p) => p.id == playerId)) {
      serverLog('room:$id', 'player DISCONNECTED (mid-game): $playerId — grace ${_reconnectGrace.inSeconds}s');
      _disconnectedPlayerIds.add(playerId);
      _game?.markDisconnected(playerId);
      _reconnectTimers[playerId]?.cancel();
      _reconnectTimers[playerId] = Timer(_reconnectGrace, () {
        _disconnectedPlayerIds.remove(playerId);
        _reconnectTimers.remove(playerId);
        _reconnectTokens.remove(playerId);
        _eliminatedPlayerIds.add(playerId);
        // Keep _state.players indices intact so surviving players' StoneColors
        // never shift in 3/4-player matches.
        serverLog('room:$id', 'player TIMED OUT after ${_reconnectGrace.inSeconds}s: $playerId');
        _broadcast(GameMessage(
          type: MessageType.playerLeft,
          roomId: id,
          payload: {'playerId': playerId, 'reason': 'TIMED_OUT'},
        ));
        // Forfeit only after the grace period expires without reconnection;
        // the controller also resolves the eliminated player's turns.
        _game?.markEliminated(playerId);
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
      serverLog('room:$id', 'host left pre-game: $playerId — closing room');
      close();
      onEmpty();
      return;
    }

    // Pre-game guest or player not found: immediate removal.
    serverLog('room:$id', 'player left (pre-game): $playerId');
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
    _touch();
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
        serverLog('room:$id', 'placeStone: player=$verifiedPlayerId pos=($x,$y)');
        result = GameEngine.placeStone(
          _state!,
          verifiedPlayerId, // use server-verified id, not client-supplied
          Position(x, y),
        );

      case MessageType.pass:
        serverLog('room:$id', 'pass: player=$verifiedPlayerId');
        result = GameEngine.pass(_state!, verifiedPlayerId);

      case MessageType.endAttackPhase:
        serverLog('room:$id', 'endAttackPhase: player=$verifiedPlayerId');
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
        serverLog('room:$id', 'attack: player=$verifiedPlayerId type=${action.type.name} target=${action.targetPlayerId}');
        result = GameEngine.launchAttack(_state!, action);

      default:
        serverLog('room:$id', 'unknown action ${message.type.name} from $verifiedPlayerId');
        _sendError(verifiedPlayerId, 'UNKNOWN_ACTION');
        return;
    }

    if (_game!.commit(result) case ActionFailure(:final reason)) {
      serverLog('room:$id', 'action rejected: player=$verifiedPlayerId reason=$reason');
      _sendError(verifiedPlayerId, reason);
    }
  }

  // ── Internals ─────────────────────────────────────────────────────────────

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
    _touch();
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
    serverLog('room:$id',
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
    _touch();
    final saved = _savedState;
    if (saved == null) return 'NOT_A_RESTORE_ROOM';
    if (slotIndex < 0 || slotIndex >= saved.players.length) return 'INVALID_SLOT';
    if (_claimedSlots.containsValue(slotIndex)) return 'SLOT_ALREADY_CLAIMED';
    if (_claimedSlots.containsKey(playerId)) return 'ALREADY_CLAIMED_SLOT';
    _claimedSlots[playerId] = slotIndex;
    serverLog('room:$id', 'slot claimed: player=$playerId slot=$slotIndex');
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
    final restored = SaveRestore.remap(saved, _claimedSlots);
    serverLog('room:$id', 'game RESTORED — ${restored.players.length} players from save');
    _beginGame(restored, 'GAME_RESTORED');
  }

  // ── Normal game start ─────────────────────────────────────────────────────

  void _startGame() {
    serverLog('room:$id', 'game STARTED — ${_players.length} players, ${boardSize}x$boardSize board');
    _beginGame(
      GameState.newGame(players: List<Player>.of(_players), boardSize: boardSize),
      'GAME_START',
    );
  }

  void _beginGame(GameState initial, String logMessage) {
    // Players eliminated in a restored save stay out of the match.
    _eliminatedPlayerIds.addAll(initial.eliminatedPlayerIds);
    _game = RoomTurnController(
      initial,
      turnTimeout: _turnTimeout,
      psycheTurnTimeout: _psycheTurnTimeout,
      reconnectGrace: _reconnectGrace,
      onState: (_, log) => _broadcastState(logMessage: log),
      onGameOver: (_, scores, log) => _broadcastGameOver(scores, log),
      onLog: (msg) => serverLog('room:$id', msg),
    );
    // Assign before start(): the initial broadcast reads [_state].
    _game!.start(logMessage);
  }

  void _broadcastState({String? logMessage}) {
    _broadcast(GameMessage.gameStateUpdate(
      roomId: id,
      state: _state!,
      logMessage: logMessage,
      turnStartedAt: _game?.turnStartedAt,
    ));
  }

  /// Publishes the final (scoring-phase) state followed by `gameOver`.
  void _broadcastGameOver(Map<StoneColor, int> scores, String logMessage) {
    serverLog('room:$id', 'game OVER — scores: ${scores.map((k, v) => MapEntry(k.name, v))}');
    _broadcastState(logMessage: logMessage);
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
        serverLog('room:$id', 'broadcast error (stale sink): $e');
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
    _touch();
    // Strip '>' from senderName so the CHAT> log format stays unambiguous.
    final safeName = senderName.replaceAll('>', '');
    _broadcast(GameMessage(
      type: MessageType.chat,
      roomId: id,
      payload: {'senderId': senderId, 'senderName': safeName, 'text': text},
    ));
  }

  /// Notifies every connected client with `ROOM_CLOSED`, closes their
  /// sockets and drops all players. Does not call [onEmpty]; the caller
  /// decides how the room is reaped.
  void close() {
    if (_closed) return;
    _closed = true;
    _broadcast(GameMessage.error(reason: 'ROOM_CLOSED', roomId: id));
    // Snapshot first: closing a sink can synchronously fire the socket's
    // onDone → removePlayer, which must not mutate the map mid-iteration.
    final channels = _connections.values.toList();
    _connections.clear();
    _players.clear();
    dispose();
    for (final ch in channels) {
      try {
        ch.sink.close();
      } catch (_) {}
    }
  }

  /// Set by [close]; a closed room ignores late joins and disconnects.
  bool _closed = false;
  bool get isClosed => _closed;

  /// Cancels all pending timers.  Called by [RoomManager] when the room is reaped.
  void dispose() {
    _game?.dispose();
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
