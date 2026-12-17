import 'dart:async';
import 'dart:io';

import 'package:go_engine/go_engine.dart';

import 'i_game_transport.dart';
import 'connected_player.dart';
import 'lan_line_framer.dart';

// ── LanClientService ───────────────────────────────────────────────────────────────

/// Connects to a LAN host over TCP and exchanges [GameMessage] JSON lines.
///
/// After calling [connect], the caller should listen on [stateStream] for
/// authoritative [GameState] updates and use [sendAction] to dispatch player
/// actions.
class LanClientService implements IGameTransport {
  Socket? _socket;
  StreamSubscription<List<int>>? _socketSub;
  final LanLineFramer _framer = LanLineFramer(maxLineBytes: _kMaxBufBytes);

  // ── Keepalive ────────────────────────────────────────────────────────────
  Timer? _pingTimer;
  DateTime _lastPong = DateTime.now();
  static const _kPingInterval = Duration(seconds: 5);
  static const _kPingTimeout = Duration(seconds: 15);

  // ── Reconnection state ─────────────────────────────────────────────────
  InternetAddress? _lastHostAddress;
  int? _lastTcpPort;
  String? _lastPlayerId;
  String? _lastDisplayName;
  String? _lastRoomCode;
  String? _reconnectToken;
  bool _disposed = false;
  Timer? _reconnectTimer;
  int _reconnectAttempts = 0;
  /// Backoff 3, 6, 9, 9, 9 s: the last retry lands at 36 s, inside the
  /// host's reconnect grace (RoomTurnController.defaultReconnectGrace, 45 s).
  static const _kMaxReconnectAttempts = 5;

  final StreamController<GameState> _stateCtrl =
      StreamController<GameState>.broadcast();
  final StreamController<String> _logCtrl =
      StreamController<String>.broadcast();
  final StreamController<String> _errorCtrl =
      StreamController<String>.broadcast();
  final StreamController<List<ConnectedPlayer>> _playersCtrl =
      StreamController<List<ConnectedPlayer>>.broadcast();

  final List<ConnectedPlayer> _players = [];

  @override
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

  bool get isConnected => _socket != null;

  // ── Connect ───────────────────────────────────────────────────────────────

  Future<void> connect({
    required InternetAddress hostAddress,
    required int tcpPort,
    required String playerId,
    required String displayName,
    required String roomCode,
  }) async {
    // Keep _reconnectToken only when reconnecting to the same session.
    if (_lastPlayerId != playerId || _lastRoomCode != roomCode) {
      _reconnectToken = null;
    }
    // Store params so _scheduleReconnect() can retry the same connection.
    _lastHostAddress = hostAddress;
    _lastTcpPort = tcpPort;
    _lastPlayerId = playerId;
    _lastDisplayName = displayName;
    _lastRoomCode = roomCode;

    // Cancel any running keepalive or pending reconnect timer before re-opening.
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _pingTimer?.cancel();
    _pingTimer = null;

    // Close any existing socket without touching the stream controllers.
    // The provider always creates a fresh LanClientService before calling
    // connect(), so controllers are already open and subscriptions are already
    // attached — destroying them here would break those subscriptions.
    await _socketSub?.cancel();
    _socketSub = null;
    if (_socket != null) {
      await _socket!.close();
      _socket = null;
    }
    _framer.clear();
    _players.clear();

    _socket = await Socket.connect(hostAddress, tcpPort,
        timeout: const Duration(seconds: 5));
    try {
      _socket!.setOption(SocketOption.tcpNoDelay, true);
    } catch (_) {}

    _socketSub = _socket!.listen(
      _onData,
      onDone: () {
        _socket = null;
        _socketSub = null;
        _pingTimer?.cancel();
        _pingTimer = null;
        if (!_disposed && !_logCtrl.isClosed) {
          _logCtrl.add('DISCONNECTED — RECONNECTING...');
          _scheduleReconnect();
        }
      },
      onError: (e) {
        _socket = null;
        _socketSub = null;
        _pingTimer?.cancel();
        _pingTimer = null;
        if (!_disposed && !_logCtrl.isClosed) {
          _logCtrl.add('TCP_ERROR: $e — RECONNECTING...');
          _scheduleReconnect();
        }
      },
      cancelOnError: true,
    );

    // Introduce ourselves
    sendAction(GameMessage.joinRoom(
      playerId: playerId,
      roomId: roomCode,
      displayName: displayName,
      reconnectToken: _reconnectToken,
    ));

    // Seed the local player list with ourselves.
    _players.add(ConnectedPlayer(id: playerId, displayName: displayName));
    _playersCtrl.add(List.unmodifiable(_players));

    // Start keepalive — send ping every 5 s, error out if host goes silent.
    _lastPong = DateTime.now();
    _pingTimer = Timer.periodic(_kPingInterval, (_) {
      if (DateTime.now().difference(_lastPong) > _kPingTimeout) {
        _errorCtrl.add('HOST_TIMEOUT');
        dispose();
        return;
      }
      sendAction(GameMessage.ping());
    });
  }
  // ── Reconnection ───────────────────────────────────────────────────────────

  void _scheduleReconnect() {
    if (_disposed || _reconnectTimer?.isActive == true) return;
    if (_reconnectAttempts >= _kMaxReconnectAttempts) {
      _errorCtrl.add('HOST_DISCONNECTED');
      return;
    }
    _reconnectAttempts++;
    _logCtrl
        .add('RECONNECT_ATTEMPT: $_reconnectAttempts/$_kMaxReconnectAttempts');
    _reconnectTimer =
        Timer(Duration(seconds: (_reconnectAttempts * 3).clamp(3, 9)), () async {
      _reconnectTimer = null;
      if (_disposed) return;
      try {
        await connect(
          hostAddress: _lastHostAddress!,
          tcpPort: _lastTcpPort!,
          playerId: _lastPlayerId!,
          displayName: _lastDisplayName!,
          roomCode: _lastRoomCode!,
        );
        _reconnectAttempts = 0;
      } catch (_) {
        _scheduleReconnect();
      }
    });
  }

