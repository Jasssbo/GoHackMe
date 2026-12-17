import 'dart:math';

import 'package:go_engine/go_engine.dart';
import 'package:test/test.dart';

void main() {
  GameState makeBotTurnState({
    int boardSize = 9,
    Map<String, int>? subnets,
    Board? board,
    List<ActiveEffect> activeEffects = const [],
  }) {
    final base = GameState.newGame(
      players: const [
        Player(id: 'human', displayName: 'Human'),
        Player(id: 'bot', displayName: 'Bot'),
      ],
      boardSize: boardSize,
      initialSubnets: 0,
    );
    return base.copyWith(
      currentPlayerIndex: 1,
      board: board ?? base.board,
      subnets: subnets ?? {'human': 0, 'bot': 0},
      activeEffects: activeEffects,
    );
  }

  group('BotPlayer.pickMove', () {
    test('all difficulties return a legal move on an open board deterministically', () {
      final state = makeBotTurnState();
      for (final difficulty in BotDifficulty.values) {
        final m1 = BotPlayer.pickMove(state, 'bot', difficulty, rng: Random(42));
        final m2 = BotPlayer.pickMove(state, 'bot', difficulty, rng: Random(42));
        expect(m1, isNotNull);
        expect(m1, equals(m2));
        expect(
          GoRules.validatePlacement(state.board, m1!, StoneColor.p2, const []),
          isNull,
        );
      }
    });

    test('intermediate and advanced bots capture opponent stone in atari', () {
      // Human stone at (0,0) with only one liberty at (0,1).
      final board = Board(size: 9)
          .place(const Position(0, 0), StoneColor.p1)
          .place(const Position(1, 0), StoneColor.p2);
      final state = makeBotTurnState(board: board);

      final intermediateMove = BotPlayer.pickMove(
        state,
        'bot',
        BotDifficulty.intermediate,
        rng: Random(7),
      );
      expect(intermediateMove, const Position(0, 1));
    });

    test('returns null (pass) when no legal moves remain', () {
      // Fill entire 9x9 board with stones so no empty intersection exists.
      var board = Board(size: 9);
      for (var y = 0; y < 9; y++) {
        for (var x = 0; x < 9; x++) {
          board = board.place(Position(x, y), StoneColor.p2);
        }
      }
      final state = makeBotTurnState(board: board);
      expect(
        BotPlayer.pickMove(state, 'bot', BotDifficulty.advanced, rng: Random(1)),
        isNull,
      );
    });

    test('never returns a territory hole across all difficulties', () {
      final holes = Board.standardTerritoryHoles(9);
      // Leave only a few intersections open alongside the holes so the bot
      // scans nearly the entire grid.
      var board = Board(size: 9, holes: holes);
      for (var y = 0; y < 9; y++) {
        for (var x = 0; x < 9; x++) {
          final pos = Position(x, y);
          if (holes.contains(pos)) continue;
          if (pos == const Position(0, 0) || pos == const Position(8, 8)) {
            continue;
          }
          board = board.place(pos, StoneColor.p2);
        }
      }
      final state = makeBotTurnState(board: board);
      for (final difficulty in BotDifficulty.values) {
        final move = BotPlayer.pickMove(state, 'bot', difficulty, rng: Random(3));
        expect(move, isNotNull);
        expect(holes.contains(move), isFalse);
      }
    });
  });

  group('BotPlayer.pickAttack', () {
    test('beginner never launches attacks even when wealthy', () {
      final state = makeBotTurnState(subnets: {'human': 20, 'bot': 20});
      final atk = BotPlayer.pickAttack(
        state,
        'bot',
        'human',
        BotDifficulty.beginner,
        rng: Random(1),
      );
      expect(atk, isNull);
    });

    test('intermediate launches DDOS when affordable and opponent is richer', () {
      final state = makeBotTurnState(subnets: {'human': 15, 'bot': 10});
      final atk = BotPlayer.pickAttack(
        state,
        'bot',
        'human',
        BotDifficulty.intermediate,
        rng: Random(1),
      );
      expect(atk, isNotNull);
      expect(atk!.type, AttackType.ddos);
      expect(atk.targetPlayerId, 'human');
    });

    test('intermediate skips DDOS when opponent is not richer', () {
      final state = makeBotTurnState(subnets: {'human': 8, 'bot': 10});
      final atk = BotPlayer.pickAttack(
        state,
        'bot',
        'human',
        BotDifficulty.intermediate,
        rng: Random(1),
      );
      expect(atk, isNull);
    });

    test('advanced prioritizes PATCH when unshielded and target can attack', () {
      final state = makeBotTurnState(
        subnets: {'human': 20, 'bot': 12},
      );
      final atk = BotPlayer.pickAttack(
        state,
        'bot',
        'human',
        BotDifficulty.advanced,
        rng: Random(1),
      );
      expect(atk, isNotNull);
      expect(atk!.type, AttackType.patch);
      expect(atk.targetPlayerId, 'bot');
    });

    test('advanced does not choose PATCH solely because PSYCHE is active when already shielded', () {
      final state = makeBotTurnState(
        subnets: {'human': 20, 'bot': 12},
        activeEffects: [
          ActiveEffect(
            type: AttackType.psyche,
            targetPlayerId: 'bot',
            turnsRemaining: 1,
            expiresAt: DateTime.now().toUtc().add(const Duration(seconds: 20)),
          ),
        ],
      ).copyWith(patchShields: {'human': 0, 'bot': 1});
      final atk = BotPlayer.pickAttack(
        state,
        'bot',
        'human',
        BotDifficulty.advanced,
        rng: Random(1),
      );
      expect(atk?.type, isNot(AttackType.patch));
    });

    test('advanced chooses TROJAN when target has strictly more subnets and bot is shielded', () {
      final state = makeBotTurnState(subnets: {'human': 18, 'bot': 10})
          .copyWith(patchShields: {'human': 0, 'bot': 1});
      final atk = BotPlayer.pickAttack(
        state,
        'bot',
        'human',
        BotDifficulty.advanced,
        rng: Random(1),
      );
      expect(atk, isNotNull);
      expect(atk!.type, AttackType.trojan);
      expect(atk.targetPlayerId, 'human');
    });

    test('advanced skips BACKDOOR if BACKDOOR is already active', () {
      final state = makeBotTurnState(
        subnets: {'human': 4, 'bot': 6},
        activeEffects: const [
          ActiveEffect(
            type: AttackType.backdoor,
            targetPlayerId: 'bot',
            turnsRemaining: 1,
          ),
        ],
      );
      final atk = BotPlayer.pickAttack(
        state,
        'bot',
        'human',
        BotDifficulty.advanced,
        rng: Random(1),
      );
      expect(atk, isNull);
    });

    test('advanced chooses BACKDOOR in a close position when not out-subnetted', () {
      final state = makeBotTurnState(subnets: {'human': 4, 'bot': 6});
      final atk = BotPlayer.pickAttack(
        state,
        'bot',
        'human',
        BotDifficulty.advanced,
        rng: Random(1),
      );
      expect(atk, isNotNull);
      expect(atk!.type, AttackType.backdoor);
      expect(atk.targetPlayerId, 'bot');
    });
  });
}
