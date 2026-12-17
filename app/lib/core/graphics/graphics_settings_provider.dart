import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Color quantization depth for the retro Webcore/Noir board pipeline.
enum ColorBitDepth {
  full('full', '24-BIT FULL', 0),
  bit8('8bit', '8-BIT (216c)', 6),
  bit6('6bit', '6-BIT (64c)', 4),
  bit2('2bit', '2-BIT (8c)', 2);

  final String code;
  final String label;

  /// Per-channel quantization levels (`0` disables quantization).
  final int levels;

  const ColorBitDepth(this.code, this.label, this.levels);

  /// Parses bit-depth tokens (`full`, `24bit`, `8bit`, `6bit`, `2bit`, `4c`, `8c`, `64c`, `216c`).
  static ColorBitDepth? tryParse(String raw) {
    switch (raw.trim().toLowerCase()) {
      case 'full':
      case '24':
      case '24bit':
      case '24-bit':
        return ColorBitDepth.full;
      case '8':
      case '8bit':
      case '8-bit':
      case '216':
      case '216c':
        return ColorBitDepth.bit8;
      case '6':
      case '6bit':
      case '6-bit':
      case '64':
      case '64c':
        return ColorBitDepth.bit6;
      case '2':
      case '2bit':
      case '2-bit':
      case '4c':
      case '8c':
      case '1bit':
        return ColorBitDepth.bit2;
      default:
        return null;
    }
  }
}

/// Quantizes an RGB [color] into the discrete palette defined by [depth].
Color quantizeColor(Color color, ColorBitDepth depth) {
  if (depth.levels <= 1) return color;
  final maxIdx = depth.levels - 1;
  double q(double channel) =>
      ((channel * maxIdx).round() / maxIdx).clamp(0.0, 1.0);
  return Color.from(
    alpha: color.a,
    red: q(color.r),
    green: q(color.g),
    blue: q(color.b),
  );
}

/// World rendering architecture for the Go board viewport.
enum BoardWorldStyle {
  noir3d('noir3d', 'NOIR_CITY.3D'),
  austerityIso('iso', 'AUSTERITY.ISO');

  final String code;
  final String title;

  const BoardWorldStyle(this.code, this.title);

  /// Parses world style tokens (`noir3d`, `noir`, `iso`, `austerity`, `undertale`).
  static BoardWorldStyle? tryParse(String raw) {
    switch (raw.trim().toLowerCase()) {
      case 'noir':
      case 'noir3d':
      case '3d':
        return BoardWorldStyle.noir3d;
      case 'iso':
      case 'austerity':
      case 'undertale':
        return BoardWorldStyle.austerityIso;
      default:
        return null;
    }
  }
}

/// Immutable visual & rendering configuration controlled via HUD or NAVI.
class GraphicsSettings {
  final BoardWorldStyle worldStyle;
  final ColorBitDepth bitDepth;
  final bool showCity;
  final bool showFractal;
  final bool showRain;
  final bool showScanlines;
  final bool showGlitch;
  final bool showDither;
  final bool showSockets;

  const GraphicsSettings({
    this.worldStyle = BoardWorldStyle.noir3d,
    this.bitDepth = ColorBitDepth.bit6,
    this.showCity = true,
    this.showFractal = true,
    this.showRain = true,
    this.showScanlines = true,
    this.showGlitch = true,
    this.showDither = true,
    this.showSockets = true,
  });

  GraphicsSettings copyWith({
    BoardWorldStyle? worldStyle,
    ColorBitDepth? bitDepth,
    bool? showCity,
    bool? showFractal,
    bool? showRain,
    bool? showScanlines,
    bool? showGlitch,
    bool? showDither,
    bool? showSockets,
  }) {
    return GraphicsSettings(
      worldStyle: worldStyle ?? this.worldStyle,
      bitDepth: bitDepth ?? this.bitDepth,
      showCity: showCity ?? this.showCity,
      showFractal: showFractal ?? this.showFractal,
      showRain: showRain ?? this.showRain,
      showScanlines: showScanlines ?? this.showScanlines,
      showGlitch: showGlitch ?? this.showGlitch,
      showDither: showDither ?? this.showDither,
      showSockets: showSockets ?? this.showSockets,
    );
  }

  /// The built-in [GraphicsPreset] this configuration belongs to.
  ///
  /// Each preset owns exactly one [BoardWorldStyle], so a player's per-preset
  /// tweaks (bits, FX toggles) never turn it into a separate
  /// "custom" preset.
  GraphicsPreset get matchingPreset => GraphicsPreset.forWorld(worldStyle);

  /// Whether the player tweaked this preset away from its factory defaults.
  bool get isTweaked => this != matchingPreset.settings;

  /// Display badge label of the active preset.
  String get activePresetLabel => matchingPreset.label;

