part of '../noir_city_environment.dart';

abstract final class NoirWorldQueue {
  NoirWorldQueue._();

  static void _drawBuildingDoor(
    Canvas canvas, {
    required WorldBuildingSpec def,
    required double bx,
    required double by,
    required bool faceZ,
    required double sign,
    required double y0,
    required double y1,
    required double sx,
    required double sz,
    required double unit,
    required double doorOpen,
    required ColorBitDepth bitDepth,
    required BoardProjectFn proj,
  }) {
    final span = faceZ ? sx : sz;
    final dw = math.min(0.28, span * 0.14);
    final doorH = math.min(unit * 0.48, (y1 - y0) * 0.36);
    final yDoor = y0 + doorH;
    final nx = faceZ ? 0.0 : sign;
    final nz = faceZ ? sign : 0.0;
    final tx = faceZ ? 1.0 : 0.0;
    final tz = faceZ ? 0.0 : 1.0;

    final wallX = faceZ ? bx : bx + sign * (sx * 0.5 + 0.024);
    final wallZ = faceZ ? by + sign * (sz * 0.5 + 0.024) : by;

    final pBotL = proj(wallX - tx * dw, wallZ - tz * dw, y0);
    final pBotR = proj(wallX + tx * dw, wallZ + tz * dw, y0);
    final pTopR = proj(wallX + tx * dw, wallZ + tz * dw, yDoor);
    final pTopL = proj(wallX - tx * dw, wallZ - tz * dw, yDoor);

    final open = doorOpen.clamp(0.0, 1.0);
    final warmColor = quantizeColor(
      def.landmark == NoirLandmark.cafe.id
          ? const Color(0xFF42B5A0)
          : const Color(0xFFC49752),
      bitDepth,
    );

    if (open > 0.02) {
      // Muted doorway spillover light on the wet asphalt.
      final reach = 0.85 * open;
      final outHalf = dw * (1.25 + 0.65 * open);
      final s0 = proj(wallX - tx * dw, wallZ - tz * dw, y0 + 0.005);
      final s1 = proj(wallX + tx * dw, wallZ + tz * dw, y0 + 0.005);
      final s2 = proj(
        wallX + nx * reach + tx * outHalf,
        wallZ + nz * reach + tz * outHalf,
        y0 + 0.005,
      );
      final s3 = proj(
        wallX + nx * reach - tx * outHalf,
        wallZ + nz * reach - tz * outHalf,
        y0 + 0.005,
      );
      NoirCityEnvironment._polyPath
        ..reset()
        ..moveTo(s0.dx, s0.dy)
        ..lineTo(s1.dx, s1.dy)
        ..lineTo(s2.dx, s2.dy)
        ..lineTo(s3.dx, s3.dy)
        ..close();
      NoirCityEnvironment._fillPaint.color =
          warmColor.withValues(alpha: 0.30 * open);
      canvas.drawPath(
          NoirCityEnvironment._polyPath, NoirCityEnvironment._fillPaint);
    }

    // Recessed dark doorway frame (or dim slit glow when swung open).
    final interiorColor = open > 0.02
        ? warmColor.withValues(alpha: (0.40 + 0.50 * open).clamp(0.0, 1.0))
        : quantizeColor(const Color(0xFF06070B), bitDepth);
    NoirCourtyardQueue._drawQuad(
      canvas,
      pTopL,
      pTopR,
      pBotR,
      pBotL,
      interiorColor,
      quantizeColor(const Color(0xFF34384A), bitDepth),
    );

    if (open > 0.02) {
      // Swung door leaf pivoting outward from left jamb.
      final theta = open * (math.pi * 0.48);
      final leafLen = dw * 2.0;
      final edgeX = (wallX - tx * dw) +
          tx * leafLen * math.cos(theta) +
          nx * leafLen * math.sin(theta);
      final edgeZ = (wallZ - tz * dw) +
          tz * leafLen * math.cos(theta) +
          nz * leafLen * math.sin(theta);
      final leafTop = proj(edgeX, edgeZ, yDoor);
      final leafBot = proj(edgeX, edgeZ, y0);
      NoirCourtyardQueue._drawQuad(
        canvas,
        pTopL,
        leafTop,
        leafBot,
        pBotL,
        quantizeColor(const Color(0xFF15161F), bitDepth),
        quantizeColor(const Color(0xFF45495C), bitDepth),
      );
    }

    // Subtle lintel / canopy line over the doorway.
    NoirCityEnvironment._strokePaint
      ..color = quantizeColor(def.signColor, bitDepth).withValues(alpha: 0.65)
      ..strokeWidth = 1.2;
    canvas.drawLine(pTopL, pTopR, NoirCityEnvironment._strokePaint);
  }

