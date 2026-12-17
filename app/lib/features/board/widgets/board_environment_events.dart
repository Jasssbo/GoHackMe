import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:go_engine/go_engine.dart';

import '../../../core/graphics/graphics_settings_provider.dart';
import 'noir_city_environment.dart';

/// Live board and camera metrics passed to ambient environment events on each paint.
class BoardEventRenderContext {
  final Board board;
  final int boardSize;
  final double scale;
  final double azimuth;
  final double elevation;
  final ColorBitDepth bitDepth;
  final BoardProjectFn proj;
  final BoardDepthFn depthOf;

  const BoardEventRenderContext({
    required this.board,
    required this.boardSize,
    required this.scale,
    required this.azimuth,
    required this.elevation,
    required this.bitDepth,
    required this.proj,
    required this.depthOf,
  });
}

/// Extensible base contract for ambient environment vignettes that step onto
/// the Go board and interact with live board geometry and stones.
abstract class BoardEnvironmentEvent {
  /// Total playback duration for one vignette cycle.
  Duration get duration;

  /// Map of landmark door IDs (`'home'`, `'cafe'`, …) to open fraction `[0..1]`.
  Map<String, double> doorOpenAmountsAt(double progress);

  /// Camera-space depth `rz` of the actor at normalized [progress] `[0..1]`,
  /// used to interleave behind and in front of 3D Go stones.
  double depthAt(double progress, BoardDepthFn depthOf);

  /// Renders the event actor and any ASCII cues into [canvas].
  void paint(Canvas canvas, BoardEventRenderContext ctx, double progress);
}

/// A 3D waypoint along a board-traversing route.
///
/// Coordinates match [BoardProjectFn]: `(x, y)` spans intersections `0..n-1`
/// (extending onto the surrounding street apron), while `z` is vertical height
/// above the board plaza (`-0.30` on street apron, `0.0` on board surface).
class BoardPathPoint {
  final double x;
  final double y;
  final double z;
  final bool isVault;

  const BoardPathPoint(
    this.x,
    this.y,
    this.z, {
    this.isVault = false,
  });
}

