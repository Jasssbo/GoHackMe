import 'dart:async';

import 'package:go_engine/go_engine.dart';

import 'connected_player.dart';
import 'i_game_transport.dart';
import 'lan_discovery_service_web.dart';

/// Web stub for [LanClientService]: raw TCP sockets are unsupported on Web.
class LanClientService implements IGameTransport {
  final _stateCtrl = StreamController<GameState>.broadcast();
  final _logCtrl = StreamController<String>.broadcast();
  final _errorCtrl = StreamController<String>.broadcast();
  final _playersCtrl = StreamController<List<ConnectedPlayer>>.broadcast();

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

  bool get isConnected => false;

  Future<void> connect({
    required InternetAddress hostAddress,
    required int tcpPort,
    required String playerId,
    required String displayName,
    required String roomCode,
  }) async {
    _errorCtrl.add('LAN_NOT_SUPPORTED_ON_WEB');
    throw UnsupportedError(
        'LAN client sockets are not supported on Flutter Web');
  }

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
    if (!_errorCtrl.isClosed) await _errorCtrl.close();
    if (!_playersCtrl.isClosed) await _playersCtrl.close();
  }
}
