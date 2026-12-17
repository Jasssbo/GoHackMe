import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:go_engine/go_engine.dart';

import 'noir_steam_bums.dart';
import 'stone_pixel_streams.dart';

/// Analytical 3D camera supporting both true perspective (`fov / vz` for Noir
/// City 3D) and 2:1 orthographic isometric projection (for Austerity/Undertale).
class BoardCamera3D {
  final Size size;
  final int boardSize;
  final double azimuth;
  final double elevation;
  final double zoom;
  final bool isOrtho;

  late final double _boardCx;
  late final double _step;
  late final double _dist;
  late final double _camX;
  late final double _camY;
  late final double _camZ;
  late final double _fwdX;
  late final double _fwdY;
  late final double _fwdZ;
  late final double _rightX;
  late final double _rightZ;
  late final double _upX;
  late final double _upY;
  late final double _upZ;
  late final double _cx;
  late final double _cy;
  late final double _orthoScale;
  late final double _fov;

  BoardCamera3D({
    required this.size,
    required this.boardSize,
    required this.azimuth,
    required this.elevation,
    required this.zoom,
    this.isOrtho = false,
  }) {
    final n1 = math.max(1, boardSize - 1).toDouble();
    _boardCx = (boardSize - 1) / 2.0;
    _step = 8.0 / n1;

    final safeZoom = zoom.clamp(0.35, 4.0);
    _dist = (isOrtho ? 11.8 : 12.8) / safeZoom;

    final cosAz = math.cos(azimuth);
    final sinAz = math.sin(azimuth);
    final cosEl = math.cos(elevation);
    final sinEl = math.sin(elevation).clamp(0.1, 1.0);

    final targetY = isOrtho ? -0.10 : 0.25;
    final dirX = cosEl * sinAz;
    final dirY = sinEl;
    final dirZ = cosEl * cosAz;

    _camX = _dist * dirX;
    _camY = targetY + _dist * dirY;
    _camZ = _dist * dirZ;

    _fwdX = -dirX;
    _fwdY = -dirY;
    _fwdZ = -dirZ;

    _rightX = cosAz;
    _rightZ = -sinAz;

    _upX = -sinEl * sinAz;
    _upY = cosEl;
    _upZ = -sinEl * cosAz;

    _cx = size.width * 0.5;
    _cy = size.height * (isOrtho ? 0.46 : 0.58);

    final minDim = math.min(size.width, size.height);
    _orthoScale = minDim * 0.088 * (13.4 / _dist);
    _fov = minDim * 1.12;
  }

  /// World step size per board intersection.
  double get step => _step;

  double get camX => _camX;
  double get camY => _camY;
  double get camZ => _camZ;

  double get fwdX => _fwdX;
  double get fwdY => _fwdY;
  double get fwdZ => _fwdZ;

  double get rightX => _rightX;
  double get rightZ => _rightZ;

  double get upX => _upX;
  double get upY => _upY;
  double get upZ => _upZ;

  double get centerX => _cx;
  double get centerY => _cy;

  double get fov => _fov;
  double get orthoScale => _orthoScale;

  /// Exact camera-space forward distance `vz` (larger = farther from camera)
  /// used to sort one unified 3D painter's-algorithm [DrawQueueItem] queue.
  double cameraZ(double bx, double by, double y) {
    final wx = (bx - _boardCx) * _step;
    final wy = y * _step;
    final wz = (by - _boardCx) * _step;
    return (wx - _camX) * _fwdX +
        (wy - _camY) * _fwdY +
        (wz - _camZ) * _fwdZ;
  }

  /// True when the face at board-space `(bx, by, y)` with outward unit normal
  /// `(nx, ny, nz)` faces the camera.
  bool isFaceVisible(
    double nx,
    double ny,
    double nz,
    double bx,
    double by,
    double y,
  ) {
    if (isOrtho) {
      return nx * -_fwdX + ny * -_fwdY + nz * -_fwdZ > 0;
    }
    final wx = (bx - _boardCx) * _step;
    final wy = y * _step;
    final wz = (by - _boardCx) * _step;
    return nx * (_camX - wx) + ny * (_camY - wy) + nz * (_camZ - wz) > 0;
  }

