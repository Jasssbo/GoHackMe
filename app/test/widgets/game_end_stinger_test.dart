import 'package:flutter_test/flutter_test.dart';
import 'package:go_engine/go_engine.dart';
import 'package:gohackme/features/board/widgets/game_end_stinger.dart';

void main() {
  GameState stateWith(Map<Position, StoneColor> stones) {
    var board = Board(size: 9);
    for (final e in stones.entries) {
      board = board.place(e.key, e.value);
    }
    return GameState.newGame(
      players: const [
        Player(id: 'a', displayName: 'A'),
        Player(id: 'b', displayName: 'B'),
      ],
      boardSize: 9,
    ).copyWith(board: board, phase: GamePhase.scoring);
  }

  test('localPlayerWon is true only for the leading player', () {
    // p1 walls off the left column; p2 holds a single stone.
    final state = stateWith({
      for (var y = 0; y < 9; y++) Position(1, y): StoneColor.p1,
      const Position(8, 8): StoneColor.p2,
    });
    expect(localPlayerWon(state, 'a'), isTrue);
    expect(localPlayerWon(state, 'b'), isFalse);
  });

  test('localPlayerWon treats a tie as a win', () {
    final state = stateWith(const {});
    expect(localPlayerWon(state, 'a'), isTrue);
    expect(localPlayerWon(state, 'b'), isTrue);
  });
}
