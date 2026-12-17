import 'graphics_settings_provider.dart';

/// Descriptor for an individual visual FX toggle exposed in settings dialogs.
class GraphicsFxToggle {
  /// Option key accepted by [GraphicsSettingsNotifier.setOption].
  final String key;

  /// Short uppercase UI label (kept distinct from `'ON'`/`'OFF'` test tokens).
  final String label;

  /// Reads the current flag value from [GraphicsSettings].
  final bool Function(GraphicsSettings settings) read;

  const GraphicsFxToggle({
    required this.key,
    required this.label,
    required this.read,
  });
}

/// Ordered list of toggleable post-process and board FX flags in settings UIs.
final List<GraphicsFxToggle> kGraphicsFxToggles = [
  GraphicsFxToggle(
    key: 'rain',
    label: 'RAIN',
    read: (g) => g.showRain,
  ),
  GraphicsFxToggle(
    key: 'scanlines',
    label: 'SCANLINES',
    read: (g) => g.showScanlines,
  ),
  GraphicsFxToggle(
    key: 'glitch',
    label: 'GLITCH',
    read: (g) => g.showGlitch,
  ),
  GraphicsFxToggle(
    key: 'dither',
    label: 'DITHER',
    read: (g) => g.showDither,
  ),
  GraphicsFxToggle(
    key: 'sockets',
    label: 'SOCKETS',
    read: (g) => g.showSockets,
  ),
];