  /// Projects board-space `(bx, by, y)` (where `y` is vertical height above the
  /// board surface in grid units) into screen pixel coordinates.
  Offset project(double bx, double by, double y, {double snap = 1.0}) {
    final wx = (bx - _boardCx) * _step;
    final wy = y * _step;
    final wz = (by - _boardCx) * _step;

    final rx = wx - _camX;
    final ry = wy - _camY;
    final rz = wz - _camZ;

    final vx = rx * _rightX + rz * _rightZ;
    final vy = rx * _upX + ry * _upY + rz * _upZ;

    final double s;
    if (isOrtho) {
      s = _orthoScale;
    } else {
      final vz = rx * _fwdX + ry * _fwdY + rz * _fwdZ;
      final safeVz = vz < 0.35 ? 0.35 : vz;
      s = _fov / safeVz;
    }

    final rawX = _cx + vx * s;
    final rawY = _cy - vy * s;
    if (snap <= 1.0) return Offset(rawX, rawY);
    return Offset(
      (rawX / snap).round() * snap,
      (rawY / snap).round() * snap,
    );
  }

  /// Returns screen pixels per 1.0 board-grid unit at `(bx, by, y)`.
  double scaleAt(double bx, double by, double y) {
    if (isOrtho) return _orthoScale * _step;
    final wx = (bx - _boardCx) * _step;
    final wy = y * _step;
    final wz = (by - _boardCx) * _step;
    final vz = (wx - _camX) * _fwdX +
        (wy - _camY) * _fwdY +
        (wz - _camZ) * _fwdZ;
    final safeVz = vz < 0.35 ? 0.35 : vz;
    return (_fov / safeVz) * _step;
  }

  /// Camera-space painter's depth centered at 0: negative is far/back,
  /// positive is near/foreground.
  double depthOf(double bx, double by) {
    final wx = (bx - _boardCx) * _step;
    final wz = (by - _boardCx) * _step;
    final vz = (wx - _camX) * _fwdX -
        _camY * _fwdY +
        (wz - _camZ) * _fwdZ;
    return (_dist - vz) / _step;
  }

  /// Converts a board depth value from [depthOf] back to exact camera `vz`.
  double cameraZFromDepth(double depth) => _dist - depth * _step;

  /// Intersects a screen [tap] ray with the `y = 0` board plane and returns the
  /// nearest valid intersection if within `0.48` grid units.
  Position? hitTest(Offset tap) {
    if (size.width <= 0 || size.height <= 0) return null;
    final ndcX = tap.dx - _cx;
    final ndcY = _cy - tap.dy;

    final double origX;
    final double origY;
    final double origZ;
    final double rayX;
    final double rayY;
    final double rayZ;

    if (isOrtho) {
      if (_orthoScale <= 1e-6) return null;
      final ox = ndcX / _orthoScale;
      final oy = ndcY / _orthoScale;
      origX = _camX + _rightX * ox + _upX * oy;
      origY = _camY + _upY * oy;
      origZ = _camZ + _rightZ * ox + _upZ * oy;
      rayX = _fwdX;
      rayY = _fwdY;
      rayZ = _fwdZ;
    } else {
      if (_fov <= 1e-6) return null;
      final dx = ndcX / _fov;
      final dy = ndcY / _fov;
      origX = _camX;
      origY = _camY;
      origZ = _camZ;
      rayX = _rightX * dx + _upX * dy + _fwdX;
      rayY = _upY * dy + _fwdY;
      rayZ = _rightZ * dx + _upZ * dy + _fwdZ;
    }

    if (rayY.abs() < 1e-5) return null;
    final t = -origY / rayY;
    if (t <= 0) return null;

    final hx = origX + rayX * t;
    final hz = origZ + rayZ * t;
    final bx = _boardCx + hx / _step;
    final by = _boardCx + hz / _step;

    final ix = bx.round();
    final iy = by.round();
    if (ix < 0 || ix >= boardSize || iy < 0 || iy >= boardSize) return null;
    final dx = bx - ix;
    final dy = by - iy;
    if (dx * dx + dy * dy > 0.48 * 0.48) return null;
    return Position(ix, iy);
  }
}

/// Normalized depth-sorted 3D draw command for unified painter's order.
class DrawQueueItem {
  final double z;
  final void Function() draw;

  const DrawQueueItem(this.z, this.draw);
}

/// Concentric 3D board surface wave spawned on stone landing or capture.
class BoardRipple {
  final double x;
  final double y;
  double age;
  final double amp;

  BoardRipple(this.x, this.y, this.age, this.amp);
}

/// Expanding wireframe capture ring emitted when enemy stones are captured.
class CaptureDissolveRing {
  final Position pos;
  final StoneColor color;
  double age;

  CaptureDissolveRing(this.pos, this.color, this.age);
}

/// Expanding pulse halo emitted periodically from board star points.
class HubPulseRing {
  final Position pos;
  double age;

