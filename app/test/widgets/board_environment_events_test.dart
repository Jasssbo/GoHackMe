import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_engine/go_engine.dart';
import 'package:gohackme/core/graphics/graphics_settings_provider.dart';
import 'package:gohackme/core/performance/performance_provider.dart';
import 'package:gohackme/features/board/widgets/board_environment_events.dart';
import 'package:gohackme/features/board/widgets/board_painter.dart';
import 'package:gohackme/features/board/widgets/board_widget.dart';
import 'package:gohackme/features/board/widgets/noir_city_environment.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('NoirCityEnvironment landmarks & BoardEnvironmentEvent', () {
    test('landmarkDoorAnchor returns distinct perimeter anchors across sizes',
        () {
      for (final size in const [9, 13, 19]) {
        final home =
            NoirCityEnvironment.landmarkDoorAnchor(NoirLandmark.home, size);
        final cafe =
            NoirCityEnvironment.landmarkDoorAnchor(NoirLandmark.cafe, size);

        expect(home.x, isNot(equals(cafe.x)));
        expect(home.z, isNot(equals(cafe.z)));
        expect(home.y, closeTo(-0.32, 1e-6));
        expect(cafe.y, closeTo(-0.32, 1e-6));

        // Both doorways must sit outside the board grid on the street apron.
        final homeOutside = home.x < 0 ||
            home.x > size - 1 ||
            home.z < 0 ||
            home.z > size - 1;
        final cafeOutside = cafe.x < 0 ||
            cafe.x > size - 1 ||
            cafe.z < 0 ||
            cafe.z > size - 1;
        expect(homeOutside, isTrue);
        expect(cafeOutside, isTrue);
      }
    });

    test('buildStoneAwareBoardRoute detours around stones when an open path exists',
        () {
      const size = 9;
      final board = Board(size: size)
          .place(const Position(4, 4), StoneColor.p1)
          .place(const Position(5, 3), StoneColor.p2)
          .place(const Position(3, 5), StoneColor.p1);

      final home =
          NoirCityEnvironment.landmarkDoorAnchor(NoirLandmark.home, size);
      final cafe =
          NoirCityEnvironment.landmarkDoorAnchor(NoirLandmark.cafe, size);

      final route = buildStoneAwareBoardRoute(
        board: board,
        boardSize: size,
        startDoor: home,
        endDoor: cafe,
        rng: math.Random(42),
      );

      final onBoardPoints = route.where((p) => p.z == 0.0).toList();
      expect(onBoardPoints, isNotEmpty);
      expect(route.any((p) => p.isVault), isFalse);
      for (final p in onBoardPoints) {
        final cell = Position(p.x.round(), p.y.round());
        expect(board.stones.containsKey(cell), isFalse);
      }
    });

    test('buildStoneAwareBoardRoute vaults over a complete stone wall', () {
      const size = 9;
      var board = Board(size: size);
      // Build an unbroken diagonal barrier separating upper-right from left.
      for (int i = 0; i < size; i++) {
        board = board.place(Position(i, i), StoneColor.p1);
        if (i + 1 < size) {
          board = board.place(Position(i + 1, i), StoneColor.p2);
        }
      }

      final home =
          NoirCityEnvironment.landmarkDoorAnchor(NoirLandmark.home, size);
      final cafe =
          NoirCityEnvironment.landmarkDoorAnchor(NoirLandmark.cafe, size);

      final route = buildStoneAwareBoardRoute(
        board: board,
        boardSize: size,
        startDoor: home,
        endDoor: cafe,
        rng: math.Random(7),
      );

      expect(route.any((p) => p.isVault), isTrue);
    });

    test('buildStoneAwareBoardRoute avoids interior territory holes', () {
      const size = 9;
      final holes = Board.standardTerritoryHoles(size);
      final board = Board(size: size, holes: holes);
      final home =
          NoirCityEnvironment.landmarkDoorAnchor(NoirLandmark.home, size);
      final cafe =
          NoirCityEnvironment.landmarkDoorAnchor(NoirLandmark.cafe, size);

      final route = buildStoneAwareBoardRoute(
        board: board,
        boardSize: size,
        startDoor: home,
        endDoor: cafe,
        rng: math.Random(11),
      );

      final onBoardPoints = route.where((p) => p.z == 0.0).toList();
      expect(onBoardPoints, isNotEmpty);
      for (final p in onBoardPoints) {
        final cell = Position(p.x.round(), p.y.round());
        expect(holes.contains(cell), isFalse);
      }
    });

    test('NoirHomeToCafeEvent opens HOME early, closes mid-run, and opens CAFE late',
        () {
      final board = Board(size: 9).place(const Position(4, 4), StoneColor.p1);
      final event = NoirHomeToCafeEvent.spawn(
        board: board,
        boardSize: 9,
        rng: math.Random(1),
      );

      final early = event.doorOpenAmountsAt(0.07);
      expect(early['home'], equals(1.0));
      expect(early['cafe'], equals(0.0));

      final mid = event.doorOpenAmountsAt(0.50);
      expect(mid['home'] ?? 0.0, equals(0.0));
      expect(mid['cafe'] ?? 0.0, equals(0.0));

      final late = event.doorOpenAmountsAt(0.90);
      expect(late['home'], equals(0.0));
      expect(late['cafe'], equals(1.0));
    });

    testWidgets(
        'BoardPainter renders active NoirHomeToCafeEvent cleanly across phases and bit depths',
        (tester) async {
      final board = Board(size: 9)
          .place(const Position(4, 4), StoneColor.p1)
          .place(const Position(2, 5), StoneColor.p2)
          .place(const Position(6, 2), StoneColor.p3);
      final event = NoirHomeToCafeEvent.spawn(
        board: board,
        boardSize: 9,
        rng: math.Random(3),
      );

      for (final progress in const [0.06, 0.50, 0.90]) {
        for (final depth in const [ColorBitDepth.full, ColorBitDepth.bit2]) {
          await tester.pumpWidget(
            MaterialApp(
              home: Scaffold(
                body: Center(
                  child: CustomPaint(
                    size: const Size(420, 420),
                    painter: BoardPainter(
                      board: board,
                      boardSize: 9,
                      activePlayerColor: StoneColor.p1,
                      graphics: GraphicsSettings(bitDepth: depth),
                      environmentEvent: event,
                      environmentEventProgress: progress,
                    ),
                  ),
                ),
              ),
            ),
          );
          expect(tester.takeException(), isNull);
        }
      }
    });

    testWidgets(
        'BoardWidget achieves 0-FPS idle and cancels event timers in powerSave and when city is toggled off',
        (tester) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final board = Board(size: 9)
          .place(const Position(4, 4), StoneColor.p1)
          .place(const Position(4, 5), StoneColor.p2);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 380,
                height: 380,
                child: BoardWidget(
                  board: board,
                  boardSize: 9,
                  activePlayerColor: StoneColor.p1,
                ),
              ),
            ),
          ),
        ),
      );

      // Advance briefly with ambient city timers armed, then turn off city.
      await tester.pump(const Duration(milliseconds: 250));
      container.read(graphicsSettingsProvider.notifier).setOption('city', false);
      await tester.pump(const Duration(milliseconds: 50));
      expect(tester.takeException(), isNull);

      // Re-enable city and verify powerSave yields clean 0-FPS settle & disposal.
      container.read(graphicsSettingsProvider.notifier).setOption('city', true);
      await tester.pump(const Duration(milliseconds: 50));

      container
          .read(performanceModeProvider.notifier)
          .setMode(PerformanceMode.powerSave);
      await tester.pumpAndSettle();

      expect(tester.binding.hasScheduledFrame, isFalse);
    });
  });
}
