import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';

import '../../features/board/widgets/board_scene_dynamics.dart';
import '../theme/cyberpunk_colors.dart';
import 'graphics_settings_provider.dart';
import 'world_map_config.dart';

/// Loads and caches the GLSL cathedral-scale Menger-Goban raymarch shader.
class MengerShaderLoader {
  MengerShaderLoader._();

  static const String assetPath = 'assets/shaders/menger_goban.frag';
  static Future<ui.FragmentProgram?>? _cachedFuture;

  /// 1x1 transparent image bound to the `uTimeline` sampler whenever no
  /// fractal timeline is available yet (samplers must always be bound).
  static ui.Image? placeholderTimeline;

  /// Loads and caches the compiled [ui.FragmentProgram], returning `null` if
  /// unavailable in the current test or runtime environment.
  static Future<ui.FragmentProgram?> load() {
    return _cachedFuture ??= _loadInternal();
  }

  static Future<ui.FragmentProgram?> _loadInternal() async {
    try {
      final program = await ui.FragmentProgram.fromAsset(assetPath);
      placeholderTimeline ??= await _makePlaceholder();
      return program;
    } catch (_) {
      return null;
    }
  }

  static Future<ui.Image> _makePlaceholder() {
    final completer = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      Uint8List(4),
      1,
      1,
      ui.PixelFormat.rgba8888,
      completer.complete,
    );
    return completer.future;
  }
}

/// Paints the deterministic camera-locked cathedral Menger-Goban backdrop behind
/// the playable Go board, with a lightweight wireframe fallback for headless tests.
class MengerSpongeBackdrop {
  MengerSpongeBackdrop._();

  static final Paint _shaderPaint = Paint()..style = PaintingStyle.fill;
  static final Paint _fallbackFill = Paint()..style = PaintingStyle.fill;
  static final Paint _fallbackStroke = Paint()..style = PaintingStyle.stroke;