  HubPulseRing(this.pos, this.age);
}

/// Short-lived micro texture glitch artifact rendered over the board canvas.
class TextureGlitchPatch {
  /// 0 = displaced macro rect, 1 = scanline tear, 2 = chromatic tint block.
  final int kind;
  final double xFrac;
  final double yFrac;
  final double wPx;
  final double hPx;
  final double dxPx;
  final int colorIdx;
  double ttl;

  TextureGlitchPatch(
    this.kind,
    this.xFrac,
    this.yFrac,
    this.wPx,
    this.hPx,
    this.dxPx,
    this.colorIdx,
    this.ttl,
  );
}

/// Holds real-time board kinetic state: parabolic stone drop-ins, undulating
/// tile ripples, capture dissolve rings, hub rings, and micro texture glitches.
class BoardSceneDynamics extends ChangeNotifier {
  double simTime = 0.0;

  final List<BoardRipple> ripples = [];
  final Map<Position, double> stoneDrops = {};
  final List<CaptureDissolveRing> dissolveRings = [];
  final List<HubPulseRing> hubRings = [];
  final List<TextureGlitchPatch> glitchPatches = [];
  final NoirSteamBumsController steamBums = NoirSteamBumsController();

  /// Stones of an eliminated player dissolving into streaming pixels.
  final StonePixelStreamController pixelStreams = StonePixelStreamController();

  final _rng = math.Random();
  double _glitchSpawnTimer = 6.5;
  double _hubPulseTimer = 1.6;

  /// True when any vertical ripple wave is displacing board tiles.
  bool get hasActiveRipples => ripples.isNotEmpty;

  /// Periodic triangle wave `[0..1]` for star-point beacon glow.
  double get starPulseTriangle =>
      0.5 + 0.5 * math.sin(simTime * (2.0 * math.pi / 1.8));

  /// Normalized `[0..1)` cycle phase.
  double get starPhase => (simTime / 1.8) % 1.0;

  /// Gentle pulse `[0..1]` for the active turn border and stones.
  double get activeTurnPulse =>
      0.5 + 0.5 * math.sin(simTime * (2.0 * math.pi / 1.4));

  /// Registers a stone placement at [pos] starting its parabolic drop from height.
  void onStonePlaced(Position pos) {
    stoneDrops[pos] = 0.0;
  }

  /// Registers a capture at [pos] of [color], emitting a dissolve ring & ripple.
  void onStoneCaptured(Position pos, StoneColor color) {
    stoneDrops.remove(pos);
    dissolveRings.add(CaptureDissolveRing(pos, color, 0.0));
    spawnRipple(pos.x.toDouble(), pos.y.toDouble(), amp: 0.14);
  }

  /// Registers stones purged from the board when their owner was
  /// eliminated: they dissolve into pixels instead of a capture ring.
  void onStonesPurged(Map<Position, StoneColor> purged) {
    for (final pos in purged.keys) {
      stoneDrops.remove(pos);
    }
    pixelStreams.spawn(purged);
  }

  /// Triggers an expanding ripple wave centered at `(x, y)`.
  void spawnRipple(double x, double y, {double amp = 0.11}) {
    ripples.add(BoardRipple(x, y, 0.0, amp));
    if (ripples.length > 12) {
      ripples.removeAt(0);
    }
  }

