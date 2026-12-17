import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:go_engine/go_engine.dart';
import 'package:http/http.dart' as http;
import 'package:web_socket_channel/web_socket_channel.dart';

import '../core/config/app_config.dart';
import 'i_game_transport.dart';
import 'connected_player.dart';

// ── WiredRoomInfo ─────────────────────────────────────────────────────────

/// A room visible in the Wired lobby browser.
class WiredRoomInfo {
  final String code;
  final int boardSize;
  final int playerCount;
  final int maxPlayers;
  final double? lat;
  final double? lon;
  final String? country;
  /// True when the game has already started but a player disconnected within
  /// their 30-second reconnect grace window — shown so they can rejoin.
  final bool reconnecting;

  const WiredRoomInfo({
    required this.code,
    required this.boardSize,
    required this.playerCount,
    required this.maxPlayers,
    this.lat,
    this.lon,
    this.country,
    this.reconnecting = false,
  });

  factory WiredRoomInfo.fromJson(Map<String, dynamic> j) => WiredRoomInfo(
        code: j['code'] as String,
        boardSize: j['boardSize'] as int,
        playerCount: j['playerCount'] as int,
        maxPlayers: j['maxPlayers'] as int,
        lat: (j['lat'] as num?)?.toDouble(),
        lon: (j['lon'] as num?)?.toDouble(),
        country: j['country'] as String?,
        reconnecting: j['reconnecting'] as bool? ?? false,
      );
}

// ── WiredServerService ────────────────────────────────────────────────────

/// WebSocket client for internet ("Wired") multiplayer.
///
/// Connects to the public Render.com server (URL injected at compile time via
/// `--dart-define=WIRED_SERVER_URL=https://...`) and implements [IGameTransport]
/// so [WiredGameNotifier] can treat it like any other transport.
///
/// Player list is tracked by listening to [MessageType.playerJoined] /
/// [MessageType.playerLeft] server broadcasts.
class WiredServerService implements IGameTransport {
  /// Backoff 3, 6, 9, 9, 9 s: the last retry lands at 36 s, inside the
  /// server's reconnect grace (RoomTurnController.defaultReconnectGrace, 45 s).
  static const _kMaxReconnectAttempts = 5;
  /// Number of cold-start wake retries before giving up with CONNECTION_FAILED.
  static const _kMaxWakeAttempts = 8;

  WebSocketChannel? _channel;
  StreamSubscription? _sub;
  Timer? _wakeTimer;
  Timer? _reconnectTimer;
  bool _disposed = false;
  bool _isSocketConnected = false;
  int _reconnectAttempts = 0;
  int _wakeAttempts = 0;
  /// True once the socket has successfully connected at least once.  Used to
  /// distinguish an initial cold-start from a mid-game reconnect attempt.
  bool _hasConnectedOnce = false;

  // Stored for reconnection
  String? _playerId;
  String? _displayName;
  String? _roomCode;
  String? _reconnectToken;
  int _boardSize = 19;
  int _maxPlayers = 2;
  double? _lat;
  double? _lon;
  String? _country;

  final _stateCtrl   = StreamController<GameState>.broadcast();
  final _logCtrl     = StreamController<String>.broadcast();
  final _errorCtrl   = StreamController<String>.broadcast();
  final _playersCtrl = StreamController<List<ConnectedPlayer>>.broadcast();
  final _turnTsCtrl  = StreamController<DateTime?>.broadcast();
  final _players = <ConnectedPlayer>[];

  @override
  Stream<GameState> get stateStream => _stateCtrl.stream;
  @override
  Stream<String> get logStream => _logCtrl.stream;
  @override
  Stream<String> get errorStream => _errorCtrl.stream;
  @override
  Stream<List<ConnectedPlayer>> get playerListStream => _playersCtrl.stream;
  @override
  Stream<DateTime?> get turnStartedAtStream => _turnTsCtrl.stream;

  // ── Connection ────────────────────────────────────────────────────────────

  Future<void> connect({
    required String playerId,
    required String displayName,
    required String roomCode,
    int boardSize = 19,
    int maxPlayers = 2,
    double? lat,
    double? lon,
    String? country,
  }) async {
    if (_playerId != playerId || _roomCode != roomCode) {
      _reconnectToken = null;
    }
    _playerId = playerId;
    _displayName = displayName;
    _roomCode = roomCode;
    _boardSize = boardSize;
    _maxPlayers = maxPlayers;
    _lat = lat;
    _lon = lon;
    _country = country;
    await _openSocket();
  }