/// Computes a stone-aware route from [startDoor] across the Go board to [endDoor].
///
/// Open intersections carry base cost ~`1.0` while intersections occupied by
/// stones carry cost `10.0`, so the walker weaves around placed stones whenever
/// an open path exists and marks `isVault = true` only when forced over a wall.
List<BoardPathPoint> buildStoneAwareBoardRoute({
  required Board board,
  required int boardSize,
  required NoirDoorAnchor startDoor,
  required NoirDoorAnchor endDoor,
  math.Random? rng,
}) {
  final rand = rng ?? math.Random(0);
  final total = boardSize * boardSize;
  final startCell = Position(
    startDoor.x.round().clamp(0, boardSize - 1),
    startDoor.z.round().clamp(0, boardSize - 1),
  );
  final endCell = Position(
    endDoor.x.round().clamp(0, boardSize - 1),
    endDoor.z.round().clamp(0, boardSize - 1),
  );

  int indexOf(int x, int y) => y * boardSize + x;

  final dist = List<double>.filled(total, double.infinity);
  final prev = List<int>.filled(total, -1);
  final visited = List<bool>.filled(total, false);
  final jitter = List<double>.generate(
    total,
    (_) => rand.nextDouble() * 0.35,
    growable: false,
  );

  final startIdx = indexOf(startCell.x, startCell.y);
  final goalIdx = indexOf(endCell.x, endCell.y);
  dist[startIdx] = 0.0;

  for (int iter = 0; iter < total; iter++) {
    int u = -1;
    var best = double.infinity;
    for (int i = 0; i < total; i++) {
      if (!visited[i] && dist[i] < best) {
        best = dist[i];
        u = i;
      }
    }
    if (u == -1 || u == goalIdx) break;
    visited[u] = true;

    final ux = u % boardSize;
    final uy = u ~/ boardSize;

    for (int dx = -1; dx <= 1; dx++) {
      for (int dy = -1; dy <= 1; dy++) {
        if (dx == 0 && dy == 0) continue;
        final vx = ux + dx;
        final vy = uy + dy;
        if (vx < 0 || vx >= boardSize || vy < 0 || vy >= boardSize) continue;
        final targetCell = Position(vx, vy);
        if (board.isHole(targetCell)) continue;

        final isDiag = dx != 0 && dy != 0;
        if (isDiag) {
          final p1 = Position(ux + dx, uy);
          final p2 = Position(ux, uy + dy);
          final c1 = board.isHole(p1) || board.stones.containsKey(p1);
          final c2 = board.isHole(p2) || board.stones.containsKey(p2);
          if (c1 || c2) continue;
        }

        final v = indexOf(vx, vy);
        if (visited[v]) continue;
        final occupied = board.stones.containsKey(targetCell);
        final cellCost = (occupied ? 10.0 : 1.0) + jitter[v];
        final stepCost = isDiag ? cellCost * math.sqrt2 : cellCost;
        final alt = dist[u] + stepCost;
        if (alt < dist[v]) {
          dist[v] = alt;
          prev[v] = u;
        }
      }
    }
  }

  final gridPath = <Position>[];
  var cur = goalIdx;
  while (cur != -1) {
    gridPath.add(Position(cur % boardSize, cur ~/ boardSize));
    if (cur == startIdx) break;
    cur = prev[cur];
  }
  if (gridPath.isEmpty || gridPath.last != startCell) {
    gridPath
      ..clear()
      ..add(startCell);
    if (endCell != startCell) {
      gridPath.add(endCell);
    }
  }
  final orderedCells = gridPath.reversed.toList(growable: false);

  final waypoints = <BoardPathPoint>[
    BoardPathPoint(
      startDoor.x - startDoor.nx * 0.22,
      startDoor.z - startDoor.nz * 0.22,
      -0.30,
    ),
    BoardPathPoint(
      startDoor.x + startDoor.nx * 0.30,
      startDoor.z + startDoor.nz * 0.30,
      -0.30,
    ),
    BoardPathPoint(
      startCell.x - startDoor.nx * 0.52,
      startCell.y - startDoor.nz * 0.52,
      -0.30,
    ),
    for (final cell in orderedCells)
      BoardPathPoint(
        cell.x.toDouble(),
        cell.y.toDouble(),
        0.0,
        isVault: board.stones.containsKey(cell),
      ),
    BoardPathPoint(
      endCell.x - endDoor.nx * 0.52,
      endCell.y - endDoor.nz * 0.52,
      -0.30,
    ),
    BoardPathPoint(
      endDoor.x + endDoor.nx * 0.30,
      endDoor.z + endDoor.nz * 0.30,
      -0.30,
    ),
    BoardPathPoint(
      endDoor.x - endDoor.nx * 0.22,
      endDoor.z - endDoor.nz * 0.22,
      -0.30,
    ),
  ];

  return waypoints;
}

class _SampledPose {
  final double x;
  final double y;
  final double zGround;
  final double hopZ;
  final double tx;
  final double ty;
  final bool isHopping;

  const _SampledPose({
    required this.x,
    required this.y,
    required this.zGround,
    required this.hopZ,
    required this.tx,
    required this.ty,
    required this.isHopping,
  });
}

/// Noir City vignette: a tiny chalk-and-ASCII stickman slips out of the HOME
/// door, sprints across the Go plaza weaving around or vaulting stones, and
/// ducks into the CAFE door.
class NoirHomeToCafeEvent extends BoardEnvironmentEvent {
  final List<BoardPathPoint> waypoints;
  final List<double> _cumDist;
  final double _totalDist;
  final int _boardSize;
  @override
  final Duration duration;

  final Map<String, double> _doorMap = <String, double>{
    'home': 0.0,
    'cafe': 0.0,
  };

