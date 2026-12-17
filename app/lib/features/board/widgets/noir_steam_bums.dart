import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:go_engine/go_engine.dart';

import 'board_environment_events.dart';
import 'board_scene_dynamics.dart';
import 'noir_bum_painter.dart';
import 'noir_bum_routing.dart';
import 'noir_city_environment.dart';

enum BumPhase { arriving, resting, leaving }

enum BumActivity { standWarmHands, sit, sleep }

/// Individual ambient stickman drifter emerging from behind buildings to warm
/// up, sit, or curl up sleeping beside active steam vents.
class NoirSteamBum {
  final int id;
  final int variant;
  final double walkSpeed;
  final NoirSteamVentAnchor vent;
  final Position? adjacentCell;
  final double spotBx;
  final double spotBy;
  final double spotZ;
  final List<(BumActivity, double)> activities;

  BumPhase phase;
  int stageIndex = 0;
  double stageElapsed = 0.0;
  double startledTimer = 0.0;
  double travelDist = 0.0;
  double simAge = 0.0;
  bool isFinished = false;

  List<BoardPathPoint> _waypoints;
  List<double> _cumDist;
  double _totalDist;

  NoirSteamBum._({
    required this.id,
    required this.variant,
    required this.walkSpeed,
    required this.vent,
    required this.adjacentCell,
    required this.spotBx,
    required this.spotBy,
    required this.spotZ,
    required this.activities,
    required this.phase,
    required List<BoardPathPoint> waypoints,
  })  : _waypoints = waypoints,
        _cumDist = _buildCumDist(waypoints),
        _totalDist = 0.001 {
    _totalDist = math.max(0.001, _cumDist.last);
  }

  static List<double> _buildCumDist(List<BoardPathPoint> pts) {
    final cum = List<double>.filled(pts.length, 0.0);
    var acc = 0.0;
    for (int i = 1; i < pts.length; i++) {
      final a = pts[i - 1];
      final b = pts[i];
      acc += math.sqrt(
        (b.x - a.x) * (b.x - a.x) +
            (b.y - a.y) * (b.y - a.y) +
            (b.z - a.z) * (b.z - a.z),
      );
      cum[i] = acc;
    }
    return cum;
  }

  void _setRoute(List<BoardPathPoint> waypoints) {
    _waypoints = waypoints;
    _cumDist = _buildCumDist(waypoints);
    _totalDist = math.max(0.001, _cumDist.last);
    travelDist = 0.0;
  }

  BumActivity get currentActivity =>
      activities[stageIndex.clamp(0, activities.length - 1)].$1;

  List<BoardPathPoint> get activeWaypoints => List.unmodifiable(_waypoints);

  double get alpha {
    if (phase == BumPhase.arriving) {
      return (travelDist / 0.42).clamp(0.0, 1.0);
    }
    if (phase == BumPhase.leaving) {
      return ((_totalDist - travelDist) / 0.42).clamp(0.0, 1.0);
    }
    return 1.0;
  }

  NoirBumSampledPose samplePose(Board? liveBoard, int boardSize) {
    if (phase == BumPhase.resting) {
      return (
        bx: spotBx,
        by: spotBy,
        groundZ: spotZ,
        hopZ: 0.0,
        lookBx: vent.bx,
        lookBy: vent.by,
        isHopping: false,
      );
    }
    final d = travelDist.clamp(0.0, _totalDist);
    int seg = 0;
    while (seg < _cumDist.length - 2 && _cumDist[seg + 1] < d) {
      seg++;
    }
    final a = _waypoints[seg];
    final b = _waypoints[seg + 1];
    final segLen = math.max(0.0001, _cumDist[seg + 1] - _cumDist[seg]);
    final frac = ((d - _cumDist[seg]) / segLen).clamp(0.0, 1.0);
    final bx = a.x + (b.x - a.x) * frac;
    final by = a.y + (b.y - a.y) * frac;
    final groundZ = a.z + (b.z - a.z) * frac;

    var hopZ = 0.0;
    var isHopping = false;
    if (a.isVault || b.isVault) {
      hopZ = 0.34 * ((a.isVault && b.isVault) ? 1.0 : math.sin(frac * math.pi));
      isHopping = hopZ > 0.06;
    }
    if (liveBoard != null &&
        groundZ > -0.15 &&
        bx >= -0.3 &&
        bx <= boardSize - 0.7 &&
        by >= -0.3 &&
        by <= boardSize - 0.7) {
      final gx = bx.round().clamp(0, boardSize - 1);
      final gy = by.round().clamp(0, boardSize - 1);
      if (liveBoard.stones.containsKey(Position(gx, gy))) {
        if (hopZ < 0.30) hopZ = 0.30;
        isHopping = true;
      }
    }

    final dx = b.x - a.x;
    final dy = b.y - a.y;
    final len = math.sqrt(dx * dx + dy * dy);
    return (
      bx: bx,
      by: by,
      groundZ: groundZ,
      hopZ: hopZ,
      lookBx: len > 0.001 ? bx + (dx / len) * 0.25 : vent.bx,
      lookBy: len > 0.001 ? by + (dy / len) * 0.25 : vent.by,
      isHopping: isHopping,
    );
  }
}

