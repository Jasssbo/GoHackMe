import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_engine/go_engine.dart';
import 'package:gohackme/core/graphics/graphics_settings_provider.dart';
import 'package:gohackme/core/graphics/world_map_config.dart';
import 'package:gohackme/core/performance/performance_provider.dart';
import 'package:gohackme/features/board/widgets/board_painter.dart';
import 'package:gohackme/features/board/widgets/board_widget.dart';
import 'package:gohackme/features/board/widgets/noir_city_environment.dart';
import 'package:gohackme/features/board/widgets/noir_steam_bums.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('NoirCityEnvironment steam vents & behind-building portals', () {
    test('buildingAlleyPortals start behind perimeter buildings and stay clear across board sizes',
        () {
      final buildings =
          WorldMapRegistry.forStyle(BoardWorldStyle.noir3d).buildings;
      for (final size in const [9, 13, 19]) {
        final portals = NoirCityEnvironment.buildingAlleyPortals(size);
        expect(portals, isNotEmpty);
        final cx = (size - 1) / 2.0;
        final ringRadius = cx + math.max(2.4, size * 0.28);

        for (final p in portals) {
          final bDist2 =
              (p.buildingBx - cx) * (p.buildingBx - cx) +
              (p.buildingBy - cx) * (p.buildingBy - cx);
          final behindDist2 =
              (p.behindBx - cx) * (p.behindBx - cx) +
              (p.behindBy - cx) * (p.behindBy - cx);
          expect(behindDist2, greaterThan(bDist2));

          // Verify portal polyline does not clip inside any building box.
          final pts = [
            (p.behindBx, p.behindBy),
            (p.rearCornerBx, p.rearCornerBy),
            (p.streetEntryBx, p.streetEntryBy),
          ];
          for (int seg = 0; seg < pts.length - 1; seg++) {
            for (int s = 0; s <= 4; s++) {
              final f = s / 4.0;
              final px = pts[seg].$1 + (pts[seg + 1].$1 - pts[seg].$1) * f;
              final pz = pts[seg].$2 + (pts[seg + 1].$2 - pts[seg].$2) * f;
              for (final def in buildings) {
                final bx = cx + def.fx * ringRadius;
                final bz = cx + def.fz * ringRadius;
                final sx = def.sx * size * 0.72;
                final sz = def.sz * size * 0.72;
                final inside =
                    (px - bx).abs() < sx * 0.5 && (pz - bz).abs() < sz * 0.5;
                expect(inside, isFalse);
              }
            }
          }
        }
      }
    });

    test('steamVentAnchors resolves in-board grates when holes exist and perimeter grates otherwise',
        () {
      final holeBoard = Board(
        size: 9,
        holes: Board.standardTerritoryHoles(9),
      );
      final inBoardVents = NoirCityEnvironment.steamVentAnchors(holeBoard, 9);
      expect(inBoardVents.length, 2);
      expect(inBoardVents.every((v) => v.isInBoard && v.groundY == 0.0), isTrue);

      final flatBoard = Board(size: 9);
      final perimVents = NoirCityEnvironment.steamVentAnchors(flatBoard, 9);
      expect(perimVents.length, 2);
      expect(
        perimVents.every((v) => !v.isInBoard && v.groundY == -0.30),
        isTrue,
      );
    });
  });

  group('NoirSteamBumsController lifecycle & rendering', () {
    test('bums emerge from behind buildings, rest/stand/sit/sleep by in-board steam, and depart behind buildings',
        () {
      final board = Board(
        size: 9,
        holes: Board.standardTerritoryHoles(9),
      )
          .place(const Position(4, 4), StoneColor.p1)
          .place(const Position(3, 4), StoneColor.p2);
      final portals = NoirCityEnvironment.buildingAlleyPortals(9);
      final ctrl = NoirSteamBumsController(rng: math.Random(7));

      final seenIds = <int>{};
      final seenActivities = <BumActivity>{};
      final hadResting = <int>{};
      final hadLeaving = <int>{};
      final trackedBums = <int, NoirSteamBum>{};

      for (int i = 0; i < 1600; i++) {
        ctrl.step(0.05, board: board, boardSize: 9, enabled: true);
        expect(ctrl.bums.length, lessThanOrEqualTo(NoirSteamBumsController.maxBums));

        for (final bum in ctrl.bums) {
          trackedBums[bum.id] = bum;
          if (seenIds.add(bum.id)) {
            final start = bum.activeWaypoints.first;
            final matchesBehind = portals.any((p) =>
                (p.behindBx - start.x).abs() < 1e-6 &&
                (p.behindBy - start.y).abs() < 1e-6);
            expect(matchesBehind, isTrue);
          }

          if (bum.phase == BumPhase.resting) {
            hadResting.add(bum.id);
            seenActivities.add(bum.currentActivity);
            final distToVent = math.sqrt(
              (bum.spotBx - bum.vent.bx) * (bum.spotBx - bum.vent.bx) +
                  (bum.spotBy - bum.vent.by) * (bum.spotBy - bum.vent.by),
            );
            expect(distToVent, lessThanOrEqualTo(1.35));
          } else if (bum.phase == BumPhase.leaving) {
            hadLeaving.add(bum.id);
            final end = bum.activeWaypoints.last;
            final matchesBehind = portals.any((p) =>
                (p.behindBx - end.x).abs() < 1e-6 &&
                (p.behindBy - end.y).abs() < 1e-6);
            expect(matchesBehind, isTrue);
          }

          final pose = bum.samplePose(board, 9);
          if (pose.groundZ > -0.1) {
            final cell = Position(pose.bx.round(), pose.by.round());
            expect(board.isHole(cell), isFalse);
          }
        }
      }

      expect(seenIds.length, greaterThanOrEqualTo(3));
      expect(hadResting.length, greaterThanOrEqualTo(2));
      expect(hadLeaving.length, greaterThanOrEqualTo(2));
      expect(
        seenActivities,
        containsAll([
          BumActivity.standWarmHands,
          BumActivity.sit,
          BumActivity.sleep,
        ]),
      );
      expect(trackedBums.values.any((b) => b.isFinished), isTrue);
    });

    test('bums also visit perimeter alley steam grates on hole-free boards', () {
      final board = Board(size: 9);
      final portals = NoirCityEnvironment.buildingAlleyPortals(9);
      final ctrl = NoirSteamBumsController(rng: math.Random(19));

      var reachedRest = false;
      var reachedLeave = false;
      for (int i = 0; i < 800; i++) {
        ctrl.step(0.05, board: board, boardSize: 9, enabled: true);
        for (final bum in ctrl.bums) {
          if (bum.phase == BumPhase.resting) {
            reachedRest = true;
            expect(bum.vent.isInBoard, isFalse);
            expect(bum.spotZ, closeTo(-0.30, 1e-6));
          }
          if (bum.phase == BumPhase.leaving) {
            reachedLeave = true;
            final end = bum.activeWaypoints.last;
            expect(
              portals.any((p) =>
                  (p.behindBx - end.x).abs() < 1e-6 &&
                  (p.behindBy - end.y).abs() < 1e-6),
              isTrue,
            );
          }
        }
      }

      expect(reachedRest, isTrue);
      expect(reachedLeave, isTrue);
    });

    test('placing a stone on a resting bum spot startles them into leaving', () {
      var board = Board(
        size: 9,
        holes: Board.standardTerritoryHoles(9),
      );
      final ctrl = NoirSteamBumsController(rng: math.Random(5));

      NoirSteamBum? restingBum;
      for (int i = 0; i < 400; i++) {
        ctrl.step(0.05, board: board, boardSize: 9, enabled: true);
        restingBum = ctrl.bums
            .where((b) => b.phase == BumPhase.resting && b.adjacentCell != null)
            .firstOrNull;
        if (restingBum != null) break;
      }

      expect(restingBum, isNotNull);
      final cell = restingBum!.adjacentCell!;
      board = board.place(cell, StoneColor.p1);
      ctrl.step(0.05, board: board, boardSize: 9, enabled: true);

      expect(restingBum.phase, BumPhase.leaving);
      expect(restingBum.startledTimer, greaterThan(0.0));
    });

    test('disabling city mode immediately clears active bums', () {
      final board = Board(size: 9, holes: Board.standardTerritoryHoles(9));
      final ctrl = NoirSteamBumsController(rng: math.Random(3));
      for (int i = 0; i < 60; i++) {
        ctrl.step(0.05, board: board, boardSize: 9, enabled: true);
      }
      expect(ctrl.bums, isNotEmpty);

      ctrl.step(0.05, board: board, boardSize: 9, enabled: false);
      expect(ctrl.bums, isEmpty);
    });

    testWidgets('BoardPainter renders bums cleanly across phases and bit depths',
        (tester) async {
      final board = Board(
        size: 9,
        holes: Board.standardTerritoryHoles(9),
      ).place(const Position(4, 4), StoneColor.p1);
      final ctrl = NoirSteamBumsController(rng: math.Random(11));

      final phasesSeen = <BumPhase>{};
      final actsSeen = <BumActivity>{};
      for (int i = 0; i < 900; i++) {
        ctrl.step(0.05, board: board, boardSize: 9, enabled: true);
        for (final b in ctrl.bums) {
          phasesSeen.add(b.phase);
          if (b.phase == BumPhase.resting) actsSeen.add(b.currentActivity);
        }
        if (phasesSeen.length == 3 &&
            actsSeen.length == 3 &&
            ctrl.bums.length >= 2) {
          break;
        }
      }
      expect(ctrl.bums, isNotEmpty);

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
                    steamBums: ctrl,
                  ),
                ),
              ),
            ),
          ),
        );
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets('BoardWidget still settles to 0 FPS in powerSave mode',
        (tester) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final board = Board(
        size: 9,
        holes: Board.standardTerritoryHoles(9),
      );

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

      await tester.pump(const Duration(milliseconds: 1200));
      container
          .read(performanceModeProvider.notifier)
          .setMode(PerformanceMode.powerSave);
      await tester.pumpAndSettle();
      expect(tester.binding.hasScheduledFrame, isFalse);
    });
  });
}