  NoirHomeToCafeEvent._({
    required this.waypoints,
    required List<double> cumDist,
    required double totalDist,
    required int boardSize,
    required this.duration,
  })  : _cumDist = cumDist,
        _totalDist = totalDist,
        _boardSize = boardSize;

  /// Builds a stone-aware [NoirHomeToCafeEvent] from current [board] state.
  factory NoirHomeToCafeEvent.spawn({
    required Board board,
    required int boardSize,
    math.Random? rng,
  }) {
    final homeDoor =
        NoirCityEnvironment.landmarkDoorAnchor(NoirLandmark.home, boardSize);
    final cafeDoor =
        NoirCityEnvironment.landmarkDoorAnchor(NoirLandmark.cafe, boardSize);
    final waypoints = buildStoneAwareBoardRoute(
      board: board,
      boardSize: boardSize,
      startDoor: homeDoor,
      endDoor: cafeDoor,
      rng: rng,
    );

    final cumDist = List<double>.filled(waypoints.length, 0.0);
    var acc = 0.0;
    for (int i = 1; i < waypoints.length; i++) {
      final a = waypoints[i - 1];
      final b = waypoints[i];
      acc += math.sqrt(
        (b.x - a.x) * (b.x - a.x) +
            (b.y - a.y) * (b.y - a.y) +
            (b.z - a.z) * (b.z - a.z),
      );
      cumDist[i] = acc;
    }

    return NoirHomeToCafeEvent._(
      waypoints: waypoints,
      cumDist: cumDist,
      totalDist: math.max(0.001, acc),
      boardSize: boardSize,
      duration: Duration(milliseconds: 6200 + boardSize * 120),
    );
  }

  static final Paint _outlinePaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  static final Paint _inkPaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.round
    ..strokeJoin = StrokeJoin.round;

  static final Paint _fillPaint = Paint()..style = PaintingStyle.fill;
  static final Map<String, TextPainter> _asciiCache = {};

  static double _doorWindow(
    double t, {
    required double openStart,
    required double holdStart,
    required double holdEnd,
    required double closeEnd,
  }) {
    if (t <= openStart || t >= closeEnd) return 0.0;
    if (t < holdStart) {
      return ((t - openStart) / (holdStart - openStart)).clamp(0.0, 1.0);
    }
    if (t <= holdEnd) return 1.0;
    return (1.0 - (t - holdEnd) / (closeEnd - holdEnd)).clamp(0.0, 1.0);
  }

  @override
  Map<String, double> doorOpenAmountsAt(double progress) {
    final t = progress.clamp(0.0, 1.0);
    final home = _doorWindow(
      t,
      openStart: 0.00,
      holdStart: 0.06,
      holdEnd: 0.11,
      closeEnd: 0.18,
    );
    final cafe = _doorWindow(
      t,
      openStart: 0.80,
      holdStart: 0.88,
      holdEnd: 0.94,
      closeEnd: 1.00,
    );
    if (home == 0.0 && cafe == 0.0) return const <String, double>{};
    _doorMap[NoirLandmark.home.id] = home;
    _doorMap[NoirLandmark.cafe.id] = cafe;
    return _doorMap;
  }

