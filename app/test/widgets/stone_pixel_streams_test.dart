import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_engine/go_engine.dart';
import 'package:gohackme/core/graphics/graphics_settings_provider.dart';
import 'package:gohackme/core/performance/performance_provider.dart';
import 'package:gohackme/features/board/widgets/board_painter.dart';
import 'package:gohackme/features/board/widgets/board_scene_dynamics.dart';
import 'package:gohackme/features/board/widgets/board_widget.dart';
import 'package:gohackme/features/board/widgets/stone_pixel_streams.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('StonePixelStreamController', () {
    test('classifyRemovals separates a purge from ordinary captures', () {
      final before = Board(size: 9)
          .place(const Position(1, 1), StoneColor.p2)
          .place(const Position(2, 2), StoneColor.p2)
          .place(const Position(5, 5), StoneColor.p3)
          .place(const Position(7, 7), StoneColor.p1);
      final after = Board(size: 9).place(const Position(7, 7), StoneColor.p1);

      final r = StonePixelStreamController.classifyRemovals(
        before,
        after,
        eliminatedColors: {StoneColor.p2},
        previouslyEliminated: const {},
      );
      expect(r.purged.keys, unorderedEquals(
          [const Position(1, 1), const Position(2, 2)]));
      expect(r.captured, {const Position(5, 5): StoneColor.p3});

      // A colour that was already eliminated never re-triggers a purge.
      final again = StonePixelStreamController.classifyRemovals(
        before,
        after,
        eliminatedColors: {StoneColor.p2},
        previouslyEliminated: {StoneColor.p2},
      );
      expect(again.purged, isEmpty);
    });

    test('a purge sweeps across the board and stays under the pixel budget',
        () {
      final c = StonePixelStreamController(random: math.Random(1));
      final purged = {
        for (var x = 0; x < 19; x++)
          for (var y = 0; y < 10; y++) Position(x, y): StoneColor.p2,
      };
      c.spawn(purged);
      expect(c.streams, hasLength(purged.length));
      final total = c.streams.fold<int>(0, (n, s) => n + s.pixels.length);
      expect(total, lessThanOrEqualTo(StonePixelStreamController.maxPixels));
      // First stone starts now, the last one waits for the end of the sweep.
      final ages = c.streams.map((s) => s.age).toList()..sort();
      expect(ages.last, 0.0);
      expect(ages.first,
          closeTo(-StonePixelStreamController.maxSweepSeconds, 1e-9));
    });

    test('pixels rest on the stone, then stream up and downwind, then fade',
        () {
      final c = StonePixelStreamController(random: math.Random(2))
        ..spawn({const Position(4, 4): StoneColor.p1});
      final stream = c.streams.single;
      final p = stream.pixels.first;

      final rest = StonePixelStreamController.sample(stream, p)!;
      expect(rest.z, p.oz);
      expect(rest.alpha, 1.0);

      stream.age = p.delay + StonePixelStream.flightSeconds * 0.5;
      final mid = StonePixelStreamController.sample(stream, p)!;
      expect(mid.z, greaterThan(p.oz));
      final downwind = (mid.x - p.ox) * StonePixelStreamController.windX +
          (mid.y - p.oy) * StonePixelStreamController.windY;
      expect(downwind, greaterThan(0));
      expect(mid.size, lessThan(1.0));

      stream.age = p.delay + StonePixelStream.flightSeconds;
      expect(StonePixelStreamController.sample(stream, p), isNull);
    });

    test('finished streams are dropped and clear() empties everything', () {
      final c = StonePixelStreamController(random: math.Random(3))
        ..spawn({const Position(1, 1): StoneColor.p4});
      for (var i = 0; i < 60; i++) {
        c.step(0.05);
      }
      expect(c.isActive, isFalse);

      c.spawn({const Position(2, 2): StoneColor.p4});
      c.clear();
      expect(c.streams, isEmpty);
    });

    test('BoardSceneDynamics routes purges to pixel streams and clears them',
        () {
      final dyn = BoardSceneDynamics();
      addTearDown(dyn.dispose);
      dyn.onStonesPurged({const Position(3, 3): StoneColor.p2});
      expect(dyn.pixelStreams.isActive, isTrue);
      expect(dyn.dissolveRings, isEmpty);
      dyn.clearTransients();
      expect(dyn.pixelStreams.isActive, isFalse);
    });
  });

  testWidgets(
      'BoardPainter draws pixel streams and offline stones in every style',
      (tester) async {
    final dyn = BoardSceneDynamics();
    addTearDown(dyn.dispose);
    dyn.onStonesPurged({
      const Position(2, 2): StoneColor.p3,
      const Position(3, 2): StoneColor.p3,
    });
    for (var i = 0; i < 12; i++) {
      dyn.step(0.05, enableGlitches: false, starPoints: const {});
    }
    expect(dyn.pixelStreams.isActive, isTrue);

    final board = Board(size: 9)
        .place(const Position(4, 4), StoneColor.p1)
        .place(const Position(5, 5), StoneColor.p2);
    for (final style in BoardWorldStyle.values) {
      for (final staticMode in const [false, true]) {
        await tester.pumpWidget(MaterialApp(
          home: CustomPaint(
            size: const Size(400, 400),
            painter: BoardPainter(
              board: board,
              boardSize: 9,
              dynamics: dyn,
              staticAtmosphere: staticMode,
              offlineColors: const {StoneColor.p2},
              graphics: GraphicsSettings(worldStyle: style),
            ),
          ),
        ));
        expect(tester.takeException(), isNull);
      }
    }
  });

  testWidgets('BoardWidget dissolves a purged colour and still idles in powerSave',
      (tester) async {
    final container = ProviderContainer();
    addTearDown(container.dispose);

    Widget host(Board board, Set<StoneColor> eliminated) =>
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: SizedBox(
              width: 360,
              height: 360,
              child: BoardWidget(
                board: board,
                boardSize: 9,
                offlineColors: eliminated.isEmpty ? {StoneColor.p2} : const {},
                eliminatedColors: eliminated,
              ),
            ),
          ),
        );

    final before = Board(size: 9)
        .place(const Position(4, 4), StoneColor.p1)
        .place(const Position(2, 2), StoneColor.p2)
        .place(const Position(2, 3), StoneColor.p2);
    final after = Board(size: 9).place(const Position(4, 4), StoneColor.p1);

    await tester.pumpWidget(host(before, const {}));
    await tester.pump(const Duration(milliseconds: 100));
    await tester.pumpWidget(host(after, {StoneColor.p2}));
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 80));
    }
    expect(tester.takeException(), isNull);

    container
        .read(performanceModeProvider.notifier)
        .setMode(PerformanceMode.powerSave);
    await tester.pumpAndSettle();
    expect(tester.binding.hasScheduledFrame, isFalse);
  });
}
