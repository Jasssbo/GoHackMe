import 'dart:async';

import 'package:go_engine/go_engine.dart';

import 'connected_player.dart';
import 'i_game_transport.dart';

/// Sanitizes an untrusted display name (pure Dart, shared signature with IO).
String sanitizeLanDisplayName(String raw, String fallback) {
  final clean = raw.replaceAll(RegExp(r'[\x00-\x1F\x7F]'), '').trim();
  if (clean.isEmpty) return fallback;
  return clean.length > 32 ? clean.substring(0, 32) : clean;
}

/// Web stub for [LanHostService]: raw TCP/UDP sockets are unsupported on Web.
class LanHostService implements IGameTransport {
  final _stateCtrl = StreamController<GameState>.broadcast();
  final _logCtrl = StreamController<String>.broadcast();
  final _playersCtrl = StreamController<List<ConnectedPlayer>>.broadcast();
  final _errorCtrl = StreamController<String>.broadcast();

  @override
  Stream<GameState> get stateStream => _stateCtrl.stream;
  @override
  Stream<String> get logStream => _logCtrl.stream;
  @override
  Stream<String> get errorStream => _errorCtrl.stream;
  @override
  Stream<List<ConnectedPlayer>> get playerListStream => _playersCtrl.stream;
  @override
  Stream<DateTime?> get turnStartedAtStream => const Stream.empty();

  List<ConnectedPlayer> get players => const [];
  GameState? get currentState => null;
  String get roomCode => '';
  bool get gameStarted => false;

  Future<int> startServer({
    required String roomCode,
    required String hostPlayerId,
    required String hostDisplayName,
    required int boardSize,
    required int maxPlayers,
  }) async {
    _errorCtrl.add('LAN_NOT_SUPPORTED_ON_WEB');
    throw UnsupportedError('LAN hosting is not supported on Flutter Web');
  }

  String? restoreFromSave({
    required GameState savedState,
    required int hostSlotIndex,
    required String hostPlayerId,
  }) =>
      'LAN_NOT_SUPPORTED_ON_WEB';

  void startGame() {}

  @override
  void sendAction(GameMessage msg) {
    _errorCtrl.add('LAN_NOT_SUPPORTED_ON_WEB');
  }

  @override
  void onAppResumed() {}

  @override
  Future<void> dispose() async {
    if (!_stateCtrl.isClosed) await _stateCtrl.close();
    if (!_logCtrl.isClosed) await _logCtrl.close();
    if (!_playersCtrl.isClosed) await _playersCtrl.close();
    if (!_errorCtrl.isClosed) await _errorCtrl.close();
  }
}