  _SampledPose _sample(double progress, Board? liveBoard) {
    final moveT = ((progress - 0.03) / 0.93).clamp(0.0, 1.0);
    final targetD = moveT * _totalDist;

    int seg = 0;
    while (seg < _cumDist.length - 2 && _cumDist[seg + 1] < targetD) {
      seg++;
    }
    final a = waypoints[seg];
    final b = waypoints[seg + 1];
    final segLen = math.max(0.0001, _cumDist[seg + 1] - _cumDist[seg]);
    final frac = ((targetD - _cumDist[seg]) / segLen).clamp(0.0, 1.0);

    final x = a.x + (b.x - a.x) * frac;
    final y = a.y + (b.y - a.y) * frac;
    final zGround = a.z + (b.z - a.z) * frac;

    final dx = b.x - a.x;
    final dy = b.y - a.y;
    final len2 = math.max(0.0001, math.sqrt(dx * dx + dy * dy));
    final tx = dx / len2;
    final ty = dy / len2;

    var hopZ = 0.0;
    var isHopping = false;
    if (a.isVault || b.isVault) {
      final vaultPhase = (a.isVault && b.isVault)
          ? 1.0
          : math.sin(frac * math.pi);
      hopZ = 0.36 * vaultPhase;
      isHopping = hopZ > 0.06;
    }

    if (liveBoard != null &&
        x >= -0.3 &&
        x <= _boardSize - 0.7 &&
        y >= -0.3 &&
        y <= _boardSize - 0.7) {
      final gx = x.round().clamp(0, _boardSize - 1);
      final gy = y.round().clamp(0, _boardSize - 1);
      if (liveBoard.stones.containsKey(Position(gx, gy))) {
        if (hopZ < 0.32) hopZ = 0.32;
        isHopping = true;
      }
    }

    return _SampledPose(
      x: x,
      y: y,
      zGround: zGround,
      hopZ: hopZ,
      tx: tx,
      ty: ty,
      isHopping: isHopping,
    );
  }

  @override
  double depthAt(double progress, BoardDepthFn depthOf) {
    final s = _sample(progress, null);
    return depthOf(s.x, s.y);
  }

