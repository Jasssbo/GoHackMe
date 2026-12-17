import 'package:go_engine/go_engine.dart';
import 'package:test/test.dart';

GameState _game(int players) => GameState.newGame(
      players: [
        for (var i = 0; i < players; i++) Player(id: 'p$i', displayName: 'P$i'),
      ],
      boardSize: 9,
      initialSubnets: 9,
    );

/// A 3-player board where p1 (colour p2) owns two stones and a KNIGHTS_EYE
/// trap, and p0 and p2 own one stone each.
GameState _midGame() {
  final s = _game(3);
  final board = s.board
      .place(const Position(0, 0), StoneColor.p1)
      .place(const Position(4, 4), StoneColor.p2)
      .place(const Position(5, 4), StoneColor.p2)
      .place(const Position(8, 8), StoneColor.p3);
  return s.copyWith(
    board: board,
    patchShields: {...s.patchShields, 'p1': 2},
    activeEffects: const [
      ActiveEffect(
        type: AttackType.knightseye,
        targetPlayerId: 'p1',
        turnsRemaining: AttackSystem.permanentEffectTurns,
        anchorPosition: Position(5, 4),
      ),
      ActiveEffect(
          type: AttackType.ddos, targetPlayerId: 'p2', turnsRemaining: 2),
    ],
  );
}

