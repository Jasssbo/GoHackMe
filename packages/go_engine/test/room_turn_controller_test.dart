import 'package:go_engine/go_engine.dart';
import 'package:test/test.dart';

void main() {
  GameState newGame(int players) => GameState.newGame(
        players: [
          for (var i = 0; i < players; i++)
            Player(id: 'p$i', displayName: 'P$i'),
        ],
        boardSize: 9,
      );

  group('RoomTurnController', () {
    late List<(GameState, String?)> states;
    late List<(GameState, String)> gameOvers;

    RoomTurnController build(GameState initial,
        {Duration timeout = const Duration(milliseconds: 20)}) {
      final c = RoomTurnController(
        initial,
        turnTimeout: timeout,
        psycheTurnTimeout: timeout,
        onState: (s, log) => states.add((s, log)),
        onGameOver: (s, _, log) => gameOvers.add((s, log)),
      );
      addTearDown(c.dispose);
      return c;
    }

    setUp(() {
      states = [];
      gameOvers = [];
    });

    test('start publishes the state and arms a turn clock', () {
      final c = build(newGame(2))..start('GAME_START');
      expect(states.single.$2, 'GAME_START');
      expect(c.turnStartedAt, isNotNull);
    });

    test('a turn timeout passes for the AFK player and advances', () async {
      final c = build(newGame(2))..start('GAME_START');
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(c.state.consecutivePasses, greaterThanOrEqualTo(1));
      expect(states.any((s) => s.$2 == 'TURN_TIMEOUT'), isTrue);
    });

    test('consecutive timeouts end the game exactly once', () async {
      final c = build(newGame(2))..start('GAME_START');
      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect(c.isOver, isTrue);
      expect(gameOvers, hasLength(1));
      expect(gameOvers.single.$1.phase, GamePhase.scoring);
      expect(c.turnStartedAt, isNull);
    });

    test('commit returns failures untouched and applies successes', () {
      final initial = newGame(2);
      final c = build(initial, timeout: const Duration(minutes: 1))
        ..start('GAME_START');
      final bad = c.commit(GameEngine.pass(initial, 'p1'));
      expect(bad, isA<ActionFailure>());
      expect(c.state, same(initial));

      c.commit(GameEngine.placeStone(initial, 'p0', const Position(4, 4)));
      expect(c.state.currentPlayerId, 'p1');
      expect(states.last.$1, same(c.state));
    });

    test('disconnected players in grace keep counting as alive', () {
      final c = build(newGame(2), timeout: const Duration(minutes: 1))
        ..start('GAME_START');
      c.markDisconnected('p1');
      expect(c.isOver, isFalse);
      expect(c.isInactive('p1'), isTrue);
      c.markReconnected('p1');
      expect(c.isInactive('p1'), isFalse);
    });

    test('elimination down to one player forfeits with a sequenceId bump',
        () {
      final initial = newGame(2);
      final c = build(initial, timeout: const Duration(minutes: 1))
        ..start('GAME_START');
      c.markEliminated('p1');
      expect(gameOvers, hasLength(1));
      final (finalState, log) = gameOvers.single;
      expect(finalState.phase, GamePhase.scoring);
      expect(finalState.sequenceId, greaterThan(initial.sequenceId));
      expect(log, contains('P0 WINS BY FORFEIT'));
      // Further input is ignored once finished.
      c.markEliminated('p0');
      expect(gameOvers, hasLength(1));
    });

    test("an eliminated player's turn resolves immediately", () async {
      final c = build(newGame(3), timeout: const Duration(minutes: 1))
        ..start('GAME_START');
      c.markEliminated('p0'); // current player
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(c.state.currentPlayerId, 'p1');
      expect(states.last.$2, '>> AUTO_SKIP :: P0 OFFLINE');
      expect(c.isOver, isFalse);
    });

    test('resolveTurnTimeout auto-places during a hijack', () {
      final s = newGame(2).copyWith(
        phase: GamePhase.hijackedVictimPlacement,
        backdoorBy: const {'p1': 'p0'},
      );
      final r = RoomTurnController.resolveTurnTimeout(s);
      expect(r, isA<ActionSuccess>());
    });
  });

  test('controller timers never fire after dispose', () async {
    var fired = false;
    final c = RoomTurnController(
      newGame(2),
      turnTimeout: const Duration(milliseconds: 10),
      onState: (_, log) {
        if (log == 'TURN_TIMEOUT') fired = true;
      },
      onGameOver: (_, __, ___) => fired = true,
    )..start('GAME_START');
    c.dispose();
    await Future<void>.delayed(const Duration(milliseconds: 40));
    expect(fired, isFalse);
  });
}
