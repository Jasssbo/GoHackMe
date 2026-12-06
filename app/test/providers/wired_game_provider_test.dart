import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_engine/go_engine.dart';
import 'package:go_router/go_router.dart';
import 'package:gohackme/core/lifecycle/app_lifecycle_provider.dart';
import 'package:gohackme/core/router/app_router.dart';
import 'package:gohackme/features/board/providers/wired_game_provider.dart';
import 'package:gohackme/features/board/screens/wired_game_screen.dart';
import 'package:gohackme/services/connected_player.dart';
import 'package:gohackme/services/i_game_transport.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeTransport implements IGameTransport {
  final stateCtrl = StreamController<GameState>.broadcast();
  final logCtrl = StreamController<String>.broadcast();
  final errorCtrl = StreamController<String>.broadcast();
  final playersCtrl = StreamController<List<ConnectedPlayer>>.broadcast();
  final turnStartedCtrl = StreamController<DateTime?>.broadcast();

  final List<GameMessage> sentMessages = [];
  bool disposed = false;
  int resumeCalls = 0;

  @override
  Stream<GameState> get stateStream => stateCtrl.stream;
  @override
  Stream<String> get logStream => logCtrl.stream;
  @override
  Stream<String> get errorStream => errorCtrl.stream;
  @override
  Stream<List<ConnectedPlayer>> get playerListStream => playersCtrl.stream;
  @override
  Stream<DateTime?> get turnStartedAtStream => turnStartedCtrl.stream;

  @override
  void sendAction(GameMessage msg) => sentMessages.add(msg);

  @override
  void onAppResumed() => resumeCalls++;

  @override
  Future<void> dispose() async {
    disposed = true;
    await stateCtrl.close();
    await logCtrl.close();
    await errorCtrl.close();
    await playersCtrl.close();
    await turnStartedCtrl.close();
  }
}

class _SlowDisposeFakeTransport extends _FakeTransport {
  final Completer<void> disposeBlocker = Completer<void>();

  @override
  Future<void> dispose() async {
    disposed = true;
    await disposeBlocker.future;
    await super.dispose();
  }
}

