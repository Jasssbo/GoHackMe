part of '../board_painter.dart';

extension _BoardNodesAndStones on BoardPainter {
  /// Enqueues bold same-color links plugging orthogonally adjacent stones.
  void _queueNodeConnections(List<DrawQueueItem> queue, Canvas canvas) {
    if (board.stones.isEmpty) return;

    final byColor = <StoneColor, Set<Position>>{};
    for (final e in board.stones.entries) {
      byColor.putIfAbsent(e.value, () => {}).add(e.key);
    }

    const h = 0.08;
    for (final entry in byColor.entries) {
      final color = _q(_worldMap.stoneStyle(entry.key).baseColor);
      final posSet = entry.value;

      for (final pos in posSet) {
        for (int dir = 0; dir < 2; dir++) {
          final nb = dir == 0
              ? Position(pos.x + 1, pos.y)
              : Position(pos.x, pos.y + 1);
          if (!posSet.contains(nb)) continue;

          final z0 = _elev(pos.x.toDouble(), pos.y.toDouble()) + h;
          final z1 = _elev(nb.x.toDouble(), nb.y.toDouble()) + h;
          final mx = (pos.x + nb.x) * 0.5;
          final my = (pos.y + nb.y) * 0.5;
          final mz = (z0 + z1) * 0.5;
          final segZ = math.min(
                _cam.cameraZ(pos.x.toDouble(), pos.y.toDouble(), z0),
                _cam.cameraZ(nb.x.toDouble(), nb.y.toDouble(), z1),
              ) -
              0.025;

          queue.add(DrawQueueItem(segZ, () {
            final p0 = _proj(pos.x.toDouble(), pos.y.toDouble(), z0);
            final p1 = _proj(nb.x.toDouble(), nb.y.toDouble(), z1);
            final localS = _scaleAt(mx, my, mz);
            final wCore = math.max(2.6, localS * 0.095);
            final wBorder = wCore + 2.0;

            BoardPainter._buttStrokePaint
              ..color = const Color(0xFF0A0B10)
              ..strokeWidth = wBorder;
            canvas.drawLine(p0, p1, BoardPainter._buttStrokePaint);

            BoardPainter._buttStrokePaint
              ..color = color
              ..strokeWidth = wCore;
            canvas.drawLine(p0, p1, BoardPainter._buttStrokePaint);
          }));
        }
      }
    }
  }

  void _queueNetworkNodes(List<DrawQueueItem> queue, Canvas canvas) {
    final n = boardSize;
    final starSet = BoardPainter._starSetCache[n] ?? const <Position>{};

    for (int x = 0; x < n; x++) {
      for (int y = 0; y < n; y++) {
        final pos = Position(x, y);
        if (board.isHole(pos) || board.at(pos) != null) continue;

        final z = _elev(x.toDouble(), y.toDouble()) + 0.008;
        final isStar = starSet.contains(pos);
        final isHovered = hoveredPosition == pos;
        if (!isStar && !graphics.showSockets && !isHovered) continue;

        final nodeZ = _cam.cameraZ(x.toDouble(), y.toDouble(), z) - 0.025;
        queue.add(DrawQueueItem(nodeZ, () {
          final c = _proj(x.toDouble(), y.toDouble(), z);
          final localS = _scaleAt(x.toDouble(), y.toDouble(), z);

          if (_isIso) {
            if (isStar || graphics.showSockets) {
              final d = math.max(3.0, localS * (isStar ? 0.115 : 0.085));
              BoardPainter._capPathBuffer
                ..reset()
                ..moveTo(c.dx, c.dy - d)
                ..lineTo(c.dx + d, c.dy)
                ..lineTo(c.dx, c.dy + d)
                ..lineTo(c.dx - d, c.dy)
                ..close();
              BoardPainter._fillPaint.color = _q(
                isStar ? const Color(0xFFFF2020) : const Color(0xFFFFFFFF),
              );
              canvas.drawPath(
                  BoardPainter._capPathBuffer, BoardPainter._fillPaint);
              BoardPainter._strokePaint
                ..color = const Color(0xFF000000)
                ..strokeWidth = 1.1;
              canvas.drawPath(
                  BoardPainter._capPathBuffer, BoardPainter._strokePaint);
              if (isStar) {
                BoardPainter._fillPaint.color = const Color(0xFF000000);
                canvas.drawRect(
                  Rect.fromCenter(center: c, width: 2.2, height: 2.2),
                  BoardPainter._fillPaint,
                );
              }
            }
          } else if (isStar) {
            _drawHubNode(canvas, c, localS);
          } else if (graphics.showSockets) {
            final rx = math.max(2.6, localS * 0.088);
            final ry = math.max(1.6, rx * _sinEl);
            final rect =
                Rect.fromCenter(center: c, width: rx * 2, height: ry * 2);
            BoardPainter._fillPaint.color = _q(XpLunaColors.noirSocketBrass);
            canvas.drawOval(rect, BoardPainter._fillPaint);
            BoardPainter._strokePaint
              ..color = const Color(0xFF0A0B10)
              ..strokeWidth = 1.0;
            canvas.drawOval(rect, BoardPainter._strokePaint);
          }

          if (isHovered) {
            _drawHoverReticle(canvas, c, pos, localS, z);
          }
        }));
      }
    }
  }

