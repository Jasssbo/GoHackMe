part of '../board_painter.dart';

extension _BoardGeometry on BoardPainter {
  void _drawOuterBasinFloor(Canvas canvas) {
    const m = -BoardPainter._plazaMargin - 0.08;
    final n1 = boardSize - 1.0 + BoardPainter._plazaMargin + 0.08;
    final baseY = -BoardPainter._thickness;
    final path = _quad(
      _proj(m, m, baseY),
      _proj(n1, m, baseY),
      _proj(n1, n1, baseY),
      _proj(m, n1, baseY),
    );
    BoardPainter._fillPaint.color = _q(_worldMap.plaza.basin);
    canvas.drawPath(path, BoardPainter._fillPaint);
    if (_isIso) {
      final rawActive = activePlayerColor != null
          ? _worldMap.stoneStyle(activePlayerColor!).baseColor
          : null;
      final activeCol = rawActive == null
          ? null
          : _q(
              rawActive == const Color(0xFF000000)
                  ? const Color(0xFFFFFFFF)
                  : rawActive,
            );
      BoardPainter._strokePaint
        ..color = activeCol != null
            ? activeCol.withValues(alpha: 0.45 + 0.45 * _effectiveActivePulse)
            : _q(const Color(0xFFFFFFFF))
        ..strokeWidth = activeCol != null ? 1.8 : 1.1;
    } else {
      BoardPainter._strokePaint
        ..color = _q(_worldMap.plaza.edge)
        ..strokeWidth = 1.1;
    }
    canvas.drawPath(path, BoardPainter._strokePaint);
  }

  List<({int rx0, int rx1, int ry0, int ry1})> _nonHoleBlocks(
    int n,
    Set<Position> holes,
  ) {
    if (holes.isEmpty) {
      return [(rx0: 0, rx1: n - 1, ry0: 0, ry1: n - 1)];
    }
    final hasHoleX = List<bool>.filled(n, false);
    final hasHoleY = List<bool>.filled(n, false);
    for (final h in holes) {
      if (h.x >= 0 && h.x < n) hasHoleX[h.x] = true;
      if (h.y >= 0 && h.y < n) hasHoleY[h.y] = true;
    }

    List<(int, int, bool)> splitRuns(List<bool> flags) {
      final runs = <(int, int, bool)>[];
      var start = 0;
      for (int i = 1; i <= n; i++) {
        if (i == n || flags[i] != flags[start]) {
          runs.add((start, i - 1, flags[start]));
          start = i;
        }
      }
      return runs;
    }

    final xRuns = splitRuns(hasHoleX);
    final yRuns = splitRuns(hasHoleY);
    final blocks = <({int rx0, int rx1, int ry0, int ry1})>[];

    for (final (rx0, rx1, hx) in xRuns) {
      for (final (ry0, ry1, hy) in yRuns) {
        if (!hx || !hy) {
          blocks.add((rx0: rx0, rx1: rx1, ry0: ry0, ry1: ry1));
          continue;
        }
        for (int x = rx0; x <= rx1; x++) {
          for (int y = ry0; y <= ry1; y++) {
            if (!holes.contains(Position(x, y))) {
              blocks.add((rx0: x, rx1: x, ry0: y, ry1: y));
            }
          }
        }
      }
    }
    return blocks;
  }

  void _drawCellTraces(Canvas canvas, int x, int y, double topY) {
    final traceY = topY + 0.002;
    final center = _proj(x.toDouble(), y.toDouble(), traceY);
    BoardPainter._strokePaint
      ..color = _traceColor()
      ..strokeWidth = _traceStrokeW;
    for (final (dx, dy) in const [(1, 0), (-1, 0), (0, 1), (0, -1)]) {
      final nx = x + dx;
      final ny = y + dy;
      if (!board.isInBounds(Position(nx, ny))) continue;
      final midY = (_elev(x.toDouble(), y.toDouble()) +
                  _elev(nx.toDouble(), ny.toDouble())) *
              0.5 +
          0.004;
      final edgePt = _proj(x + dx * 0.5, y + dy * 0.5, midY);
      canvas.drawLine(center, edgePt, BoardPainter._strokePaint);
    }
  }

