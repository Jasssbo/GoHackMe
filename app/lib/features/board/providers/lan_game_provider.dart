import 'dart:async';

import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_engine/go_engine.dart';
import 'package:uuid/uuid.dart';

import '../../../core/lifecycle/app_lifecycle_provider.dart';
import '../../../services/i_game_transport.dart';
import '../../../services/lan_discovery_service.dart';
import '../../../services/lan_host_service.dart';
import '../../../services/lan_client_service.dart';
import '../../../services/connected_player.dart';

// ── LAN role ───────────────────────────────────────────────────────────────

enum LanRole { host, client }

// ── LanGameStatus ─────────────────────────────────────────────────────────

/// Phase of the LAN session from the app's perspective.
enum LanGameStatus {
  /// Nothing started.
  idle,

  /// Host: server started, broadcasting, waiting for players.
  /// Client: connected to host, waiting for host to start.
  waiting,

  /// Game is in progress.
  playing,

  /// Game finished (final scoring phase or finished).
  over,

  /// A network or protocol error occurred.
  error,
}

// ── LanGameState ──────────────────────────────────────────────────────────

class LanGameState {
  final LanGameStatus status;
  final LanRole? role;
  final GameState? gameState;
  final List<String> logLines;
  final String localPlayerId;
  final String roomCode;
  final List<ConnectedPlayer> connectedPlayers; // host waiting room
  final int maxPlayers;
  final String? errorMessage;

  const LanGameState({
    this.status = LanGameStatus.idle,
    this.role,
    this.gameState,
    this.logLines = const [],
    this.localPlayerId = '',
    this.roomCode = '',
    this.connectedPlayers = const [],
    this.maxPlayers = 2,
    this.errorMessage,
  });

  LanGameState copyWith({
    LanGameStatus? status,
    LanRole? role,
    GameState? gameState,
    List<String>? logLines,
    String? localPlayerId,
    String? roomCode,
    List<ConnectedPlayer>? connectedPlayers,
    int? maxPlayers,
    String? errorMessage,
  }) =>
      LanGameState(
        status: status ?? this.status,
        role: role ?? this.role,
        gameState: gameState ?? this.gameState,
        logLines: logLines ?? this.logLines,
        localPlayerId: localPlayerId ?? this.localPlayerId,
        roomCode: roomCode ?? this.roomCode,
        connectedPlayers: connectedPlayers ?? this.connectedPlayers,
        maxPlayers: maxPlayers ?? this.maxPlayers,
        errorMessage: errorMessage ?? this.errorMessage,
      );
}

// ── LanGameNotifier ───────────────────────────────────────────────────────

class LanGameNotifier extends Notifier<LanGameState> {
  static const _maxLogLines = 60;

  /// Unified transport — set to whichever concrete service is active.
  /// Using [IGameTransport] eliminates host/client branching in action methods
  /// (DIP: high-level policy depends on abstraction, not on concrete details).
  IGameTransport? _transport;

  /// Host-only reference, kept solely for the [startGameNow] call.
  LanHostService? _hostService;

  final List<StreamSubscription> _subs = [];
  int _sessionId = 0;

  /// Monotonic identifier for the current active LAN session.
  int get sessionId => _sessionId;

  @override
  LanGameState build() {
    ref.listen<AppLifecycleState>(appLifecycleProvider, (previous, next) {
      if (next != AppLifecycleState.resumed ||
          _transport == null ||
          state.role != LanRole.client) {
        return;
      }
      if (state.status == LanGameStatus.error &&
          state.errorMessage == 'HOST_DISCONNECTED') {
        state = state.copyWith(
          status: state.gameState != null
              ? LanGameStatus.playing
              : LanGameStatus.waiting,
        );
      }
      _transport?.onAppResumed();
    });
    ref.onDispose(() {
      ++_sessionId;
      unawaited(_detachCurrentTransport());
    });
    return const LanGameState();
  }

  // ── Host setup ────────────────────────────────────────────────────────────

