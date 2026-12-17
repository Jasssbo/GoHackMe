import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:go_engine/go_engine.dart';

import '../../../core/graphics/austerity_stipple_patterns.dart';
import '../../../core/graphics/graphics_settings_provider.dart';
import '../../../core/graphics/world_map_config.dart';
import 'board_scene_dynamics.dart';

part 'noir_city_environment/noir_world_queue.dart';
part 'noir_city_environment/noir_courtyard_queue.dart';

/// Callback that projects board-space coordinates `(bx, by, y)` to screen offsets.
typedef BoardProjectFn = Offset Function(double bx, double by, double y);

/// Callback returning the camera-space depth `rz` of board-space `(bx, by)`.
typedef BoardDepthFn = double Function(double bx, double by);

/// Callback returning pixels-per-grid-unit scale at `(bx, by, y)`.
typedef BoardScaleFn = double Function(double bx, double by, double y);

/// Named city buildings around the Noir perimeter that can open doors and
/// interact directly with the Go board.
enum NoirLandmark {
  home('home'),
  cafe('cafe');

  final String id;
  const NoirLandmark(this.id);
}

/// Ground-level 3D doorway threshold anchor for a [NoirLandmark].
class NoirDoorAnchor {
  final double x;
  final double z;
  final double y;
  final double nx;
  final double nz;
  final double width;
  final double height;

  const NoirDoorAnchor({
    required this.x,
    required this.z,
    required this.y,
    required this.nx,
    required this.nz,
    required this.width,
    required this.height,
  });
}

/// Active steam grate/courtyard anchor targeted by ambient Noir City bums.
class NoirSteamVentAnchor {
  final double bx;
  final double by;
  final double groundY;
  final bool isInBoard;

  const NoirSteamVentAnchor({
    required this.bx,
    required this.by,
    required this.groundY,
    required this.isInBoard,
  });
}

/// Behind-building spawn/despawn alley portal around the perimeter skyline.
class NoirAlleyPortal {
  final int buildingIndex;
  final double buildingBx;
  final double buildingBy;
  final double behindBx;
  final double behindBy;
  final double rearCornerBx;
  final double rearCornerBy;
  final double streetEntryBx;
  final double streetEntryBy;

  const NoirAlleyPortal({
    required this.buildingIndex,
    required this.buildingBx,
    required this.buildingBy,
    required this.behindBx,
    required this.behindBy,
    required this.rearCornerBx,
    required this.rearCornerBy,
    required this.streetEntryBx,
    required this.streetEntryBy,
  });
}

/// Renders the surrounding gritty glitched 3D pixel-noir city skyline
/// (from `noir_alley_3d.map`) and 1-bit Undertale/Austerity Torii ink-pond
/// courtyards (from `austerity_iso.map`).
class NoirCityEnvironment {
  NoirCityEnvironment._();

  static List<WorldBuildingSpec> get _buildings =>
      WorldMapRegistry.forStyle(BoardWorldStyle.noir3d).buildings;

  // Cached sky shader keyed by (Size, bitDepth, topSkyColor).
  static Size _cachedSize = Size.zero;
  static ColorBitDepth? _cachedBitDepth;
  static int _cachedSkyKey = 0;
  static Shader? _cachedSkyShader;

  // Cached neon-sign TextPainters keyed by (label, quantizedSize, bitDepth).
  // Bounded LRU: evicted painters are disposed so their native paragraph
  // memory is released instead of accumulating for the app's lifetime.
  static const int _kMaxSignCacheEntries = 64;
  static final Map<String, TextPainter> _signCache = {};

  static TextPainter _cachedSignPainter(
    String key,
    TextPainter Function() build,
  ) {
    final hit = _signCache.remove(key);
    if (hit != null) {
      _signCache[key] = hit; // re-insert as most recently used
      return hit;
    }
    if (_signCache.length >= _kMaxSignCacheEntries) {
      final oldestKey = _signCache.keys.first;
      _signCache.remove(oldestKey)?.dispose();
    }
    return _signCache[key] = build();
  }

  /// Disposes every cached sign painter (e.g. when leaving the Noir world).
  static void clearSignCache() {
    for (final tp in _signCache.values) {
      tp.dispose();
    }
    _signCache.clear();
  }

  static final Paint _fillPaint = Paint()..style = PaintingStyle.fill;
  static final Paint _strokePaint = Paint()..style = PaintingStyle.stroke;
  static final Path _polyPath = Path();

  /// Sets anti-aliasing on environment paints (disabled for low-res pixel mode).
  static void setAntiAlias(bool aa) {
    _fillPaint.isAntiAlias = aa;
    _strokePaint.isAntiAlias = aa;
  }

