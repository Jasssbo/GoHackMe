import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:go_engine/go_engine.dart';

import 'graphics_settings_provider.dart';

/// Camera preset embedded in a `.map` world file.
class WorldCameraConfig {
  final double yaw;
  final double pitch;
  final double zoom;
  final bool ortho;

  const WorldCameraConfig({
    required this.yaw,
    required this.pitch,
    required this.zoom,
    required this.ortho,
  });

  factory WorldCameraConfig.fromJson(
    Map<String, dynamic> json, {
    required WorldCameraConfig fallback,
  }) {
    return WorldCameraConfig(
      yaw: (json['yaw'] as num?)?.toDouble() ?? fallback.yaw,
      pitch: (json['pitch'] as num?)?.toDouble() ?? fallback.pitch,
      zoom: (json['zoom'] as num?)?.toDouble() ?? fallback.zoom,
      ortho: (json['ortho'] as bool?) ?? fallback.ortho,
    );
  }
}

/// Sky and street-apron colors loaded from a `.map` file.
class WorldSkyPalette {
  final Color top;
  final Color mid;
  final Color bot;
  final Color street;

  const WorldSkyPalette({
    required this.top,
    required this.mid,
    required this.bot,
    required this.street,
  });

  factory WorldSkyPalette.fromJson(
    Map<String, dynamic> json, {
    required WorldSkyPalette fallback,
  }) {
    return WorldSkyPalette(
      top: _parseHexColor(json['top'], fallback.top),
      mid: _parseHexColor(json['mid'], fallback.mid),
      bot: _parseHexColor(json['bot'], fallback.bot),
      street: _parseHexColor(json['street'], fallback.street),
    );
  }
}

/// Board tile, side wall, edge, and outer basin colors loaded from a `.map` file.
class WorldPlazaPalette {
  final Color top;
  final Color alt;
  final Color sideA;
  final Color sideB;
  final Color edge;
  final Color basin;
  final Color accent;

  const WorldPlazaPalette({
    required this.top,
    required this.alt,
    required this.sideA,
    required this.sideB,
    required this.edge,
    required this.basin,
    required this.accent,
  });

  factory WorldPlazaPalette.fromJson(
    Map<String, dynamic> json, {
    required WorldPlazaPalette fallback,
  }) {
    return WorldPlazaPalette(
      top: _parseHexColor(json['top'], fallback.top),
      alt: _parseHexColor(json['alt'], fallback.alt),
      sideA: _parseHexColor(json['sideA'], fallback.sideA),
      sideB: _parseHexColor(json['sideB'], fallback.sideB),
      edge: _parseHexColor(json['edge'], fallback.edge),
      basin: _parseHexColor(json['basin'], fallback.basin),
      accent: _parseHexColor(json['accent'], fallback.accent),
    );
  }
}

/// Per-team 3D stone material colors (independent of polygon geometry).
class WorldStoneStyle {
  final Color baseColor;
  final Color bandLo;
  final Color bandMid;
  final Color bandHi;
  final Color capFill;
  final Color rimColor;

  const WorldStoneStyle({
    required this.baseColor,
    required this.bandLo,
    required this.bandMid,
    required this.bandHi,
    required this.capFill,
    required this.rimColor,
  });

  factory WorldStoneStyle.fromJson(
    Map<String, dynamic> json, {
    required WorldStoneStyle fallback,
  }) {
    return WorldStoneStyle(
      baseColor: _parseHexColor(json['base'], fallback.baseColor),
      bandLo: _parseHexColor(json['bandLo'], fallback.bandLo),
      bandMid: _parseHexColor(json['bandMid'], fallback.bandMid),
      bandHi: _parseHexColor(json['bandHi'], fallback.bandHi),
      capFill: _parseHexColor(json['capFill'], fallback.capFill),
      rimColor: _parseHexColor(json['rimColor'], fallback.rimColor),
    );
  }
}

/// Perimeter building descriptor parsed from a `.map` world file.
class WorldBuildingSpec {
  final double fx;
  final double fz;
  final double sx;
  final double sz;
  final double heightMul;
  final Color wallA;
  final Color wallB;
  final Color roof;
  final Color windowColor;
  final String? sign;
  final Color signColor;
  final bool hasTower;
  final String? landmark;
  final bool hasDoor;