  Future<void> startAsHost({
    required String playerId,
    required String displayName,
    required int boardSize,
    required int maxPlayers,
  }) async {
    final mySession = ++_sessionId;
    final prevDispose = _detachCurrentTransport();
    state = const LanGameState();
    await prevDispose;
    if (_sessionId != mySession) return;

    final roomCode = const Uuid().v4().substring(0, 8).toUpperCase();
    final svc = LanHostService();
    _hostService = svc;
    _transport = svc;

    try {
      await svc.startServer(
        roomCode: roomCode,
        hostPlayerId: playerId,
        hostDisplayName: displayName,
        boardSize: boardSize,
        maxPlayers: maxPlayers,
      );
    } catch (e) {
      if (_sessionId == mySession) {
        _hostService = null;
        _transport = null;
        state = LanGameState(
          status: LanGameStatus.error,
          errorMessage: 'HOST_START_FAILED: $e',
        );
      } else {
        unawaited(svc.dispose());
      }
      return;
    }

    if (_sessionId != mySession) {
      unawaited(svc.dispose());
      return;
    }

    state = LanGameState(
      status: LanGameStatus.waiting,
      role: LanRole.host,
      localPlayerId: playerId,
      roomCode: roomCode,
      connectedPlayers: svc.players,
      maxPlayers: maxPlayers,
    );

    _subscribeToTransport(mySession);
  }

  /// Host-only: manually start the game before all slots are filled.
  void startGameNow() {
    _hostService?.startGame();
  }

  // ── Client setup ──────────────────────────────────────────────────────────

  Future<void> joinRoom({
    required LanRoom room,
    required String playerId,
    required String displayName,
  }) async {
    final mySession = ++_sessionId;
    final prevDispose = _detachCurrentTransport();
    state = const LanGameState();
    await prevDispose;
    if (_sessionId != mySession) return;

    final svc = LanClientService();
    _transport = svc;

    state = LanGameState(
      status: LanGameStatus.waiting,
      role: LanRole.client,
      localPlayerId: playerId,
      roomCode: room.roomCode,
      maxPlayers: room.maxPlayers,
    );

    _subscribeToTransport(mySession);

    try {
      await svc.connect(
        hostAddress: room.hostAddress,
        tcpPort: room.tcpPort,
        playerId: playerId,
        displayName: displayName,
        roomCode: room.roomCode,
      );
    } catch (e) {
      if (_sessionId == mySession) {
        state = state.copyWith(
          status: LanGameStatus.error,
          errorMessage: 'CONNECT_FAILED: $e',
        );
      }
    }
  }

  // ── Game actions ──────────────────────────────────────────────────────────

  void placeStone(Position pos) {
    _transport?.sendAction(GameMessage.placeStone(
      playerId: state.localPlayerId,
      roomId: state.roomCode,
      pos: pos,
    ));
  }

  void pass() {
    _transport?.sendAction(GameMessage.pass(
        playerId: state.localPlayerId, roomId: state.roomCode));
  }

  void launchAttack(AttackAction action) {
    _transport?.sendAction(
        GameMessage.performAttack(roomId: state.roomCode, action: action));
  }

  /// Host → Server: seed this room with a previously saved [GameState].
  void restoreGame(GameState savedState, int hostSlotIndex) {
    _transport?.sendAction(GameMessage.restoreGame(
      playerId: state.localPlayerId,
      roomId: state.roomCode,
      savedState: savedState,
      hostSlotIndex: hostSlotIndex,
    ));
  }

  /// Client → Server: claim a player slot in a restore room.
  void claimSlot(int slotIndex) {
    _transport?.sendAction(GameMessage.claimSlot(
      playerId: state.localPlayerId,
      roomId: state.roomCode,
      slotIndex: slotIndex,
    ));
  }

  // ── Stream subscriptions ──────────────────────────────────────────────────