  /// Paints the HTML-exact Noir dusk-purple night sky and dark wet-asphalt street apron.
  static void paintBackdrop(
    Canvas canvas,
    Size size, {
    required int boardSize,
    required BoardProjectFn proj,
    ColorBitDepth bitDepth = ColorBitDepth.full,
    bool showStreetApron = true,
    bool paintSky = true,
  }) {
    final map = WorldMapRegistry.forStyle(BoardWorldStyle.noir3d);
    final sky = map.sky;
    if (paintSky) {
      final skyKey = sky.top.toARGB32() ^ sky.mid.toARGB32();
      if (_cachedSize != size ||
          _cachedBitDepth != bitDepth ||
          _cachedSkyKey != skyKey ||
          _cachedSkyShader == null) {
        _cachedSize = size;
        _cachedBitDepth = bitDepth;
        _cachedSkyKey = skyKey;
        final rect = Rect.fromLTWH(0, 0, size.width, size.height);
        _cachedSkyShader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            quantizeColor(sky.top, bitDepth),
            quantizeColor(sky.mid, bitDepth),
            quantizeColor(sky.bot, bitDepth),
          ],
          stops: const [0.0, 0.55, 1.0],
        ).createShader(rect);
      }

      final fullRect = Rect.fromLTWH(0, 0, size.width, size.height);
      _fillPaint.shader = _cachedSkyShader;
      canvas.drawRect(fullRect, _fillPaint);
      _fillPaint.shader = null;
    }

    if (showStreetApron) {
      final n1 = boardSize - 1.0;
      final pad = math.max(2.2, boardSize * 0.42);
      final a = proj(-pad, -pad, -0.32);
      final b = proj(n1 + pad, -pad, -0.32);
      final c = proj(n1 + pad, n1 + pad, -0.32);
      final d = proj(-pad, n1 + pad, -0.32);
      _polyPath
        ..reset()
        ..moveTo(a.dx, a.dy)
        ..lineTo(b.dx, b.dy)
        ..lineTo(c.dx, c.dy)
        ..lineTo(d.dx, d.dy)
        ..close();
      _fillPaint.color = quantizeColor(sky.street, bitDepth);
      canvas.drawPath(_polyPath, _fillPaint);
      _strokePaint
        ..color =
            quantizeColor(map.plaza.edge, bitDepth).withValues(alpha: 0.72)
        ..strokeWidth = 1.0;
      canvas.drawPath(_polyPath, _strokePaint);
    }
  }

  static ({
    double cx,
    double bx,
    double by,
    double sx,
    double sz,
    double unit,
    bool faceZ,
    double sign,
  }) _buildingGeometry(WorldBuildingSpec def, int boardSize) {
    final cx = (boardSize - 1) / 2.0;
    final ringRadius = cx + math.max(2.4, boardSize * 0.28);
    final unit = math.max(1.0, boardSize * 0.11);
    final bx = cx + def.fx * ringRadius;
    final by = cx + def.fz * ringRadius;
    final sx = def.sx * boardSize * 0.72;
    final sz = def.sz * boardSize * 0.72;
    final dx = cx - bx;
    final dz = cx - by;
    final faceZ = dz.abs() >= dx.abs();
    final sign = faceZ ? (dz >= 0 ? 1.0 : -1.0) : (dx >= 0 ? 1.0 : -1.0);
    return (
      cx: cx,
      bx: bx,
      by: by,
      sx: sx,
      sz: sz,
      unit: unit,
      faceZ: faceZ,
      sign: sign,
    );
  }

  /// Returns the ground-level 3D doorway anchor on the street apron for [landmark].
  static NoirDoorAnchor landmarkDoorAnchor(
    NoirLandmark landmark,
    int boardSize,
  ) {
    final def = _buildings.firstWhere((b) => b.landmark == landmark.id);
    final g = _buildingGeometry(def, boardSize);
    final x = g.faceZ ? g.bx : g.bx + g.sign * (g.sx * 0.5 + 0.02);
    final z = g.faceZ ? g.by + g.sign * (g.sz * 0.5 + 0.02) : g.by;
    final width = math.min(0.55, (g.faceZ ? g.sx : g.sz) * 0.28);
    return NoirDoorAnchor(
      x: x,
      z: z,
      y: -0.32,
      nx: g.faceZ ? 0.0 : g.sign,
      nz: g.faceZ ? g.sign : 0.0,
      width: width,
      height: g.unit * 0.48,
    );
  }

  /// Returns active steam vent anchors for [board] (`isInBoard: true` when
  /// interior territory holes exist, otherwise the 2 perimeter alley grates).
  static List<NoirSteamVentAnchor> steamVentAnchors(
    Board board,
    int boardSize,
  ) {
    final centers = Board.courtyardCentersFor(board);
    if (centers.isNotEmpty) {
      return [
        for (final c in centers)
          NoirSteamVentAnchor(
            bx: c.x,
            by: c.y,
            groundY: 0.0,
            isInBoard: true,
          ),
      ];
    }
    final n1 = boardSize - 1.0;
    return [
      const NoirSteamVentAnchor(
        bx: -1.45,
        by: -1.45,
        groundY: -0.30,
        isInBoard: false,
      ),
      NoirSteamVentAnchor(
        bx: n1 + 1.45,
        by: n1 + 1.45,
        groundY: -0.30,
        isInBoard: false,
      ),
    ];
  }

  /// Returns unobstructed alley portals originating behind perimeter buildings.
  static List<NoirAlleyPortal> buildingAlleyPortals(int boardSize) {
    final buildings = _buildings;
    if (buildings.isEmpty) return const [];
    final geoms = [
      for (final def in buildings) _buildingGeometry(def, boardSize),
    ];

    bool hitsAnyBuilding(double px, double pz, double pad) {
      for (final gj in geoms) {
        if ((px - gj.bx).abs() <= gj.sx * 0.5 + pad &&
            (pz - gj.by).abs() <= gj.sz * 0.5 + pad) {
          return true;
        }
      }
      return false;
    }

    bool segmentClear(
      double ax,
      double az,
      double bx,
      double bz,
      double pad,
    ) {
      for (int s = 0; s <= 4; s++) {
        final f = s / 4.0;
        if (hitsAnyBuilding(ax + (bx - ax) * f, az + (bz - az) * f, pad)) {
          return false;
        }
      }
      return true;
    }

    List<NoirAlleyPortal> collect({
      required double alleyOff,
      required double pad,
    }) {
      final portals = <NoirAlleyPortal>[];
      for (int i = 0; i < geoms.length; i++) {
        final g = geoms[i];
        for (final sideSign in const [-1.0, 1.0]) {
          final double behindBx;
          final double behindBy;
          final double rearCornerBx;
          final double rearCornerBy;
          final double streetEntryBx;
          final double streetEntryBy;
          if (g.faceZ) {
            behindBx = g.bx + sideSign * g.sx * 0.16;
            behindBy = g.by - g.sign * (g.sz * 0.5 + 0.30);
            rearCornerBx = g.bx + sideSign * (g.sx * 0.5 + alleyOff);
            rearCornerBy = behindBy;
            streetEntryBx = rearCornerBx;
            streetEntryBy = g.by + g.sign * (g.sz * 0.5 + alleyOff);
          } else {
            behindBx = g.bx - g.sign * (g.sx * 0.5 + 0.30);
            behindBy = g.by + sideSign * g.sz * 0.16;
            rearCornerBx = behindBx;
            rearCornerBy = g.by + sideSign * (g.sz * 0.5 + alleyOff);
            streetEntryBx = g.bx + g.sign * (g.sx * 0.5 + alleyOff);
            streetEntryBy = rearCornerBy;
          }

          if (segmentClear(
                  behindBx, behindBy, rearCornerBx, rearCornerBy, pad) &&
              segmentClear(rearCornerBx, rearCornerBy, streetEntryBx,
                  streetEntryBy, pad)) {
            portals.add(NoirAlleyPortal(
              buildingIndex: i,
              buildingBx: g.bx,
              buildingBy: g.by,
              behindBx: behindBx,
              behindBy: behindBy,
              rearCornerBx: rearCornerBx,
              rearCornerBy: rearCornerBy,
              streetEntryBx: streetEntryBx,
              streetEntryBy: streetEntryBy,
            ));
          }
        }
      }
      return portals;
    }

    final primary = collect(alleyOff: 0.34, pad: 0.10);
    if (primary.isNotEmpty) return primary;
    return collect(alleyOff: 0.65, pad: 0.04);
  }

  /// Paints the Undertale/Austerity 1-bit void backdrop with crisp battle box.
  static void paintAusterityBackdrop(
    Canvas canvas,
    Size size, {
    ColorBitDepth bitDepth = ColorBitDepth.full,
    bool paintFill = true,
  }) {
    final map = WorldMapRegistry.forStyle(BoardWorldStyle.austerityIso);
    if (paintFill) {
      _fillPaint.color = quantizeColor(map.sky.top, bitDepth);
      canvas.drawRect(Offset.zero & size, _fillPaint);
    }
    if (size.width > 20 && size.height > 20) {
      _strokePaint
        ..color = quantizeColor(const Color(0xFFFFFFFF), bitDepth)
        ..strokeWidth = 1.5;
      canvas.drawRect(
        Rect.fromLTWH(4, 4, size.width - 8, size.height - 8),
        _strokePaint,
      );
    }
  }
}