  const WorldBuildingSpec({
    required this.fx,
    required this.fz,
    required this.sx,
    required this.sz,
    required this.heightMul,
    required this.wallA,
    required this.wallB,
    required this.roof,
    required this.windowColor,
    this.sign,
    this.signColor = const Color(0xFFC82D44),
    this.hasTower = false,
    this.landmark,
    this.hasDoor = false,
  });

  factory WorldBuildingSpec.fromJson(Map<String, dynamic> json) {
    return WorldBuildingSpec(
      fx: (json['fx'] as num?)?.toDouble() ?? 0.0,
      fz: (json['fz'] as num?)?.toDouble() ?? 0.0,
      sx: (json['sx'] as num?)?.toDouble() ?? 0.30,
      sz: (json['sz'] as num?)?.toDouble() ?? 0.30,
      heightMul: (json['heightMul'] as num?)?.toDouble() ?? 1.0,
      wallA: _parseHexColor(json['wallA'], const Color(0xFF12131B)),
      wallB: _parseHexColor(json['wallB'], const Color(0xFF0B0C12)),
      roof: _parseHexColor(json['roof'], const Color(0xFF1C1F2B)),
      windowColor: _parseHexColor(json['windowColor'], const Color(0xFFC49752)),
      sign: json['sign'] as String?,
      signColor: _parseHexColor(json['signColor'], const Color(0xFFC82D44)),
      hasTower: (json['hasTower'] as bool?) ?? false,
      landmark: json['landmark'] as String?,
      hasDoor: (json['hasDoor'] as bool?) ?? false,
    );
  }
}

/// Complete world descriptor loaded from `assets/worlds/*.map`.
class WorldMapConfig {
  final String id;
  final String winPath;
  final String title;
  final BoardWorldStyle worldStyle;
  final WorldCameraConfig camera;
  final WorldSkyPalette sky;
  final WorldPlazaPalette plaza;
  final Map<StoneColor, WorldStoneStyle> stones;
  final List<WorldBuildingSpec> buildings;

  const WorldMapConfig({
    required this.id,
    required this.winPath,
    required this.title,
    required this.worldStyle,
    required this.camera,
    required this.sky,
    required this.plaza,
    required this.stones,
    required this.buildings,
  });

  /// Returns the [WorldStoneStyle] for [color], defaulting safely to p1.
  WorldStoneStyle stoneStyle(StoneColor color) =>
      stones[color] ?? stones[StoneColor.p1]!;

  factory WorldMapConfig.fromJson(
    Map<String, dynamic> json, {
    required WorldMapConfig fallback,
  }) {
    final styleRaw = json['worldStyle'] as String?;
    final style = (styleRaw != null ? BoardWorldStyle.tryParse(styleRaw) : null) ??
        fallback.worldStyle;

    final camJson = json['camera'];
    final camera = camJson is Map<String, dynamic>
        ? WorldCameraConfig.fromJson(camJson, fallback: fallback.camera)
        : fallback.camera;

    final skyJson = json['sky'];
    final sky = skyJson is Map<String, dynamic>
        ? WorldSkyPalette.fromJson(skyJson, fallback: fallback.sky)
        : fallback.sky;

    final plazaJson = json['plaza'];
    final plaza = plazaJson is Map<String, dynamic>
        ? WorldPlazaPalette.fromJson(plazaJson, fallback: fallback.plaza)
        : fallback.plaza;

    final stonesJson = json['stones'];
    final stones = <StoneColor, WorldStoneStyle>{};
    for (final sc in StoneColor.values) {
      final fb = fallback.stones[sc]!;
      final raw = stonesJson is Map<String, dynamic> ? stonesJson[sc.name] : null;
      stones[sc] = raw is Map<String, dynamic>
          ? WorldStoneStyle.fromJson(raw, fallback: fb)
          : fb;
    }

    final buildingsJson = json['buildings'];
    final buildings = buildingsJson is List
        ? buildingsJson
            .whereType<Map<String, dynamic>>()
            .map(WorldBuildingSpec.fromJson)
            .toList(growable: false)
        : fallback.buildings;

    return WorldMapConfig(
      id: (json['id'] as String?) ?? fallback.id,
      winPath: (json['winPath'] as String?) ?? fallback.winPath,
      title: (json['title'] as String?) ?? fallback.title,
      worldStyle: style,
      camera: camera,
      sky: sky,
      plaza: plaza,
      stones: stones,
      buildings: buildings,
    );
  }
}