  void _drawHubNode(Canvas canvas, Offset c, double localS) {
    final rx = math.max(3.2, localS * 0.11);
    final ry = math.max(2.0, rx * _sinEl);
    final rect = Rect.fromCenter(center: c, width: rx * 2.0, height: ry * 2.0);
    BoardPainter._fillPaint.color = _q(const Color(0xFF464E62));
    canvas.drawOval(rect, BoardPainter._fillPaint);
    BoardPainter._strokePaint
      ..color = const Color(0xFF0A0C12)
      ..strokeWidth = 1.1;
    canvas.drawOval(rect, BoardPainter._strokePaint);
    BoardPainter._fillPaint.color = _q(const Color(0xFF8C7248));
    canvas.drawRect(
      Rect.fromCenter(
          center: c,
          width: math.max(1.8, rx * 0.55),
          height: math.max(1.5, ry * 0.55)),
      BoardPainter._fillPaint,
    );
  }

  void _drawHoverReticle(
    Canvas canvas,
    Offset c,
    Position pos,
    double localS,
    double surfaceY,
  ) {
    final shape = activePlayerColor != null
        ? BoardPainter._teamShapes[activePlayerColor]
        : null;
    final ghostColor = _q(
      activePlayerColor != null
          ? _worldMap.stoneStyle(activePlayerColor!).baseColor
          : _worldMap.plaza.accent,
    );
    final grx = math.max(6.0, localS * 0.36);
    final gry = math.max(3.6, grx * _sinEl);

    if (shape != null) {
      final sides = shape.sides;
      final r = shape.outerScale * 0.96;
      final bx = pos.x.toDouble();
      final by = pos.y.toDouble();
      BoardPainter._capPathBuffer.reset();
      for (int i = 0; i < sides; i++) {
        final p = _proj(
          bx + shape.cos[i] * r,
          by + shape.sin[i] * r,
          surfaceY + 0.004,
        );
        if (i == 0) {
          BoardPainter._capPathBuffer.moveTo(p.dx, p.dy);
        } else {
          BoardPainter._capPathBuffer.lineTo(p.dx, p.dy);
        }
      }
      BoardPainter._capPathBuffer.close();
      BoardPainter._fillPaint.color = ghostColor.withValues(alpha: 0.42);
      canvas.drawPath(BoardPainter._capPathBuffer, BoardPainter._fillPaint);
      BoardPainter._strokePaint
        ..color = ghostColor
        ..strokeWidth = 1.3;
      canvas.drawPath(BoardPainter._capPathBuffer, BoardPainter._strokePaint);
    } else {
      BoardPainter._fillPaint.color = ghostColor.withValues(alpha: 0.42);
      canvas.drawOval(
        Rect.fromCenter(center: c, width: grx * 2, height: gry * 2),
        BoardPainter._fillPaint,
      );
      BoardPainter._strokePaint
        ..color = ghostColor
        ..strokeWidth = 1.3;
      canvas.drawOval(
        Rect.fromCenter(center: c, width: grx * 2, height: gry * 2),
        BoardPainter._strokePaint,
      );
    }

    final br = grx * 1.18;
    final bh = gry * 1.25;
    final arm = math.max(3.5, br * 0.36);
    BoardPainter._strokePaint
      ..color = _q(_isIso ? const Color(0xFFFF2020) : XpLunaColors.noirAmber)
      ..strokeWidth = 1.6;

    canvas.drawLine(Offset(c.dx - br + arm, c.dy - bh),
        Offset(c.dx - br, c.dy - bh), BoardPainter._strokePaint);
    canvas.drawLine(Offset(c.dx - br, c.dy - bh), Offset(c.dx - br, c.dy + bh),
        BoardPainter._strokePaint);
    canvas.drawLine(Offset(c.dx - br, c.dy + bh),
        Offset(c.dx - br + arm, c.dy + bh), BoardPainter._strokePaint);
    canvas.drawLine(Offset(c.dx + br - arm, c.dy - bh),
        Offset(c.dx + br, c.dy - bh), BoardPainter._strokePaint);
    canvas.drawLine(Offset(c.dx + br, c.dy - bh), Offset(c.dx + br, c.dy + bh),
        BoardPainter._strokePaint);
    canvas.drawLine(Offset(c.dx + br, c.dy + bh),
        Offset(c.dx + br - arm, c.dy + bh), BoardPainter._strokePaint);
  }

