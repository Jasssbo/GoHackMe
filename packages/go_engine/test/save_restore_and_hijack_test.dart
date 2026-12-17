import 'package:go_engine/go_engine.dart';
import 'package:test/test.dart';

GameState _base({int players = 2}) => GameState.newGame(
      players: [
        for (var i = 0; i < players; i++)
          Player(id: 'p${i + 1}', displayName: 'P${i + 1}'),
      ],
      boardSize: 9,
    );

void main() {
  group('SaveRestore', () {
    test('isValid accepts a fresh game and rejects tampered states', () {
      final s = _base();
      expect(SaveRestore.isValid(s), isTrue);
      expect(SaveRestore.isValid(s.copyWith(turnNumber: 0)), isFalse);
      expect(SaveRestore.isValid(s.copyWith(currentPlayerIndex: 5)), isFalse);
      expect(SaveRestore.isValid(s.copyWith(subnets: {'p1': 9999})), isFalse);
      expect(SaveRestore.isValid(s.copyWith(subnets: {'ghost': 1})), isFalse);
      expect(SaveRestore.isValid(s.copyWith(phase: GamePhase.scoring)), isFalse);
    });

    test('isValid rejects excessive, out-of-grid, stone-overlapping, or anchor-overlapping holes', () {
      final s = _base();

      // > 32 holes
      final tooManyHoles = <Position>{
        for (var i = 0; i < 33; i++) Position(i % 9, i ~/ 9),
      };
      expect(
        SaveRestore.isValid(s.copyWith(board: Board(size: 9, holes: tooManyHoles))),
        isFalse,
      );

      // Out-of-grid hole
      expect(
        SaveRestore.isValid(
          s.copyWith(board: Board(size: 9, holes: {const Position(9, 0)})),
        ),
        isFalse,
      );

      // Stone placed on a hole
      final holeAt11 = Board(size: 9, holes: {const Position(1, 1)})
          .place(const Position(1, 1), StoneColor.p1);
      expect(SaveRestore.isValid(s.copyWith(board: holeAt11)), isFalse);

      // Valid KNIGHTS_EYE permanent trap on an in-bounds stone is accepted.
      expect(
        SaveRestore.isValid(
          s.copyWith(
            board: Board(size: 9, holes: {const Position(1, 1)})
                .place(const Position(4, 4), StoneColor.p1),
            activeEffects: const [
              ActiveEffect(
                type: AttackType.knightseye,
                targetPlayerId: 'p1',
                turnsRemaining: AttackSystem.permanentEffectTurns,
                anchorPosition: Position(4, 4),
              ),
            ],
          ),
        ),
        isTrue,
      );

      // Honeypot anchor on a hole
      expect(
        SaveRestore.isValid(
          s.copyWith(
            board: Board(size: 9, holes: {const Position(1, 1)}),
            activeEffects: const [
              ActiveEffect(
                type: AttackType.knightseye,
                targetPlayerId: 'p1',
                turnsRemaining: 999,
                anchorPosition: Position(1, 1),
              ),
            ],
          ),
        ),
        isFalse,
      );
    });

    test('remap swaps ids across players, subnets, backdoors and effects', () {
      final exp = DateTime.utc(2026, 6, 1, 12, 0, 25);
      final saved = _base().copyWith(
        subnets: {'p1': 7, 'p2': 3},
        backdoorBy: {'p1': null, 'p2': 'p1'},
        activeEffects: [
          ActiveEffect(
            type: AttackType.psyche,
            targetPlayerId: 'p2',
            turnsRemaining: 1,
            expiresAt: exp,
          ),
        ],
      );
      expect(SaveRestore.isValid(saved), isTrue);
      final out = SaveRestore.remap(saved, {'new-a': 0, 'new-b': 1});
      expect(out.players.map((p) => p.id), ['new-a', 'new-b']);
      expect(out.subnetsOf('new-a'), 7);
      expect(out.subnetsOf('new-b'), 3);
      expect(out.backdoorBy['new-b'], 'new-a');
      expect(out.activeEffects.single.targetPlayerId, 'new-b');
      expect(out.activeEffects.single.expiresAt, exp);
    });
  });

  group('autoResolveHijackedPlacement', () {
    GameState hijacked() => _base().copyWith(
          phase: GamePhase.hijackedVictimPlacement,
          backdoorBy: {'p1': null, 'p2': 'p1'},
        );

    test('places the hijacked stone and leaves the hijack phase', () {
      final r = GameEngine.autoResolveHijackedPlacement(hijacked());
      expect(r, isA<ActionSuccess>());
      final st = (r as ActionSuccess).newState;
      expect(st.phase, isNot(GamePhase.hijackedVictimPlacement));
      expect(st.backdoorBy['p2'], isNull);
      expect(st.board.at(const Position(0, 0)), StoneColor.p2);
    });

    test('fails outside the hijack phase', () {
      final r = GameEngine.autoResolveHijackedPlacement(_base());
      expect(r, isA<ActionFailure>());
    });
  });
}