Color _parseHexColor(Object? raw, Color fallback) {
  if (raw is! String) return fallback;
  var hex = raw.trim();
  if (hex.startsWith('#')) hex = hex.substring(1);
  if (hex.length == 6) hex = 'FF$hex';
  final parsed = int.tryParse(hex, radix: 16);
  return parsed != null ? Color(parsed) : fallback;
}

/// Synchronous-first registry of `.map` world definitions loaded from
/// `app/assets/worlds/noir_alley_3d.map` and `app/assets/worlds/austerity_iso.map`.
class WorldMapRegistry {
  WorldMapRegistry._();

  static const noirAssetPath = 'assets/worlds/noir_alley_3d.map';
  static const austerityAssetPath = 'assets/worlds/austerity_iso.map';

  static final WorldMapConfig _defaultNoir = WorldMapConfig(
    id: 'noir_alley_3d',
    winPath: r'C:\Program Files\GoHackMe\worlds\noir_alley_3d.map',
    title: 'NOIR_CITY.3D',
    worldStyle: BoardWorldStyle.noir3d,
    camera: const WorldCameraConfig(
      yaw: 0.64,
      pitch: 0.56,
      zoom: 0.88,
      ortho: false,
    ),
    sky: const WorldSkyPalette(
      top: Color(0xFF07060D),
      mid: Color(0xFF151224),
      bot: Color(0xFF261B30),
      street: Color(0xFF0E1018),
    ),
    plaza: const WorldPlazaPalette(
      top: Color(0xFFA4A8B0),
      alt: Color(0xFFA4A8B0),
      sideA: Color(0xFF6A6E78),
      sideB: Color(0xFF4E525C),
      edge: Color(0xFF2A2E38),
      basin: Color(0xFF0A1C24),
      accent: Color(0xFF2A2E38),
    ),
    stones: const {
      StoneColor.p1: WorldStoneStyle(
        baseColor: Color(0xFF14161F),
        bandLo: Color(0xFF07080C),
        bandMid: Color(0xFF191C28),
        bandHi: Color(0xFF3D465E),
        capFill: Color(0xFFA8B6D4),
        rimColor: Color(0xFF000000),
      ),
      StoneColor.p2: WorldStoneStyle(
        baseColor: Color(0xFFEFE6D2),
        bandLo: Color(0xFF8B8270),
        bandMid: Color(0xFFD6CCB6),
        bandHi: Color(0xFFFFF8EA),
        capFill: Color(0xFFFFFFFF),
        rimColor: Color(0xFF2A241C),
      ),
      StoneColor.p3: WorldStoneStyle(
        baseColor: Color(0xFFFF2448),
        bandLo: Color(0xFF7A0A1E),
        bandMid: Color(0xFFE0193C),
        bandHi: Color(0xFFFF6E87),
        capFill: Color(0xFFFFE0E6),
        rimColor: Color(0xFF33000A),
      ),
      StoneColor.p4: WorldStoneStyle(
        baseColor: Color(0xFF24E0B8),
        bandLo: Color(0xFF0A5E4D),
        bandMid: Color(0xFF18C29E),
        bandHi: Color(0xFF7EF5DC),
        capFill: Color(0xFFE6FFF9),
        rimColor: Color(0xFF042921),
      ),
    },
    buildings: const [
      WorldBuildingSpec(
        fx: -1.0, fz: -0.95, sx: 0.30, sz: 0.30, heightMul: 1.05,
        wallA: Color(0xFF12131B), wallB: Color(0xFF0B0C12), roof: Color(0xFF1C1F2B),
        windowColor: Color(0xFFC49752), sign: 'NOIR', signColor: Color(0xFFC82D44),
        hasTower: true,
      ),
      WorldBuildingSpec(
        fx: -0.46, fz: -1.05, sx: 0.34, sz: 0.25, heightMul: 0.78,
        wallA: Color(0xFF15161F), wallB: Color(0xFF0D0E14), roof: Color(0xFF20222E),
        windowColor: Color(0xFF289C8E), sign: 'SECTOR_07', signColor: Color(0xFF2AC2A8),
      ),
      WorldBuildingSpec(
        fx: 0.12, fz: -1.08, sx: 0.32, sz: 0.26, heightMul: 1.18,
        wallA: Color(0xFF11151E), wallB: Color(0xFF0A0D14), roof: Color(0xFF1B212E),
        windowColor: Color(0xFFB89D68), sign: '24H', signColor: Color(0xFFC82D44),
        hasTower: true,
      ),
      WorldBuildingSpec(
        fx: 0.70, fz: -1.00, sx: 0.32, sz: 0.28, heightMul: 0.88,
        wallA: Color(0xFF161620), wallB: Color(0xFF0E0E15), roof: Color(0xFF212230),
        windowColor: Color(0xFFB8845A), sign: 'HOME', signColor: Color(0xFFC99648),
        landmark: 'home', hasDoor: true,
      ),
      WorldBuildingSpec(
        fx: 1.04, fz: -0.48, sx: 0.26, sz: 0.34, heightMul: 0.96,
        wallA: Color(0xFF131721), wallB: Color(0xFF0C0F16), roof: Color(0xFF1E2433),
        windowColor: Color(0xFF289C8E), sign: 'PROXY', signColor: Color(0xFFC99648),
      ),
      WorldBuildingSpec(
        fx: 1.08, fz: 0.14, sx: 0.28, sz: 0.32, heightMul: 0.74,
        wallA: Color(0xFF17141D), wallB: Color(0xFF0E0C13), roof: Color(0xFF221E2B),
        windowColor: Color(0xFFB89D68), hasTower: true,
      ),
      WorldBuildingSpec(
        fx: 1.00, fz: 0.72, sx: 0.30, sz: 0.30, heightMul: 1.10,
        wallA: Color(0xFF12151E), wallB: Color(0xFF0B0D14), roof: Color(0xFF1C212E),
        windowColor: Color(0xFF9C3E52), sign: 'WIRED', signColor: Color(0xFFC82D44),
      ),
      WorldBuildingSpec(
        fx: 0.50, fz: 1.05, sx: 0.34, sz: 0.26, heightMul: 0.84,
        wallA: Color(0xFF141720), wallB: Color(0xFF0D0F16), roof: Color(0xFF1F2330),
        windowColor: Color(0xFFA89364),
      ),
      WorldBuildingSpec(
        fx: -0.10, fz: 1.08, sx: 0.32, sz: 0.26, heightMul: 1.12,
        wallA: Color(0xFF12151D), wallB: Color(0xFF0B0D14), roof: Color(0xFF1C202B),
        windowColor: Color(0xFF289C8E), sign: 'NODE', signColor: Color(0xFF2AC2A8),
        hasTower: true,
      ),
      WorldBuildingSpec(
        fx: -0.68, fz: 1.02, sx: 0.30, sz: 0.28, heightMul: 0.80,
        wallA: Color(0xFF16141D), wallB: Color(0xFF0E0C13), roof: Color(0xFF221F2B),
        windowColor: Color(0xFFB8845A),
      ),
      WorldBuildingSpec(
        fx: -1.04, fz: 0.50, sx: 0.26, sz: 0.32, heightMul: 0.98,
        wallA: Color(0xFF131720), wallB: Color(0xFF0C0F16), roof: Color(0xFF1E2330),
        windowColor: Color(0xFFA86670), sign: 'CAFE', signColor: Color(0xFFC82D44),
        landmark: 'cafe', hasDoor: true,
      ),
      WorldBuildingSpec(
        fx: -1.06, fz: -0.14, sx: 0.28, sz: 0.34, heightMul: 0.86,
        wallA: Color(0xFF151620), wallB: Color(0xFF0D0E16), roof: Color(0xFF20212E),
        windowColor: Color(0xFFA89364), hasTower: true,
      ),
    ],
  );

