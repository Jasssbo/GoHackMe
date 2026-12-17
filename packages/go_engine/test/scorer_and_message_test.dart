import 'package:go_engine/go_engine.dart';
import 'package:test/test.dart';

void main() {
  group('Scorer', () {
    test('counts live stones + single-owner territory and omits dame', () {
      // P1 encloses corner (0,0) with (1,0) and (0,1).
      // P2 encloses corner (8,8) with (7,8) and (8,7).
      // Remaining empty intersections border both P1 and P2 (dame -> 0).
      final board = Board(size: 9)
          .place(const Position(1, 0), StoneColor.p1)
          .place(const Position(0, 1), StoneColor.p1)
          .place(const Position(7, 8), StoneColor.p2)
          .place(const Position(8, 7), StoneColor.p2);

      final scores = Scorer.areaScore(board);
      expect(scores[StoneColor.p1], 3); // 2 stones + (0,0)
      expect(scores[StoneColor.p2], 3); // 2 stones + (8,8)

      final regions = Scorer.territoryRegions(board);
      expect(regions[const Position(0, 0)], StoneColor.p1);
      expect(regions[const Position(8, 8)], StoneColor.p2);
      expect(regions.containsKey(const Position(4, 4)), isFalse);
    });

    test('subnetsForPlacement awards base + captures + star point bonus', () {
      final board9 = Board(size: 9);
      // Regular non-star point: base 1 + 0 captures = 1.
      expect(Scorer.subnetsForPlacement(board9, const Position(0, 0), 0), 1);
      // Star point (tengen 4,4 on 9x9): base 1 + 1 star bonus = 2.
      expect(Scorer.subnetsForPlacement(board9, const Position(4, 4), 0), 2);
      // Star point + 3 captures: 1 + 3 + 1 = 5.
      expect(Scorer.subnetsForPlacement(board9, const Position(2, 2), 3), 5);
    });
  });

  group('GameState & GameMessage serialization', () {
    test('GameState round-trip preserves fields and omits boardHashes', () {
      final initial = GameState.newGame(
        players: const [
          Player(id: 'p1', displayName: 'Alice'),
          Player(id: 'p2', displayName: 'Bob'),
        ],
        boardSize: 9,
        initialSubnets: 10,
      );
      final moved =
          (GameEngine.placeStone(initial, 'p1', const Position(4, 4))
                  as ActionSuccess)
              .newState;
      final patched = (GameEngine.launchAttack(
        moved,
        const AttackAction(
          type: AttackType.patch,
          attackerPlayerId: 'p2',
          targetPlayerId: 'p2',
        ),
      ) as ActionSuccess)
          .newState;

      final json = patched.toJson();
      expect(json.containsKey('boardHashes'), isFalse);

      final restored = GameState.fromJson(json);
      expect(restored.board.size, 9);
      expect(restored.board.at(const Position(4, 4)), StoneColor.p1);
      expect(restored.patchShields['p2'], 1);
      expect(restored.sequenceId, patched.sequenceId);
      expect(restored.turnNumber, patched.turnNumber);
      expect(restored.boardHashes, isEmpty);
    });

    test('GameMessage round-trip preserves version, payload, and turnStartedAt', () {
      final state = GameState.newGame(
        players: const [
          Player(id: 'p1', displayName: 'Alice'),
          Player(id: 'p2', displayName: 'Bob'),
        ],
        boardSize: 9,
      );
      final startedAt = DateTime.utc(2026, 7, 1, 12, 0, 0);
      final msg = GameMessage.gameStateUpdate(
        roomId: 'ROOM1234',
        state: state,
        logMessage: 'TEST_LOG',
        turnStartedAt: startedAt,
      );

      final decoded = GameMessage.fromJsonString(msg.toJsonString());
      expect(decoded.type, MessageType.gameStateUpdate);
      expect(decoded.version, 1);
      expect(decoded.roomId, 'ROOM1234');
      expect(decoded.payload['log'], 'TEST_LOG');
      expect(decoded.payload['turnStartedAt'], startedAt.millisecondsSinceEpoch);
    });

    test('GameMessage defaults missing v field to 1 for backward compatibility', () {
      final decoded = GameMessage.fromJsonString('{"type":"ping"}');
      expect(decoded.type, MessageType.ping);
      expect(decoded.version, 1);
      expect(decoded.payload, isEmpty);
    });

    test('AttackAction.fromJson ignores malformed targetPosition safely', () {
      final action = AttackAction.fromJson({
        'type': 'worm',
        'attackerPlayerId': 'p1',
        'targetPlayerId': 'p2',
        'targetPosition': {'x': 'bad', 'y': null},
      });
      expect(action.type, AttackType.worm);
      expect(action.targetPosition, isNull);
    });

    test('GameState.fromJson rejects out-of-bounds boardSize, stones, and player index', () {
      final valid = GameState.newGame(
        players: const [
          Player(id: 'p1', displayName: 'Alice'),
          Player(id: 'p2', displayName: 'Bob'),
        ],
        boardSize: 9,
      ).toJson();

      final hugeBoard = Map<String, dynamic>.from(valid)
        ..['board'] = {'size': 1000000, 'stones': <String, dynamic>{}};
      expect(() => GameState.fromJson(hugeBoard), throwsFormatException);

      final zeroBoard = Map<String, dynamic>.from(valid)
        ..['board'] = {'size': 0, 'stones': <String, dynamic>{}};
      expect(() => GameState.fromJson(zeroBoard), throwsFormatException);

      final badStone = Map<String, dynamic>.from(valid)
        ..['board'] = {'size': 9, 'stones': {'9,0': 'p1'}};
      expect(() => GameState.fromJson(badStone), throwsFormatException);

      final badIndex = Map<String, dynamic>.from(valid)
        ..['currentPlayerIndex'] = 5;
      expect(() => GameState.fromJson(badIndex), throwsFormatException);

      final noPlayers = Map<String, dynamic>.from(valid)..['players'] = [];
      expect(() => GameState.fromJson(noPlayers), throwsFormatException);
    });

    test('Scorer omits hole intersections and respects hole-bounded enclosures', () {
      // Corner (0,0) plus (1,0), (0,1), and courtyard holes at (1..2, 1..2):
      // Placing p1 at (1,0) and (0,1) completely encloses (0,0) against board
      // edges and the hole at (1,1), without counting hole intersections.
      final holes = {
        const Position(1, 1),
        const Position(2, 1),
        const Position(1, 2),
        const Position(2, 2),
      };
      final board = Board(size: 9, holes: holes)
          .place(const Position(1, 0), StoneColor.p1)
          .place(const Position(0, 1), StoneColor.p1)
          .place(const Position(8, 7), StoneColor.p2)
          .place(const Position(7, 8), StoneColor.p2);

      final regions = Scorer.territoryRegions(board);
      for (final h in holes) {
        expect(regions.containsKey(h), isFalse);
      }
      expect(regions[const Position(0, 0)], StoneColor.p1);
      expect(regions[const Position(8, 8)], StoneColor.p2);

      final scores = Scorer.areaScore(board);
      expect(scores[StoneColor.p1], 3);
      expect(scores[StoneColor.p2], 3);
    });

    test('GameState toJson/fromJson round-trips holes, supports omitted holes, and rejects overlapping stones', () {
      final state = GameState.newGame(
        players: const [
          Player(id: 'p1', displayName: 'Alice'),
          Player(id: 'p2', displayName: 'Bob'),
        ],
        boardSize: 9,
      );
      final encoded = state.toJson();
      final boardMap = encoded['board'] as Map<String, dynamic>;
      expect(boardMap.containsKey('holes'), isTrue);

      final decoded = GameState.fromJson(encoded);
      expect(decoded.board.holes, equals(state.board.holes));

      // Backwards-compatible when 'holes' is omitted.
      final legacyJson = Map<String, dynamic>.from(encoded)
        ..['board'] = {
          'size': 9,
          'stones': <String, dynamic>{},
        };
      final legacyDecoded = GameState.fromJson(legacyJson);
      expect(legacyDecoded.board.holes, isEmpty);

      // Rejects stone overlapping a hole.
      final overlapping = Map<String, dynamic>.from(encoded)
        ..['board'] = {
          'size': 9,
          'holes': ['1,1'],
          'stones': {'1,1': 'p1'},
        };
      expect(() => GameState.fromJson(overlapping), throwsFormatException);
    });
  });
}