/// Manages up to 3 concurrent Noir City drifters visiting active steam vents.
class NoirSteamBumsController {
  static const int maxBums = 3;

  final List<NoirSteamBum> bums = [];
  final math.Random _rng;

  int _nextId = 1;
  double _spawnCooldown = 0.9;
  int _trackedBoardSize = -1;

  NoirSteamBumsController({math.Random? rng}) : _rng = rng ?? math.Random();

  void clear() {
    bums.clear();
    _spawnCooldown = 0.9;
  }

  /// Advances active bums, handles stone-startled departures, and spawns new
  /// drifters from behind perimeter buildings when [enabled].
  void step(
    double dt, {
    required Board board,
    required int boardSize,
    required bool enabled,
    double cameraAzimuth = 0.64,
  }) {
    if (!enabled || boardSize != _trackedBoardSize) {
      clear();
      _trackedBoardSize = boardSize;
      if (!enabled) return;
    }
    final safeDt = dt.clamp(0.0, 0.05);
    if (safeDt <= 0.0) return;

    for (final bum in bums) {
      bum.simAge += safeDt;
      if (bum.startledTimer > 0.0) {
        bum.startledTimer = math.max(0.0, bum.startledTimer - safeDt);
      }

      switch (bum.phase) {
        case BumPhase.arriving:
          bum.travelDist += bum.walkSpeed * safeDt;
          if (bum.travelDist >= bum._totalDist) {
            bum.phase = BumPhase.resting;
            bum.stageIndex = 0;
            bum.stageElapsed = 0.0;
          }
        case BumPhase.resting:
          if (bum.adjacentCell != null &&
              board.stones.containsKey(bum.adjacentCell!)) {
            bum.startledTimer = 0.65;
            _beginLeaving(bum, board, boardSize, cameraAzimuth);
            break;
          }
          bum.stageElapsed += safeDt;
          final stageDur = bum.activities[bum.stageIndex].$2;
          if (bum.stageElapsed >= stageDur) {
            if (bum.stageIndex + 1 < bum.activities.length) {
              bum.stageIndex++;
              bum.stageElapsed = 0.0;
            } else {
              _beginLeaving(bum, board, boardSize, cameraAzimuth);
            }
          }
        case BumPhase.leaving:
          bum.travelDist += bum.walkSpeed * safeDt;
          if (bum.travelDist >= bum._totalDist) {
            bum.isFinished = true;
          }
      }
    }

    bums.removeWhere((b) => b.isFinished);

    _spawnCooldown -= safeDt;
    if (_spawnCooldown <= 0.0 && bums.length < maxBums) {
      final spawned = _trySpawn(board, boardSize, cameraAzimuth);
      if (spawned) {
        _spawnCooldown = bums.length < 2
            ? (2.0 + _rng.nextDouble() * 1.6)
            : (2.5 + _rng.nextDouble() * 3.0);
      } else {
        _spawnCooldown = 1.5;
      }
    }
  }

  void _beginLeaving(
    NoirSteamBum bum,
    Board board,
    int boardSize,
    double cameraAzimuth,
  ) {
    final portals = NoirCityEnvironment.buildingAlleyPortals(boardSize);
    if (portals.isEmpty) {
      bum.isFinished = true;
      return;
    }
    final exitPortal = _pickPortal(portals, boardSize, cameraAzimuth);
    final route = NoirBumRouting.buildExitRoute(
      vent: bum.vent,
      adjacentCell: bum.adjacentCell,
      spotBx: bum.spotBx,
      spotBy: bum.spotBy,
      board: board,
      boardSize: boardSize,
      portal: exitPortal,
      rng: _rng,
    );
    bum.phase = BumPhase.leaving;
    bum._setRoute(route);
  }

