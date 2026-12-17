import 'package:flutter_test/flutter_test.dart';
import 'package:go_engine/go_engine.dart';
import 'package:gohackme/core/graphics/fractal_timeline.dart';

void main() {
  group('FractalTimeline', () {
    test('encodes stones and ignores duplicate consecutive snapshots', () {
      final tl = FractalTimeline(boardSize: 9);
      final empty = Board(size: 9);
      final one = empty.place(const Position(2, 3), StoneColor.p2);

      expect(tl.push(empty), isTrue);
      expect(tl.push(empty), isFalse);
      expect(tl.push(one), isTrue);
      expect(tl.frameCount, 2);

      final rgba = tl.toRgba();
      expect(rgba.length, 81 * 2 * 4);
      final texel = (81 + 3 * 9 + 2) * 4; // row 1, (x=2, y=3)
      expect(rgba[texel], 2 * 63);
      expect(rgba[texel + 3], 255);
      expect(rgba[0], 0);
    });

    test('evicts oldest frames beyond capacity', () {
      final tl = FractalTimeline(boardSize: 9, capacity: 3);
      var b = Board(size: 9);
      for (var i = 0; i < 6; i++) {
        b = b.place(Position(i, 0), StoneColor.p1);
        tl.push(b);
      }
      expect(tl.frameCount, 3);
    });

    test('seed prepends replay frames before live frames', () {
      final tl = FractalTimeline(boardSize: 9, capacity: 4);
      final live = Board(size: 9).place(const Position(4, 4), StoneColor.p1);
      tl.push(live);
      final replay = generateSelfPlayFrames(
        (boardSize: 9, maxFrames: 10, seed: 7),
      );
      tl.seed(replay);
      expect(tl.frameCount, 4);
      // Newest frame is still the live board.
      final rgba = tl.toRgba();
      final last = (3 * 81 + 4 * 9 + 4) * 4;
      expect(rgba[last], 63);
    });

    test('self-play is bounded, deterministic per seed, and board-sized', () {
      final a = generateSelfPlayFrames((boardSize: 9, maxFrames: 20, seed: 1));
      final b = generateSelfPlayFrames((boardSize: 9, maxFrames: 20, seed: 1));
      expect(a.length, inInclusiveRange(1, 20));
      expect(a.length, b.length);
      for (var i = 0; i < a.length; i++) {
        expect(a[i], b[i]);
        expect(a[i].length, 81);
      }
    });

    test('controller stays dormant before activateGpu and disposes cleanly', () {
      var changes = 0;
      final ctrl = FractalTimelineController(
        boardSize: 9,
        initialBoard: Board(size: 9),
        seed: 42,
        onImageChanged: () => changes++,
      );

      expect(ctrl.image, isNull);
      ctrl.recordBoard(
        Board(size: 9).place(const Position(1, 1), StoneColor.p1),
      );
      expect(changes, 0);
      expect(ctrl.image, isNull);

      ctrl.dispose();
      // Subsequent calls after dispose are safe no-ops.
      ctrl.recordBoard(
        Board(size: 9).place(const Position(2, 2), StoneColor.p2),
      );
      ctrl.activateGpu();
      expect(ctrl.image, isNull);
    });
  });
}