  void _drawBlockTraces(
    Canvas canvas,
    int rx0,
    int rx1,
    int ry0,
    int ry1,
    double topY,
  ) {
    final traceY = topY + 0.002;
    BoardPainter._strokePaint
      ..color = _traceColor()
      ..strokeWidth = _traceStrokeW;
    for (int y = ry0; y <= ry1; y++) {
      final leftOpen = board.isInBounds(Position(rx0 - 1, y));
      final rightOpen = board.isInBounds(Position(rx1 + 1, y));
      final xStart = leftOpen ? rx0 - 0.5 : rx0.toDouble();
      final xEnd = rightOpen ? rx1 + 0.5 : rx1.toDouble();
      if (xEnd > xStart) {
        canvas.drawLine(
          _proj(xStart, y.toDouble(), traceY),
          _proj(xEnd, y.toDouble(), traceY),
          BoardPainter._strokePaint,
        );
      }
    }
    for (int x = rx0; x <= rx1; x++) {
      final topOpen = board.isInBounds(Position(x, ry0 - 1));
      final botOpen = board.isInBounds(Position(x, ry1 + 1));
      final yStart = topOpen ? ry0 - 0.5 : ry0.toDouble();
      final yEnd = botOpen ? ry1 + 0.5 : ry1.toDouble();
      if (yEnd > yStart) {
        canvas.drawLine(
          _proj(x.toDouble(), yStart, traceY),
          _proj(x.toDouble(), yEnd, traceY),
          BoardPainter._strokePaint,
        );
      }
    }
  }

  /// Painter's-sort key for a flat ground slab whose top face spans
  /// `[x0..x1] × [z0..z1]` at height [topY]: the camera depth of its
  /// FARTHEST top corner (plus [bias]).
  ///
  /// Keying a large slab by its center lets on-surface items (stones, sockets,
  /// links) in its far half sort *behind* it, so the slab top overpaints them —
  /// visible on 19×19, where tiles merge into big blocks, as pieces vanishing
  /// when the camera orbits. Everything a ground slab could hide lies below
  /// `y≈0`, and the camera is always above the board, so drawing the slab
  /// before anything nearer than its far edge is always correct.
  double _groundSlabKey(
    double x0,
    double x1,
    double z0,
    double z1,
    double topY,
    double bias,
  ) {
    final k = math.max(
      math.max(_cam.cameraZ(x0, z0, topY), _cam.cameraZ(x1, z0, topY)),
      math.max(_cam.cameraZ(x0, z1, topY), _cam.cameraZ(x1, z1, topY)),
    );
    return k + bias;
  }