  /// Closes [ch] without awaiting `sink.close()`, which would otherwise block
  /// until an in-flight `WebSocket.connect` to a sleeping Render proxy finishes.
  void _abandonChannel(WebSocketChannel? ch, {bool alreadySubscribed = false}) {
    if (ch == null) return;
    if (!alreadySubscribed) {
      ch.ready.ignore();
      ch.stream.listen((_) {}, onError: (Object _) {}, cancelOnError: true);
    }
    unawaited(ch.sink.close().catchError((Object _) {}));
  }

  Future<bool> _openSocket() async {
    if (_disposed) return false;
    final base = AppConfig.wiredServerUrl;
    // Guard against unconfigured server URL.
    if (base.isEmpty) {
      if (!_errorCtrl.isClosed) _errorCtrl.add('INVALID_SERVER_URL');
      return false;
    }
    // Convert http(s):// → ws(s)://.
    // Reject plain HTTP for non-localhost hosts: internet-facing Wired
    // connections must use TLS.  http://localhost is allowed for local dev.
    final baseUri = Uri.tryParse(base);
    if (baseUri == null) {
      if (!_errorCtrl.isClosed) _errorCtrl.add('INVALID_SERVER_URL');
      return false;
    }
    if (!isTransportAllowed(baseUri)) {
      if (!_errorCtrl.isClosed) _errorCtrl.add('INSECURE_SERVER_URL');
      return false;
    }
    final wsScheme = baseUri.scheme == 'https' ? 'wss' : 'ws';
    final uri = baseUri.replace(scheme: wsScheme, path: '/ws');

    WebSocketChannel? candidate;
    try {
      // Connect is inside the try/catch so that a synchronous throw from the
      // WebSocket library (e.g. SocketException on Linux with an invalid host)
      // is caught here rather than propagating out of _openSocket().
      candidate = WebSocketChannel.connect(uri);
      _channel = candidate;
      await candidate.ready.timeout(const Duration(seconds: 8));
    } catch (e) {
      if (identical(_channel, candidate)) {
        _channel = null;
        _abandonChannel(candidate);
      }
      // Only show the "waking up" UX for the initial connection to a potentially
      // sleeping Render.com server.  Mid-game reconnects are driven by
      // _scheduleReconnect() up to _kMaxReconnectAttempts.
      if (!_hasConnectedOnce && !_disposed) {
        if (_wakeAttempts < _kMaxWakeAttempts) {
          _wakeAttempts++;
          _logCtrl.add('WAKE_ATTEMPT: $_wakeAttempts/$_kMaxWakeAttempts');
          _errorCtrl.add('WAKING_UP');
          _wakeTimer?.cancel();
          _wakeTimer = Timer(const Duration(seconds: 5), () {
            if (!_disposed) _openSocket();
          });
        } else {
          _errorCtrl.add('CONNECTION_FAILED');
        }
      }
      return false;
    }
    if (_disposed || !identical(_channel, candidate)) {
      if (identical(_channel, candidate)) {
        _channel = null;
        _abandonChannel(candidate);
      }
      return false;
    }
    _hasConnectedOnce = true;
    _isSocketConnected = true;
    _wakeAttempts = 0;

    _sub = candidate.stream.listen(
      _handleMessage,
      onDone: _onDone,
      onError: _onWsError,
      cancelOnError: true,
    );

    // Announce ourselves; server creates the room if it doesn't exist.
    candidate.sink.add(GameMessage.joinRoom(
      playerId: _playerId!,
      roomId: _roomCode!,
      displayName: _displayName!,
      boardSize: _boardSize,
      maxPlayers: _maxPlayers,
      lat: _lat,
      lon: _lon,
      country: _country,
      reconnectToken: _reconnectToken,
    ).toJsonString());

    _logCtrl.add('UPLINK_ESTABLISHED');
    return true;
  }

  // ── Incoming messages ─────────────────────────────────────────────────────

  void _handleMessage(dynamic raw) {
    try {
      _handleMessageUnsafe(raw);
    } catch (e) {
      if (!_logCtrl.isClosed) _logCtrl.add('INVALID_PAYLOAD: $e');
    }
  }

