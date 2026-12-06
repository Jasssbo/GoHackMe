import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:go_engine/go_engine.dart';

import 'i_game_transport.dart';
import 'lan_discovery_service.dart';
import 'connected_player.dart';

// ── _ClientConnection (internal) ───────────────────────────────────────────

/// Maximum bytes buffered per TCP connection before the connection is dropped.
/// Matches the Wired server's 64 KB cap so populated 19×19 GameState snapshots
/// and restoreGame payloads (~15 KB) never trigger false buffer overflows.
const _kMaxLanMessageBytes = 65536;

class _ClientConn {
  final Socket socket;
  String? playerId;
  final StringBuffer _buf = StringBuffer();
  DateTime lastSeen = DateTime.now(); // updated on every pong received

  _ClientConn(this.socket);

  /// Appends incoming bytes and drains complete newline-terminated messages.
  /// Returns null if the buffer limit is exceeded (caller must drop the conn).
  Iterable<String>? feed(List<int> data) {
    _buf.write(utf8.decode(data, allowMalformed: true));
    if (_buf.length > _kMaxLanMessageBytes) return null; // signal overflow
    final raw = _buf.toString();
    final lines = raw.split('\n');
    _buf.clear();
    // The last element is an incomplete fragment (possibly empty).
    if (lines.isNotEmpty) _buf.write(lines.last);
    return lines.take(lines.length - 1).where((l) => l.trim().isNotEmpty);
  }
}

// ── LanHostService ─────────────────────────────────────────────────────────

/// Runs a TCP game server on a random LAN port and broadcasts UDP beacons
/// for automatic discovery.
///
/// The host device is player 0.  Remote devices connect via TCP, send a
/// [MessageType.joinRoom] message, and from then on exchange
/// [GameMessage] JSON lines.
///
/// Implements [IGameTransport] so [LanGameNotifier] can treat host and client
/// uniformly (DIP).  [sendAction] replaces the old [applyHostAction] and
/// bypasses the socket layer, applying actions directly to the engine.
class LanHostService implements IGameTransport {
  // ── TCP server ────────────────────────────────────────────────────────────
  ServerSocket? _server;
  final _beacon = LanBeaconBroadcaster();
  final _clients = <String, _ClientConn>{}; // playerId → conn

  // ── Game state ────────────────────────────────────────────────────────────
  GameState? _state;
  late String _hostPlayerId;
  late String _hostDisplayName;
  late String _roomCode;
  late int _boardSize;
  late int _maxPlayers;
  final List<ConnectedPlayer> _pending = []; // players waiting for game start

  // ── Restore-from-save (Resume → LAN) ──────────────────────────────────────
  /// Non-null once the host has seeded this room with a validated save.
  GameState? _savedState;

  /// playerId → slot index in [_savedState].
  final Map<String, int> _claimedSlots = {};

  /// Player IDs that disconnected after the game started.
  /// They may reconnect; their subnets are zeroed-out on disconnect.
  final Set<String> _disconnectedPlayers = {};

  /// Timers that expire the reconnect window (30 s) for each disconnected
  /// player.  When the timer fires the player is permanently marked offline.
  final _reconnectTimers = <String, Timer>{};

  /// Per-player secret tokens issued on initial join and verified on mid-game
  /// reconnects to prevent slot hijacking via publicly broadcast UUIDs.
  final Map<String, String> _reconnectTokens = {};
  static final _rng = Random.secure();

  static String _generateReconnectToken() => List<int>.generate(
        16,
        (_) => _rng.nextInt(256),
      ).map((b) => b.toRadixString(16).padLeft(2, '0')).join();

  // ── Streams ───────────────────────────────────────────────────────────────
  final _stateCtrl = StreamController<GameState>.broadcast();
  final _logCtrl = StreamController<String>.broadcast();
  final _playersCtrl = StreamController<List<ConnectedPlayer>>.broadcast();

  // Host never emits transport errors to the notifier; exposed via interface
  // with a no-op controller so subscribers receive an orderly close on dispose.
  final _errorCtrl = StreamController<String>.broadcast();

  // ── Keepalive ─────────────────────────────────────────────────────────────
  Timer? _pingTimer;
  static const _kPingInterval = Duration(seconds: 5);
  static const _kPingTimeout = Duration(seconds: 15);
  // ── Turn timer ───────────────────────────────────────────────
  Timer? _turnTimer;
  static const _kTurnTimeout = Duration(seconds: 15);
  static const _kReconnectGrace = Duration(seconds: 30);  Timer? _countdownTimer;  @override
  Stream<GameState> get stateStream => _stateCtrl.stream;
  @override
  Stream<String> get logStream => _logCtrl.stream;
  @override
  Stream<String> get errorStream => _errorCtrl.stream;
  @override
  Stream<List<ConnectedPlayer>> get playerListStream => _playersCtrl.stream;
  @override
  // LAN play is real-time; no clock-sync needed.
  Stream<DateTime?> get turnStartedAtStream => const Stream.empty();

