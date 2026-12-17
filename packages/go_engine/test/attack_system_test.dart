import 'package:go_engine/go_engine.dart';
import 'package:test/test.dart';

void main() {
  GameState makeState({int initialSubnets = 15, int boardSize = 9}) =>
      GameState.newGame(
        players: const [
          Player(id: 'p1', displayName: 'Alice'),
          Player(id: 'p2', displayName: 'Bob'),
        ],
        boardSize: boardSize,
        initialSubnets: initialSubnets,
      );

  group('AttackSystem & GameEngine attacks', () {
    test('rejects attack when not your turn or insufficient subnets', () {
      final state = makeState(initialSubnets: 2);

      final wrongTurn = GameEngine.launchAttack(
        state,
        const AttackAction(
          type: AttackType.patch,
          attackerPlayerId: 'p2',
          targetPlayerId: 'p2',
        ),
      );
      expect(wrongTurn, isA<ActionFailure>());
      expect((wrongTurn as ActionFailure).reason, 'NOT_YOUR_TURN');

      final poor = GameEngine.launchAttack(
        state,
        const AttackAction(
          type: AttackType.ddos,
          attackerPlayerId: 'p1',
          targetPlayerId: 'p2',
        ),
      );
      expect(poor, isA<ActionFailure>());
      expect((poor as ActionFailure).reason, 'INSUFFICIENT_SUBNETS');
    });

    test('rejects targeting self for offensive attacks and unknown targets', () {
      final state = makeState();

      final selfDdos = GameEngine.launchAttack(
        state,
        const AttackAction(
          type: AttackType.ddos,
          attackerPlayerId: 'p1',
          targetPlayerId: 'p1',
        ),
      );
      expect(selfDdos, isA<ActionFailure>());
      expect((selfDdos as ActionFailure).reason, 'CANNOT_ATTACK_SELF');

      final missingTarget = GameEngine.launchAttack(
        state,
        const AttackAction(
          type: AttackType.trojan,
          attackerPlayerId: 'p1',
          targetPlayerId: 'ghost',
        ),
      );
      expect(missingTarget, isA<ActionFailure>());
      expect((missingTarget as ActionFailure).reason, 'TARGET_PLAYER_NOT_FOUND');
    });

    test('BACKDOOR allows placing 2 stones in one turn and prevents stacking', () {
      final state = makeState(initialSubnets: 10);

      final bd1 = GameEngine.launchAttack(
        state,
        const AttackAction(
          type: AttackType.backdoor,
          attackerPlayerId: 'p1',
          targetPlayerId: 'p1',
        ),
      ) as ActionSuccess;
      expect(bd1.newState.subnetsOf('p1'), 7);
      expect(bd1.newState.hasEffect('p1', AttackType.backdoor), isTrue);

      // Stacking BACKDOOR is rejected.
      final bd2 = GameEngine.launchAttack(
        bd1.newState,
        const AttackAction(
          type: AttackType.backdoor,
          attackerPlayerId: 'p1',
          targetPlayerId: 'p1',
        ),
      );
      expect(bd2, isA<ActionFailure>());
      expect((bd2 as ActionFailure).reason, 'BACKDOOR_ALREADY_ACTIVE');

      // First stone keeps p1 as active player and consumes BACKDOOR.
      final firstMove =
          GameEngine.placeStone(bd1.newState, 'p1', const Position(3, 2))
              as ActionSuccess;
      expect(firstMove.newState.currentPlayerId, 'p1');
      expect(firstMove.newState.hasEffect('p1', AttackType.backdoor), isFalse);

      // Second stone advances turn to p2.
      final secondMove =
          GameEngine.placeStone(firstMove.newState, 'p1', const Position(2, 3))
              as ActionSuccess;
      expect(secondMove.newState.currentPlayerId, 'p2');
    });

    test('self-applied attacks do NOT consume the attacker own PATCH shield', () {
      final state = makeState(initialSubnets: 20);

      final patched = GameEngine.launchAttack(
        state,
        const AttackAction(
          type: AttackType.patch,
          attackerPlayerId: 'p1',
          targetPlayerId: 'p1',
        ),
      ) as ActionSuccess;
      expect(patched.newState.patchShields['p1'], 1);

      final backdoor = GameEngine.launchAttack(
        patched.newState,
        const AttackAction(
          type: AttackType.backdoor,
          attackerPlayerId: 'p1',
          targetPlayerId: 'p1',
        ),
      ) as ActionSuccess;
      expect((backdoor.event as AttackLaunchedEvent).wasBlocked, isFalse);
      expect(backdoor.newState.patchShields['p1'], 1);
      expect(backdoor.newState.hasEffect('p1', AttackType.backdoor), isTrue);
    });

    test('DDOS auto-skips the target next turn', () {
      final state = makeState(initialSubnets: 15);

      final ddos = GameEngine.launchAttack(
        state,
        const AttackAction(
          type: AttackType.ddos,
          attackerPlayerId: 'p1',
          targetPlayerId: 'p2',
        ),
      ) as ActionSuccess;
      expect(ddos.newState.subnetsOf('p1'), 8);
      expect(ddos.newState.hasEffect('p2', AttackType.ddos), isTrue);

      // p1 places a stone -> p2 is auto-skipped by DDOS -> turn returns to p1.
      final placed =
          GameEngine.placeStone(ddos.newState, 'p1', const Position(4, 4))
              as ActionSuccess;
      expect(placed.newState.currentPlayerId, 'p1');
      expect(placed.newState.hasEffect('p2', AttackType.ddos), isFalse);
    });

    test('MITM hijacks victim next turn into hijackedVictimPlacement phase', () {
      final state = makeState(initialSubnets: 15);

      final mitm = GameEngine.launchAttack(
        state,
        const AttackAction(
          type: AttackType.mitm,
          attackerPlayerId: 'p1',
          targetPlayerId: 'p2',
        ),
      ) as ActionSuccess;
      expect(mitm.newState.backdoorBy['p2'], 'p1');

      // Stacking MITM on the same victim is rejected.
      final duplicate = GameEngine.launchAttack(
        mitm.newState.copyWith(subnets: {'p1': 20, 'p2': 10}),
        const AttackAction(
          type: AttackType.mitm,
          attackerPlayerId: 'p1',
          targetPlayerId: 'p2',
        ),
      );
      expect(duplicate, isA<ActionFailure>());
      expect((duplicate as ActionFailure).reason, 'MITM_ALREADY_ACTIVE');

      // p1 places their own stone -> enters hijackedVictimPlacement with p1 still active.
      final p1Stone =
          GameEngine.placeStone(mitm.newState, 'p1', const Position(3, 3))
              as ActionSuccess;
      expect(p1Stone.newState.phase, GamePhase.hijackedVictimPlacement);
      expect(p1Stone.newState.currentPlayerId, 'p1');

      // p2 cannot place during hijack.
      final p2Attempt =
          GameEngine.placeStone(p1Stone.newState, 'p2', const Position(0, 0));
      expect(p2Attempt, isA<ActionFailure>());

      // p1 places victim's stone (StoneColor.p2) at (0, 0).
      final hijackMove =
          GameEngine.placeStone(p1Stone.newState, 'p1', const Position(0, 0))
              as ActionSuccess;
      expect(hijackMove.newState.board.at(const Position(0, 0)), StoneColor.p2);
      expect(hijackMove.newState.phase, GamePhase.attack);
      expect(hijackMove.newState.backdoorBy['p2'], isNull);
      expect(hijackMove.newState.currentPlayerId, 'p1');
      expect((hijackMove.event as StonePlacedEvent).isHijacked, isTrue);
    });

    test('TROJAN uses floor division for odd subnet totals', () {
      final state = makeState(initialSubnets: 10)
          .copyWith(subnets: {'p1': 5, 'p2': 7});

      final res = GameEngine.launchAttack(
        state,
        const AttackAction(
          type: AttackType.trojan,
          attackerPlayerId: 'p1',
          targetPlayerId: 'p2',
        ),
      ) as ActionSuccess;

      // Cost 5 -> p1 has 0, steals 7 ~/ 2 = 3 -> p1=3, p2=4.
      expect(res.newState.subnetsOf('p1'), 3);
      expect(res.newState.subnetsOf('p2'), 4);
    });

    test('WORM validates position bounds, enemy presence, and suicide prevention', () {
      // Surround (0,0) with p2 stones at (1,0) and (0,1), and put p2 stone at (0,0)
      // Wait: if p1 overwrites (0,0) with p1 stone while (1,0) and (0,1) are p2
      // with liberties elsewhere, overwriting (0,0) is suicide for p1!
      var board = Board(size: 9)
          .place(const Position(0, 0), StoneColor.p2)
          .place(const Position(1, 0), StoneColor.p2)
          .place(const Position(0, 1), StoneColor.p2);
      final state = makeState(initialSubnets: 10).copyWith(board: board);

      final missingPos = GameEngine.launchAttack(
        state,
        const AttackAction(
          type: AttackType.worm,
          attackerPlayerId: 'p1',
          targetPlayerId: 'p2',
        ),
      );
      expect((missingPos as ActionFailure).reason, 'POSITION_REQUIRED');

      final emptyPos = GameEngine.launchAttack(
        state,
        const AttackAction(
          type: AttackType.worm,
          attackerPlayerId: 'p1',
          targetPlayerId: 'p2',
          targetPosition: Position(5, 5),
        ),
      );
      expect((emptyPos as ActionFailure).reason, 'NO_ENEMY_STONE_AT_POSITION');

      final suicideWorm = GameEngine.launchAttack(
        state,
        const AttackAction(
          type: AttackType.worm,
          attackerPlayerId: 'p1',
          targetPlayerId: 'p2',
          targetPosition: Position(0, 0),
        ),
      );
      expect((suicideWorm as ActionFailure).reason, 'WORM_WOULD_SUICIDE');
    });

    test('KNIGHTS_EYE reclaims node and adjacent intersections when captured', () {
      // p1 plants KNIGHTS_EYE at corner (0,0); p2 captures it by filling (1,0) and (0,1).
      final state = makeState(initialSubnets: 10);
      final planted = GameEngine.launchAttack(
        state,
        const AttackAction(
          type: AttackType.knightseye,
          attackerPlayerId: 'p1',
          targetPlayerId: 'p1',
          targetPosition: Position(0, 0),
        ),
      ) as ActionSuccess;
      expect(AttackSystem.isHoneypot(planted.newState, const Position(0, 0), 'p1'), isTrue);

      // Prepare board so p2 is one move away from capturing (0,0).
      final setup = planted.newState.copyWith(
        board: planted.newState.board.place(const Position(1, 0), StoneColor.p2),
        currentPlayerIndex: 1,
      );

      final triggered =
          GameEngine.placeStone(setup, 'p2', const Position(0, 1))
              as ActionSuccess;
      // Trap fires: (0,0) reclaimed by p1 and honeypot effect consumed.
      expect(triggered.newState.board.at(const Position(0, 0)), StoneColor.p1);
      expect(AttackSystem.isHoneypot(triggered.newState, const Position(0, 0), 'p1'), isFalse);
    });

    test('PSYCHE applies 25-second time-based effect to all opponents and survives turn ticks', () {
      final state = GameState.newGame(
        players: const [
          Player(id: 'p1', displayName: 'A'),
          Player(id: 'p2', displayName: 'B'),
          Player(id: 'p3', displayName: 'C'),
        ],
        boardSize: 9,
        initialSubnets: 15,
      );
      final t0 = DateTime.utc(2026, 1, 1, 12, 0, 0);

      final psyche = GameEngine.launchAttack(
        state,
        const AttackAction(
          type: AttackType.psyche,
          attackerPlayerId: 'p1',
          targetPlayerId: 'p1',
        ),
        now: t0,
      ) as ActionSuccess;
      expect(psyche.newState.subnetsOf('p1'), 5);
      expect(psyche.newState.hasEffect('p1', AttackType.psyche, now: t0), isFalse);
      expect(psyche.newState.hasEffect('p2', AttackType.psyche, now: t0), isTrue);
      expect(psyche.newState.hasEffect('p3', AttackType.psyche, now: t0), isTrue);
      expect(
        psyche.newState.psycheExpiresAt(),
        t0.add(const Duration(seconds: 25)),
      );

      // Multiple turn ticks before 25s elapse must NOT expire PSYCHE.
      var ticked = psyche.newState;
      for (var i = 0; i < 5; i++) {
        ticked = AttackSystem.tickEffectsForPlayer(
          ticked,
          'p2',
          now: t0.add(const Duration(seconds: 10)),
        );
      }
      expect(
        ticked.hasEffect('p2', AttackType.psyche, now: t0.add(const Duration(seconds: 10))),
        isTrue,
      );
      expect(
        ticked.hasActivePsyche(now: t0.add(const Duration(seconds: 24))),
        isTrue,
      );

      // At t0 + 25s, PSYCHE is expired and GameEngine.pruneExpiredEffects removes it.
      final tExpired = t0.add(const Duration(seconds: 25));
      expect(ticked.hasEffect('p2', AttackType.psyche, now: tExpired), isFalse);
      expect(ticked.hasActivePsyche(now: tExpired), isFalse);

      final pruned = GameEngine.pruneExpiredEffects(ticked, now: tExpired);
      expect(pruned, isNotNull);
      expect(pruned!.newState.activeEffects, isEmpty);
      expect(pruned.newState.sequenceId, greaterThan(ticked.sequenceId));
    });

    test('PSYCHE cannot be blocked or deflected by PATCH shields', () {
      final state = GameState.newGame(
        players: const [
          Player(id: 'p1', displayName: 'A'),
          Player(id: 'p2', displayName: 'B'),
          Player(id: 'p3', displayName: 'C'),
        ],
        boardSize: 9,
        initialSubnets: 25,
      ).copyWith(
        patchShields: const {'p1': 2, 'p2': 3, 'p3': 1},
      );
      final t0 = DateTime.utc(2026, 1, 1, 12, 0, 0);

      // Standard broadcast call (targetPlayerId == attackerPlayerId).
      final broadcastPsyche = GameEngine.launchAttack(
        state,
        const AttackAction(
          type: AttackType.psyche,
          attackerPlayerId: 'p1',
          targetPlayerId: 'p1',
        ),
        now: t0,
      ) as ActionSuccess;
      expect((broadcastPsyche.event as AttackLaunchedEvent).wasBlocked, isFalse);
      expect(broadcastPsyche.newState.patchShields, const {'p1': 2, 'p2': 3, 'p3': 1});
      expect(broadcastPsyche.newState.hasEffect('p2', AttackType.psyche, now: t0), isTrue);
      expect(broadcastPsyche.newState.hasEffect('p3', AttackType.psyche, now: t0), isTrue);

      // Explicit opponent targetPlayerId must still bypass p2's PATCH shield.
      final targetedPsyche = GameEngine.launchAttack(
        state,
        const AttackAction(
          type: AttackType.psyche,
          attackerPlayerId: 'p1',
          targetPlayerId: 'p2',
        ),
        now: t0,
      ) as ActionSuccess;
      expect((targetedPsyche.event as AttackLaunchedEvent).wasBlocked, isFalse);
      expect(targetedPsyche.newState.patchShields, const {'p1': 2, 'p2': 3, 'p3': 1});
      expect(targetedPsyche.newState.hasEffect('p2', AttackType.psyche, now: t0), isTrue);
      expect(targetedPsyche.newState.hasEffect('p3', AttackType.psyche, now: t0), isTrue);
    });

    test('sequenceId increments monotonically on every ActionSuccess', () {
      var s = makeState(initialSubnets: 20);
      expect(s.sequenceId, 0);

      var prev = s.sequenceId;
      s = (GameEngine.launchAttack(
        s,
        const AttackAction(
          type: AttackType.patch,
          attackerPlayerId: 'p1',
          targetPlayerId: 'p1',
        ),
      ) as ActionSuccess)
          .newState;
      expect(s.sequenceId, greaterThan(prev));

      prev = s.sequenceId;
      s = (GameEngine.placeStone(s, 'p1', const Position(4, 4)) as ActionSuccess)
          .newState;
      expect(s.sequenceId, greaterThan(prev));

      prev = s.sequenceId;
      s = (GameEngine.pass(s, 'p2') as ActionSuccess).newState;
      expect(s.sequenceId, greaterThan(prev));
    });
  });
}