  /// Compact monospace summary of bit depth and primary FX.
  String get specSummary {
    final tags = <String>[
      if (worldStyle == BoardWorldStyle.austerityIso) 'ISO',
      if (showCity) 'CITY',
      if (showFractal) 'FRACTAL',
      if (showRain) 'RAIN',
      if (showDither) 'DITHER',
      if (showScanlines) 'SCAN',
      if (showGlitch) 'GLITCH',
      if (showSockets) 'SOCKETS',
    ];
    final fxTag = tags.isEmpty ? 'BOARD_ONLY' : tags.join('+');
    return '${bitDepth.code.toUpperCase()} · $fxTag';
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is GraphicsSettings &&
          worldStyle == other.worldStyle &&
          bitDepth == other.bitDepth &&
          showCity == other.showCity &&
          showFractal == other.showFractal &&
          showRain == other.showRain &&
          showScanlines == other.showScanlines &&
          showGlitch == other.showGlitch &&
          showDither == other.showDither &&
          showSockets == other.showSockets;

  @override
  int get hashCode => Object.hash(
        worldStyle,
        bitDepth,
        showCity,
        showFractal,
        showRain,
        showScanlines,
        showGlitch,
        showDither,
        showSockets,
      );
}

/// Built-in visual presets, tweakable in-game and switchable via NAVI
/// (`gfx preset <retro|austerity>`).
enum GraphicsPreset {
  retro(
    id: 'retro',
    label: 'RETRO_NOIR',
    shortLabel: 'RETRO',
    mapPath: r'C:\Program Files\GoHackMe\worlds\noir_alley_3d.map',
    tagline: 'Glitched 3D Noir alley, Bayer 4x4 dither & RGB CRT tear',
    settings: GraphicsSettings(),
  ),
  austerity(
    id: 'austerity',
    label: 'AUSTERITY_ISO',
    shortLabel: 'ISO',
    mapPath: r'C:\Program Files\GoHackMe\worlds\austerity_iso.map',
    tagline: '6-bit Undertale/Austerity 2:1 iso void, Torii gates & koi',
    settings: GraphicsSettings(
      worldStyle: BoardWorldStyle.austerityIso,
      bitDepth: ColorBitDepth.bit6,
      showCity: false,
      showFractal: false,
      showRain: false,
      showScanlines: true,
      showGlitch: true,
      showDither: true,
      showSockets: true,
    ),
  );

  final String id;
  final String label;
  final String shortLabel;
  final String mapPath;
  final String tagline;
  final GraphicsSettings settings;

  const GraphicsPreset({
    required this.id,
    required this.label,
    required this.shortLabel,
    required this.mapPath,
    required this.tagline,
    required this.settings,
  });

  /// The preset that owns [world].
  static GraphicsPreset forWorld(BoardWorldStyle world) => switch (world) {
        BoardWorldStyle.noir3d => GraphicsPreset.retro,
        BoardWorldStyle.austerityIso => GraphicsPreset.austerity,
      };

  /// Parses preset identifiers (`retro`, `noir`, `default`, `austerity`, `iso`, `undertale`).
  static GraphicsPreset? tryParse(String raw) {
    switch (raw.trim().toLowerCase()) {
      case 'retro':
      case 'noir':
      case 'default':
        return GraphicsPreset.retro;
      case 'austerity':
      case 'iso':
      case 'undertale':
        return GraphicsPreset.austerity;
      default:
        return null;
    }
  }
}

/// Manages [GraphicsSettings] state with local-only `SharedPreferences`
/// persistence.
///
/// The player picks one of the built-in [GraphicsPreset]s (no user-created
/// presets). Tweaks made while a preset is active are remembered per preset
/// on-device, so switching Retro ↔ Austerity, or starting a new game, restores
/// that preset exactly as the player last left it.
class GraphicsSettingsNotifier extends Notifier<GraphicsSettings> {
  /// Active preset/world key (kept from the original single-slot schema).
  static const _kWorld = 'gfx_world_style';

  // Per-setting suffixes; stored as `gfx_<presetId>_<suffix>`.
  static const _sBits = 'bit_depth';
  static const _sCity = 'show_city';
  static const _sFractal = 'show_fractal';
  static const _sRain = 'show_rain';
  static const _sScan = 'show_scanlines';
  static const _sGlitch = 'show_glitch';
  static const _sDither = 'show_dither';
  static const _sSockets = 'show_sockets';

  static String _key(GraphicsPreset preset, String suffix) =>
      'gfx_${preset.id}_$suffix';

  /// Legacy single-slot key (pre per-preset storage), migrated on first load.
  static String _legacyKey(String suffix) => 'gfx_$suffix';

  final Map<GraphicsPreset, GraphicsSettings> _saved = {
    for (final p in GraphicsPreset.values) p: p.settings,
  };

  bool _mutatedLocally = false;

  @override
  GraphicsSettings build() {
    unawaited(_loadSaved());
    return GraphicsPreset.retro.settings;
  }

  /// The settings [preset] will apply when selected (its saved tweaks, or its
  /// factory defaults when untouched).
  GraphicsSettings savedFor(GraphicsPreset preset) =>
      preset == state.matchingPreset ? state : _saved[preset]!;