  void _ensureCoordLabelCache(int n, int fontBucket, double fs) {
    if (BoardPainter._cachedCoordBoardSize == n &&
        BoardPainter._cachedCoordFontBucket == fontBucket &&
        BoardPainter._cachedCoordBitDepth == graphics.bitDepth &&
        BoardPainter._cachedCoordIsIso == _isIso) {
      return;
    }
    BoardPainter._cachedCoordBoardSize = n;
    BoardPainter._cachedCoordFontBucket = fontBucket;
    BoardPainter._cachedCoordBitDepth = graphics.bitDepth;
    BoardPainter._cachedCoordIsIso = _isIso;
    final style = TextStyle(
      color: _q(_isIso ? const Color(0xFFD8D8D8) : const Color(0xFF93A1BF))
          .withValues(alpha: _isIso ? 0.85 : 0.72),
      fontSize: fs,
      fontFamily: 'ShareTechMono',
      fontWeight: FontWeight.bold,
    );
    BoardPainter._cachedColLabels = List<TextPainter>.generate(n, (i) {
      final charCode = i < 8 ? 65 + i : 66 + i;
      return TextPainter(
        text: TextSpan(text: String.fromCharCode(charCode), style: style),
        textDirection: TextDirection.ltr,
      )..layout();
    }, growable: false);
    BoardPainter._cachedRowLabels = List<TextPainter>.generate(n, (i) {
      return TextPainter(
        text: TextSpan(text: '${i + 1}', style: style),
        textDirection: TextDirection.ltr,
      )..layout();
    }, growable: false);
  }

  void _queueCoordLabels(List<DrawQueueItem> queue, Canvas canvas) {
    final n = boardSize;
    final n1 = n - 1.0;
    final fs = (_s * 0.25).clamp(5.0, 13.0);
    final fontBucket = (fs * 10).round();
    final quantizedFs = fontBucket / 10.0;
    _ensureCoordLabelCache(n, fontBucket, quantizedFs);

    for (int i = 0; i < n; i++) {
      final iy = i.toDouble();
      final zLeft = _cam.cameraZ(-0.78, iy, 0.01) - 0.03;
      queue.add(DrawQueueItem(zLeft, () {
        final lp = _proj(-0.78, iy, 0.01);
        BoardPainter._cachedColLabels[i]
            .paint(canvas, lp + Offset(-quantizedFs * 0.5, -quantizedFs * 0.5));
      }));
      final zRight = _cam.cameraZ(n1 + 0.58, iy, 0.01) - 0.03;
      queue.add(DrawQueueItem(zRight, () {
        final rp = _proj(n1 + 0.58, iy, 0.01);
        BoardPainter._cachedRowLabels[i]
            .paint(canvas, rp + Offset(0, -quantizedFs * 0.5));
      }));
    }
  }