  /// Enqueues the entire 3D Noir skyline, streetlamps, recessed neon kiosks,
  /// steam wisps, and 3D perspective rain into one shared z-sorted [queue].
  static void queueNoirWorld(
    List<DrawQueueItem> queue,
    Canvas canvas, {
    required BoardCamera3D cam,
    required int boardSize,
    required double pulse,
    required double simTime,
    required bool staticMode,
    required bool showRain,
    required ColorBitDepth bitDepth,
    bool quantizePalette = true,
    bool includePerimeterGrates = true,
    Map<String, double> doorOpenAmounts = const {},
  }) {
    Color qc(Color c) => quantizePalette ? quantizeColor(c, bitDepth) : c;
    Offset proj(double bx, double by, double y) => cam.project(bx, by, y);

    final map = WorldMapRegistry.forStyle(BoardWorldStyle.noir3d);
    final buildings = map.buildings;
    final cx = (boardSize - 1) / 2.0;
    final half = cx;
    final n1 = boardSize - 1.0;
    final unit = math.max(1.0, boardSize * 0.11);
    final cosAz = math.cos(cam.azimuth);
    final sinAz = math.sin(cam.azimuth);

    for (int i = 0; i < buildings.length; i++) {
      final def = buildings[i];
      final g = NoirCityEnvironment._buildingGeometry(def, boardSize);
      final rz = cam.depthOf(g.bx, g.by);
      final heightScale = rz > half * 0.72 ? 0.28 : 1.0;
      final h = def.heightMul * unit * 2.55 * heightScale;
      const y0 = -0.32;
      final y1 = y0 + h;

      NoirCourtyardQueue._queueBox(
        queue,
        canvas,
        cam,
        bx: g.bx,
        by: g.by,
        y0: y0,
        y1: y1,
        sx: g.sx,
        sz: g.sz,
        roof: qc(def.roof),
        wallA: qc(def.wallA),
        wallB: qc(def.wallB),
        border: const Color(0xFF07080D),
        lineW: 0.8,
      );

      if (def.hasTower && heightScale >= 0.5) {
        NoirCourtyardQueue._queueBox(
          queue,
          canvas,
          cam,
          bx: g.bx - g.sx * 0.14,
          by: g.by + g.sz * 0.12,
          y0: y1,
          y1: y1 + unit * 0.36,
          sx: g.sx * 0.34,
          sz: g.sz * 0.34,
          roof: qc(const Color(0xFF282B38)),
          wallA: qc(const Color(0xFF14161F)),
          wallB: qc(const Color(0xFF0C0E14)),
          border: const Color(0xFF07080D),
          lineW: 0.7,
        );
        final ax = g.bx + g.sx * 0.18;
        final az = g.by - g.sz * 0.15;
        final ayTop = y1 + unit * 0.62;
        final zAnt = cam.cameraZ(ax, az, ayTop);
        final beaconCol = qc(
          (simTime > 0.0 ? math.sin(simTime * 3.0 + i) > 0 : pulse > 0.5)
              ? const Color(0xFFC82D44)
              : const Color(0xFF4A0D18),
        );
        queue.add(DrawQueueItem(zAnt, () {
          final a0 = proj(ax, az, y1);
          final a1 = proj(ax, az, ayTop);
          NoirCityEnvironment._strokePaint
            ..color = qc(const Color(0xFF4D5468))
            ..strokeWidth = 1.0;
          canvas.drawLine(a0, a1, NoirCityEnvironment._strokePaint);
          NoirCityEnvironment._fillPaint.color = beaconCol;
          canvas.drawRect(
            Rect.fromCenter(center: a1, width: 2.4, height: 2.4),
            NoirCityEnvironment._fillPaint,
          );
        }));
      }

      if (heightScale >= 0.5) {
        if (def.hasDoor) {
          final doorFaceVisible =
              g.faceZ ? (g.sign * cosAz > 0.05) : (g.sign * sinAz > 0.05);
          if (doorFaceVisible) {
            final doorOpen = def.landmark != null
                ? (doorOpenAmounts[def.landmark!] ?? 0.0)
                : 0.0;
            final wx = g.faceZ ? g.bx : g.bx + g.sign * (g.sx * 0.5 + 0.025);
            final wz = g.faceZ ? g.by + g.sign * (g.sz * 0.5 + 0.025) : g.by;
            final zDoor = cam.cameraZ(wx, wz, y0 + 0.25) - 0.03;
            queue.add(DrawQueueItem(zDoor, () {
              _drawBuildingDoor(
                canvas,
                def: def,
                bx: g.bx,
                by: g.by,
                faceZ: g.faceZ,
                sign: g.sign,
                y0: y0,
                y1: y1,
                sx: g.sx,
                sz: g.sz,
                unit: unit,
                doorOpen: doorOpen,
                bitDepth: bitDepth,
                proj: proj,
              );
            }));
          }
        }

        // Sparse, occasionally flickering industrial window slits.
        final winColorBase = qc(def.windowColor);
        for (double wy = y0 + unit * 0.58;
            wy < y1 - unit * 0.35;
            wy += unit * 0.56) {
          for (final off in const [-0.30, 0.0, 0.30]) {
            final hash = ((wy * 5 + off * 7 + i * 3).floor()).abs();
            if ((hash % 5) == 0 || (hash & 3) == 0) continue;
            final wx = g.faceZ
                ? g.bx + off * g.sx
                : g.bx + g.sign * (g.sx * 0.5 + 0.02);
            final wz = g.faceZ
                ? g.by + g.sign * (g.sz * 0.5 + 0.02)
                : g.by + off * g.sz;
            final wzDepth = cam.cameraZ(wx, wz, wy) - 0.02;
            final paneFlicker = !staticMode && (hash % 7 == 0)
                ? (math.sin(simTime * 15.0 + hash) > -0.35 ? 0.72 : 0.18)
                : 0.72;
            final winColor = winColorBase.withValues(alpha: paneFlicker);
            queue.add(DrawQueueItem(wzDepth, () {
              final wp = proj(wx, wz, wy);
              final s = cam.scaleAt(wx, wz, wy);
              final ww = math.max(1.8, s * 0.11);
              final wh = math.max(1.8, s * 0.14);
              NoirCityEnvironment._fillPaint.color = winColor;
              canvas.drawRect(
                Rect.fromCenter(center: wp, width: ww, height: wh),
                NoirCityEnvironment._fillPaint,
              );
            }));
          }
        }

        // Independently flickering neon sign.
        if (def.sign != null) {
          final sxPos = g.faceZ ? g.bx : g.bx + g.sign * (g.sx * 0.5 + 0.06);
          final szPos = g.faceZ ? g.by + g.sign * (g.sz * 0.5 + 0.06) : g.by;
          final syPos = y0 + unit * 1.15;
          final zSign = cam.cameraZ(sxPos, szPos, syPos) - 0.03;
          final flicker = simTime > 0.0
              ? (math.sin(simTime * 11.0 + i * 3.0) > -0.82 ? 0.94 : 0.30)
              : ((i % 2 == 0 || pulse > 0.12) ? 0.92 : 0.42);
          final signCol = qc(def.signColor);

          queue.add(DrawQueueItem(zSign, () {
            final sp = proj(sxPos, szPos, syPos);
            final s = cam.scaleAt(sxPos, szPos, syPos);
            final bw = math.max(16.0, s * 0.58);
            final bh = math.max(8.0, s * 0.25);
            final rect = Rect.fromCenter(center: sp, width: bw, height: bh);
            NoirCityEnvironment._fillPaint.color =
                const Color(0xFF07080C).withValues(alpha: flicker);
            canvas.drawRect(rect, NoirCityEnvironment._fillPaint);
            NoirCityEnvironment._strokePaint
              ..color = signCol.withValues(alpha: flicker)
              ..strokeWidth = 1.0;
            canvas.drawRect(rect, NoirCityEnvironment._strokePaint);

            final fs = (bh * 0.60).clamp(5.5, 11.5);
            final bucket = (fs * 4).round();
            final key =
                '${def.sign}_${bucket}_${bitDepth.code}_${quantizePalette ? 1 : 0}';
            final tp = NoirCityEnvironment._cachedSignPainter(
              key,
              () => TextPainter(
                text: TextSpan(
                  text: def.sign,
                  style: TextStyle(
                    color: signCol,
                    fontSize: bucket / 4.0,
                    fontFamily: 'ShareTechMono',
                    fontWeight: FontWeight.bold,
                  ),
                ),
                textDirection: TextDirection.ltr,
              )..layout(),
            );
            tp.paint(canvas, sp - Offset(tp.width * 0.5, tp.height * 0.5));
          }));
        }
      }
    }

    // 4 Corner Noir Streetlamps around the perimeter.
    final lampOff = math.max(0.85, boardSize * 0.10);
    final sodiumPool = qc(const Color(0xFFC49752));
    final lampHead = qc(const Color(0xFFD6B574));
    for (final (lx, ly) in [
      (-lampOff, -lampOff),
      (n1 + lampOff, -lampOff),
      (n1 + lampOff, n1 + lampOff),
      (-lampOff, n1 + lampOff),
    ]) {
      final zLamp = cam.cameraZ(lx, ly, 0.5);
      queue.add(DrawQueueItem(zLamp, () {
        final base = proj(lx, ly, -0.30);
        final top = proj(lx, ly, 1.05);
        final ls = cam.scaleAt(lx, ly, -0.30);
        NoirCityEnvironment._fillPaint.color =
            sodiumPool.withValues(alpha: 0.10);
        canvas.drawOval(
          Rect.fromCenter(center: base, width: ls * 1.15, height: ls * 0.62),
          NoirCityEnvironment._fillPaint,
        );
        NoirCityEnvironment._strokePaint
          ..color = const Color(0xFF343A4A)
          ..strokeWidth = 1.6;
        canvas.drawLine(base, top, NoirCityEnvironment._strokePaint);
        NoirCityEnvironment._fillPaint.color = lampHead;
        canvas.drawRect(
          Rect.fromCenter(center: top, width: 3.5, height: 3.5),
          NoirCityEnvironment._fillPaint,
        );
      }));
    }

    // 2 Perimeter Utility Junction Boxes & Alley Grates (muted industrial steel, no neon bursts).
    if (includePerimeterGrates) {
      final courtyards = [
        (-1.45, -1.45),
        (n1 + 1.45, n1 + 1.45),
      ];
      final steelEdge = qc(map.plaza.edge);
      final pondFill = qc(map.plaza.basin);
      for (int idx = 0; idx < courtyards.length; idx++) {
        final (kx, ky) = courtyards[idx];
        final zBasin = cam.cameraZ(kx, ky, -0.30) + 0.04;
        queue.add(DrawQueueItem(zBasin, () {
          final p0 = proj(kx - 0.58, ky - 0.58, -0.31);
          final p1 = proj(kx + 0.58, ky - 0.58, -0.31);
          final p2 = proj(kx + 0.58, ky + 0.58, -0.31);
          final p3 = proj(kx - 0.58, ky + 0.58, -0.31);
          NoirCourtyardQueue._drawQuad(
              canvas, p0, p1, p2, p3, pondFill, steelEdge);
        }));

        NoirCourtyardQueue._queueBox(
          queue,
          canvas,
          cam,
          bx: kx,
          by: ky,
          y0: -0.31,
          y1: 0.20,
          sx: 0.42,
          sz: 0.42,
          roof: qc(const Color(0xFF1A1E28)),
          wallA: qc(const Color(0xFF11141C)),
          wallB: qc(const Color(0xFF0A0C12)),
          border: steelEdge,
          lineW: 0.9,
        );
        NoirCourtyardQueue._queueBox(
          queue,
          canvas,
          cam,
          bx: kx,
          by: ky,
          y0: 0.20,
          y1: 0.48,
          sx: 0.16,
          sz: 0.16,
          roof: qc(const Color(0xFF2B3140)),
          wallA: qc(const Color(0xFF151822)),
          wallB: qc(const Color(0xFF0E1018)),
          border: steelEdge,
          lineW: 0.8,
        );
      }

      // Rising alley steam wisps above the two perimeter grates.
      if (!staticMode) {
        final steamCol = qc(const Color(0xFFB8C4CC));
        for (int i = 0; i < 12; i++) {
          final (kx, ky) = courtyards[i & 1];
          final phase = (i * 0.87) % (math.pi * 2);
          final speed = 0.35 + (i % 3) * 0.14;
          final yMod = ((i * 0.21) + simTime * speed) % 1.45;
          final sx = kx + math.sin(simTime * 1.4 + phase) * 0.24;
          final sy = ky + math.cos(simTime * 1.1 + phase) * 0.24;
          final wz = cam.cameraZ(sx, sy, -0.18 + yMod);
          final alpha =
              (math.sin((yMod / 1.45) * math.pi) * 0.26).clamp(0.0, 0.28);
          if (alpha <= 0.02) continue;
          queue.add(DrawQueueItem(wz, () {
            final sp = proj(sx, sy, -0.18 + yMod);
            final s = cam.scaleAt(sx, sy, -0.18 + yMod);
            final sizePx = math.max(2.0, s * 0.12);
            NoirCityEnvironment._fillPaint.color =
                steamCol.withValues(alpha: alpha);
            canvas.drawRect(
              Rect.fromCenter(center: sp, width: sizePx, height: sizePx * 0.72),
              NoirCityEnvironment._fillPaint,
            );
          }));
        }
      }
    }

    // 48 perspective 3D rain streaks sorted natively in depth.
    if (showRain && !staticMode) {
      queue3dRain(
        queue,
        canvas,
        cam: cam,
        boardSize: boardSize,
        simTime: simTime,
        staticMode: staticMode,
        bitDepth: bitDepth,
        quantizePalette: quantizePalette,
      );
    }
  }