  NoirAlleyPortal _pickPortal(
    List<NoirAlleyPortal> portals,
    int boardSize,
    double cameraAzimuth,
  ) {
    final cx = (boardSize - 1) / 2.0;
    final sinAz = math.sin(cameraAzimuth);
    final cosAz = math.cos(cameraAzimuth);
    final backPortals = portals.where((p) {
      final rz = (p.buildingBx - cx) * sinAz + (p.buildingBy - cx) * cosAz;
      return rz <= cx * 0.60;
    }).toList(growable: false);
    final pool = backPortals.isNotEmpty ? backPortals : portals;
    return pool[_rng.nextInt(pool.length)];
  }

  bool _trySpawn(Board board, int boardSize, double cameraAzimuth) {
    final vents = NoirCityEnvironment.steamVentAnchors(board, boardSize);
    final portals = NoirCityEnvironment.buildingAlleyPortals(boardSize);
    if (vents.isEmpty || portals.isEmpty) return false;

    final ventOrder = List<NoirSteamVentAnchor>.of(vents)..shuffle(_rng);
    final claimedCells = {
      for (final b in bums)
        if (b.adjacentCell != null) b.adjacentCell!,
    };
    final claimedSpots = [
      for (final b in bums) (bx: b.spotBx, by: b.spotBy),
    ];
    for (final vent in ventOrder) {
      final spot = NoirBumRouting.pickHangoutSpot(
        vent: vent,
        board: board,
        boardSize: boardSize,
        claimedCells: claimedCells,
        claimedSpots: claimedSpots,
        rng: _rng,
      );
      if (spot == null) continue;
      final portal = _pickPortal(portals, boardSize, cameraAzimuth);
      final route = NoirBumRouting.buildEntryRoute(
        vent: vent,
        spot: spot,
        board: board,
        boardSize: boardSize,
        portal: portal,
        rng: _rng,
      );
      final bum = NoirSteamBum._(
        id: _nextId++,
        variant: _rng.nextInt(3),
        walkSpeed: 1.75 + _rng.nextDouble() * 0.50,
        vent: vent,
        adjacentCell: spot.cell,
        spotBx: spot.bx,
        spotBy: spot.by,
        spotZ: vent.groundY,
        activities: _pickSchedule(),
        phase: BumPhase.arriving,
        waypoints: route,
      );
      bums.add(bum);
      return true;
    }
    return false;
  }

  List<(BumActivity, double)> _pickSchedule() {
    final activeActs = <BumActivity>{
      for (final b in bums) b.currentActivity,
    };
    final missing = BumActivity.values
        .where((a) => !activeActs.contains(a))
        .toList(growable: false);
    final primary = missing.isNotEmpty
        ? missing[_rng.nextInt(missing.length)]
        : BumActivity.values[_rng.nextInt(BumActivity.values.length)];

    if (primary == BumActivity.sleep) {
      return [(BumActivity.sleep, 9.0 + _rng.nextDouble() * 5.0)];
    }
    if (_rng.nextBool()) {
      final second = primary == BumActivity.standWarmHands
          ? (_rng.nextBool() ? BumActivity.sit : BumActivity.sleep)
          : BumActivity.sleep;
      return [
        (primary, 4.5 + _rng.nextDouble() * 2.5),
        (second, 5.5 + _rng.nextDouble() * 3.5),
      ];
    }
    return [(primary, 8.0 + _rng.nextDouble() * 5.0)];
  }

  /// Enqueues each visible bum into [queue] for unified 3D painter's sorting.
  void queueBums(
    List<DrawQueueItem> queue,
    Canvas canvas, {
    required BoardCamera3D cam,
    required BoardEventRenderContext ctx,
  }) {
    for (final bum in bums) {
      final a = bum.alpha;
      if (a <= 0.01) continue;
      final pose = bum.samplePose(ctx.board, ctx.boardSize);
      final zBum = cam.cameraZ(pose.bx, pose.by, pose.groundZ + 0.08) - 0.045;
      queue.add(DrawQueueItem(zBum, () {
        NoirBumPainter.paintBum(canvas, cam, ctx, bum, pose, a);
      }));
    }
  }
}