  @override
  void onAppResumed() {
    if (_disposed || _socket != null || _lastHostAddress == null) return;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _reconnectAttempts = 0;
    if (!_logCtrl.isClosed) _logCtrl.add('LIFECYCLE_RESUMED — RECONNECTING');
    unawaited(
      connect(
        hostAddress: _lastHostAddress!,
        tcpPort: _lastTcpPort!,
        playerId: _lastPlayerId!,
        displayName: _lastDisplayName!,
        roomCode: _lastRoomCode!,
      ).then((_) {
        _reconnectAttempts = 0;
      }).catchError((Object _) {
        if (!_disposed) _scheduleReconnect();
      }),
    );
  }
  // ── Send ──────────────────────────────────────────────────────────────────

  @override
  void sendAction(GameMessage msg) {
    try {
      // Never call unawaited `_socket?.flush()`: IOSink.flush() binds the sink
      // asynchronously and causes consecutive synchronous writes in the same
      // microtask to throw StateError("StreamSink is bound to a stream").
      _socket?.write('${msg.toJsonString()}\n');
    } catch (e) {
      _errorCtrl.add('SEND_ERROR: $e');
    }
  }

  // ── Incoming data ─────────────────────────────────────────────────────────

  /// Maximum bytes buffered before treating the connection as hostile and
  /// dropping it — matches host-side and Wired server 64 KB limits so 19×19
  /// GameState snapshots never overflow the buffer.
  static const _kMaxBufBytes = 65536;

  void _onData(List<int> data) {
    final lines = _framer.feed(data);
    // Guard against a rogue host sending a giant payload with no newline.
    if (lines == null) {
      _errorCtrl.add('HOST_MESSAGE_TOO_LARGE');
      dispose();
      return;
    }
    for (final line in lines) {
      _handleLine(line);
    }
  }

  void _handleLine(String line) {
    try {
      _handleLineUnsafe(line);
    } catch (e) {
      if (!_disposed && !_logCtrl.isClosed) {
        _logCtrl.add('INVALID_PAYLOAD: $e');
      }
    }
  }

  void _handleLineUnsafe(String line) {
    if (_disposed) return;
    GameMessage msg;
    try {
      msg = GameMessage.fromJsonString(line);
    } catch (_) {
      return;
    }

    switch (msg.type) {
      case MessageType.ping:
        // Host is checking we are alive — reply immediately.
        sendAction(GameMessage.pong());

      case MessageType.pong:
        _lastPong = DateTime.now();

      case MessageType.gameStateUpdate:
        final stateJson = msg.payload['state'];
        if (stateJson is Map<String, dynamic>) {
          try {
            _stateCtrl.add(GameState.fromJson(stateJson));
          } catch (e) {
            _logCtrl.add('STATE_PARSE_ERROR: $e');
          }
        }
        final rawLog = msg.payload['log'];
        if (rawLog is String && rawLog.isNotEmpty) _logCtrl.add(rawLog);

      case MessageType.error:
        final rawReason = msg.payload['reason'];
        final reason = rawReason is String ? rawReason : 'UNKNOWN_ERROR';
        _errorCtrl.add(reason);
        _logCtrl.add('ERROR: $reason');

      case MessageType.playerJoined:
        final player = msg.payload['player'];
        if (player is Map<String, dynamic>) {
          final rawId = player['id'];
          final rawName = player['displayName'];
          final id = rawId is String ? rawId : '';
          final name = rawName is String ? rawName : '?';
          final tok = msg.payload['reconnectToken'];
          if (id == _lastPlayerId && tok is String && tok.isNotEmpty) {
            _reconnectToken = tok;
          }
          if (id.isNotEmpty && _players.every((p) => p.id != id)) {
            _players.add(ConnectedPlayer(id: id, displayName: name));
            _playersCtrl.add(List.unmodifiable(_players));
          }
          _logCtrl.add('PLAYER_JOINED: $name');
        }

      case MessageType.playerLeft:
        final rawId = msg.payload['playerId'];
        final id = rawId is String ? rawId : '';
        if (id.isNotEmpty) {
          final leaving = _players.where((p) => p.id == id).firstOrNull;
          _players.removeWhere((p) => p.id == id);
          _playersCtrl.add(List.unmodifiable(_players));
          _logCtrl.add('PLAYER_LEFT: ${leaving?.displayName ?? id}');
        }

      case MessageType.gameOver:
        _logCtrl.add('GAME_OVER');

      default:
        break;
    }
  }

  // ── Dispose ───────────────────────────────────────────────────────────────

  @override
  Future<void> dispose() async {
    _disposed = true;
    _reconnectToken = null;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _pingTimer?.cancel();
    _pingTimer = null;
    await _socketSub?.cancel();
    _socketSub = null;
    await _socket?.close();
    _socket = null;
    _framer.clear();
    _players.clear();
    if (!_stateCtrl.isClosed) await _stateCtrl.close();
    if (!_logCtrl.isClosed) await _logCtrl.close();
    if (!_errorCtrl.isClosed) await _errorCtrl.close();
    if (!_playersCtrl.isClosed) await _playersCtrl.close();
  }
}