  static GraphicsSettings _readPreset(
    SharedPreferences prefs,
    GraphicsPreset preset,
    String Function(String suffix) key,
  ) {
    final d = preset.settings;
    final bitsRaw = prefs.getString(key(_sBits));
    return d.copyWith(
      bitDepth: (bitsRaw != null ? ColorBitDepth.tryParse(bitsRaw) : null) ??
          d.bitDepth,
      showCity: prefs.getBool(key(_sCity)) ?? d.showCity,
      showFractal: prefs.getBool(key(_sFractal)) ?? d.showFractal,
      showRain: prefs.getBool(key(_sRain)) ?? d.showRain,
      showScanlines: prefs.getBool(key(_sScan)) ?? d.showScanlines,
      showGlitch: prefs.getBool(key(_sGlitch)) ?? d.showGlitch,
      showDither: prefs.getBool(key(_sDither)) ?? d.showDither,
      showSockets: prefs.getBool(key(_sSockets)) ?? d.showSockets,
    );
  }

  Future<void> _loadSaved() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (_mutatedLocally) return;
      final worldRaw = prefs.getString(_kWorld);
      final active = GraphicsPreset.forWorld(
        (worldRaw != null ? BoardWorldStyle.tryParse(worldRaw) : null) ??
            BoardWorldStyle.noir3d,
      );
      final hasPerPreset =
          GraphicsPreset.values.any((p) => prefs.containsKey(_key(p, _sBits)));
      for (final p in GraphicsPreset.values) {
        _saved[p] = _readPreset(prefs, p, (sfx) => _key(p, sfx));
      }
      if (!hasPerPreset && prefs.containsKey(_legacyKey(_sBits))) {
        // Migrate the old single-slot settings into the preset that was active.
        _saved[active] = _readPreset(prefs, active, _legacyKey);
      }
      state = _saved[active]!;
    } catch (_) {
      // Ignore missing platform channels during headless unit/widget tests.
    }
  }

  /// Persists snapshot [s] (captured synchronously so a quick preset switch
  /// right after a tweak can't save the wrong preset).
  Future<void> _persist(GraphicsSettings s) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final p = s.matchingPreset;
      await prefs.setString(_kWorld, s.worldStyle.code);
      await prefs.setString(_key(p, _sBits), s.bitDepth.code);
      await prefs.setBool(_key(p, _sCity), s.showCity);
      await prefs.setBool(_key(p, _sFractal), s.showFractal);
      await prefs.setBool(_key(p, _sRain), s.showRain);
      await prefs.setBool(_key(p, _sScan), s.showScanlines);
      await prefs.setBool(_key(p, _sGlitch), s.showGlitch);
      await prefs.setBool(_key(p, _sDither), s.showDither);
      await prefs.setBool(_key(p, _sSockets), s.showSockets);
    } catch (_) {
      // Best-effort local persistence.
    }
  }

  /// Sets [next] as the active settings, remembers it for its preset, and
  /// persists it locally.
  void _commit(GraphicsSettings next) {
    _mutatedLocally = true;
    state = next;
    _saved[next.matchingPreset] = next;
    unawaited(_persist(next));
  }

  void setBitDepth(ColorBitDepth bitDepth) =>
      _commit(state.copyWith(bitDepth: bitDepth));

  void setShowFractal(bool showFractal) =>
      _commit(state.copyWith(showFractal: showFractal));

  /// Updates an optional boolean FX flag by [key]. Returns `false` if unknown.
  bool setOption(String key, bool value) {
    final GraphicsSettings next;
    switch (key.trim().toLowerCase()) {
      case 'city':
      case 'skyline':
        next = state.copyWith(showCity: value);
      case 'fractal':
      case 'menger':
      case 'void':
        next = state.copyWith(showFractal: value);
      case 'rain':
        next = state.copyWith(showRain: value);
      case 'scanlines':
      case 'scan':
      case 'crt':
        next = state.copyWith(showScanlines: value);
      case 'glitch':
        next = state.copyWith(showGlitch: value);
      case 'dither':
        next = state.copyWith(showDither: value);
      case 'sockets':
      case 'studs':
        next = state.copyWith(showSockets: value);
      default:
        return false;
    }
    _commit(next);
    return true;
  }

  /// Switches to [preset], restoring the player's saved tweaks for it.
  void selectPreset(GraphicsPreset preset) => _commit(_saved[preset]!);

  /// Cycles to the next built-in [GraphicsPreset].
  void cyclePreset() {
    final nextIdx =
        (state.matchingPreset.index + 1) % GraphicsPreset.values.length;
    selectPreset(GraphicsPreset.values[nextIdx]);
  }

  /// Applies a named graphics preset (`retro` or `austerity`).
  bool applyPreset(String preset) {
    final parsed = GraphicsPreset.tryParse(preset);
    if (parsed == null) return false;
    selectPreset(parsed);
    return true;
  }

  /// Restores the active preset to its factory defaults.
  void reset() => _commit(state.matchingPreset.settings);
}

final graphicsSettingsProvider =
    NotifierProvider<GraphicsSettingsNotifier, GraphicsSettings>(
  GraphicsSettingsNotifier.new,
);