void main() {
  GameState makeState({required int sequenceId, GamePhase phase = GamePhase.attack}) =>
      GameState.newGame(
        players: const [
          Player(id: 'p1', displayName: 'Alice'),
          Player(id: 'p2', displayName: 'Bob'),
        ],
        boardSize: 9,
      ).copyWith(sequenceId: sequenceId, phase: phase);

  group('WiredGameNotifier', () {
    test('enforces monotonic sequenceId and discards stale/out-of-order snapshots',
        () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final transport = _FakeTransport();
      final notifier = container.read(wiredGameProvider.notifier);

      notifier.attachTransportForTest(
        transport,
        localPlayerId: 'p1',
        roomCode: 'ROOM1234',
      );

      // Receive seq=5 -> accepted.
      transport.stateCtrl.add(makeState(sequenceId: 5));
      await Future<void>.delayed(Duration.zero);
      expect(container.read(wiredGameProvider).status, WiredStatus.playing);
      expect(container.read(wiredGameProvider).gameState?.sequenceId, 5);

      // Receive stale seq=3 and duplicate seq=5 -> both ignored.
      transport.stateCtrl.add(makeState(sequenceId: 3));
      transport.stateCtrl.add(makeState(sequenceId: 5));
      await Future<void>.delayed(Duration.zero);
      expect(container.read(wiredGameProvider).gameState?.sequenceId, 5);

      // Receive newer seq=6 with scoring phase -> transitions to over.
      transport.stateCtrl.add(makeState(sequenceId: 6, phase: GamePhase.scoring));
      await Future<void>.delayed(Duration.zero);
      expect(container.read(wiredGameProvider).gameState?.sequenceId, 6);
      expect(container.read(wiredGameProvider).status, WiredStatus.over);
    });

    test('propagates serverTurnStartedAt and handles ROOM_CLOSED fatal error',
        () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final transport = _FakeTransport();
      final notifier = container.read(wiredGameProvider.notifier);

      notifier.attachTransportForTest(
        transport,
        localPlayerId: 'p2',
        roomCode: 'ROOM1234',
        role: WiredRole.client,
      );

      final ts = DateTime.utc(2026, 7, 15, 12, 30, 0);
      transport.stateCtrl.add(makeState(sequenceId: 1));
      transport.turnStartedCtrl.add(ts);
      await Future<void>.delayed(Duration.zero);
      expect(container.read(wiredGameProvider).serverTurnStartedAt, ts);

      // Non-fatal error during play only logs; does not enter error status.
      transport.errorCtrl.add('NOT_YOUR_TURN');
      await Future<void>.delayed(Duration.zero);
      expect(container.read(wiredGameProvider).status, WiredStatus.playing);

      // ROOM_CLOSED is fatal even during gameplay.
      transport.errorCtrl.add('ROOM_CLOSED');
      await Future<void>.delayed(Duration.zero);
      expect(container.read(wiredGameProvider).status, WiredStatus.error);
      expect(container.read(wiredGameProvider).errorMessage, 'ROOM_CLOSED');
    });

    test('forwards placeStone, pass, and disposes transport on container dispose',
        () async {
      final container = ProviderContainer();
      final transport = _FakeTransport();
      final notifier = container.read(wiredGameProvider.notifier);

      notifier.attachTransportForTest(
        transport,
        localPlayerId: 'p1',
        roomCode: 'ROOM9999',
      );

      notifier.placeStone(const Position(4, 4));
      notifier.pass();
      expect(transport.sentMessages.length, 2);
      expect(transport.sentMessages[0].type, MessageType.placeStone);
      expect(transport.sentMessages[1].type, MessageType.pass);

      container.dispose();
      await Future<void>.delayed(Duration.zero);
      expect(transport.disposed, isTrue);
    });

    test('stays in waking on WAKING_UP and transitions to waiting on UPLINK_ESTABLISHED',
        () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final transport = _FakeTransport();
      final notifier = container.read(wiredGameProvider.notifier);

      notifier.attachTransportForTest(
        transport,
        localPlayerId: 'p1',
        roomCode: 'WAKE1234',
        initialStatus: WiredStatus.waking,
      );

      transport.errorCtrl.add('WAKING_UP');
      await Future<void>.delayed(Duration.zero);
      expect(container.read(wiredGameProvider).status, WiredStatus.waking);

      transport.logCtrl.add('UPLINK_ESTABLISHED');
      await Future<void>.delayed(Duration.zero);
      expect(container.read(wiredGameProvider).status, WiredStatus.waiting);
    });

    test('wiredGameCoreProvider ignores log/chat churn while wiredGameLogProvider updates',
        () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final transport = _FakeTransport();
      final notifier = container.read(wiredGameProvider.notifier);

      notifier.attachTransportForTest(
        transport,
        localPlayerId: 'p1',
        roomCode: 'PERF1234',
      );
      transport.stateCtrl.add(makeState(sequenceId: 1));
      await Future<void>.delayed(Duration.zero);

      var coreRebuildCount = 0;
      var logRebuildCount = 0;
      final coreSub = container.listen<WiredGameState>(
        wiredGameCoreProvider,
        (_, __) => coreRebuildCount++,
      );
      final logSub = container.listen<List<String>>(
        wiredGameLogProvider,
        (_, __) => logRebuildCount++,
      );
      addTearDown(coreSub.close);
      addTearDown(logSub.close);

      // Emit 5 chat/log lines across ticks during active play -> zero core rebuilds.
      for (var i = 0; i < 5; i++) {
        transport.logCtrl.add('CHAT>Bob>ping_$i');
        await Future<void>.delayed(Duration.zero);
        await container.pump();
      }

      expect(coreRebuildCount, 0);
      expect(logRebuildCount, 5);
      expect(container.read(wiredGameLogProvider).length, 5);

      // Emit a real board move -> core rebuilds exactly once.
      transport.stateCtrl.add(makeState(sequenceId: 2));
      await Future<void>.delayed(Duration.zero);
      await container.pump();
      expect(coreRebuildCount, 1);
    });

    test('mute, block, unblock, and report filter CHAT> lines without rebuilding core',
        () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final transport = _FakeTransport();
      final notifier = container.read(wiredGameProvider.notifier);

      notifier.attachTransportForTest(
        transport,
        localPlayerId: 'p1',
        roomCode: 'MOD01234',
      );
      transport.stateCtrl.add(makeState(sequenceId: 1));
      await Future<void>.delayed(Duration.zero);

      var coreRebuilds = 0;
      final coreSub = container.listen<WiredGameState>(
        wiredGameCoreProvider,
        (_, __) => coreRebuilds++,
      );
      addTearDown(coreSub.close);

      transport.logCtrl.add('CHAT>Bob>hello');
      transport.logCtrl.add('CHAT>Troll>spam');
      transport.logCtrl.add('GAME_START');
      await Future<void>.delayed(Duration.zero);
      expect(container.read(wiredGameLogProvider).length, 3);

      // Block Troll via slash command -> Troll chat hidden, Bob + system logs stay.
      notifier.sendChatMessage('/block Troll');
      final afterBlock = container.read(wiredGameLogProvider);
      expect(afterBlock.any((l) => l.contains('CHAT>Troll>')), isFalse);
      expect(afterBlock.any((l) => l.contains('CHAT>Bob>hello')), isTrue);
      expect(afterBlock.any((l) => l.contains('ENTITY_BLOCKED: Troll')), isTrue);

      // Mute all chat -> all CHAT> lines hidden while system logs stay visible.
      notifier.toggleChatMute();
      expect(container.read(wiredChatMutedProvider), isTrue);
      final afterMute = container.read(wiredGameLogProvider);
      expect(afterMute.any((l) => l.contains('CHAT>')), isFalse);
      expect(afterMute.any((l) => l.contains('GAME_START')), isTrue);

      // Unmute + unblock restores Bob and Troll; reportSender re-blocks & logs room.
      notifier.sendChatMessage('/unmute');
      notifier.sendChatMessage('/unblock Troll');
      expect(container.read(wiredGameLogProvider).any((l) => l.contains('CHAT>Troll>')), isTrue);

      notifier.reportSender('Troll');
      final afterReport = container.read(wiredGameLogProvider);
      expect(afterReport.any((l) => l.contains('CHAT>Troll>')), isFalse);
      expect(afterReport.any((l) => l.contains('ABUSE_REPORTED: Troll (ROOM:MOD01234)')), isTrue);

      // Zero core rebuilds throughout all moderation actions.
      expect(coreRebuilds, 0);
    });

    test(
        'session-scoped leave and slow transport dispose never overwrite a newer session',
        () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier = container.read(wiredGameProvider.notifier);

      final slowTransport = _SlowDisposeFakeTransport();
      notifier.attachTransportForTest(
        slowTransport,
        localPlayerId: 'p1',
        roomCode: 'OLD_ROOM',
        initialStatus: WiredStatus.waking,
      );
      final oldSessionId = notifier.sessionId;

      // Leave session 1 without awaiting (simulates route pop / cancel button
      // while WebSocket teardown is still completing in the background).
      final leaveFuture = notifier.leave(onlyIfSessionId: oldSessionId);
      expect(container.read(wiredGameProvider).status, WiredStatus.idle);
      expect(slowTransport.disposed, isTrue);

      // Immediately start session 2 BEFORE slowTransport finishes disposing.
      final freshTransport = _FakeTransport();
      notifier.attachTransportForTest(
        freshTransport,
        localPlayerId: 'p1',
        roomCode: 'NEW_ROOM',
        initialStatus: WiredStatus.waiting,
      );
      final newSessionId = notifier.sessionId;
      expect(newSessionId, greaterThan(oldSessionId));
      expect(container.read(wiredGameProvider).roomCode, 'NEW_ROOM');
      expect(container.read(wiredGameProvider).status, WiredStatus.waiting);

      // Late stream events from the old transport and a delayed dispose()
      // callback from the old screen must be completely ignored.
      slowTransport.errorCtrl.add('CONNECTION_FAILED');
      await notifier.leave(onlyIfSessionId: oldSessionId);
      slowTransport.disposeBlocker.complete();
      await leaveFuture;
      await Future<void>.delayed(Duration.zero);

      expect(container.read(wiredGameProvider).roomCode, 'NEW_ROOM');
      expect(container.read(wiredGameProvider).status, WiredStatus.waiting);
      expect(freshTransport.disposed, isFalse);
    });
  });

  group('WiredGameScreen desktop lifecycle & cancel safety', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
    });

    testWidgets(
        'window focus loss (inactive/paused) does not trap host in INITIALISING, and idle/waking expose < CANCEL',
        (tester) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final router = GoRouter(
        initialLocation: Routes.wiredHost,
        routes: [
          GoRoute(
            path: Routes.lobby,
            builder: (_, __) => const Scaffold(body: Text('LOBBY_SCREEN')),
          ),
          GoRoute(
            path: Routes.wiredHost,
            builder: (_, __) => const WiredGameScreen(isHost: true),
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pump();

      // Attach a live waking session (simulating Render cold-start wake-up).
      final transport = _FakeTransport();
      final notifier = container.read(wiredGameProvider.notifier);
      notifier.attachTransportForTest(
        transport,
        localPlayerId: 'p1',
        roomCode: 'LINUX123',
        role: WiredRole.host,
        initialStatus: WiredStatus.waking,
      );
      await tester.pump();

      expect(find.textContaining('WAKING_UP_SERVER'), findsOneWidget);
      expect(find.text('< CANCEL'), findsOneWidget);

      // Simulate Linux GTK window losing focus (`inactive`) and backgrounding (`paused`).
      container
          .read(appLifecycleProvider.notifier)
          .didChangeAppLifecycleState(AppLifecycleState.inactive);
      await tester.pump();
      container
          .read(appLifecycleProvider.notifier)
          .didChangeAppLifecycleState(AppLifecycleState.paused);
      await tester.pump();
      container
          .read(appLifecycleProvider.notifier)
          .didChangeAppLifecycleState(AppLifecycleState.resumed);
      await tester.pump();

      // Host session must remain alive in waking (not reset to idle / INITIALISING).
      expect(container.read(wiredGameProvider).status, WiredStatus.waking);
      expect(transport.disposed, isFalse);
      expect(find.text('INITIALISING...'), findsNothing);

      // Transition to waiting and lose window focus again (e.g. copying room code).
      transport.logCtrl.add('UPLINK_ESTABLISHED');
      await tester.pump();
      expect(container.read(wiredGameProvider).status, WiredStatus.waiting);
      expect(find.text('LINUX123'), findsOneWidget);

      container
          .read(appLifecycleProvider.notifier)
          .didChangeAppLifecycleState(AppLifecycleState.inactive);
      await tester.pump();
      expect(container.read(wiredGameProvider).status, WiredStatus.waiting);
      expect(transport.disposed, isFalse);

      // Even if state is forced back to idle (`INITIALISING...`), `< CANCEL` is
      // rendered and navigates cleanly back to the lobby on desktop.
      await notifier.leave();
      await tester.pump();
      expect(find.text('INITIALISING...'), findsOneWidget);
      expect(find.text('< CANCEL'), findsOneWidget);

      await tester.tap(find.text('< CANCEL'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));

      expect(find.text('LOBBY_SCREEN'), findsOneWidget);
    });

    test(
        'resuming app foreground triggers reconnect and restores active match status',
        () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final transport = _FakeTransport();
      final notifier = container.read(wiredGameProvider.notifier);
      notifier.attachTransportForTest(
        transport,
        localPlayerId: 'p1',
        roomCode: 'RESUME01',
        role: WiredRole.client,
        initialStatus: WiredStatus.waiting,
      );

      // Active game running.
      transport.stateCtrl.add(makeState(sequenceId: 1));
      await Future<void>.delayed(Duration.zero);
      expect(container.read(wiredGameProvider).status, WiredStatus.playing);

      // Simulate mobile backgrounding exhausting reconnect attempts.
      container
          .read(appLifecycleProvider.notifier)
          .didChangeAppLifecycleState(AppLifecycleState.paused);
      transport.errorCtrl.add('SERVER_DISCONNECTED');
      await Future<void>.delayed(Duration.zero);
      expect(container.read(wiredGameProvider).status, WiredStatus.error);
      expect(
        container.read(wiredGameProvider).errorMessage,
        'SERVER_DISCONNECTED',
      );

      // Returning to foreground restores playing status and calls onAppResumed().
      container
          .read(appLifecycleProvider.notifier)
          .didChangeAppLifecycleState(AppLifecycleState.resumed);
      expect(container.read(wiredGameProvider).status, WiredStatus.playing);
      expect(transport.resumeCalls, 1);
    });
  });
}

