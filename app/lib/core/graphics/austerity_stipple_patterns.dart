import 'dart:async';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart' show TileMode;

/// Repeating 1-bit Decker / Austerity pixel stipple shaders matching the two
/// canvas patterns (`4x4` sparse crosshatch + `2x2` checkerboard) used on
/// Austerity/Undertale isometric tile walls and Torii gates.
class AusterityStipplePatterns {
  AusterityStipplePatterns._();

  static ui.Image? _imageA;
  static ui.Image? _imageB;
  static Future<void>? _preloadFuture;

  static final Map<double, ui.ImageShader> _shaderACache = {};
  static final Map<double, ui.ImageShader> _shaderBCache = {};

  /// Whether both 1-bit stipple patterns have finished decoding.
  static bool get isReady => _imageA != null && _imageB != null;

  /// Decodes and caches the `4x4` and `2x2` 1-bit stipple images once.
  static Future<void> preload() {
    return _preloadFuture ??= _decodeAll();
  }

  static Future<void> _decodeAll() async {
    try {
      // 4x4 pattern: black background with white dots at (0,0) and (2,2).
      final pixelsA = Uint8List(4 * 4 * 4);
      for (int y = 0; y < 4; y++) {
        for (int x = 0; x < 4; x++) {
          final isWhite = (x == 0 && y == 0) || (x == 2 && y == 2);
          final c = isWhite ? 255 : 0;
          final idx = (y * 4 + x) * 4;
          pixelsA[idx] = c;
          pixelsA[idx + 1] = c;
          pixelsA[idx + 2] = c;
          pixelsA[idx + 3] = 255;
        }
      }

      // 2x2 pattern: black background with white dot at (0,0).
      final pixelsB = Uint8List(2 * 2 * 4);
      for (int y = 0; y < 2; y++) {
        for (int x = 0; x < 2; x++) {
          final isWhite = x == 0 && y == 0;
          final c = isWhite ? 255 : 0;
          final idx = (y * 2 + x) * 4;
          pixelsB[idx] = c;
          pixelsB[idx + 1] = c;
          pixelsB[idx + 2] = c;
          pixelsB[idx + 3] = 255;
        }
      }

      _imageA = await _decodeRgba(pixelsA, 4, 4);
      _imageB = await _decodeRgba(pixelsB, 2, 2);
    } catch (_) {
      // Safe fallback to vector hatch when headless decode is unavailable.
    }
  }

  static Future<ui.Image> _decodeRgba(Uint8List rgba, int width, int height) {
    final completer = Completer<ui.Image>();
    ui.decodeImageFromPixels(
      rgba,
      width,
      height,
      ui.PixelFormat.rgba8888,
      completer.complete,
    );
    return completer.future;
  }

  static Float64List _scaleMatrix(double scale) => Float64List.fromList([
        scale, 0, 0, 0,
        0, scale, 0, 0,
        0, 0, 1, 0,
        0, 0, 0, 1,
      ]);

  /// Repeating `4x4` stipple shader scaled cleanly by pixel [scale].
  static ui.ImageShader? shaderA([double scale = 1.0]) {
    final img = _imageA;
    if (img == null) return null;
    final s = scale.clamp(1.0, 4.0);
    return _shaderACache.putIfAbsent(
      s,
      () => ui.ImageShader(
        img,
        TileMode.repeated,
        TileMode.repeated,
        _scaleMatrix(s),
        filterQuality: ui.FilterQuality.none,
      ),
    );
  }

  /// Repeating `2x2` stipple shader scaled cleanly by pixel [scale].
  static ui.ImageShader? shaderB([double scale = 1.0]) {
    final img = _imageB;
    if (img == null) return null;
    final s = scale.clamp(1.0, 4.0);
    return _shaderBCache.putIfAbsent(
      s,
      () => ui.ImageShader(
        img,
        TileMode.repeated,
        TileMode.repeated,
        _scaleMatrix(s),
        filterQuality: ui.FilterQuality.none,
      ),
    );
  }
}