  void _queueBoardGeometry(List<DrawQueueItem> queue, Canvas canvas) {
    final n = boardSize;
    final plaza = _worldMap.plaza;
    final hasRipples =
        !staticAtmosphere && dynamics != null && dynamics!.hasActiveRipples;
    final usePerTileCubes = n <= 13;

    if (!_isIso) {
      final uniformTop = _q(plaza.top);
      final sideA = _q(plaza.sideA);
      final sideB = _q(plaza.sideB);
      final edgeCol = _q(plaza.edge).withValues(alpha: 0.78);

      if (!usePerTileCubes) {
        final blocks = _nonHoleBlocks(n, board.holes);
        for (final block in blocks) {
          final rx0 = block.rx0;
          final rx1 = block.rx1;
          final ry0 = block.ry0;
          final ry1 = block.ry1;
          var wallN = ry0 == 0;
          var wallS = ry1 == n - 1;
          for (int x = rx0; x <= rx1; x++) {
            if (!wallN && board.isHole(Position(x, ry0 - 1))) wallN = true;
            if (!wallS && board.isHole(Position(x, ry1 + 1))) wallS = true;
          }
          var wallW = rx0 == 0;
          var wallE = rx1 == n - 1;
          for (int y = ry0; y <= ry1; y++) {
            if (!wallW && board.isHole(Position(rx0 - 1, y))) wallW = true;
            if (!wallE && board.isHole(Position(rx1 + 1, y))) wallE = true;
          }

          final x0 = rx0 == 0
              ? -BoardPainter._plazaMargin
              : (!wallW ? rx0 - 0.504 : rx0 - 0.50);
          final x1 = rx1 == n - 1
              ? n - 1.0 + BoardPainter._plazaMargin
              : (!wallE ? rx1 + 0.504 : rx1 + 0.50);
          final z0 = ry0 == 0
              ? -BoardPainter._plazaMargin
              : (!wallN ? ry0 - 0.504 : ry0 - 0.50);
          final z1 = ry1 == n - 1
              ? n - 1.0 + BoardPainter._plazaMargin
              : (!wallS ? ry1 + 0.504 : ry1 + 0.50);

          _queueNoirExtrudedBlock(
            queue,
            canvas,
            x0: x0,
            x1: x1,
            z0: z0,
            z1: z1,
            y0: -BoardPainter._thickness,
            y1: 0.002,
            topCol: uniformTop,
            sideA: sideA,
            sideB: sideB,
            edgeCol: edgeCol,
            depthBias: 0.02,
            wallN: wallN,
            wallE: wallE,
            wallS: wallS,
            wallW: wallW,
            onTopPainted: () =>
                _drawBlockTraces(canvas, rx0, rx1, ry0, ry1, 0.002),
          );
        }
        if (hasRipples) {
          for (int x = 0; x < n; x++) {
            for (int y = 0; y < n; y++) {
              final pos = Position(x, y);
              if (board.isHole(pos)) continue;
              final elev = _elev(x.toDouble(), y.toDouble());
              if (elev.abs() <= 0.004) continue;
              final topY = elev + 0.002;
              _queueNoirExtrudedBlock(
                queue,
                canvas,
                x0: x - 0.50,
                x1: x + 0.50,
                z0: y - 0.50,
                z1: y + 0.50,
                y0: -BoardPainter._thickness,
                y1: topY,
                topCol: uniformTop,
                sideA: sideA,
                sideB: sideB,
                edgeCol: edgeCol,
                depthBias: 0.01,
                onTopPainted: () => _drawCellTraces(canvas, x, y, topY),
              );
            }
          }
        }
      } else {
        for (int x = 0; x < n; x++) {
          for (int y = 0; y < n; y++) {
            final pos = Position(x, y);
            if (board.isHole(pos)) continue;
            final elev = hasRipples ? _elev(x.toDouble(), y.toDouble()) : 0.0;
            final isRippled = elev.abs() > 0.004;
            final openN = board.isInBounds(Position(x, y - 1));
            final openS = board.isInBounds(Position(x, y + 1));
            final openW = board.isInBounds(Position(x - 1, y));
            final openE = board.isInBounds(Position(x + 1, y));

            final x0 = x == 0
                ? -BoardPainter._plazaMargin
                : (openW && !isRippled ? x - 0.504 : x - 0.50);
            final x1 = x == n - 1
                ? n - 1.0 + BoardPainter._plazaMargin
                : (openE && !isRippled ? x + 0.504 : x + 0.50);
            final z0 = y == 0
                ? -BoardPainter._plazaMargin
                : (openN && !isRippled ? y - 0.504 : y - 0.50);
            final z1 = y == n - 1
                ? n - 1.0 + BoardPainter._plazaMargin
                : (openS && !isRippled ? y + 0.504 : y + 0.50);
            final topY = elev + 0.002;

            _queueNoirExtrudedBlock(
              queue,
              canvas,
              x0: x0,
              x1: x1,
              z0: z0,
              z1: z1,
              y0: -BoardPainter._thickness,
              y1: topY,
              topCol: uniformTop,
              sideA: sideA,
              sideB: sideB,
              edgeCol: edgeCol,
              depthBias: 0.01,
              wallN: !openN || isRippled,
              wallE: !openE || isRippled,
              wallS: !openS || isRippled,
              wallW: !openW || isRippled,
              onTopPainted: () => _drawCellTraces(canvas, x, y, topY),
            );
          }
        }
      }
      return;
    }

    if (!usePerTileCubes) {
      final blocks = _nonHoleBlocks(n, board.holes);
      for (final block in blocks) {
        final rx0 = block.rx0;
        final rx1 = block.rx1;
        final ry0 = block.ry0;
        final ry1 = block.ry1;
        var wallN = ry0 == 0;
        var wallS = ry1 == n - 1;
        for (int x = rx0; x <= rx1; x++) {
          if (!wallN && board.isHole(Position(x, ry0 - 1))) wallN = true;
          if (!wallS && board.isHole(Position(x, ry1 + 1))) wallS = true;
        }
        var wallW = rx0 == 0;
        var wallE = rx1 == n - 1;
        for (int y = ry0; y <= ry1; y++) {
          if (!wallW && board.isHole(Position(rx0 - 1, y))) wallW = true;
          if (!wallE && board.isHole(Position(rx1 + 1, y))) wallE = true;
        }

        final x0 = rx0 == 0
            ? -BoardPainter._plazaMargin
            : (!wallW ? rx0 - 0.504 : rx0 - 0.50);
        final x1 = rx1 == n - 1
            ? n - 1.0 + BoardPainter._plazaMargin
            : (!wallE ? rx1 + 0.504 : rx1 + 0.50);
        final z0 = ry0 == 0
            ? -BoardPainter._plazaMargin
            : (!wallN ? ry0 - 0.504 : ry0 - 0.50);
        final z1 = ry1 == n - 1
            ? n - 1.0 + BoardPainter._plazaMargin
            : (!wallS ? ry1 + 0.504 : ry1 + 0.50);
        final zSlab = _groundSlabKey(x0, x1, z0, z1, 0.0, 0.02);

        queue.add(DrawQueueItem(zSlab, () {
          final t00 = _proj(x0, z0, 0);
          final t10 = _proj(x1, z0, 0);
          final t11 = _proj(x1, z1, 0);
          final t01 = _proj(x0, z1, 0);
          final b00 = _proj(x0, z0, -BoardPainter._thickness);
          final b10 = _proj(x1, z0, -BoardPainter._thickness);
          final b11 = _proj(x1, z1, -BoardPainter._thickness);
          final b01 = _proj(x0, z1, -BoardPainter._thickness);
          final faces = [
            (pts: [t00, t10, b10, b00], rz: -_cosAz, show: wallN),
            (pts: [t10, t11, b11, b10], rz: _sinAz, show: wallE),
            (pts: [t11, t01, b01, b11], rz: _cosAz, show: wallS),
            (pts: [t01, t00, b00, b01], rz: -_sinAz, show: wallW),
          ]..sort((a, b) => a.rz.compareTo(b.rz));
          for (final f in faces) {
            if (!f.show) continue;
            _drawSideFace(
              canvas,
              f.pts[0],
              f.pts[1],
              f.pts[2],
              f.pts[3],
              hidden: f.rz <= 0,
            );
          }
          _drawBoardTopSurface(
            canvas,
            t00,
            t10,
            t11,
            t01,
            borderN: wallN,
            borderE: wallE,
            borderS: wallS,
            borderW: wallW,
          );
          BoardPainter._fillPaint.color = _q(plaza.top);
          BoardPainter._strokePaint
            ..color = _q(const Color(0xFFB8B8B8)).withValues(alpha: 0.45)
            ..strokeWidth = 0.6;
          for (int x = rx0; x <= rx1; x++) {
            for (int y = ry0; y <= ry1; y++) {
              if (board.isHole(Position(x, y))) continue;
              final path = _quad(
                _proj(x - 0.46, y - 0.46, 0.002),
                _proj(x + 0.46, y - 0.46, 0.002),
                _proj(x + 0.46, y + 0.46, 0.002),
                _proj(x - 0.46, y + 0.46, 0.002),
              );
              canvas.drawPath(path, BoardPainter._fillPaint);
              canvas.drawPath(path, BoardPainter._strokePaint);
            }
          }
          _drawBlockTraces(canvas, rx0, rx1, ry0, ry1, 0.002);
        }));
      }
      if (!hasRipples) return;
    }

    final sideA = _q(plaza.sideA);
    final sideB = _q(plaza.sideB);
    final edgeCol = _q(const Color(0xFFB8B8B8)).withValues(alpha: 0.80);

    for (int x = 0; x < n; x++) {
      for (int y = 0; y < n; y++) {
        final pos = Position(x, y);
        if (board.isHole(pos)) continue;
        final elev = hasRipples ? _elev(x.toDouble(), y.toDouble()) : 0.0;
        final isRippled = elev.abs() > 0.004;
        if (!usePerTileCubes && !isRippled) continue;
        final topY = elev + 0.002;
        final baseY = -BoardPainter._thickness;
        final midY = (topY + baseY) * 0.5;
        final zTile = _cam.cameraZ(x.toDouble(), y.toDouble(), midY) + 0.08;
        final wallN = isRippled || !board.isInBounds(Position(x, y - 1));
        final wallE = isRippled || !board.isInBounds(Position(x + 1, y));
        final wallS = isRippled || !board.isInBounds(Position(x, y + 1));
        final wallW = isRippled || !board.isInBounds(Position(x - 1, y));

        queue.add(DrawQueueItem(zTile, () {
          final a = _proj(x - 0.485, y - 0.485, topY);
          final b = _proj(x + 0.485, y - 0.485, topY);
          final c = _proj(x + 0.485, y + 0.485, topY);
          final d = _proj(x - 0.485, y + 0.485, topY);

          final b0 = _proj(x - 0.485, y - 0.485, baseY);
          final b1 = _proj(x + 0.485, y - 0.485, baseY);
          final b2 = _proj(x + 0.485, y + 0.485, baseY);
          final b3 = _proj(x - 0.485, y + 0.485, baseY);

          final walls = [
            (
              p0: a,
              p1: b,
              p2: b1,
              p3: b0,
              nx: 0.0,
              nz: -1.0,
              mx: x.toDouble(),
              mz: y - 0.485,
              col: sideA,
              show: wallN
            ),
            (
              p0: b,
              p1: c,
              p2: b2,
              p3: b1,
              nx: 1.0,
              nz: 0.0,
              mx: x + 0.485,
              mz: y.toDouble(),
              col: sideB,
              show: wallE
            ),
            (
              p0: c,
              p1: d,
              p2: b3,
              p3: b2,
              nx: 0.0,
              nz: 1.0,
              mx: x.toDouble(),
              mz: y + 0.485,
              col: sideA,
              show: wallS
            ),
            (
              p0: d,
              p1: a,
              p2: b0,
              p3: b3,
              nx: -1.0,
              nz: 0.0,
              mx: x - 0.485,
              mz: y.toDouble(),
              col: sideB,
              show: wallW
            ),
          ];

          for (final w in walls) {
            if (w.show &&
                _cam.isFaceVisible(w.nx, 0.0, w.nz, w.mx, w.mz, midY)) {
              final qPath = _quad(w.p0, w.p1, w.p2, w.p3);
              const patScale = 1.0;
              final stipple = graphics.showDither
                  ? (w.nx == 0.0
                      ? AusterityStipplePatterns.shaderA(patScale)
                      : AusterityStipplePatterns.shaderB(patScale))
                  : null;
              if (stipple != null) {
                BoardPainter._fillPaint.shader = stipple;
                canvas.drawPath(qPath, BoardPainter._fillPaint);
                BoardPainter._fillPaint.shader = null;
              } else {
                BoardPainter._fillPaint.color = w.col;
                canvas.drawPath(qPath, BoardPainter._fillPaint);
                BoardPainter._strokePaint
                  ..color = const Color(0xFFFFFFFF).withValues(alpha: 0.35)
                  ..strokeWidth = 0.7;
                canvas.drawLine(
                  Offset.lerp(w.p0, w.p3, 0.35)!,
                  Offset.lerp(w.p1, w.p2, 0.35)!,
                  BoardPainter._strokePaint,
                );
                canvas.drawLine(
                  Offset.lerp(w.p0, w.p3, 0.70)!,
                  Offset.lerp(w.p1, w.p2, 0.70)!,
                  BoardPainter._strokePaint,
                );
              }
              BoardPainter._strokePaint
                ..color = edgeCol
                ..strokeWidth = 0.55;
              canvas.drawPath(qPath, BoardPainter._strokePaint);
            }
          }

          BoardPainter._fillPaint.color =
              _q(((x + y) & 1) == 0 ? plaza.top : plaza.alt);
          final topPath = _quad(a, b, c, d);
          canvas.drawPath(topPath, BoardPainter._fillPaint);
          BoardPainter._strokePaint
            ..color = edgeCol
            ..strokeWidth = 0.6;
          canvas.drawPath(topPath, BoardPainter._strokePaint);
          _drawCellTraces(canvas, x, y, topY);
        }));
      }
    }
  }