  void _handleMessageUnsafe(dynamic raw) {
    if (_disposed || raw is! String) return;
    GameMessage msg;
    try {
      msg = GameMessage.fromJsonString(raw);
    } catch (_) {
      return;
    }

    switch (msg.type) {
      case MessageType.gameStateUpdate:
        // ⚠ Emit the timestamp FIRST so it is already in Riverpod state when
        // the game-state emission triggers GameLayout.didUpdateWidget →
        // _resetTurnCountdown().  Emitting second caused a race: the countdown
        // always read the stale (previous turn's) serverTurnStartedAt and
        // therefore always seeded at 15 s regardless of actual elapsed time.
        final tsMs = msg.payload['turnStartedAt'];
        if (tsMs is int) {
          _turnTsCtrl.add(
              DateTime.fromMillisecondsSinceEpoch(tsMs, isUtc: true));
        }
        final stateJson = msg.payload['state'];
        if (stateJson is Map<String, dynamic>) {
          try {
            _stateCtrl.add(GameState.fromJson(stateJson));
          } catch (e) {
            _logCtrl.add('STATE_PARSE_ERROR: $e');
          }
        }
        final log = msg.payload['log'] as String?;
        if (log != null && log.isNotEmpty) _logCtrl.add(log);

      case MessageType.playerJoined:
        final p = msg.payload['player'] as Map<String, dynamic>?;
        if (p != null) {
          final player = ConnectedPlayer(
            id: p['id'] as String? ?? '',
            displayName: p['displayName'] as String? ?? '?',
          );
          final tok = msg.payload['reconnectToken'];
          if (player.id == _playerId && tok is String && tok.isNotEmpty) {
            _reconnectToken = tok;
          }
          if (!_players.any((e) => e.id == player.id)) {
            _players.add(player);
            _playersCtrl.add([..._players]);
          }
          _logCtrl.add('PLAYER_JOINED: ${player.displayName}');
        }

      case MessageType.playerLeft:
        final pid = msg.payload['playerId'] as String?;
        if (pid != null) {
          final leaving = _players.where((p) => p.id == pid).firstOrNull;
          _players.removeWhere((p) => p.id == pid);
          _playersCtrl.add([..._players]);
          _logCtrl.add('PLAYER_LEFT: ${leaving?.displayName ?? pid}');
        }

      case MessageType.error:
        final reason = msg.payload['reason'] as String? ?? 'UNKNOWN_ERROR';
        _errorCtrl.add(reason);
        _logCtrl.add('ERROR: $reason');

      case MessageType.gameOver:
        _logCtrl.add('GAME_OVER');

      case MessageType.chat:
        final senderName = msg.payload['senderName'] as String? ?? '?';
        final text = msg.payload['text'] as String? ?? '';
        // Emit with CHAT> prefix so the terminal widget can colour it.
        _logCtrl.add('CHAT>$senderName>$text');

      case MessageType.ping:
        _channel?.sink.add(GameMessage.pong().toJsonString());

      case MessageType.pong:
        break;

      default:
        break;
    }
  }

  void _onDone() {
    if (_disposed) return;
    _isSocketConnected = false;
    if (!_logCtrl.isClosed) _logCtrl.add('DISCONNECTED');
    _scheduleReconnect();
  }

  void _onWsError(Object e) {
    if (_disposed) return;
    _isSocketConnected = false;
    if (!_logCtrl.isClosed) _logCtrl.add('WS_ERROR: $e');
    _scheduleReconnect();
  }

  void _scheduleReconnect() {
    if (_disposed || _reconnectTimer?.isActive == true) return;
    if (_reconnectAttempts >= _kMaxReconnectAttempts) {
      if (!_errorCtrl.isClosed) _errorCtrl.add('SERVER_DISCONNECTED');
      return;
    }
    // Clear stale player list so it is rebuilt from server announcements
    // after reconnection — players who left while we were disconnected
    // would otherwise persist as ghost entries.
    _players.clear();
    if (!_playersCtrl.isClosed) _playersCtrl.add([]);
    _reconnectAttempts++;
    if (!_logCtrl.isClosed) {
      _logCtrl
          .add('RECONNECT_ATTEMPT: $_reconnectAttempts/$_kMaxReconnectAttempts');
    }
    _reconnectTimer = Timer(Duration(seconds: (_reconnectAttempts * 3).clamp(3, 9)), () async {
      _reconnectTimer = null;
      if (_disposed) return;
      final prevChannel = _channel;
      final hadSub = _sub != null;
      final subCancel = _sub?.cancel();
      _channel = null;
      _sub = null;
      if (subCancel != null) {
        unawaited(subCancel.catchError((Object _) {}));
      }
      _abandonChannel(prevChannel, alreadySubscribed: hadSub);
      final connected = await _openSocket();
      if (_disposed) return;
      if (connected) {
        _reconnectAttempts = 0;
      } else {
        _scheduleReconnect();
      }
    });
  }