  /// Enqueues 48 depth-sorted 3D falling rain streaks around the board.
  static void queue3dRain(
    List<DrawQueueItem> queue,
    Canvas canvas, {
    required BoardCamera3D cam,
    required int boardSize,
    required double simTime,
    required bool staticMode,
    required ColorBitDepth bitDepth,
    bool quantizePalette = true,
    bool isIso = false,
  }) {
    if (staticMode) return;
    Color qc(Color c) => quantizePalette ? quantizeColor(c, bitDepth) : c;
    Offset proj(double bx, double by, double y) => cam.project(bx, by, y);
    final n1 = boardSize - 1.0;
    final rainCol = isIso
        ? qc(const Color(0xFF788292)).withValues(alpha: 0.42)
        : qc(const Color(0xFFA5C8EB)).withValues(alpha: 0.25);
    final span = boardSize + 4.4;
    final maxH = math.max(3.6, boardSize * 0.58);
    for (int i = 0; i < 48; i++) {
      final seedX = (((i * 73 + 17) % 100) / 100.0 - 0.5) * span;
      final seedZ = (((i * 41 + 31) % 100) / 100.0 - 0.5) * span;
      final seedY = ((i * 59 + 11) % 100) / 100.0;
      final speed = 2.6 + (i % 4) * 0.55;
      final rawY = (seedY * maxH - simTime * speed) % maxH;
      final yy = rawY < 0 ? rawY + maxH : rawY;
      final bx = n1 * 0.5 + seedX;
      final by = n1 * 0.5 + seedZ;
      final zDrop = cam.cameraZ(bx, by, yy);
      queue.add(DrawQueueItem(zDrop, () {
        final a = proj(bx, by, yy);
        final b = proj(bx - 0.10, by, yy - 0.32);
        NoirCityEnvironment._strokePaint
          ..color = rainCol
          ..strokeWidth = 1.0;
        canvas.drawLine(a, b, NoirCityEnvironment._strokePaint);
      }));
    }
  }
}