  List<ConnectedPlayer> get players => List.unmodifiable(_pending);
  GameState? get currentState => _state;
  String get roomCode => _roomCode;
  bool get gameStarted => _state != null;

  // ── Start ─────────────────────────────────────────────────────────────────

  /// Binds the server socket, begins advertising, and returns the TCP port.
  Future<int> startServer({
    required String roomCode,
    required String hostPlayerId,
    required String hostDisplayName,
    required int boardSize,
    required int maxPlayers,
  }) async {
    _roomCode = roomCode;
    _hostPlayerId = hostPlayerId;
    _hostDisplayName = hostDisplayName;
    _boardSize = boardSize;
    _maxPlayers = maxPlayers;

    _server = await ServerSocket.bind(InternetAddress.anyIPv4, 0);
    final port = _server!.port;

    _pending.add(ConnectedPlayer(id: hostPlayerId, displayName: hostDisplayName));
    _playersCtrl.add(players);

    final room = LanRoom(
      roomCode: roomCode,
      hostAddress: InternetAddress.anyIPv4,
      tcpPort: port,
      hostName: hostDisplayName,
      boardSize: boardSize,
      maxPlayers: maxPlayers,
      currentPlayers: 1,
      lastSeen: DateTime.now(),
    );
    await _beacon.start(room);

    _server!.listen(_onClientSocket);
    _pingTimer = Timer.periodic(_kPingInterval, (_) => _pingAll());
    _log('HOST_READY port=$port ROOM:$roomCode');
    return port;
  }

  // ── Incoming client connection ────────────────────────────────────────────

  void _onClientSocket(Socket socket) {
    try {
      socket.setOption(SocketOption.tcpNoDelay, true);
    } catch (_) {}
    _log('CLIENT_CONNECTED: ${socket.remoteAddress.address}');
    final conn = _ClientConn(socket);

    socket.listen(
      (data) {
        final lines = conn.feed(data);
        if (lines == null) {
          // Buffer overflow: drop the connection to prevent memory exhaustion.
          _log('TCP_OVERFLOW: dropping connection from ${socket.remoteAddress.address}');
          socket.destroy();
          return;
        }
        for (final line in lines) {
          _handleLine(conn, line);
        }
      },
      onDone: () => _onClientGone(conn),
      onError: (_) => _onClientGone(conn),
      cancelOnError: true,
    );
  }

  void _handleLine(_ClientConn conn, String line) {
    // Malformed payload types from an untrusted peer must never crash the host.
    try {
      _handleLineUnsafe(conn, line);
    } catch (_) {
      try {
        _sendTo(conn, GameMessage.error(reason: 'INVALID_PAYLOAD'));
      } catch (_) {}
    }
  }

  void _handleLineUnsafe(_ClientConn conn, String line) {
    GameMessage msg;
    try {
      msg = GameMessage.fromJsonString(line);
    } catch (_) {
      return;
    }

    // Ping/pong are handled before the player-ID check because they carry no ID.
    if (msg.type == MessageType.ping) {
      _sendTo(conn, GameMessage.pong());
      return;
    }
    if (msg.type == MessageType.pong) {
      conn.lastSeen = DateTime.now();
      return;
    }

    final pid = msg.playerId;
    if (pid == null) return;

    // Identity enforcement: after join, ignore any message whose playerId
    // does not match the player ID bound to this socket connection.
    // This prevents a connected client from impersonating another player.
    if (msg.type != MessageType.joinRoom && conn.playerId != pid) return;

    switch (msg.type) {
      case MessageType.joinRoom:
        _handleJoin(conn, pid, msg);
      case MessageType.placeStone:
        if (!_isCurrentPlayer(pid)) return;
        final x = msg.payload['x'] as int?;
        final y = msg.payload['y'] as int?;
        if (x != null && y != null) {
          _applyResult(GameEngine.placeStone(_state!, pid, Position(x, y)));
        }
      case MessageType.pass:
        if (!_isCurrentPlayer(pid)) return;
        _applyResult(GameEngine.pass(_state!, pid));
      case MessageType.performAttack:
        if (!_isCurrentPlayer(pid)) return;
        try {
          // Overwrite attackerPlayerId with the socket-verified pid to prevent
          // a client from attributing the attack to a different player identity.
          final rawAction = Map<String, dynamic>.from(msg.payload)
            ..['attackerPlayerId'] = pid;
          final a = AttackAction.fromJson(rawAction);
          _applyResult(GameEngine.launchAttack(_state!, a));
        } catch (e) {
          _log('ATTACK_PARSE_ERROR: $e');
        }
      case MessageType.endAttackPhase:
        if (!_isCurrentPlayer(pid)) return;
        _applyResult(GameEngine.endAttackPhase(_state!, pid));
      case MessageType.restoreGame:
        final err = _handleRestoreGame(pid, msg);
        if (err != null) _sendTo(conn, GameMessage.error(reason: err));
      case MessageType.claimSlot:
        final err = _handleClaimSlot(pid, msg);
        if (err != null) _sendTo(conn, GameMessage.error(reason: err));
      default:
        break;
    }
  }