  // ── Actions ───────────────────────────────────────────────────────────────

  @override
  void sendAction(GameMessage msg) {
    if (_disposed) return;
    _channel?.sink.add(msg.toJsonString());
  }

  /// Sends a chat message to the current room.
  void sendChatMessage(String text) {
    if (_disposed) return;
    final pid = _playerId;
    final room = _roomCode;
    if (pid == null || room == null) return;
    _channel?.sink.add(
      GameMessage.chat(playerId: pid, roomId: room, text: text).toJsonString(),
    );
  }

  // ── Lifecycle & Dispose ───────────────────────────────────────────────────

  @override
  void onAppResumed() {
    if (_disposed || _isSocketConnected || _playerId == null || _roomCode == null) {
      return;
    }
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _wakeTimer?.cancel();
    _wakeTimer = null;
    _reconnectAttempts = 0;
    if (!_hasConnectedOnce) _wakeAttempts = 0;

    final prevChannel = _channel;
    final hadSub = _sub != null;
    final subCancel = _sub?.cancel();
    _channel = null;
    _sub = null;
    if (subCancel != null) {
      unawaited(subCancel.catchError((Object _) {}));
    }
    _abandonChannel(prevChannel, alreadySubscribed: hadSub);

    if (!_logCtrl.isClosed) _logCtrl.add('LIFECYCLE_RESUMED — RECONNECTING');
    unawaited(_openSocket().then((connected) {
      if (_disposed || connected) return;
      if (_hasConnectedOnce) _scheduleReconnect();
    }));
  }

  @override
  Future<void> dispose() async {
    _disposed = true;
    _isSocketConnected = false;
    _reconnectToken = null;
    _wakeTimer?.cancel();
    _wakeTimer = null;
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    final prevChannel = _channel;
    final hadSub = _sub != null;
    final subCancel = _sub?.cancel();
    _channel = null;
    _sub = null;
    if (subCancel != null) {
      unawaited(subCancel.catchError((Object _) {}));
    }
    _abandonChannel(prevChannel, alreadySubscribed: hadSub);
    if (!_stateCtrl.isClosed) await _stateCtrl.close();
    if (!_logCtrl.isClosed) await _logCtrl.close();
    if (!_errorCtrl.isClosed) await _errorCtrl.close();
    if (!_playersCtrl.isClosed) await _playersCtrl.close();
    if (!_turnTsCtrl.isClosed) await _turnTsCtrl.close();
  }

  // ── Static helpers ────────────────────────────────────────────────────────

  /// True if [uri] may be used for Wired traffic: `https`, or `http` only for
  /// local development hosts (`localhost` / `127.0.0.1`).
  @visibleForTesting
  static bool isTransportAllowed(Uri uri) {
    if (uri.scheme == 'https') return true;
    return uri.scheme == 'http' &&
        (uri.host == 'localhost' || uri.host == '127.0.0.1');
  }

  /// Fetches the list of open (not-started) rooms from the server.
  /// Used by the Wired lobby browser.
  static Future<List<WiredRoomInfo>> fetchOpenRooms() async {
    if (!AppConfig.isWiredConfigured) return const [];
    try {
      final baseUri = Uri.tryParse(AppConfig.wiredServerUrl);
      // Same TLS policy as the WebSocket: no cleartext lobby polling.
      if (baseUri == null || !isTransportAllowed(baseUri)) return const [];
      final resp = await http
          .get(baseUri.replace(path: '/rooms'))
          .timeout(const Duration(seconds: 8));
      if (resp.statusCode != 200) return const [];
      final list = jsonDecode(resp.body) as List<dynamic>;
      return list
          .map((e) => WiredRoomInfo.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (_) {
      return const [];
    }
  }
}
