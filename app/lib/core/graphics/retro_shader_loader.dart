import 'dart:ui' as ui;

import 'graphics_settings_provider.dart';

/// Loads and configures the bundled GLSL pixelation + Bayer 4x4 ordered dither
/// + UV glitch fragment shader for [BoardWidget].
class RetroShaderLoader {
  RetroShaderLoader._();

  static const String assetPath = 'assets/shaders/retro_pixel_dither.frag';
  static Future<ui.FragmentProgram?>? _cachedFuture;

  /// True when the active Flutter rasterizer supports `ImageFilter.shader`.
  static bool get isSupported => ui.ImageFilter.isShaderFilterSupported;

  /// Loads and caches the compiled [ui.FragmentProgram], returning `null` if
  /// unavailable in the current test or runtime environment.
  static Future<ui.FragmentProgram?> load() {
    return _cachedFuture ??= _loadInternal();
  }

  static Future<ui.FragmentProgram?> _loadInternal() async {
    try {
      return await ui.FragmentProgram.fromAsset(assetPath);
    } catch (_) {
      return null;
    }
  }

  /// Builds a configured [ui.ImageFilter] for the current [graphics] preset,
  /// [simTime], and logical [devicePixelRatio], or returns `null` when no pass is needed.
  static ui.ImageFilter? buildRetroImageFilter(
    ui.FragmentProgram? program, {
    required GraphicsSettings graphics,
    required bool staticAtmosphere,
    required double simTime,
    double devicePixelRatio = 1.0,
  }) {
    if (program == null || !isSupported) return null;

    final dpr = devicePixelRatio.clamp(1.0, 4.0);
    final scanlinesOn = graphics.showScanlines && !staticAtmosphere;
    final glitchOn = graphics.showGlitch && !staticAtmosphere;
    // Board renders at native 1x resolution; only the DPR scales the pixel grid.
    final pixelScale = dpr;
    final colorLevels = graphics.bitDepth.levels.toDouble();

    final hasAnyFx = colorLevels > 1.5 ||
        graphics.showDither ||
        scanlinesOn ||
        glitchOn;
    if (!hasAnyFx) return null;

    final shader = program.fragmentShader();
    // Float indices 0 & 1 (`uSize`) and sampler 0 (`uTexture`) are auto-bound
    // by Flutter's `ImageFilter.shader`.
    shader.setFloat(2, pixelScale);
    shader.setFloat(3, colorLevels);
    shader.setFloat(4, graphics.showDither ? 1.0 : 0.0);
    shader.setFloat(5, scanlinesOn ? 1.0 : 0.0);
    shader.setFloat(6, glitchOn ? 1.0 : 0.0);
    shader.setFloat(7, glitchOn ? simTime : 0.0);
    shader.setFloat(8, dpr);
    return ui.ImageFilter.shader(shader);
  }
}