  // ── Restore-from-save ─────────────────────────────────────────────────────

  /// Seeds the lobby with a saved [GameState]. Host only, pre-game only.
  /// Returns an error code on failure, null on success.
  String? _handleRestoreGame(String pid, GameMessage msg) {
    if (pid != _hostPlayerId) return 'NOT_HOST';
    if (_state != null) return 'GAME_ALREADY_STARTED';
    if (_savedState != null) return 'RESTORE_ALREADY_SEEDED';
    final stateJson = msg.payload['state'];
    final hostSlot = msg.payload['hostSlotIndex'];
    if (stateJson is! Map<String, dynamic>) return 'INVALID_RESTORE_STATE';
    if (hostSlot is! int) return 'INVALID_HOST_SLOT';
    final GameState saved;
    try {
      saved = GameState.fromJson(stateJson);
    } catch (_) {
      return 'INVALID_RESTORE_STATE';
    }
    if (!SaveRestore.isValid(saved)) return 'INVALID_RESTORE_STATE';
    if (hostSlot < 0 || hostSlot >= saved.players.length) {
      return 'INVALID_HOST_SLOT';
    }
    _savedState = saved;
    _maxPlayers = saved.players.length;
    _claimedSlots[pid] = hostSlot;
    _log('RESTORE_SEEDED host=$pid slot=$hostSlot players=${saved.players.length}');
    // The lobby may already be full (e.g. everyone joined before the seed).
    if (_pending.length >= _maxPlayers && _countdownTimer == null) {
      _startCountdown();
    }
    return null;
  }

  /// Assigns [pid] to a slot of the saved game (needed for ≥ 3 players).
  String? _handleClaimSlot(String pid, GameMessage msg) {
    final saved = _savedState;
    if (saved == null) return 'NOT_A_RESTORE_ROOM';
    if (_state != null) return 'GAME_ALREADY_STARTED';
    final slot = msg.payload['slotIndex'];
    if (slot is! int) return 'MISSING_SLOT_INDEX';
    if (slot < 0 || slot >= saved.players.length) return 'INVALID_SLOT';
    if (_claimedSlots.containsValue(slot)) return 'SLOT_ALREADY_CLAIMED';
    if (_claimedSlots.containsKey(pid)) return 'ALREADY_CLAIMED_SLOT';
    if (!_pending.any((p) => p.id == pid)) return 'NOT_IN_ROOM';
    _claimedSlots[pid] = slot;
    _log('SLOT_CLAIMED player=$pid slot=$slot');
    _tryStartRestored();
    return null;
  }

  /// Starts the restored game once every slot is claimed and the lobby is full.
  void _tryStartRestored() {
    final saved = _savedState;
    if (saved == null || _state != null) return;
    if (_pending.length < saved.players.length) return;
    if (_claimedSlots.length < saved.players.length) return;
    _countdownTimer?.cancel();
    _countdownTimer = null;
    _state = SaveRestore.remap(saved, _claimedSlots);
    _markGameInProgress();
    _stateCtrl.add(_state!);
    _broadcastStateUpdate('GAME_RESTORED');
    _log('GAME_RESTORED players=${_state!.players.length}');
    _resetTurnTimer();
  }

  void _markGameInProgress() {
    _beacon.updateRoom(LanRoom(
      roomCode: _roomCode,
      hostAddress: InternetAddress.anyIPv4,
      tcpPort: _server!.port,
      hostName: _hostDisplayName,
      boardSize: _boardSize,
      maxPlayers: _maxPlayers,
      currentPlayers: _pending.length,
      lastSeen: DateTime.now(),
      gameInProgress: true,
    ));
  }