  void _queueScoringOverlay(List<DrawQueueItem> queue, Canvas canvas) {
    final territory = scoringTerritory;
    if (territory == null || territory.isEmpty) return;
    for (final entry in territory.entries) {
      final col = _q(_worldMap.stoneStyle(entry.value).baseColor);
      final bx = entry.key.x.toDouble();
      final by = entry.key.y.toDouble();
      final zScore = _cam.cameraZ(bx, by, 0.02) - 0.02;
      queue.add(DrawQueueItem(zScore, () {
        final c = _proj(bx, by, 0.02);
        final half = _scaleAt(bx, by, 0.02) * 0.17;
        BoardPainter._fillPaint.color = col.withValues(alpha: 0.16);
        canvas.drawCircle(c, half * 1.5, BoardPainter._fillPaint);

        final path = BoardPainter._diamondPathBuffer
          ..reset()
          ..moveTo(c.dx, c.dy - half)
          ..lineTo(c.dx + half * 0.75, c.dy)
          ..lineTo(c.dx, c.dy + half)
          ..lineTo(c.dx - half * 0.75, c.dy)
          ..close();
        BoardPainter._fillPaint.color = col.withValues(alpha: 0.78);
        canvas.drawPath(path, BoardPainter._fillPaint);
      }));
    }
  }

  void _queueHubRingsAndDissolves(List<DrawQueueItem> queue, Canvas canvas) {
    final dyn = dynamics;
    if (dyn == null || staticAtmosphere) return;

    if (_isIso) {
      for (final ring in dyn.hubRings) {
        final bx = ring.pos.x.toDouble();
        final by = ring.pos.y.toDouble();
        final alpha = (1.0 - ring.age / 2.5).clamp(0.0, 1.0) * 0.72;
        if (alpha <= 0.01) continue;
        final col = _q(const Color(0xFFFFFFFF));
        final zRing = _cam.cameraZ(bx, by, 0.015) - 0.02;
        queue.add(DrawQueueItem(zRing, () {
          final p = _proj(bx, by, 0.015);
          final s = _scaleAt(bx, by, 0.015);
          final rx = (0.14 + ring.age * 0.38) * s;
          final ry = math.max(rx * 0.28, rx * _sinEl);
          BoardPainter._strokePaint
            ..color = col.withValues(alpha: alpha)
            ..strokeWidth = 1.1;
          canvas.drawOval(
            Rect.fromCenter(center: p, width: rx * 2, height: ry * 2),
            BoardPainter._strokePaint,
          );
        }));
      }
    }

    for (final dr in dyn.dissolveRings) {
      final bx = dr.pos.x.toDouble();
      final by = dr.pos.y.toDouble();
      final alpha = (1.0 - dr.age / 0.8).clamp(0.0, 1.0);
      if (alpha <= 0.01) continue;
      final col = _q(_worldMap.stoneStyle(dr.color).baseColor);
      final zDissolve = _cam.cameraZ(bx, by, 0.04) - 0.03;
      queue.add(DrawQueueItem(zDissolve, () {
        final p = _proj(bx, by, 0.04);
        final s = _scaleAt(bx, by, 0.04);
        final side = (0.22 + dr.age * 0.65) * s;
        BoardPainter._strokePaint
          ..color = col.withValues(alpha: alpha)
          ..strokeWidth = 1.5;
        canvas.drawRect(
          Rect.fromCenter(center: p, width: side, height: side * 0.7),
          BoardPainter._strokePaint,
        );
      }));
    }
  }