  static final WorldMapConfig _defaultAusterity = WorldMapConfig(
    id: 'austerity_iso',
    winPath: r'C:\Program Files\GoHackMe\worlds\austerity_iso.map',
    title: 'AUSTERITY.ISO',
    worldStyle: BoardWorldStyle.austerityIso,
    camera: WorldCameraConfig(
      yaw: math.pi * 0.25,
      pitch: math.atan(math.sqrt1_2),
      zoom: 0.88,
      ortho: true,
    ),
    sky: const WorldSkyPalette(
      top: Color(0xFF000000),
      mid: Color(0xFF000000),
      bot: Color(0xFF000000),
      street: Color(0xFF000000),
    ),
    plaza: const WorldPlazaPalette(
      top: Color(0xFFFFFFFF),
      alt: Color(0xFFFFFFFF),
      sideA: Color(0xFF101010),
      sideB: Color(0xFF222222),
      edge: Color(0xFFB8B8B8),
      basin: Color(0xFF000000),
      accent: Color(0xFFFF2020),
    ),
    stones: const {
      StoneColor.p1: WorldStoneStyle(
        baseColor: Color(0xFF000000),
        bandLo: Color(0xFF000000),
        bandMid: Color(0xFF141414),
        bandHi: Color(0xFF2A2A2A),
        capFill: Color(0xFFFFFFFF),
        rimColor: Color(0xFFFFFFFF),
      ),
      StoneColor.p2: WorldStoneStyle(
        baseColor: Color(0xFFFF2020),
        bandLo: Color(0xFF880000),
        bandMid: Color(0xFFE61818),
        bandHi: Color(0xFFFF6666),
        capFill: Color(0xFFFFFFFF),
        rimColor: Color(0xFF000000),
      ),
      StoneColor.p3: WorldStoneStyle(
        baseColor: Color(0xFF8B38FF),
        bandLo: Color(0xFF421088),
        bandMid: Color(0xFF7A26E6),
        bandHi: Color(0xFFB880FF),
        capFill: Color(0xFFFFFFFF),
        rimColor: Color(0xFF000000),
      ),
      StoneColor.p4: WorldStoneStyle(
        baseColor: Color(0xFF00D8FF),
        bandLo: Color(0xFF005C7A),
        bandMid: Color(0xFF00C4EB),
        bandHi: Color(0xFF80EEFF),
        capFill: Color(0xFFFFFFFF),
        rimColor: Color(0xFF000000),
      ),
    },
    buildings: const [],
  );

