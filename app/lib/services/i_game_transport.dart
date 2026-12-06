import 'package:go_engine/go_engine.dart';

import 'connected_player.dart';

/// Abstraction over all multiplayer transport implementations.
///
/// [LanHostService], [LanClientService], and [WiredServerService] all implement
/// this interface so that game notifiers can work with any transport without
/// branching on role or network type.
abstract interface class IGameTransport {
  Stream<GameState> get stateStream;
  Stream<String> get logStream;

  /// Emits transport-level errors (e.g. host disconnected).
  /// Host implementations may return a stream that never emits.
  Stream<String> get errorStream;

  Stream<List<ConnectedPlayer>> get playerListStream;

  /// Emits the server wall-clock time when each new turn starts.
  /// LAN transports emit null (no clock-sync needed for local play).
  Stream<DateTime?> get turnStartedAtStream;

  /// Dispatches a player game-action message.
  ///
  /// For the host this applies the action directly to the engine; for a
  /// client it forwards the message over TCP.
  void sendAction(GameMessage msg);

  /// Called when the app returns to the foreground (`AppLifecycleState.resumed`).
  /// Socket-backed client transports should attempt immediate reconnection if
  /// disconnected while suspended.
  void onAppResumed();

  Future<void> dispose();
}