  /// Advances all active animations by [dt] seconds and notifies painters.
  void step(
    double dt, {
    required bool enableGlitches,
    required Set<Position> starPoints,
    Board? board,
    int? boardSize,
    bool enableCityBums = false,
    double cameraAzimuth = 0.64,
  }) {
    final safeDt = dt.clamp(0.0, 0.05);
    simTime += safeDt;

    if (stoneDrops.isNotEmpty) {
      final completed = <Position>[];
      for (final entry in stoneDrops.entries) {
        final next = entry.value + safeDt / 0.22;
        if (next >= 1.0) {
          completed.add(entry.key);
        } else {
          stoneDrops[entry.key] = next;
        }
      }
      for (final pos in completed) {
        stoneDrops.remove(pos);
        spawnRipple(pos.x.toDouble(), pos.y.toDouble(), amp: 0.10);
      }
    }

    for (int i = ripples.length - 1; i >= 0; i--) {
      ripples[i].age += safeDt;
      if (ripples[i].age > 2.2) {
        ripples.removeAt(i);
      }
    }

    for (int i = dissolveRings.length - 1; i >= 0; i--) {
      dissolveRings[i].age += safeDt;
      if (dissolveRings[i].age > 0.8) {
        dissolveRings.removeAt(i);
      }
    }

    pixelStreams.step(safeDt);

    for (int i = hubRings.length - 1; i >= 0; i--) {
      hubRings[i].age += safeDt;
      if (hubRings[i].age > 2.5) {
        hubRings.removeAt(i);
      }
    }

    _hubPulseTimer -= safeDt;
    if (_hubPulseTimer <= 0) {
      _hubPulseTimer = 3.4;
      for (final sp in starPoints) {
        if ((sp.x == 2 && sp.y == 2) ||
            (sp.x >= 6 && sp.y >= 6 && sp.x == sp.y)) {
          hubRings.add(HubPulseRing(sp, 0.0));
        }
      }
      if (hubRings.isEmpty && starPoints.isNotEmpty) {
        hubRings.add(HubPulseRing(starPoints.first, 0.0));
      }
      while (hubRings.length > 10) {
        hubRings.removeAt(0);
      }
    }

    if (enableGlitches) {
      for (int i = glitchPatches.length - 1; i >= 0; i--) {
        glitchPatches[i].ttl -= safeDt;
        if (glitchPatches[i].ttl <= 0) {
          glitchPatches.removeAt(i);
        }
      }
      _glitchSpawnTimer -= safeDt;
      if (_glitchSpawnTimer <= 0) {
        _glitchSpawnTimer = 7.5 + _rng.nextDouble() * 11.0;
        if (glitchPatches.length < 2) {
          final roll = _rng.nextDouble();
          if (roll < 0.50) {
            glitchPatches.add(TextureGlitchPatch(
              0,
              0.15 + _rng.nextDouble() * 0.70,
              0.15 + _rng.nextDouble() * 0.70,
              10.0 + _rng.nextInt(16),
              4.0 + _rng.nextInt(8),
              (_rng.nextBool() ? -1.0 : 1.0) * (4.0 + _rng.nextInt(8)),
              _rng.nextInt(3),
              0.07 + _rng.nextDouble() * 0.12,
            ));
          } else if (roll < 0.84) {
            glitchPatches.add(TextureGlitchPatch(
              1,
              0.12 + _rng.nextDouble() * 0.65,
              0.15 + _rng.nextDouble() * 0.70,
              24.0 + _rng.nextInt(38),
              1.5,
              (_rng.nextBool() ? -1.0 : 1.0) * (3.0 + _rng.nextInt(6)),
              _rng.nextInt(3),
              0.06 + _rng.nextDouble() * 0.10,
            ));
          } else {
            glitchPatches.add(TextureGlitchPatch(
              2,
              0.15 + _rng.nextDouble() * 0.70,
              0.15 + _rng.nextDouble() * 0.70,
              8.0 + _rng.nextInt(10),
              2.5 + _rng.nextInt(4),
              0.0,
              _rng.nextInt(3),
              0.07 + _rng.nextDouble() * 0.08,
            ));
          }
        }
      }
    } else if (glitchPatches.isNotEmpty) {
      glitchPatches.clear();
    }

    if (board != null && boardSize != null) {
      steamBums.step(
        safeDt,
        board: board,
        boardSize: boardSize,
        enabled: enableCityBums,
        cameraAzimuth: cameraAzimuth,
      );
    } else if (!enableCityBums && steamBums.bums.isNotEmpty) {
      steamBums.clear();
    }

    notifyListeners();
  }

  /// Clears all transient animations when entering static `powerSave` mode.
  void clearTransients() {
    stoneDrops.clear();
    ripples.clear();
    dissolveRings.clear();
    hubRings.clear();
    glitchPatches.clear();
    steamBums.clear();
    pixelStreams.clear();
  }

  /// Vertical drop-in offset `(0.0..1.4)` for a newly placed stone at [pos].
  double dropOffsetOf(Position pos) {
    final t = stoneDrops[pos];
    if (t == null || t >= 1.0) return 0.0;
    final inv = 1.0 - t;
    return inv * inv * 1.4;
  }

  /// Vertical tile surface displacement (negative = downward wave dip) at `(x, y)`.
  double nodeElevation(double x, double y) {
    if (ripples.isEmpty) return 0.0;
    var elev = 0.0;
    for (final rp in ripples) {
      final dx = x - rp.x;
      final dy = y - rp.y;
      final d = math.sqrt(dx * dx + dy * dy);
      final waveFront = rp.age * 5.2;
      final diff = d - waveFront;
      final env = math.exp(-diff * diff * 0.65) * math.exp(-rp.age * 1.35);
      elev -= env * rp.amp;
    }
    return elev;
  }
}