  static WorldMapConfig _noirConfig = _defaultNoir;
  static WorldMapConfig _austerityConfig = _defaultAusterity;
  static Future<void>? _loadFuture;

  /// Returns the loaded `.map` configuration for [style] synchronously.
  static WorldMapConfig forStyle(BoardWorldStyle style) {
    return style == BoardWorldStyle.austerityIso
        ? _austerityConfig
        : _noirConfig;
  }

  /// Loads `noir_alley_3d.map` and `austerity_iso.map` from bundled assets.
  static Future<void> preload() {
    return _loadFuture ??= _loadAll();
  }

  static Future<void> _loadAll() async {
    _noirConfig = await _loadSingle(noirAssetPath, _defaultNoir);
    _austerityConfig = await _loadSingle(austerityAssetPath, _defaultAusterity);
  }

  static Future<WorldMapConfig> _loadSingle(
    String assetPath,
    WorldMapConfig fallback,
  ) async {
    try {
      final raw = await rootBundle.loadString(assetPath);
      final decoded = jsonDecode(raw);
      if (decoded is Map<String, dynamic>) {
        return WorldMapConfig.fromJson(decoded, fallback: fallback);
      }
    } catch (_) {
      // Safe fallback to built-in compiled defaults when headless or missing.
    }
    return fallback;
  }
}