  void _queueStonesAndEvents(
    List<DrawQueueItem> queue,
    Canvas canvas,
    BoardEnvironmentEvent? activeEvent,
    double envProgress,
  ) {
    final activeBums = (!_isIso && graphics.showCity && !staticAtmosphere)
        ? (steamBums ?? dynamics?.steamBums)
        : null;
    final hasBums = activeBums != null && activeBums.bums.isNotEmpty;

    if (activeEvent != null || hasBums) {
      final eventCtx = BoardEventRenderContext(
        board: board,
        boardSize: boardSize,
        scale: _s,
        azimuth: azimuth,
        elevation: elevation,
        bitDepth: graphics.bitDepth,
        proj: _proj,
        depthOf: _depthOf,
      );
      if (activeEvent != null) {
        final eventDepth = activeEvent.depthAt(envProgress, _depthOf);
        final zEvent = _cam.cameraZFromDepth(eventDepth) - 0.04;
        queue.add(DrawQueueItem(zEvent, () {
          activeEvent.paint(canvas, eventCtx, envProgress);
        }));
      }
      if (hasBums) {
        activeBums.queueBums(queue, canvas, cam: _cam, ctx: eventCtx);
      }
    }

    for (final e in board.stones.entries) {
      if (!_isStoneVisibleThisFrame(e.key, e.value)) continue;
      final bx = e.key.x.toDouble();
      final by = e.key.y.toDouble();
      final zStone = _cam.cameraZ(bx, by, 0.08) - 0.05;
      queue.add(DrawQueueItem(zStone, () {
        _draw3dNoirPuck(canvas, e.key, e.value, e.key == lastPlaced);
      }));
    }
  }

