import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_engine/go_engine.dart';
import 'package:gohackme/features/board/providers/wired_game_provider.dart';
import 'package:gohackme/services/connected_player.dart';
import 'package:gohackme/services/i_game_transport.dart';

class _FakeTransport implements IGameTransport {
  final stateCtrl = StreamController<GameState>.broadcast();
  final logCtrl = StreamController<String>.broadcast();
  final errorCtrl = StreamController<String>.broadcast();
  final playersCtrl = StreamController<List<ConnectedPlayer>>.broadcast();
  final turnStartedCtrl = StreamController<DateTime?>.broadcast();

  final List<GameMessage> sentMessages = [];
  bool disposed = false;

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
  Future<void> dispose() async {
    disposed = true;
    await stateCtrl.close();
    await logCtrl.close();
    await errorCtrl.close();
    await playersCtrl.close();
    await turnStartedCtrl.close();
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
  });
}