  /// Renders the exponential Menger-Goban backdrop using [program] when
  /// available, or an analytical 3D wireframe fallback otherwise.
  static void paint(
    Canvas canvas,
    Size size, {
    required ui.FragmentProgram? program,
    required BoardCamera3D cam,
    required int boardSize,
    required GraphicsSettings graphics,
    required WorldMapConfig worldMap,
    required double simTime,
    required bool staticAtmosphere,
    required bool quantizePalette,
    ui.Image? timelineImage,
    double timelineClock = -1.0,
  }) {
    final isIso = graphics.worldStyle == BoardWorldStyle.austerityIso;
    final rawVoid = isIso ? const Color(0xFF000000) : const Color(0xFF121022);
    final rawWall = isIso ? const Color(0xFFDADADA) : const Color(0xFF353D56);
    final rawAccent = isIso ? worldMap.plaza.accent : CyberpunkColors.signalP1;

    final voidCol =
        quantizePalette ? quantizeColor(rawVoid, graphics.bitDepth) : rawVoid;
    final wallCol =
        quantizePalette ? quantizeColor(rawWall, graphics.bitDepth) : rawWall;
    final accentCol = quantizePalette
        ? quantizeColor(rawAccent, graphics.bitDepth)
        : rawAccent;

    if (program != null && MengerShaderLoader.placeholderTimeline != null) {
      final shader = program.fragmentShader();
      final slabHalf = ((boardSize - 1) * 0.5 + 0.50) * cam.step;
      final slabY = -0.30 * cam.step;
      final projScale = cam.isOrtho ? cam.orthoScale : cam.fov;

      shader.setFloat(0, size.width);
      shader.setFloat(1, size.height);
      shader.setFloat(2, cam.centerX);
      shader.setFloat(3, cam.centerY);
      shader.setFloat(4, projScale);
      shader.setFloat(5, cam.isOrtho ? 1.0 : 0.0);
      shader.setFloat(6, 1.0); // native 1x resolution
      shader.setFloat(7, staticAtmosphere ? 0.0 : simTime);

      shader.setFloat(8, cam.camX);
      shader.setFloat(9, cam.camY);
      shader.setFloat(10, cam.camZ);

      shader.setFloat(11, cam.fwdX);
      shader.setFloat(12, cam.fwdY);
      shader.setFloat(13, cam.fwdZ);

      shader.setFloat(14, cam.rightX);
      shader.setFloat(15, cam.rightZ);

      shader.setFloat(16, cam.upX);
      shader.setFloat(17, cam.upY);
      shader.setFloat(18, cam.upZ);

      shader.setFloat(19, slabHalf);
      shader.setFloat(20, slabY);

      shader.setFloat(21, voidCol.r);
      shader.setFloat(22, voidCol.g);
      shader.setFloat(23, voidCol.b);

      shader.setFloat(24, wallCol.r);
      shader.setFloat(25, wallCol.g);
      shader.setFloat(26, wallCol.b);

      shader.setFloat(27, accentCol.r);
      shader.setFloat(28, accentCol.g);
      shader.setFloat(29, accentCol.b);

      // Time-dilated game replay (see FractalTimeline). Frames = 0 disables
      // stones; clock < 0 freezes every copy on the newest snapshot.
      final tl = timelineImage != null &&
              timelineImage.width == boardSize * boardSize
          ? timelineImage
          : null;
      shader.setFloat(30, tl?.height.toDouble() ?? 0.0);
      shader.setFloat(31, boardSize.toDouble());
      shader.setFloat(32, timelineClock);
      shader.setImageSampler(0, tl ?? MengerShaderLoader.placeholderTimeline!);

      _shaderPaint.shader = shader;
      canvas.drawRect(Offset.zero & size, _shaderPaint);
      _shaderPaint.shader = null;
      return;
    }

    _paintWireframeFallback(
      canvas,
      size,
      cam: cam,
      boardSize: boardSize,
      voidCol: voidCol,
      wallCol: wallCol,
      accentCol: accentCol,
      antiAlias: true,
    );
  }

  static void _paintWireframeFallback(
    Canvas canvas,
    Size size, {
    required BoardCamera3D cam,
    required int boardSize,
    required Color voidCol,
    required Color wallCol,
    required Color accentCol,
    required bool antiAlias,
  }) {
    _fallbackFill
      ..isAntiAlias = antiAlias
      ..color = voidCol;
    canvas.drawRect(Offset.zero & size, _fallbackFill);

    final boardCx = (boardSize - 1) * 0.5;
    final invStep = 1.0 / cam.step;
    final rings = [(18.0, wallCol.withValues(alpha: 0.45)), (54.0, accentCol.withValues(alpha: 0.25))];

    _fallbackStroke
      ..isAntiAlias = antiAlias
      ..strokeWidth = 1.0;

    for (final (r, color) in rings) {
      _fallbackStroke.color = color;
      for (final yOff in [-r * 0.45, r * 0.45]) {
        final corners = <(double, double, double)>[
          (-r, yOff, -r),
          (r, yOff, -r),
          (r, yOff, r),
          (-r, yOff, r),
        ];
        for (int i = 0; i < 4; i++) {
          final a = corners[i];
          final b = corners[(i + 1) % 4];
          final abx = boardCx + a.$1 * invStep;
          final aby = boardCx + a.$3 * invStep;
          final ay = a.$2 * invStep;
          final bbx = boardCx + b.$1 * invStep;
          final bby = boardCx + b.$3 * invStep;
          final by = b.$2 * invStep;
          if (cam.cameraZ(abx, aby, ay) > 0.5 &&
              cam.cameraZ(bbx, bby, by) > 0.5) {
            canvas.drawLine(
              cam.project(abx, aby, ay),
              cam.project(bbx, bby, by),
              _fallbackStroke,
            );
          }
        }
      }
    }
  }
}