  /// Renders HTML-exact 3-band stepped pixel-shaded indie stones while
  /// preserving the 4 distinct per-team 3D polygon silhouettes (`BoardPainter._teamShapes`).
  void _draw3dNoirPuck(
    Canvas canvas,
    Position pos,
    StoneColor sc,
    bool isLast,
  ) {
    final stoneStyle = _worldMap.stoneStyle(sc);
    final shape = BoardPainter._teamShapes[sc]!;
    final sides = shape.sides;
    final bx = pos.x.toDouble();
    final by = pos.y.toDouble();

    final surfY = _elev(bx, by);
    final dropY = staticAtmosphere ? 0.0 : (dynamics?.dropOffsetOf(pos) ?? 0.0);
    final baseZ = surfY + dropY;
    final localS = _scaleAt(bx, by, surfY);

    final rOuter = shape.outerScale;
    final rCap = rOuter * 0.94;
    const hMid = 0.14;
    const hTop = 0.21;

    final bandLo = _q(stoneStyle.bandLo);
    final bandMid = _q(stoneStyle.bandMid);
    final bandHi = _q(stoneStyle.bandHi);
    final spec = _q(stoneStyle.capFill);
    final edge = _q(stoneStyle.rimColor);

    final cBot = _proj(bx, by, surfY + 0.004);
    final cTop = _proj(bx, by, baseZ + hTop + 0.004);

    final rx = rOuter * localS;
    final ry = math.max(rx * 0.25, rx * _sinEl);

    // Contact shadow matching HTML opacity (0.45 iso / 0.55 noir).
    final dropScale = (1.0 - (dropY / 1.4) * 0.45).clamp(0.55, 1.0);
    BoardPainter._fillPaint.color =
        const Color(0xFF000000).withValues(alpha: _isIso ? 0.45 : 0.55);
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(cBot.dx + rx * 0.10, cBot.dy + ry * 0.10),
        width: rx * 2.0 * dropScale,
        height: ry * 2.0 * dropScale,
      ),
      BoardPainter._fillPaint,
    );

    // Project 3 polygon rings: bottom, mid skirt, top stepped dome cap.
    for (int i = 0; i < sides; i++) {
      final ox = shape.cos[i] * rOuter;
      final oy = shape.sin[i] * rOuter;
      final cx = shape.cos[i] * rCap;
      final cy = shape.sin[i] * rCap;
      BoardPainter._botPts[i] = _proj(bx + ox, by + oy, baseZ);
      BoardPainter._rimPts[i] = _proj(bx + ox, by + oy, baseZ + hMid);
      BoardPainter._capPts[i] = _proj(bx + cx, by + cy, baseZ + hTop);
    }

    // Extruded vertical casing skirt & chamfer in solid `bandLo`.
    BoardPainter._fillPaint.color = bandLo;
    for (int i = 0; i < sides; i++) {
      final dotView = shape.faceNx[i] * _sinAz + shape.faceNy[i] * _cosAz;
      if (dotView <= -0.05) continue;
      final next = (i + 1) % sides;
      canvas.drawPath(
          _quad(BoardPainter._rimPts[i], BoardPainter._rimPts[next],
              BoardPainter._botPts[next], BoardPainter._botPts[i]),
          BoardPainter._fillPaint);
      canvas.drawPath(
          _quad(BoardPainter._capPts[i], BoardPainter._capPts[next],
              BoardPainter._rimPts[next], BoardPainter._rimPts[i]),
          BoardPainter._fillPaint);
    }

    void drawCapRing(double scale, Offset shift, Color fill) {
      BoardPainter._capPathBuffer.reset();
      for (int i = 0; i < sides; i++) {
        final p = cTop + (BoardPainter._capPts[i] - cTop) * scale + shift;
        if (i == 0) {
          BoardPainter._capPathBuffer.moveTo(p.dx, p.dy);
        } else {
          BoardPainter._capPathBuffer.lineTo(p.dx, p.dy);
        }
      }
      BoardPainter._capPathBuffer.close();
      BoardPainter._fillPaint.color = fill;
      canvas.drawPath(BoardPainter._capPathBuffer, BoardPainter._fillPaint);
    }

    // Stepped 3-band indie dome fill: bandLo -> shifted bandMid -> shifted bandHi.
    drawCapRing(1.0, Offset.zero, bandLo);
    drawCapRing(0.84, Offset(-rx * 0.12, -ry * 0.12), bandMid);
    drawCapRing(0.56, Offset(-rx * 0.22, -ry * 0.22), bandHi);

    // Sharp top-left pixel specular dot.
    final specW = math.max(1.8, (rx * 0.22).roundToDouble());
    final specH = math.max(1.8, (ry * 0.18).roundToDouble());
    BoardPainter._fillPaint.color = spec;
    canvas.drawRect(
      Rect.fromLTWH(
        (cTop.dx - rx * 0.34).roundToDouble(),
        (cTop.dy - ry * 0.32).roundToDouble(),
        specW,
        specH,
      ),
      BoardPainter._fillPaint,
    );

    // Crisp 1px outer dome rim outline.
    BoardPainter._capPathBuffer.reset();
    BoardPainter._capPathBuffer
        .moveTo(BoardPainter._capPts[0].dx, BoardPainter._capPts[0].dy);
    for (int i = 1; i < sides; i++) {
      BoardPainter._capPathBuffer
          .lineTo(BoardPainter._capPts[i].dx, BoardPainter._capPts[i].dy);
    }
    BoardPainter._capPathBuffer.close();
    BoardPainter._strokePaint
      ..color = edge
      ..strokeWidth = 1.05;
    canvas.drawPath(BoardPainter._capPathBuffer, BoardPainter._strokePaint);

    // Crisp hollow last-move square matching HTML (`isLast`).
    if (isLast) {
      final sq = math.max(3.5, (rx * 0.42).roundToDouble());
      final useLightMarker = stoneStyle.bandHi.computeLuminance() < 0.25;
      BoardPainter._strokePaint
        ..color = useLightMarker ? Colors.white : const Color(0xFF000000)
        ..strokeWidth = 1.4;
      canvas.drawRect(
        Rect.fromCenter(center: cTop, width: sq, height: sq),
        BoardPainter._strokePaint,
      );
    }

    _drawSignalLostScanlines(canvas, sc, cTop, rx);
  }
}