  void _queueNoirExtrudedBlock(
    List<DrawQueueItem> queue,
    Canvas canvas, {
    required double x0,
    required double x1,
    required double z0,
    required double z1,
    required double y0,
    required double y1,
    required Color topCol,
    required Color sideA,
    required Color sideB,
    required Color edgeCol,
    required double depthBias,
    double strokeW = 0.75,
    bool wallN = true,
    bool wallE = true,
    bool wallS = true,
    bool wallW = true,
    VoidCallback? onTopPainted,
  }) {
    final mx = (x0 + x1) * 0.5;
    final mz = (z0 + z1) * 0.5;
    final midY = (y0 + y1) * 0.5;
    final vz = _groundSlabKey(x0, x1, z0, z1, y1, depthBias);
    queue.add(DrawQueueItem(vz, () {
      final a = _proj(x0, z0, y1);
      final b = _proj(x1, z0, y1);
      final c = _proj(x1, z1, y1);
      final d = _proj(x0, z1, y1);

      final b0 = _proj(x0, z0, y0);
      final b1 = _proj(x1, z0, y0);
      final b2 = _proj(x1, z1, y0);
      final b3 = _proj(x0, z1, y0);

      final walls = [
        (
          p0: a,
          p1: b,
          p2: b1,
          p3: b0,
          nx: 0.0,
          nz: -1.0,
          fx: mx,
          fz: z0,
          col: sideA,
          show: wallN
        ),
        (
          p0: b,
          p1: c,
          p2: b2,
          p3: b1,
          nx: 1.0,
          nz: 0.0,
          fx: x1,
          fz: mz,
          col: sideB,
          show: wallE
        ),
        (
          p0: c,
          p1: d,
          p2: b3,
          p3: b2,
          nx: 0.0,
          nz: 1.0,
          fx: mx,
          fz: z1,
          col: sideA,
          show: wallS
        ),
        (
          p0: d,
          p1: a,
          p2: b0,
          p3: b3,
          nx: -1.0,
          nz: 0.0,
          fx: x0,
          fz: mz,
          col: sideB,
          show: wallW
        ),
      ];

      for (final w in walls) {
        if (w.show && _cam.isFaceVisible(w.nx, 0.0, w.nz, w.fx, w.fz, midY)) {
          final qPath = _quad(w.p0, w.p1, w.p2, w.p3);
          BoardPainter._fillPaint.color = w.col;
          canvas.drawPath(qPath, BoardPainter._fillPaint);
          BoardPainter._strokePaint
            ..color = edgeCol
            ..strokeWidth = 0.55;
          canvas.drawPath(qPath, BoardPainter._strokePaint);
        }
      }

      final topPath = _quad(a, b, c, d);
      BoardPainter._fillPaint.color = topCol;
      canvas.drawPath(topPath, BoardPainter._fillPaint);
      BoardPainter._strokePaint
        ..color = edgeCol
        ..strokeWidth = strokeW;
      if (wallN) canvas.drawLine(a, b, BoardPainter._strokePaint);
      if (wallE) canvas.drawLine(b, c, BoardPainter._strokePaint);
      if (wallS) canvas.drawLine(c, d, BoardPainter._strokePaint);
      if (wallW) canvas.drawLine(d, a, BoardPainter._strokePaint);
      onTopPainted?.call();
    }));
  }