  /// UUID v4 pattern — must match the format the Flutter client generates.
  static final _kUuidPattern = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
    caseSensitive: false,
  );

  void _handleJoin(_ClientConn conn, String pid, GameMessage msg) {
    // ── Validate player ID format to prevent log injection and spoofing ────
    if (!_kUuidPattern.hasMatch(pid)) {
      _sendTo(
        conn,
        const GameMessage(
          type: MessageType.error,
          payload: {'reason': 'INVALID_PLAYER_ID_FORMAT'},
        ),
      );
      conn.socket.close().ignore();
      return;
    }

    // ── Reject if a different socket already owns this UUID ────────────────
    // Without this check a second TCP client could claim an existing player's
    // ID and send actions on their behalf until the original socket speaks.
    if (_clients.containsKey(pid) && !_disconnectedPlayers.contains(pid)) {
      _sendTo(
        conn,
        const GameMessage(
          type: MessageType.error,
          payload: {'reason': 'DUPLICATE_PLAYER_ID'},
        ),
      );
      conn.socket.close().ignore();
      return;
    }

    // ── Reconnection: player was in the game but disconnected ──────────────
    if (_state != null && _disconnectedPlayers.contains(pid)) {
      final suppliedToken = msg.payload['reconnectToken'];
      final expectedToken = _reconnectTokens[pid];
      if (expectedToken != null &&
          (suppliedToken is! String || suppliedToken != expectedToken)) {
        _sendTo(
          conn,
          const GameMessage(
            type: MessageType.error,
            payload: {'reason': 'INVALID_RECONNECT_TOKEN'},
          ),
        );
        conn.socket.close().ignore();
        return;
      }
      _disconnectedPlayers.remove(pid);
      _reconnectTimers[pid]?.cancel();
      _reconnectTimers.remove(pid);
      conn.playerId = pid;
      _clients[pid] = conn;
      final displayName =
          _state!.players.firstWhere((p) => p.id == pid).displayName;
      _log('PLAYER_RECONNECTED: $displayName');
      // Send current state so the rejoinee is immediately in sync.
      _sendTo(
        conn,
        GameMessage(
          type: MessageType.gameStateUpdate,
          payload: {'state': _state!.toJson(), 'log': 'RECONNECTED'},
        ),
      );
      // Notify everyone.
      _broadcastAll(
        GameMessage(
          type: MessageType.playerJoined,
          payload: {'player': {'id': pid, 'displayName': displayName}},
        ),
      );
      return;
    }

    // ── Reject if game already started and this is NOT a reconnect ─────────
    if (_state != null) {
      if (_pending.length >= _maxPlayers) {
        _sendTo(
          conn,
          const GameMessage(
            type: MessageType.error,
            payload: {'reason': 'ROOM_FULL'},
          ),
        );
        return;
      }

      // ── New player joining a game already in progress ────────────────────
      final rawNameMid = msg.payload['displayName'] as String? ?? pid;
      final displayName = rawNameMid.length > 32 ? rawNameMid.substring(0, 32) : rawNameMid;
      conn.playerId = pid;
      _clients[pid] = conn;
      final token = _generateReconnectToken();
      _reconnectTokens[pid] = token;
      _pending.add(ConnectedPlayer(id: pid, displayName: displayName));
      _playersCtrl.add(players);

      // Splice the new player into the live GameState.
      final newPlayer = Player(id: pid, displayName: displayName);
      final newPlayers = [..._state!.players, newPlayer];
      _state = _state!.copyWith(
        players: newPlayers,
        subnets: {..._state!.subnets, pid: 0},
        captureCount: {..._state!.captureCount, pid: 0},
        patchShields: {..._state!.patchShields, pid: 0},
        backdoorBy: {..._state!.backdoorBy, pid: null},
      );

      _log('PLAYER_JOINED_MIDGAME: $displayName');

      // Send the joiner their private reconnectToken + current state.
      _sendTo(
        conn,
        GameMessage(
          type: MessageType.playerJoined,
          payload: {
            'player': {'id': pid, 'displayName': displayName},
            'reconnectToken': token,
          },
        ),
      );
      _sendTo(
        conn,
        GameMessage(
          type: MessageType.gameStateUpdate,
          payload: {'state': _state!.toJson(), 'log': 'WIRED_IN'},
        ),
      );
      // Notify everyone else without exposing the joiner's reconnectToken.
      final publicJoin = GameMessage(
        type: MessageType.playerJoined,
        payload: {'player': {'id': pid, 'displayName': displayName}},
      );
      for (final entry in _clients.entries) {
        if (entry.key != pid) _sendTo(entry.value, publicJoin);
      }
      // Broadcast updated state to all (so existing players see the new
      // player in the roster and the new subnet / player-list counts).
      _broadcastStateUpdate('>> NEW_NODE :: $displayName WIRED_IN');

      _beacon.updateRoom(LanRoom(
        roomCode: _roomCode,
        hostAddress: InternetAddress.anyIPv4,
        tcpPort: _server!.port,
        hostName: _hostDisplayName,
        boardSize: _boardSize,
        maxPlayers: _maxPlayers,
        currentPlayers: _pending.length,
        lastSeen: DateTime.now(),
        gameInProgress: true,
      ));
      return;
    }
    if (_pending.length >= _maxPlayers) {
      _sendTo(
        conn,
        const GameMessage(
          type: MessageType.error,
          payload: {'reason': 'ROOM_FULL'},
        ),
      );
      return;
    }

    final rawName = msg.payload['displayName'] as String? ?? pid;
    final displayName = rawName.length > 32 ? rawName.substring(0, 32) : rawName;
    conn.playerId = pid;
    _clients[pid] = conn;
    final token = _generateReconnectToken();
    _reconnectTokens[pid] = token;
    _pending.add(ConnectedPlayer(id: pid, displayName: displayName));
    _playersCtrl.add(players);

    // Send the new client a playerJoined message for every player that was
    // already in the room (including the host) so their waiting-room list
    // stays in sync.
    for (final existing in _pending) {
      if (existing.id == pid) continue; // skip themselves
      _sendTo(
        conn,
        GameMessage(
          type: MessageType.playerJoined,
          payload: {'player': {'id': existing.id, 'displayName': existing.displayName}},
        ),
      );
    }
    _beacon.updateRoom(LanRoom(
      roomCode: _roomCode,
      hostAddress: InternetAddress.anyIPv4,
      tcpPort: _server!.port,
      hostName: _hostDisplayName,
      boardSize: _boardSize,
      maxPlayers: _maxPlayers,
      currentPlayers: _pending.length,
      lastSeen: DateTime.now(),
    ));

    // Send secret reconnectToken privately to the joiner; broadcast public
    // playerJoined without token to everyone else.
    _sendTo(
      conn,
      GameMessage(
        type: MessageType.playerJoined,
        payload: {
          'player': {'id': pid, 'displayName': displayName},
          'reconnectToken': token,
        },
      ),
    );
    final publicJoin = GameMessage(
      type: MessageType.playerJoined,
      payload: {'player': {'id': pid, 'displayName': displayName}},
    );
    for (final entry in _clients.entries) {
      if (entry.key != pid) _sendTo(entry.value, publicJoin);
    }
    _log('PLAYER_JOINED: $displayName');

    if (_pending.length >= _maxPlayers) _startCountdown();
  }

  void _onClientGone(_ClientConn conn) {
    if (_disposed) return;
    final pid = conn.playerId;
    if (pid == null) return;
    _clients.remove(pid);

    if (_state == null) {
      // Pre-game: simply remove from the lobby and release any claimed restore slot.
      _pending.removeWhere((p) => p.id == pid);
      _claimedSlots.remove(pid);
      _reconnectTokens.remove(pid);
      if (_pending.length < _maxPlayers && _countdownTimer != null) {
        _countdownTimer!.cancel();
        _countdownTimer = null;
        _log('LAUNCH_ABORTED: player left lobby');
      }
      if (_server != null) {
        _beacon.updateRoom(LanRoom(
          roomCode: _roomCode,
          hostAddress: InternetAddress.anyIPv4,
          tcpPort: _server!.port,
          hostName: _hostDisplayName,
          boardSize: _boardSize,
          maxPlayers: _maxPlayers,
          currentPlayers: _pending.length,
          lastSeen: DateTime.now(),
          gameInProgress: false,
        ));
      }
      if (!_playersCtrl.isClosed) _playersCtrl.add(players);
      _log('PLAYER_LEFT_LOBBY: $pid');
      _broadcastAll(
          GameMessage(type: MessageType.playerLeft, payload: {'playerId': pid}));
      return;
    }

    // ── Mid-game disconnect ────────────────────────────────────────────────
    _disconnectedPlayers.add(pid);

    // 30-second window: if they don't reconnect, close their slot.
    _reconnectTimers[pid]?.cancel();
    _reconnectTimers[pid] = Timer(_kReconnectGrace, () {
      _disconnectedPlayers.remove(pid);
      _reconnectTimers.remove(pid);
      _reconnectTokens.remove(pid);
      _log('RECONNECT_TIMEOUT: $pid — slot permanently closed');
    });

    final name = _state!.players
        .firstWhere((p) => p.id == pid,
            orElse: () => Player(id: pid, displayName: pid))
        .displayName;
    _log('PLAYER_DISCONNECTED: $name');

    // Redistribute their subnets evenly among still-connected players.
    _redistributeSubnets(pid);

    _broadcastAll(
        GameMessage(type: MessageType.playerLeft, payload: {'playerId': pid}));

    // Broadcast updated state (new subnet values) and auto-skip if needed.
    _broadcastStateUpdate('>> SIGNAL_LOST :: $name DISCONNECTED');
    _autoSkipDisconnected();
    _resetTurnTimer();
  }

  /// Moves [playerId]'s subnets evenly to all currently connected players.
  void _redistributeSubnets(String playerId) {
    final amount = _state!.subnetsOf(playerId);
    if (amount <= 0) return;

    final active = _state!.players
        .where((p) => p.id != playerId && !_disconnectedPlayers.contains(p.id))
        .toList();
    if (active.isEmpty) return;

    final newSubnets = Map<String, int>.from(_state!.subnets);
    final share = amount ~/ active.length;
    var leftover = amount - share * active.length;
    for (final p in active) {
      final bonus = leftover > 0 ? 1 : 0;
      leftover -= bonus;
      newSubnets[p.id] = (newSubnets[p.id] ?? 0) + share + bonus;
    }
    newSubnets[playerId] = 0;
    _state = _state!.copyWith(subnets: newSubnets);
  }

  /// Auto-passes for every disconnected player that currently holds the
  /// active turn.  Loops until the current player is connected or the game
  /// ends.  Has a guard to avoid infinite loops if everyone disconnects.
  void _autoSkipDisconnected() {
    if (_state == null || _disconnectedPlayers.isEmpty) return;

    // hijackedVictimPlacement: if the hijacker (current player) disconnected,
    // auto-place at the first available board position so the game can proceed.
    if (_state!.phase == GamePhase.hijackedVictimPlacement &&
        _disconnectedPlayers.contains(_state!.currentPlayerId)) {
      final size = _state!.board.size;
      Position? autoPos;
      outer: for (var x = 0; x < size; x++) {
        for (var y = 0; y < size; y++) {
          final p = Position(x, y);
          if (_state!.board.at(p) == null) {
            autoPos = p;
            break outer;
          }
        }
      }
      if (autoPos != null) {
        final result =
            GameEngine.placeStone(_state!, _state!.currentPlayerId, autoPos);
        if (result is ActionSuccess) {
          _state = result.newState;
          _stateCtrl.add(_state!);
          _broadcastStateUpdate('>> AUTO_HIJACK_PLACE :: HIJACKER OFFLINE');
          if (GameEngine.isGameOver(_state!)) {
            _broadcastAll(
                GameMessage(type: MessageType.gameOver, payload: {}));
            _beacon.stop();
            _log('GAME_OVER');
            return;
          }
          // Fall through to the regular DDOS-skip loop below.
        }
      }
    }
    int guard = 0;
    final maxGuard = _state!.players.length;

    while (guard < maxGuard &&
        _state!.phase == GamePhase.attack &&
        _disconnectedPlayers.contains(_state!.currentPlayerId)) {
      guard++;
      final pid = _state!.currentPlayerId;
      final name = _state!.players
          .firstWhere((p) => p.id == pid,
              orElse: () => Player(id: pid, displayName: pid))
          .displayName;

      final result = GameEngine.pass(_state!, pid);
      if (result is ActionSuccess) {
        _state = result.newState;
        _stateCtrl.add(_state!);
        _broadcastStateUpdate('>> AUTO_SKIP :: $name OFFLINE');

        if (GameEngine.isGameOver(_state!)) {
          _broadcastAll(
              GameMessage(type: MessageType.gameOver, payload: {}));
          _beacon.stop();
          _log('GAME_OVER');
          return;
        }
      } else {
        break;
      }
    }
  }

  // ── Host action (no socket round-trip) ───────────────────────────────────

  /// Implements [IGameTransport.sendAction].
  ///
  /// Applies the action directly to the engine without a socket round-trip,
  /// ensuring the host's own moves are authoritative without latency.
  @override
  void sendAction(GameMessage msg) {
    // Restore handshake happens before the game exists (_state == null).
    if (msg.type == MessageType.restoreGame ||
        msg.type == MessageType.claimSlot) {
      final err = msg.type == MessageType.restoreGame
          ? _handleRestoreGame(_hostPlayerId, msg)
          : _handleClaimSlot(_hostPlayerId, msg);
      if (err != null) {
        _log('RESTORE_ERROR: $err');
        if (!_errorCtrl.isClosed) _errorCtrl.add(err);
      }
      return;
    }
    if (_state == null) return;
    if (!_isCurrentPlayer(_hostPlayerId)) return;
    switch (msg.type) {
      case MessageType.placeStone:
        final x = msg.payload['x'] as int?;
        final y = msg.payload['y'] as int?;
        if (x != null && y != null) {
          _applyResult(
              GameEngine.placeStone(_state!, _hostPlayerId, Position(x, y)));
        }
      case MessageType.pass:
        _applyResult(GameEngine.pass(_state!, _hostPlayerId));
      case MessageType.performAttack:
        try {
          // Enforce host identity — prevent the host's own UI from accidentally
          // attributing an attack to a different player.
          final rawAction = Map<String, dynamic>.from(msg.payload)
            ..['attackerPlayerId'] = _hostPlayerId;
          final a = AttackAction.fromJson(rawAction);
          _applyResult(GameEngine.launchAttack(_state!, a));
        } catch (e) {
          _log('ATTACK_PARSE_ERROR: $e');
        }
      default:
        break;
    }
  }

  // ── Start game ────────────────────────────────────────────────────────────
  /// Called automatically when the lobby fills; counts down 3 s then starts.
  void _startCountdown() {
    if (_countdownTimer != null) return;
    var remaining = 3;
    _log('ALL_NODES_WIRED — LAUNCHING_IN: $remaining');
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      remaining--;
      if (remaining > 0) {
        _log('LAUNCHING_IN: $remaining');
      } else {
        t.cancel();
        _countdownTimer = null;
        startGame();
      }
    });
  }
  void startGame() {
    if (_state != null) return;
    _countdownTimer?.cancel();
    _countdownTimer = null;

    // Restore room: never start a blank match. 2-player saves auto-assign the
    // remaining slot to the joiner; ≥3-player saves wait for claimSlot.
    final saved = _savedState;
    if (saved != null) {
      if (saved.players.length == 2) {
        for (final p in _pending) {
          if (_claimedSlots.containsKey(p.id)) continue;
          final free = List.generate(saved.players.length, (i) => i)
              .firstWhere((i) => !_claimedSlots.containsValue(i),
                  orElse: () => -1);
          if (free >= 0) _claimedSlots[p.id] = free;
        }
      }
      _tryStartRestored();
      return;
    }

    // Keep the beacon alive so disconnected players can still discover and
    // reconnect.  It will be stopped when the game ends.
    _markGameInProgress();

    final ps = _pending
        .map((p) => Player(id: p.id, displayName: p.displayName))
        .toList();
    _state = GameState.newGame(players: ps, boardSize: _boardSize);

    // Notify the host's own UI — clients get it via _broadcastStateUpdate.
    _stateCtrl.add(_state!);
    _broadcastStateUpdate('GAME_START');
    _log('GAME_STARTED players=${_pending.length}');
    _resetTurnTimer();
  }

  // ── Helpers ───────────────────────────────────────────────────────────────

  bool _isCurrentPlayer(String pid) =>
      _state != null && _state!.currentPlayerId == pid;
  void _resetTurnTimer() {
    _turnTimer?.cancel();
    if (_state == null || _state!.phase == GamePhase.scoring) return;
    final playerId = _state!.currentPlayerId;
    _turnTimer = Timer(_kTurnTimeout, () {
      if (_state == null) return;
      if (_state!.currentPlayerId != playerId) return;
      _log('TURN_TIMEOUT: auto-acting for player=$playerId phase=${_state!.phase.name}');
      final ActionResult result;
      if (_state!.phase == GamePhase.attack) {
        result = GameEngine.endAttackPhase(_state!, playerId);
      } else if (_state!.phase == GamePhase.hijackedVictimPlacement) {
        // pass() is invalid here; auto-place the hijacked stone (or cancel the
        // hijack) so the game cannot stall on an AFK hijacker.
        result = GameEngine.autoResolveHijackedPlacement(_state!);
      } else {
        result = GameEngine.pass(_state!, playerId);
      }
      if (result is ActionSuccess) {
        _state = result.newState;
        _stateCtrl.add(_state!);
        _broadcastStateUpdate('TURN_TIMEOUT');
        if (GameEngine.isGameOver(_state!)) {
          _broadcastAll(GameMessage(type: MessageType.gameOver, payload: {}));
          _beacon.stop();
          _turnTimer?.cancel();
          _log('GAME_OVER');
          return;
        }
        _autoSkipDisconnected();
        if (_checkLastEntityStanding()) return;
        _resetTurnTimer();
      } else {
        _resetTurnTimer(); // keep the clock running
      }
    });
  }

  /// Returns true (and ends the game) if only one entity is still connected.
  /// Only triggers when the game started with more than one player.
  bool _checkLastEntityStanding() {
    if (_state == null) return false;
    if (_state!.players.length <= 1) return false;
    final active = _state!.players
        .where((p) => !_disconnectedPlayers.contains(p.id))
        .toList();
    if (active.length != 1) return false;
    final winner = active.first;
    _log('LAST_ENTITY_STANDING: ${winner.displayName} wins by forfeit');
    _broadcastStateUpdate('>> LAST_ENTITY_STANDING :: ${winner.displayName} WINS BY FORFEIT');
    _broadcastAll(GameMessage(type: MessageType.gameOver, payload: {}));
    _beacon.stop();
    _turnTimer?.cancel();
    return true;
  }

  void _applyResult(ActionResult result) {
    switch (result) {
      case ActionSuccess(:final newState, :final logMessage):
        _state = newState;
        _stateCtrl.add(_state!);
        _broadcastStateUpdate(logMessage ?? '');

        if (GameEngine.isGameOver(_state!)) {
          _broadcastAll(GameMessage(type: MessageType.gameOver, payload: {}));
          _beacon.stop(); // Room is finished — stop advertising.
          _turnTimer?.cancel();
          _log('GAME_OVER');
          return;
        }
        // Auto-skip any disconnected players who now hold the turn.
        _autoSkipDisconnected();
        _resetTurnTimer();

      case ActionFailure(:final reason):
        _log('ACTION_ERROR: $reason');
    }
  }

  bool _disposed = false;

  void _broadcastStateUpdate(String log) {
    if (_disposed || _state == null) return;
    final msg = GameMessage(
      type: MessageType.gameStateUpdate,
      payload: {'state': _state!.toJson(), 'log': log},
    );
    _broadcastAll(msg);
    if (log.isNotEmpty && !_logCtrl.isClosed) _logCtrl.add(log);
  }

  void _broadcastAll(GameMessage msg) {
    final line = '${msg.toJsonString()}\n';
    for (final conn in _clients.values) {
      try {
        // Never call unawaited `socket.flush()`: IOSink.flush() binds the sink
        // asynchronously and causes subsequent synchronous writes on the same
        // tick to throw StateError("StreamSink is bound to a stream").
        conn.socket.write(line);
      } catch (_) {}
    }
  }

  void _sendTo(_ClientConn conn, GameMessage msg) {
    try {
      conn.socket.write('${msg.toJsonString()}\n');
    } catch (_) {}
  }

  void _log(String msg) {
    if (!_disposed && !_logCtrl.isClosed) {
      _logCtrl.add(msg);
    }
  }

  /// Sends a ping to all connected clients and drops any that have not
  /// responded within [_kPingTimeout].
  void _pingAll() {
    final now = DateTime.now();
    final stale = _clients.values
        .where((c) => now.difference(c.lastSeen) > _kPingTimeout)
        .toList();
    for (final c in stale) {
      _log('PING_TIMEOUT: ${c.playerId ?? "unknown"}');
      _onClientGone(c);
      c.socket.close().ignore();
    }
    _broadcastAll(GameMessage.ping());
  }

  // ── Dispose ───────────────────────────────────────────────────────────────

  @override
  void onAppResumed() {}

  @override
  Future<void> dispose() async {
    _disposed = true;
    _pingTimer?.cancel();
    _pingTimer = null;
    _turnTimer?.cancel();
    _turnTimer = null;
    _countdownTimer?.cancel();
    _countdownTimer = null;
    for (final t in _reconnectTimers.values) { t.cancel(); }
    _reconnectTimers.clear();
    _beacon.stop();
    for (final c in _clients.values) {
      try {
        await c.socket.close();
      } catch (_) {}
    }
    _clients.clear();
    _claimedSlots.clear();
    _reconnectTokens.clear();
    await _server?.close();
    _server = null;
    if (!_stateCtrl.isClosed) await _stateCtrl.close();
    if (!_logCtrl.isClosed) await _logCtrl.close();
    if (!_playersCtrl.isClosed) await _playersCtrl.close();
    if (!_errorCtrl.isClosed) await _errorCtrl.close();
  }
}