  @override
  void paint(Canvas canvas, BoardEventRenderContext ctx, double progress) {
    final t = progress.clamp(0.0, 1.0);
    double alpha = 1.0;
    if (t < 0.06) {
      alpha = ((t - 0.015) / 0.045).clamp(0.0, 1.0);
    } else if (t > 0.92) {
      alpha = (1.0 - (t - 0.92) / 0.06).clamp(0.0, 1.0);
    }
    if (alpha <= 0.01) return;

    final s = _sample(t, ctx.board);
    final moveT = ((t - 0.03) / 0.93).clamp(0.0, 1.0);
    final foot = ctx.proj(s.x, s.y, s.zGround + s.hopZ);
    final shadow = ctx.proj(s.x, s.y, s.zGround);
    final ahead = ctx.proj(s.x + s.tx * 0.25, s.y + s.ty * 0.25, s.zGround);
    final dir = (ahead.dx - shadow.dx) >= 0 ? 1.0 : -1.0;

    final h = math.max(12.0, ctx.scale * 0.54);
    final inkColor =
        quantizeColor(const Color(0xFFD4D8E2), ctx.bitDepth).withValues(alpha: alpha);
    final outlineColor =
        const Color(0xFF05060A).withValues(alpha: 0.94 * alpha);
    final trenchColor =
        quantizeColor(const Color(0xFF6B748C), ctx.bitDepth).withValues(alpha: alpha);
    final cyanEcho =
        quantizeColor(const Color(0xFF2AC2A8), ctx.bitDepth).withValues(alpha: 0.42 * alpha);
    final redEcho =
        quantizeColor(const Color(0xFFC82D44), ctx.bitDepth).withValues(alpha: 0.42 * alpha);

    // Subtle ground contact shadow shrinking slightly on vaults.
    final shadScale = (1.0 - s.hopZ * 0.9).clamp(0.55, 1.0);
    final shadRx = math.max(3.0, h * 0.26 * shadScale);
    final shadRy = math.max(1.5, shadRx * 0.45);
    _fillPaint.color = const Color(0xFF000000).withValues(alpha: 0.42 * alpha);
    canvas.drawOval(
      Rect.fromCenter(center: shadow, width: shadRx * 2, height: shadRy * 2),
      _fillPaint,
    );

    // Stepped 4-frame indie run cadence for authentic low-FPS stickman motion.
    final frame = (moveT * _totalDist * 5.2).floor() & 3;
    final bob = s.isHopping
        ? 0.0
        : (frame == 1 || frame == 3)
            ? h * 0.07
            : 0.0;

    final hip = Offset(foot.dx, foot.dy - h * 0.36 - bob);
    final neck = Offset(hip.dx + dir * h * 0.14, hip.dy - h * 0.36);
    final headR = math.max(2.2, h * 0.135);
    final headCenter = Offset(neck.dx + dir * h * 0.03, neck.dy - headR * 1.15);

    // Leg poses (4-frame run cycle or tucked mid-air vault).
    Offset legA1;
    Offset legA2;
    Offset legB1;
    Offset legB2;
    if (s.isHopping) {
      legA1 = hip + Offset(dir * h * 0.18, h * 0.14);
      legA2 = legA1 + Offset(-dir * h * 0.08, h * 0.14);
      legB1 = hip + Offset(-dir * h * 0.14, h * 0.18);
      legB2 = legB1 + Offset(-dir * h * 0.14, h * 0.10);
    } else {
      switch (frame) {
        case 0:
          legA1 = hip + Offset(dir * h * 0.16, h * 0.18);
          legA2 = foot + Offset(dir * h * 0.24, 0);
          legB1 = hip + Offset(-dir * h * 0.14, h * 0.16);
          legB2 = foot + Offset(-dir * h * 0.24, -h * 0.04);
        case 1:
          legA1 = hip + Offset(dir * h * 0.05, h * 0.20);
          legA2 = foot + Offset(dir * h * 0.04, 0);
          legB1 = hip + Offset(-dir * h * 0.06, h * 0.14);
          legB2 = foot + Offset(-dir * h * 0.14, -h * 0.10);
        case 2:
          legA1 = hip + Offset(-dir * h * 0.14, h * 0.16);
          legA2 = foot + Offset(-dir * h * 0.22, -h * 0.04);
          legB1 = hip + Offset(dir * h * 0.17, h * 0.18);
          legB2 = foot + Offset(dir * h * 0.24, 0);
        default:
          legA1 = hip + Offset(-dir * h * 0.05, h * 0.14);
          legA2 = foot + Offset(-dir * h * 0.14, -h * 0.09);
          legB1 = hip + Offset(dir * h * 0.06, h * 0.20);
          legB2 = foot + Offset(dir * h * 0.04, 0);
      }
    }

    // Opposite pumping arms.
    final armSwing = s.isHopping
        ? 0.24
        : (frame == 0)
            ? -0.20
            : (frame == 2)
                ? 0.20
                : 0.04;
    final shoulder = Offset.lerp(hip, neck, 0.80)!;
    final handF = shoulder + Offset(dir * h * (0.20 - armSwing), h * 0.16);
    final handB = shoulder + Offset(dir * h * (-0.18 + armSwing), h * 0.14);

    final strokeW = math.max(1.5, h * 0.085);
    _outlinePaint
      ..color = outlineColor
      ..strokeWidth = strokeW + 1.8;
    _inkPaint
      ..color = inkColor
      ..strokeWidth = strokeW;

    void drawSkeleton(Paint p) {
      // Back arm
      canvas.drawLine(shoulder, handB, p);
      // Legs
      canvas.drawLine(hip, legA1, p);
      canvas.drawLine(legA1, legA2, p);
      canvas.drawLine(hip, legB1, p);
      canvas.drawLine(legB1, legB2, p);
      // Spine & head
      canvas.drawLine(hip, neck, p);
      canvas.drawCircle(headCenter, headR, p);
      // Front arm
      canvas.drawLine(shoulder, handF, p);
      // Tiny noir fedora brim
      final brimY = headCenter.dy - headR * 0.45;
      canvas.drawLine(
        Offset(headCenter.dx - dir * headR * 1.45, brimY),
        Offset(headCenter.dx + dir * headR * 1.65, brimY),
        p,
      );
    }

    drawSkeleton(_outlinePaint);
    _fillPaint.color = outlineColor;
    canvas.drawCircle(headCenter, headR, _fillPaint);
    // Subtle chromatic glitch ghost offset on alternating step frames.
    if (frame.isOdd) {
      final echoPaint = _inkPaint
        ..color = frame == 1 ? cyanEcho : redEcho
        ..strokeWidth = math.max(1.0, strokeW * 0.75);
      canvas.save();
      canvas.translate(frame == 1 ? -1.8 : 1.8, 0.0);
      drawSkeleton(echoPaint);
      canvas.restore();
    }
    _inkPaint
      ..color = inkColor
      ..strokeWidth = strokeW;
    drawSkeleton(_inkPaint);

    // Stark trailing trenchcoat hem lines instead of colorful scarf.
    final coatMid = Offset.lerp(hip, neck, 0.45)! +
        Offset(-dir * h * 0.16, h * (frame.isEven ? 0.04 : 0.09));
    final coatTip = coatMid +
        Offset(-dir * h * 0.18, h * (frame.isEven ? 0.10 : 0.05));
    _inkPaint
      ..color = trenchColor
      ..strokeWidth = math.max(1.4, strokeW * 0.95);
    canvas.drawLine(Offset.lerp(hip, neck, 0.55)!, coatMid, _inkPaint);
    canvas.drawLine(coatMid, coatTip, _inkPaint);

    // Subtle ASCII dust trail on plaza/street.
    if (!s.isHopping && t > 0.08 && t < 0.90 && frame.isEven) {
      _paintAsciiGlyph(
        canvas,
        frame == 0 ? '.' : ':',
        foot + Offset(-dir * h * 0.34, -h * 0.04),
        color: inkColor.withValues(alpha: 0.58 * alpha),
        fontSize: math.max(7.0, h * 0.32),
        bitDepth: ctx.bitDepth,
      );
    }

    // Stark terminal ASCII state tags (`[0x4F]`, `>>`, `...`).
    String? cue;
    Color cueColor = inkColor;
    if (s.isHopping) {
      cue = '>>';
      cueColor = quantizeColor(const Color(0xFF2AC2A8), ctx.bitDepth)
          .withValues(alpha: alpha);
    } else if (t >= 0.04 && t <= 0.22) {
      cue = '[0x4F]';
      cueColor = quantizeColor(const Color(0xFFC49752), ctx.bitDepth)
          .withValues(alpha: alpha);
    } else if (t >= 0.82 && t <= 0.96) {
      cue = '...';
      cueColor = quantizeColor(const Color(0xFFC82D44), ctx.bitDepth)
          .withValues(alpha: alpha);
    }
    if (cue != null) {
      _paintAsciiGlyph(
        canvas,
        cue,
        Offset(headCenter.dx, headCenter.dy - headR * 2.4),
        color: cueColor,
        fontSize: math.max(7.0, h * 0.32),
        bitDepth: ctx.bitDepth,
      );
    }
  }

  static void _paintAsciiGlyph(
    Canvas canvas,
    String text,
    Offset center, {
    required Color color,
    required double fontSize,
    required ColorBitDepth bitDepth,
  }) {
    final bucket = (fontSize * 2).round().clamp(10, 48);
    final key = '${text}_${bucket}_${color.toARGB32()}_${bitDepth.code}';
    final tp = _asciiCache.putIfAbsent(
      key,
      () => TextPainter(
        text: TextSpan(
          text: text,
          style: TextStyle(
            color: color,
            fontSize: bucket / 2.0,
            fontFamily: 'monospace',
            fontWeight: FontWeight.bold,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout(),
    );
    tp.paint(canvas, center - Offset(tp.width * 0.5, tp.height * 0.5));
  }
}

/// Spawner entry point for Noir City ambient board-interactive vignettes.
class NoirCityEventFactory {
  NoirCityEventFactory._();

  /// Creates the next ambient vignette synchronized with current [board] stones.
  static BoardEnvironmentEvent createEvent({
    required Board board,
    required int boardSize,
    math.Random? rng,
  }) =>
      NoirHomeToCafeEvent.spawn(
        board: board,
        boardSize: boardSize,
        rng: rng,
      );
}