  void _drawBoardTopSurface(
    Canvas canvas,
    Offset t00,
    Offset t10,
    Offset t11,
    Offset t01, {
    bool borderN = true,
    bool borderE = true,
    bool borderS = true,
    bool borderW = true,
  }) {
    final path = _quad(t00, t10, t11, t01);
    BoardPainter._fillPaint.color = _q(const Color(0xFF000000));
    canvas.drawPath(path, BoardPainter._fillPaint);
    BoardPainter._strokePaint
      ..color = _q(const Color(0xFFFFFFFF))
      ..strokeWidth = 1.2;
    if (borderN) canvas.drawLine(t00, t10, BoardPainter._strokePaint);
    if (borderE) canvas.drawLine(t10, t11, BoardPainter._strokePaint);
    if (borderS) canvas.drawLine(t11, t01, BoardPainter._strokePaint);
    if (borderW) canvas.drawLine(t01, t00, BoardPainter._strokePaint);
  }

  void _drawSideFace(
    Canvas canvas,
    Offset a,
    Offset b,
    Offset c,
    Offset d, {
    required bool hidden,
  }) {
    final plaza = _worldMap.plaza;
    BoardPainter._fillPaint.color = _q(hidden ? plaza.sideA : plaza.sideB);
    canvas.drawPath(_quad(a, b, c, d), BoardPainter._fillPaint);
    if (!hidden) {
      BoardPainter._strokePaint
        ..color = _q(const Color(0xFFFFFFFF)).withValues(alpha: 0.65)
        ..strokeWidth = 0.8;
      canvas.drawLine(a, d, BoardPainter._strokePaint);
      canvas.drawLine(b, c, BoardPainter._strokePaint);
      canvas.drawLine(d, c, BoardPainter._strokePaint);
      canvas.drawLine(a, b, BoardPainter._strokePaint);
    }
  }
}
