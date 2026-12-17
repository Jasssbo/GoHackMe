import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_engine/go_engine.dart';
import 'package:gohackme/core/graphics/austerity_stipple_patterns.dart';
import 'package:gohackme/core/graphics/graphics_settings_provider.dart';
import 'package:gohackme/core/graphics/menger_sponge_backdrop.dart';
import 'package:gohackme/core/graphics/retro_shader_loader.dart';
import 'package:gohackme/core/graphics/world_map_config.dart';
import 'package:gohackme/core/performance/performance_provider.dart';
import 'package:gohackme/features/board/widgets/board_painter.dart';
import 'package:gohackme/features/board/widgets/board_scene_dynamics.dart';
import 'package:gohackme/features/board/widgets/board_widget.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('BoardCamera3D & BoardSceneDynamics', () {
    test('BoardCamera3D projection and analytical hitTest round-trip across sizes',
        () {
      for (final isOrtho in const [false, true]) {
        for (final size in const [9, 13, 19]) {
          final cam = BoardCamera3D(
            size: const Size(480, 480),
            boardSize: size,
            azimuth: isOrtho ? math.pi * 0.25 : 0.64,
            elevation: isOrtho ? math.atan(math.sqrt1_2) : 0.56,
            zoom: 0.90,
            isOrtho: isOrtho,
          );
          final center = Position(size ~/ 2, size ~/ 2);
          final corner = Position(size - 2, 1);

          for (final target in [center, corner]) {
            final pt = cam.project(target.x.toDouble(), target.y.toDouble(), 0.0);
            expect(cam.hitTest(pt), target);
          }

          // Off-board coordinates reject cleanly.
          final offBoard = cam.project(-4.0, -4.0, 0.0);
          expect(cam.hitTest(offBoard), isNull);

          // CameraZ increases strictly from foreground to background.
          expect(
            cam.cameraZ(size - 1.0, size - 1.0, 0.0),
            lessThan(cam.cameraZ(0.0, 0.0, 0.0)),
          );
          expect(cam.isFaceVisible(0.0, 1.0, 0.0, 4.0, 4.0, 0.0), isTrue);
          expect(cam.isFaceVisible(0.0, -1.0, 0.0, 4.0, 4.0, 0.0), isFalse);

          // Camera basis vectors remain orthonormal.
          final fwdLen = math.sqrt(
              cam.fwdX * cam.fwdX + cam.fwdY * cam.fwdY + cam.fwdZ * cam.fwdZ);
          final rightLen =
              math.sqrt(cam.rightX * cam.rightX + cam.rightZ * cam.rightZ);
          final upLen =
              math.sqrt(cam.upX * cam.upX + cam.upY * cam.upY + cam.upZ * cam.upZ);
          expect(fwdLen, closeTo(1.0, 1e-6));
          expect(rightLen, closeTo(1.0, 1e-6));
          expect(upLen, closeTo(1.0, 1e-6));
          expect(cam.fwdX * cam.rightX + cam.fwdZ * cam.rightZ, closeTo(0.0, 1e-6));
          expect(cam.rightX * cam.upX + cam.rightZ * cam.upZ, closeTo(0.0, 1e-6));
          expect(
            cam.fwdX * cam.upX + cam.fwdY * cam.upY + cam.fwdZ * cam.upZ,
            closeTo(0.0, 1e-6),
          );
        }
      }
    });

    test('WorldMapRegistry loads distinct .map configs for retro noir and austerity iso',
        () async {
      await WorldMapRegistry.preload();
      final noir = WorldMapRegistry.forStyle(BoardWorldStyle.noir3d);
      final austerity = WorldMapRegistry.forStyle(BoardWorldStyle.austerityIso);

      expect(noir.id, 'noir_alley_3d');
      expect(noir.winPath, endsWith('noir_alley_3d.map'));
      expect(noir.camera.ortho, isFalse);
      expect(noir.plaza.top, equals(noir.plaza.alt));
      expect(noir.buildings, isNotEmpty);
      expect(noir.buildings.any((b) => b.landmark == 'home'), isTrue);
      expect(noir.buildings.any((b) => b.landmark == 'cafe'), isTrue);

      expect(austerity.id, 'austerity_iso');
      expect(austerity.winPath, endsWith('austerity_iso.map'));
      expect(austerity.camera.ortho, isTrue);
      expect(austerity.buildings, isEmpty);

      // Verify standard 2x2 interior territory holes & courtyard centers across 9, 13, 19.
      for (final size in const [9, 13, 19]) {
        final holes = Board.standardTerritoryHoles(size);
        final b = Board(size: size, holes: holes);
        final centers = Board.courtyardCentersFor(b);
        expect(holes.length, 8);
        expect(centers.length, 2);
        for (final c in centers) {
          expect(c.x, greaterThan(0));
          expect(c.x, lessThan(size - 1));
          expect(c.y, greaterThan(0));
          expect(c.y, lessThan(size - 1));
        }
      }

      // Stone palettes remain diverse across both worlds and all 4 teams.
      for (final sc in StoneColor.values) {
        expect(
          noir.stoneStyle(sc).baseColor,
          isNot(equals(austerity.stoneStyle(sc).baseColor)),
        );
        // No team in Austerity uses white stones on the white Austerity board.
        expect(
          austerity.stoneStyle(sc).baseColor,
          isNot(equals(const Color(0xFFFFFFFF))),
        );
      }
      expect(austerity.stoneStyle(StoneColor.p1).baseColor, const Color(0xFF000000));
      expect(austerity.stoneStyle(StoneColor.p2).baseColor, const Color(0xFFFF2020));
      expect(austerity.stoneStyle(StoneColor.p3).baseColor, const Color(0xFF8B38FF));
      expect(austerity.stoneStyle(StoneColor.p4).baseColor, const Color(0xFF00D8FF));
    });

    test('AusterityStipplePatterns decodes 4x4 and 2x2 repeating 1-bit shaders',
        () async {
      await AusterityStipplePatterns.preload();
      expect(AusterityStipplePatterns.isReady, isTrue);
      expect(AusterityStipplePatterns.shaderA(2.0), isNotNull);
      expect(AusterityStipplePatterns.shaderB(2.0), isNotNull);
    });

    test('RetroShaderLoader loads cleanly or degrades gracefully', () async {
      final program = await RetroShaderLoader.load();
      final filter = RetroShaderLoader.buildRetroImageFilter(
        program,
        graphics: GraphicsPreset.retro.settings,
        staticAtmosphere: false,
        simTime: 1.5,
        devicePixelRatio: 2.0,
      );
      if (program != null && RetroShaderLoader.isSupported) {
        expect(filter, isNotNull);
      } else {
        expect(filter, isNull);
      }
    });

    test('MengerShaderLoader loads cleanly or degrades gracefully', () async {
      final program = await MengerShaderLoader.load();
      if (program != null) {
        final shader = program.fragmentShader();
        shader.dispose();
      }
    });

    test('BoardSceneDynamics handles drops, ripples, dissolves, and glitch lifecycle',
        () {
      final dyn = BoardSceneDynamics();
      addTearDown(dyn.dispose);

      const p1 = Position(4, 4);
      const p2 = Position(4, 5);
      final stars = {
        const Position(2, 2),
        const Position(4, 4),
        const Position(6, 6),
      };

      dyn.onStonePlaced(p1);
      expect(dyn.dropOffsetOf(p1), closeTo(1.4, 1e-6));

      // Advance past 0.22s so stone lands and triggers a ripple wave.
      for (int i = 0; i < 6; i++) {
        dyn.step(0.05, enableGlitches: true, starPoints: stars);
      }
      expect(dyn.dropOffsetOf(p1), 0.0);
      expect(dyn.hasActiveRipples, isTrue);

      // Wave ripples outward and depresses neighboring nodes.
      dyn.step(0.05, enableGlitches: true, starPoints: stars);
      expect(dyn.nodeElevation(5.0, 4.0), lessThan(0.0));

      // Capture spawns dissolve ring + ripple.
      dyn.onStoneCaptured(p2, StoneColor.p2);
      expect(dyn.dissolveRings, isNotEmpty);

      // Advance > 2.5s to prune ripples & dissolve rings cleanly.
      for (int i = 0; i < 55; i++) {
        dyn.step(0.05, enableGlitches: false, starPoints: stars);
      }
      expect(dyn.hasActiveRipples, isFalse);
      expect(dyn.dissolveRings, isEmpty);
      expect(dyn.glitchPatches, isEmpty);

      // Ambient glitches are rare: 4.0s with glitches enabled spawns 0 patches,
      // and stepping past the initial 6.5s cooldown stays capped at <= 2.
      final rareDyn = BoardSceneDynamics();
      addTearDown(rareDyn.dispose);
      for (int i = 0; i < 80; i++) {
        rareDyn.step(0.05, enableGlitches: true, starPoints: stars);
      }
      expect(rareDyn.glitchPatches, isEmpty);
      for (int i = 0; i < 60; i++) {
        rareDyn.step(0.05, enableGlitches: true, starPoints: stars);
      }
      expect(rareDyn.glitchPatches.length, lessThanOrEqualTo(2));
    });

    testWidgets(
        'BoardPainter renders active dynamics cleanly in noir3d and austerityIso',
        (tester) async {
      final dyn = BoardSceneDynamics();
      addTearDown(dyn.dispose);

      dyn.onStonePlaced(const Position(4, 4));
      dyn.onStoneCaptured(const Position(3, 4), StoneColor.p2);
      dyn.spawnRipple(4.0, 4.0, amp: 0.14);
      for (int i = 0; i < 10; i++) {
        dyn.step(
          0.04,
          enableGlitches: true,
          starPoints: {const Position(2, 2), const Position(6, 6)},
        );
      }

      for (final style in BoardWorldStyle.values) {
        for (final size in const [9, 19]) {
          final bigBoard = Board(
            size: size,
            holes: Board.standardTerritoryHoles(size),
          )
              .place(const Position(4, 4), StoneColor.p1)
              .place(const Position(4, 5), StoneColor.p2);
          for (final shaderOn in const [false, true]) {
            for (final fractalOn in const [false, true]) {
              await tester.pumpWidget(
                MaterialApp(
                  home: Scaffold(
                    body: Center(
                      child: CustomPaint(
                        size: const Size(420, 420),
                        painter: BoardPainter(
                          board: bigBoard,
                          boardSize: size,
                          lastPlaced: const Position(4, 4),
                          activePlayerColor: StoneColor.p1,
                          dynamics: dyn,
                          shaderPostProcessActive: shaderOn,
                          graphics: GraphicsSettings(
                            worldStyle: style,
                            showFractal: fractalOn,
                            showDither: style == BoardWorldStyle.austerityIso,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              );
              expect(tester.takeException(), isNull);
            }
          }
        }
      }
    });

    testWidgets(
        'BoardWidget animates stone diffs, switches to Austerity preset, and settles in powerSave',
        (tester) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final board1 = Board(size: 9).place(const Position(4, 4), StoneColor.p1);
      final board2 = board1.place(const Position(5, 4), StoneColor.p2);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 380,
                height: 380,
                child: BoardWidget(
                  board: board1,
                  boardSize: 9,
                  activePlayerColor: StoneColor.p2,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 50));

      // Switch to Austerity Iso preset and feed a stone placement diff.
      container
          .read(graphicsSettingsProvider.notifier)
          .selectPreset(GraphicsPreset.austerity);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 380,
                height: 380,
                child: BoardWidget(
                  board: board2,
                  boardSize: 9,
                  lastPlaced: const Position(5, 4),
                  activePlayerColor: StoneColor.p1,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 120));
      expect(tester.takeException(), isNull);

      // Switch through all curated presets and toggle fractal void in powerSave (0-FPS idle).
      container
          .read(performanceModeProvider.notifier)
          .setMode(PerformanceMode.powerSave);
      for (final preset in GraphicsPreset.values) {
        container.read(graphicsSettingsProvider.notifier).selectPreset(preset);
        await tester.pumpAndSettle();
        expect(tester.binding.hasScheduledFrame, isFalse);
      }
      container.read(graphicsSettingsProvider.notifier).setShowFractal(true);
      await tester.pumpAndSettle();
      expect(tester.binding.hasScheduledFrame, isFalse);
    });
  });
}