void main() {
  group('GameEngine.eliminatePlayer', () {
    test('purges stones, subnets, shields and traps of the player only', () {
      final s = _midGame();
      final r = GameEngine.eliminatePlayer(s, 'p1') as ActionSuccess;
      final next = r.newState;

      expect(next.board.at(const Position(4, 4)), isNull);
      expect(next.board.at(const Position(5, 4)), isNull);
      expect(next.board.at(const Position(0, 0)), StoneColor.p1);
      expect(next.board.at(const Position(8, 8)), StoneColor.p3);
      expect(next.subnetsOf('p1'), 0);
      expect(next.subnetsOf('p0'), 9,
          reason: 'subnets are deleted, not shared');
      expect(next.patchShields['p1'], 0);
      expect(next.captureCount['p0'], 0, reason: 'a purge is not a capture');
      expect(
        next.activeEffects.where((e) => e.targetPlayerId == 'p1'),
        isEmpty,
        reason: 'the trap must never fire on an empty or reused point',
      );
      expect(next.activeEffects.where((e) => e.type == AttackType.ddos),
          hasLength(1));
      expect(next.isEliminated('p1'), isTrue);
      expect(next.sequenceId, s.sequenceId + 1);
      expect(
          next.board.zobristHash,
          Board(size: 9, stones: next.board.stones, holes: next.board.holes)
              .zobristHash);

      final event = r.event as PlayerEliminatedEvent;
      expect(event.playerId, 'p1');
      expect(event.color, StoneColor.p2);
      expect(event.purged, {const Position(4, 4), const Position(5, 4)});
    });

    test('purgeStones: false only records the elimination', () {
      final s = _midGame();
      final next = (GameEngine.eliminatePlayer(s, 'p1', purgeStones: false)
              as ActionSuccess)
          .newState;
      expect(next.board.stones, s.board.stones);
      expect(next.subnetsOf('p1'), 9);
      expect(next.isEliminated('p1'), isTrue);
    });

    test('cancels pending MITM hijacks in both directions', () {
      final s = _midGame().copyWith(backdoorBy: const {
        'p0': 'p1', // p1 would hijack p0
        'p1': 'p2', // p2 would hijack p1 and place p1's purged colour
        'p2': null,
      });
      final next =
          (GameEngine.eliminatePlayer(s, 'p1') as ActionSuccess).newState;
      expect(next.backdoorBy.values.whereType<String>(), isEmpty);
    });

    test('an active hijack involving the player returns the turn to the victim',
        () {
      // p2 is hijacking p1's turn right now.
      final hijacked = _midGame().copyWith(
        currentPlayerIndex: 2,
        phase: GamePhase.hijackedVictimPlacement,
        backdoorBy: const {'p0': null, 'p1': 'p2', 'p2': null},
      );
      final victimGone =
          (GameEngine.eliminatePlayer(hijacked, 'p1') as ActionSuccess)
              .newState;
      expect(victimGone.phase, GamePhase.attack);
      expect(victimGone.currentPlayerId, 'p1');

      final hijackerGone =
          (GameEngine.eliminatePlayer(hijacked, 'p2') as ActionSuccess)
              .newState;
      expect(hijackerGone.phase, GamePhase.attack);
      expect(hijackerGone.currentPlayerId, 'p1',
          reason: 'the victim gets their own turn back');
    });

    test('rejects unknown, repeated and post-game eliminations', () {
      final s = _midGame();
      expect((GameEngine.eliminatePlayer(s, 'ghost') as ActionFailure).reason,
          'PLAYER_NOT_FOUND');
      final once =
          (GameEngine.eliminatePlayer(s, 'p1') as ActionSuccess).newState;
      expect((GameEngine.eliminatePlayer(once, 'p1') as ActionFailure).reason,
          'PLAYER_ELIMINATED');
      final over = s.copyWith(phase: GamePhase.scoring);
      expect((GameEngine.eliminatePlayer(over, 'p1') as ActionFailure).reason,
          'GAME_OVER');
    });

    test('eliminated players cannot be attacked', () {
      final s = (GameEngine.eliminatePlayer(_midGame(), 'p1') as ActionSuccess)
          .newState;
      final r = GameEngine.launchAttack(
        s,
        const AttackAction(
          type: AttackType.mitm,
          attackerPlayerId: 'p0',
          targetPlayerId: 'p1',
        ),
      );
      expect((r as ActionFailure).reason, 'TARGET_ELIMINATED');
    });
  });

  group('offline markers', () {
    test('markPlayerOffline / markPlayerOnline round-trip', () {
      final s = _game(3);
      final until = DateTime.utc(2030, 1, 1, 12);
      final off = (GameEngine.markPlayerOffline(s, 'p2', graceEndsAt: until)
              as ActionSuccess)
          .newState;
      expect(off.offlineUntilOf('p2'), until);
      expect(off.sequenceId, s.sequenceId + 1);
      expect(off.currentPlayerId, s.currentPlayerId);

      final on =
          (GameEngine.markPlayerOnline(off, 'p2') as ActionSuccess).newState;
      expect(on.offlineUntilOf('p2'), isNull);
      expect((GameEngine.markPlayerOnline(on, 'p2') as ActionFailure).reason,
          'PLAYER_NOT_OFFLINE');
    });

    test('elimination clears the offline marker', () {
      final off = (GameEngine.markPlayerOffline(_midGame(), 'p1',
              graceEndsAt: DateTime.utc(2030)) as ActionSuccess)
          .newState;
      final gone =
          (GameEngine.eliminatePlayer(off, 'p1') as ActionSuccess).newState;
      expect(gone.offlineUntil, isEmpty);
    });
  });

  group('JSON', () {
    test('presence fields round-trip and are omitted when empty', () {
      final plain = _game(3);
      expect(plain.toJson().containsKey('eliminated'), isFalse);
      expect(plain.toJson().containsKey('offlineUntil'), isFalse);

      final until = DateTime.utc(2030, 1, 1, 12, 0, 45);
      final s = plain.copyWith(
        eliminatedPlayerIds: {'p1'},
        offlineUntil: {'p2': until},
      );
      final back = GameState.fromJson(s.toJson());
      expect(back.eliminatedPlayerIds, {'p1'});
      expect(back.offlineUntilOf('p2'), until);
    });

    test('malformed or unknown presence entries are ignored, never thrown', () {
      final json = _game(3).toJson()
        ..['eliminated'] = ['p1', 42, 'stranger']
        ..['offlineUntil'] = {'p2': 'soon', 'stranger': 1, 'p0': 1000};
      final s = GameState.fromJson(json);
      expect(s.eliminatedPlayerIds, {'p1'});
      expect(s.offlineUntil.keys, ['p0']);

      final garbage = _game(2).toJson()
        ..['eliminated'] = 'nope'
        ..['offlineUntil'] = [1, 2];
      expect(GameState.fromJson(garbage).eliminatedPlayerIds, isEmpty);
    });
  });

  group('SaveRestore', () {
    test('remap keeps eliminations (remapped) and drops offline markers', () {
      final saved = _game(3).copyWith(
        eliminatedPlayerIds: {'p1'},
        offlineUntil: {'p2': DateTime.utc(2030)},
      );
      final restored = SaveRestore.remap(saved, {'new0': 0, 'new1': 1});
      expect(restored.eliminatedPlayerIds, {'new1'});
      expect(restored.offlineUntil, isEmpty);
    });

    test('isValid needs two players still in the match', () {
      final s = _game(3);
      expect(
          SaveRestore.isValid(s.copyWith(eliminatedPlayerIds: {'p1'})), isTrue);
      expect(SaveRestore.isValid(s.copyWith(eliminatedPlayerIds: {'p1', 'p2'})),
          isFalse);
      expect(SaveRestore.isValid(s.copyWith(eliminatedPlayerIds: {'ghost'})),
          isFalse);
    });
  });

  group('RoomTurnController presence', () {
    late List<(GameState, String?)> states;
    late List<GameState> gameOvers;
    var now = DateTime.utc(2030, 1, 1, 12);

    RoomTurnController build(GameState initial) {
      final c = RoomTurnController(
        initial,
        turnTimeout: const Duration(minutes: 1),
        onState: (s, log) => states.add((s, log)),
        onGameOver: (s, _, __) => gameOvers.add(s),
        clock: () => now,
      );
      addTearDown(c.dispose);
      return c;
    }

    setUp(() {
      states = [];
      gameOvers = [];
      now = DateTime.utc(2030, 1, 1, 12);
    });

    test('default grace is 45 seconds', () {
      expect(RoomTurnController.defaultReconnectGrace,
          const Duration(seconds: 45));
    });

    test('disconnect publishes the deadline without touching the turn clock',
        () {
      final c = build(_midGame())..start('GAME_START');
      final clockBefore = c.turnStartedAt;
      now = now.add(const Duration(seconds: 3));
      c.markDisconnected('p2');
      expect(c.state.offlineUntilOf('p2'),
          now.add(RoomTurnController.defaultReconnectGrace));
      expect(c.turnStartedAt, clockBefore);
      expect(states.last.$2, '>> SIGNAL_LOST :: P2');

      c.markReconnected('p2');
      expect(c.state.offlineUntil, isEmpty);
      expect(states.last.$2, '>> SIGNAL_RESTORED :: P2');
    });

    test('3+ players: grace expiry purges the stones and the game goes on', () {
      final c = build(_midGame())..start('GAME_START');
      c.markDisconnected('p1');
      c.markEliminated('p1');
      expect(c.isOver, isFalse);
      expect(gameOvers, isEmpty);
      expect(c.state.board.at(const Position(4, 4)), isNull);
      expect(c.state.isEliminated('p1'), isTrue);
      expect(c.state.offlineUntil, isEmpty);
      expect(states.last.$2, contains('NODE_PURGED :: P1'));
    });

    test('2 players: grace expiry forfeits and keeps the final board', () {
      final s = _game(2);
      final withStones = s.copyWith(
        board: s.board
            .place(const Position(4, 4), StoneColor.p2)
            .place(const Position(2, 2), StoneColor.p1),
      );
      final c = build(withStones)..start('GAME_START');
      c.markDisconnected('p1');
      c.markEliminated('p1');
      expect(gameOvers, hasLength(1));
      expect(gameOvers.single.board.at(const Position(4, 4)), StoneColor.p2);
    });

    test('players eliminated in a restored save stay eliminated', () {
      final restored = _game(3).copyWith(eliminatedPlayerIds: {'p2'});
      final c = build(restored)..start('GAME_RESTORED');
      expect(c.isInactive('p2'), isTrue);
      c.markEliminated('p1');
      expect(c.isOver, isTrue, reason: 'only p0 is left');
    });
  });
}
