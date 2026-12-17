import 'package:go_engine/go_engine.dart';
import 'package:test/test.dart';

void main() {
  group('GoRules', () {
    // ── findGroup ────────────────────────────────────────────────────────
    group('findGroup', () {
      test('returns empty set for empty intersection', () {
        final board = Board(size: 9);
        expect(GoRules.findGroup(board, const Position(0, 0)), isEmpty);
      });

      test('returns single stone group', () {
        final board = Board(size: 9).place(const Position(3, 3), StoneColor.p1);
        final group = GoRules.findGroup(board, const Position(3, 3));
        expect(group, {const Position(3, 3)});
      });

      test('finds connected group of 3', () {
        var board = Board(size: 9)
            .place(const Position(0, 0), StoneColor.p1)
            .place(const Position(1, 0), StoneColor.p1)
            .place(const Position(2, 0), StoneColor.p1);
        final group = GoRules.findGroup(board, const Position(0, 0));
        expect(group, {
          const Position(0, 0),
          const Position(1, 0),
          const Position(2, 0),
        });
      });

      test('does not include opponent stones in group', () {
        var board = Board(size: 9)
            .place(const Position(0, 0), StoneColor.p1)
            .place(const Position(1, 0), StoneColor.p2);
        final group = GoRules.findGroup(board, const Position(0, 0));
        expect(group, {const Position(0, 0)});
      });
    });

    // ── libertiesOf ──────────────────────────────────────────────────────
    group('libertiesOf', () {
      test('corner stone has 2 liberties', () {
        final board = Board(size: 9).place(const Position(0, 0), StoneColor.p1);
        final group = GoRules.findGroup(board, const Position(0, 0));
        final libs = GoRules.libertiesOf(board, group);
        expect(libs.length, 2);
      });

      test('centre stone has 4 liberties', () {
        final board = Board(size: 9).place(const Position(4, 4), StoneColor.p1);
        final group = GoRules.findGroup(board, const Position(4, 4));
        final libs = GoRules.libertiesOf(board, group);
        expect(libs.length, 4);
      });

      test('stone completely surrounded has 0 liberties', () {
        var board = Board(size: 9)
            .place(const Position(4, 4), StoneColor.p1)
            .place(const Position(3, 4), StoneColor.p2)
            .place(const Position(5, 4), StoneColor.p2)
            .place(const Position(4, 3), StoneColor.p2)
            .place(const Position(4, 5), StoneColor.p2);
        final group = GoRules.findGroup(board, const Position(4, 4));
        final libs = GoRules.libertiesOf(board, group);
        expect(libs, isEmpty);
      });
    });

    // ── applyCapturesAfterPlacement ──────────────────────────────────────
    group('applyCapturesAfterPlacement', () {
      test('captures surrounded single stone', () {
        // p2 stone at (4,4) surrounded by p1 on 3 sides; p1 plays (4,5)
        var board = Board(size: 9)
            .place(const Position(4, 4), StoneColor.p2)
            .place(const Position(3, 4), StoneColor.p1)
            .place(const Position(5, 4), StoneColor.p1)
            .place(const Position(4, 3), StoneColor.p1)
            // p1 plays here to complete the capture
            .place(const Position(4, 5), StoneColor.p1);

        final (newBoard, captured) = GoRules.applyCapturesAfterPlacement(
          board,
          const Position(4, 5),
          StoneColor.p1,
        );

        expect(captured, contains(const Position(4, 4)));
        expect(newBoard.at(const Position(4, 4)), isNull);
      });

      test('captures chain of 2 stones', () {
        // Two p2 stones in a row, enclosed by p1
        var board = Board(size: 9)
            .place(const Position(1, 1), StoneColor.p2)
            .place(const Position(2, 1), StoneColor.p2)
            .place(const Position(0, 1), StoneColor.p1)
            .place(const Position(1, 0), StoneColor.p1)
            .place(const Position(2, 0), StoneColor.p1)
            .place(const Position(3, 1), StoneColor.p1)
            .place(const Position(2, 2), StoneColor.p1)
            // Last liberty
            .place(const Position(1, 2), StoneColor.p1);

        final (_, captured) = GoRules.applyCapturesAfterPlacement(
          board,
          const Position(1, 2),
          StoneColor.p1,
        );

        expect(captured, containsAll([const Position(1, 1), const Position(2, 1)]));
      });
    });

    // ── validatePlacement ────────────────────────────────────────────────
    group('validatePlacement', () {
      test('valid placement returns null', () {
        final board = Board(size: 9);
        final error = GoRules.validatePlacement(
          board,
          const Position(4, 4),
          StoneColor.p1,
          [],
        );
        expect(error, isNull);
      });

      test('occupied intersection is rejected', () {
        final board = Board(size: 9).place(const Position(4, 4), StoneColor.p2);
        final error = GoRules.validatePlacement(
          board,
          const Position(4, 4),
          StoneColor.p1,
          [],
        );
        expect(error, 'INTERSECTION_OCCUPIED');
      });

      test('out-of-bounds position is rejected', () {
        final board = Board(size: 9);
        final error = GoRules.validatePlacement(
          board,
          const Position(9, 9), // 0-indexed: valid range 0-8
          StoneColor.p1,
          [],
        );
        expect(error, 'OUT_OF_BOUNDS');
      });

      test('suicide move is rejected', () {
        // p1 surrounded on all 4 sides by p2; placing there is suicide
        var board = Board(size: 9)
            .place(const Position(3, 4), StoneColor.p2)
            .place(const Position(5, 4), StoneColor.p2)
            .place(const Position(4, 3), StoneColor.p2)
            .place(const Position(4, 5), StoneColor.p2);
        final error = GoRules.validatePlacement(
          board,
          const Position(4, 4),
          StoneColor.p1,
          [],
        );
        expect(error, 'SUICIDE_NOT_ALLOWED');
      });

      test('Ko violation is rejected', () {
        // Set up a simple Ko situation:
        // Place stones so that placing at P recreates a previous board state
        const size = 9;
        // Previous board state (before Ko move)
        final historicBoard = Board(size: size)
            .place(const Position(4, 4), StoneColor.p1);

        // Current board is identical to historicBoard after we would place
        // We just need validatePlacement to see the resulting board matches history
        // This tests the Ko check directly
        final currentBoard = Board(size: size);
        // Placing p1 at (4,4) on empty board = historicBoard
        final error = GoRules.validatePlacement(
          currentBoard,
          const Position(4, 4),
          StoneColor.p1,
          [historicBoard.zobristHash],
        );
        expect(error, 'KO_VIOLATION');
      });

      test('capture that saves placed stone is NOT suicide', () {
        // p2 stones at (1,0) and (0,1) have (0,0) as their only liberty
        // because p1 surrounds them at (2,0), (1,1), and (0,2).
        // Playing p1 at (0,0) has zero empty neighbours initially, but
        // captures both p2 stones and gains liberties → legal move.
        final board = Board(size: 9)
            .place(const Position(1, 0), StoneColor.p2)
            .place(const Position(0, 1), StoneColor.p2)
            .place(const Position(2, 0), StoneColor.p1)
            .place(const Position(1, 1), StoneColor.p1)
            .place(const Position(0, 2), StoneColor.p1);
        final error = GoRules.validatePlacement(
          board,
          const Position(0, 0),
          StoneColor.p1,
          const [],
        );
        expect(error, isNull);
        final (after, captured) =
            GoRules.applyPlacement(board, const Position(0, 0), StoneColor.p1);
        expect(captured, {const Position(1, 0), const Position(0, 1)});
        expect(after.at(const Position(0, 0)), StoneColor.p1);
      });
    });
  });

  // ── GameEngine integration tests ─────────────────────────────────────────
  group('GameEngine', () {
    late GameState state;

    setUp(() {
      state = GameState.newGame(
        players: [
          const Player(id: 'p1', displayName: 'Alice'),
          const Player(id: 'p2', displayName: 'Bob'),
        ],
        boardSize: 9,
      );
    });

    test('placeStone succeeds on first move', () {
      final result = GameEngine.placeStone(state, 'p1', const Position(4, 4));
      expect(result, isA<ActionSuccess>());
      final newState = (result as ActionSuccess).newState;
      expect(newState.board.at(const Position(4, 4)), StoneColor.p1);
      // Immediately advances to next player's attack phase.
      expect(newState.currentPlayerId, 'p2');
      expect(newState.phase, GamePhase.attack);
    });

    test('placeStone fails when not your turn', () {
      final result = GameEngine.placeStone(state, 'p2', const Position(4, 4));
      expect(result, isA<ActionFailure>());
      expect((result as ActionFailure).reason, 'NOT_YOUR_TURN');
    });

    test('pass advances turn directly to next player', () async {
      // p1 passes → immediately p2's attack phase
      final result = GameEngine.pass(state, 'p1');
      expect(result, isA<ActionSuccess>());
      final next = (result as ActionSuccess).newState;
      expect(next.currentPlayerId, 'p2');
      expect(next.phase, GamePhase.attack);
    });

    test('two consecutive passes (both players) triggers scoring phase', () {
      // p1 passes → p2's attack phase
      var r = GameEngine.pass(state, 'p1') as ActionSuccess;
      // p2 passes → all passed → scoring
      r = GameEngine.pass(r.newState, 'p2') as ActionSuccess;
      expect(r.newState.phase, GamePhase.scoring);
    });

    test('subnet earned on stone placement', () {
      // New game starts in attack phase.
      expect(state.phase, GamePhase.attack);
      final result =
          GameEngine.placeStone(state, 'p1', const Position(4, 4)) as ActionSuccess;
      expect(result.newState.subnetsOf('p1'), greaterThanOrEqualTo(1));
    });
  });

  // ── Scorer ───────────────────────────────────────────────────────────────
  group('Scorer.areaScore', () {
    test('empty board scores 0 for all players', () {
      final board = Board(size: 9);
      final scores = Scorer.areaScore(board);
      for (final score in scores.values) {
        expect(score, 0);
      }
    });

    test('single stone in corner claims adjacent territory', () {
      // p1 stone at (0,0) – on a 9×9, no other stones, so no territory claimed
      // (territory requires fully enclosed region with single-colour border)
      final board = Board(size: 9).place(const Position(0, 0), StoneColor.p1);
      final scores = Scorer.areaScore(board);
      // The entire rest of the board borders both edges (no stone) – neutral
      expect(scores[StoneColor.p1], greaterThanOrEqualTo(1)); // at least stone itself
    });
  });

  // ── Territory holes ──────────────────────────────────────────────────────
  group('Territory holes', () {
    test('standardTerritoryHoles and courtyardCentersFor handle 9, 13, 19, and unsupported sizes', () {
      final holes9 = Board.standardTerritoryHoles(9);
      expect(holes9.length, 8);
      expect(holes9.contains(const Position(1, 1)), isTrue);
      expect(holes9.contains(const Position(2, 2)), isTrue);
      expect(holes9.contains(const Position(6, 6)), isTrue);
      expect(holes9.contains(const Position(7, 7)), isTrue);

      expect(Board.standardTerritoryHoles(13).length, 8);
      expect(Board.standardTerritoryHoles(19).length, 8);
      expect(Board.standardTerritoryHoles(5), isEmpty);

      final board9 = Board(size: 9, holes: holes9);
      final centers = Board.courtyardCentersFor(board9);
      expect(centers.length, 2);
      expect(centers[0].x, closeTo(1.5, 1e-9));
      expect(centers[0].y, closeTo(1.5, 1e-9));
      expect(centers[1].x, closeTo(6.5, 1e-9));
      expect(centers[1].y, closeTo(6.5, 1e-9));
    });

    test('validatePlacement returns INTERSECTION_BLOCKED on a hole', () {
      final board = Board(
        size: 9,
        holes: Board.standardTerritoryHoles(9),
      );
      expect(
        GoRules.validatePlacement(
          board,
          const Position(1, 1),
          StoneColor.p1,
          const [],
        ),
        'INTERSECTION_BLOCKED',
      );
    });

    test('stone adjacent to a hole has 3 liberties and can be captured against the hole edge', () {
      final holes = Board.standardTerritoryHoles(9);
      // (3,1) borders hole (2,1) on the west, leaving 3 playable liberties:
      // (4,1), (3,0), (3,2).
      var board = Board(size: 9, holes: holes)
          .place(const Position(3, 1), StoneColor.p1);
      final group = GoRules.findGroup(board, const Position(3, 1));
      expect(GoRules.libertiesOf(board, group).length, 3);

      // Surround the 3 playable liberties with p2 stones to capture (3,1).
      board = board
          .place(const Position(4, 1), StoneColor.p2)
          .place(const Position(3, 0), StoneColor.p2);
      final (afterCapture, captured) =
          GoRules.applyPlacement(board, const Position(3, 2), StoneColor.p2);
      expect(captured, {const Position(3, 1)});
      expect(afterCapture.at(const Position(3, 1)), isNull);
    });

    test('Board.place and Board.remove preserve holes and equality reflects holes', () {
      final holes = Board.standardTerritoryHoles(9);
      final b1 = Board(size: 9, holes: holes);
      final b2 = Board(size: 9);
      expect(b1 == b2, isFalse);

      final placed = b1.place(const Position(4, 4), StoneColor.p1);
      expect(placed.holes, equals(holes));

      final removed = placed.remove({const Position(4, 4)});
      expect(removed.holes, equals(holes));
      expect(removed == b1, isTrue);
      expect(removed.hashCode, b1.hashCode);
    });
  });
}