  /// Subscribe to all [IGameTransport] streams uniformly.
  ///
  /// Both host and client expose the same interface — no role-branching
  /// needed here (ISP + DIP payoff).
  void _subscribeToTransport(int session) {
    final t = _transport!;
    _subs.add(t.stateStream.listen((gs) {
      if (_sessionId == session) _onGameState(gs);
    }));
    _subs.add(t.logStream.listen((line) {
      if (_sessionId == session) _addLog(line);
    }));
    _subs.add(t.errorStream.listen((msg) {
      if (_sessionId == session) _onError(msg);
    }));
    _subs.add(t.playerListStream.listen((players) {
      if (_sessionId == session) _onPlayerList(players);
    }));
  }

  // ── Stream callbacks ──────────────────────────────────────────────────────

  void _onGameState(GameState gs) {
    final isOver = gs.phase == GamePhase.scoring;
    state = state.copyWith(
      status: isOver ? LanGameStatus.over : LanGameStatus.playing,
      gameState: gs,
    );
  }

  void _onPlayerList(List<ConnectedPlayer> players) {
    state = state.copyWith(connectedPlayers: players);
  }

  void _onError(String msg) {
    const fatalDuringPlay = {
      'HOST_DISCONNECTED',
      'HOST_TIMEOUT',
      'HOST_MESSAGE_TOO_LARGE',
      'ROOM_NOT_FOUND',
      'ROOM_FULL',
      'ROOM_CLOSED',
      'DUPLICATE_PLAYER_ID',
      'INVALID_PLAYER_ID_FORMAT',
      'INVALID_RECONNECT_TOKEN',
    };
    if (state.status == LanGameStatus.playing &&
        !fatalDuringPlay.contains(msg)) {
      if (_transport is! LanClientService) {
        _addLog('ACTION_ERROR: $msg');
      }
      return;
    }
    state = state.copyWith(
      status: LanGameStatus.error,
      errorMessage: msg,
    );
    _addLog('ERROR: $msg');
  }

  void _addLog(String line) {
    final ts = DateTime.now();
    final stamp =
        '[${ts.hour.toString().padLeft(2, '0')}:${ts.minute.toString().padLeft(2, '0')}:${ts.second.toString().padLeft(2, '0')}]';
    final newLines = [...state.logLines, '$stamp $line'];
    state = state.copyWith(
      logLines: newLines.length > _maxLogLines
          ? newLines.sublist(newLines.length - _maxLogLines)
          : newLines,
    );
  }

  // ── Reset / dispose ───────────────────────────────────────────────────────

  Future<void> _detachCurrentTransport() {
    final prevSubs = List<StreamSubscription<dynamic>>.from(_subs);
    _subs.clear();
    final prevTransport = _transport;
    _transport = null;
    _hostService = null;
    for (final s in prevSubs) {
      unawaited(s.cancel().catchError((Object _) {}));
    }
    if (prevTransport != null) {
      return prevTransport.dispose();
    }
    return Future<void>.value();
  }

  /// Disconnect and clear all state (including logs) synchronously.
  ///
  /// If [onlyIfSessionId] is supplied, ignores stale teardown calls once a
  /// newer LAN session has already started.
  Future<void> leave({int? onlyIfSessionId}) {
    if (onlyIfSessionId != null && onlyIfSessionId != _sessionId) {
      return Future<void>.value();
    }
    ++_sessionId;
    final disposeFuture = _detachCurrentTransport();
    state = const LanGameState(); // clears logLines along with everything else
    return disposeFuture;
  }
}

final lanGameProvider =
    NotifierProvider<LanGameNotifier, LanGameState>(LanGameNotifier.new);

/// Isolated selector for LAN terminal log lines so HUD updates never rebuild
/// the parent screen or 3D board subtree.
final lanGameLogProvider = Provider<List<String>>(
  (ref) => ref.watch(lanGameProvider.select((s) => s.logLines)),
);

/// Watches [lanGameProvider] while ignoring [LanGameState.logLines] updates.
final lanGameCoreProvider = Provider<LanGameState>((ref) {
  ref.watch(lanGameProvider.select((s) => (
        s.status,
        s.role,
        s.gameState,
        s.localPlayerId,
        s.roomCode,
        s.connectedPlayers,
        s.maxPlayers,
        s.errorMessage,
      )));
  return ref.read(lanGameProvider);
});
