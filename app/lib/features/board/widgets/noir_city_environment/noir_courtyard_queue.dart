part of '../noir_city_environment.dart';

abstract final class NoirCourtyardQueue {
  NoirCourtyardQueue._();

  /// Enqueues recessed `#0A1C24` courtyard shafts with slatted iron steam grates,
  /// muted industrial vent totems, and cool-grey pixel steam wisps inside each
  /// 2×2 interior territory cutout.
  static void queueInBoardSteamGrates(
    List<DrawQueueItem> queue,
    Canvas canvas, {
    required BoardCamera3D cam,
    required List<({double x, double y})> centers,
    required double simTime,
    required bool staticMode,
    required ColorBitDepth bitDepth,
    bool quantizePalette = true,
  }) {
    if (centers.isEmpty) return;

    Color qc(Color c) => quantizePalette ? quantizeColor(c, bitDepth) : c;
    Offset proj(double bx, double by, double y) => cam.project(bx, by, y);

    final shaftFill = qc(const Color(0xFF0A1C24));
    final collarCol = qc(const Color(0xFF2D3342));
    final slatCol = qc(const Color(0xFF3A4254));
    final totemBaseRoof = qc(const Color(0xFF1F2433));
    final totemUpperRoof = qc(const Color(0xFF262B3B));
    final totemWallA = qc(const Color(0xFF141722));
    final totemWallB = qc(const Color(0xFF0E1018));
    final steamCol = qc(const Color(0xFFB8C4CC));

    for (final c in centers) {
      final kx = c.x;
      final ky = c.y;
      const r = 0.96;
      const yBasin = -0.29;
      final zBasin = cam.cameraZ(kx, ky, yBasin) + 0.08;
      queue.add(DrawQueueItem(zBasin, () {
        final p0 = proj(kx - r, ky - r, yBasin);
        final p1 = proj(kx + r, ky - r, yBasin);
        final p2 = proj(kx + r, ky + r, yBasin);
        final p3 = proj(kx - r, ky + r, yBasin);
        _drawQuad(canvas, p0, p1, p2, p3, shaftFill, collarCol, lineW: 1.0);

        NoirCityEnvironment._strokePaint
          ..color = slatCol
          ..strokeWidth = 1.1;
        for (int s = 1; s <= 7; s++) {
          final frac = s / 8.0;
          final offset = -r + frac * (r * 2.0);
          canvas.drawLine(
            proj(kx - r * 0.88, ky + offset, -0.26),
            proj(kx + r * 0.88, ky + offset, -0.26),
            NoirCityEnvironment._strokePaint,
          );
        }
      }));

      _queueBox(
        queue,
        canvas,
        cam,
        bx: kx,
        by: ky,
        y0: -0.29,
        y1: 0.14,
        sx: 0.56,
        sz: 0.56,
        roof: totemBaseRoof,
        wallA: totemWallA,
        wallB: totemWallB,
        border: slatCol,
        lineW: 0.9,
      );
      _queueBox(
        queue,
        canvas,
        cam,
        bx: kx,
        by: ky,
        y0: 0.14,
        y1: 0.42,
        sx: 0.24,
        sz: 0.24,
        roof: totemUpperRoof,
        wallA: totemWallA,
        wallB: totemWallB,
        border: slatCol,
        lineW: 0.8,
      );
    }

    if (!staticMode) {
      for (int i = 0; i < 16; i++) {
        final c = centers[i % centers.length];
        final phase = (i * 1.13) % (math.pi * 2);
        final speed = 0.34 + (i % 3) * 0.12;
        final yMod = ((i * 0.19) + simTime * speed) % 1.35;
        final sx = c.x + math.sin(simTime * 1.3 + phase) * 0.24;
        final sy = c.y + math.cos(simTime * 1.05 + phase) * 0.24;
        final wy = 0.05 + yMod;
        final zWisp = cam.cameraZ(sx, sy, wy) - 0.02;
        final alpha =
            (math.sin((yMod / 1.35) * math.pi) * 0.24).clamp(0.0, 0.28);
        if (alpha <= 0.02) continue;
        queue.add(DrawQueueItem(zWisp, () {
          final sp = proj(sx, sy, wy);
          final sc = cam.scaleAt(sx, sy, wy);
          final sizePx = math.max(1.8, sc * 0.11);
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

  /// Enqueues recessed Austerity 1-bit ink ponds with minimalist Torii Gates,
  /// swimming pixel koi, and water ripples inside interior [centers] (or outside
  /// opposite corners when [centers] is empty).
  static void queueAusterityCourtyards(
    List<DrawQueueItem> queue,
    Canvas canvas, {
    required BoardCamera3D cam,
    required int boardSize,
    required double simTime,
    required bool staticMode,
    required ColorBitDepth bitDepth,
    bool quantizePalette = true,
    bool showDither = true,
    List<({double x, double y})> centers = const [],
  }) {
    Color qc(Color c) => quantizePalette ? quantizeColor(c, bitDepth) : c;
    Offset proj(double bx, double by, double y) => cam.project(bx, by, y);
    final n1 = boardSize - 1.0;
    final sinEl = math.sin(cam.elevation).clamp(0.28, 1.0);
    final white = qc(const Color(0xFFFFFFFF));
    final black = qc(const Color(0xFF000000));
    final red = qc(const Color(0xFFFF2020));
    final redDark = qc(const Color(0xFF880000));

    final isInterior = centers.isNotEmpty;
    final courtyards = isInterior
        ? [for (final c in centers) (c.x, c.y)]
        : [
            (-1.45, -1.45),
            (n1 + 1.45, n1 + 1.45),
          ];
    final halfExtent = isInterior ? 0.96 : 0.62;
    final pondY = isInterior ? -0.29 : -0.31;

    for (int idx = 0; idx < courtyards.length; idx++) {
      final (kx, ky) = courtyards[idx];
      final zPond = cam.cameraZ(kx, ky, pondY) + 0.04;
      queue.add(DrawQueueItem(zPond, () {
        final p0 = proj(kx - halfExtent, ky - halfExtent, pondY);
        final p1 = proj(kx + halfExtent, ky - halfExtent, pondY);
        final p2 = proj(kx + halfExtent, ky + halfExtent, pondY);
        final p3 = proj(kx - halfExtent, ky + halfExtent, pondY);
        _drawQuad(canvas, p0, p1, p2, p3, black, white);
      }));

      // Minimal 1-bit Austerity Torii Gate (white stippled pillars + red cap)
      _queueBox(
        queue,
        canvas,
        cam,
        bx: kx - 0.34,
        by: ky,
        y0: -0.31,
        y1: 0.56,
        sx: 0.11,
        sz: 0.11,
        roof: white,
        wallA: black,
        wallB: black,
        border: white,
        lineW: 0.9,
        stipple: showDither,
      );
      _queueBox(
        queue,
        canvas,
        cam,
        bx: kx + 0.34,
        by: ky,
        y0: -0.31,
        y1: 0.56,
        sx: 0.11,
        sz: 0.11,
        roof: white,
        wallA: black,
        wallB: black,
        border: white,
        lineW: 0.9,
        stipple: showDither,
      );
      _queueBox(
        queue,
        canvas,
        cam,
        bx: kx,
        by: ky,
        y0: 0.39,
        y1: 0.47,
        sx: 0.92,
        sz: 0.11,
        roof: white,
        wallA: black,
        wallB: black,
        border: white,
        lineW: 0.8,
      );
      _queueBox(
        queue,
        canvas,
        cam,
        bx: kx,
        by: ky,
        y0: 0.56,
        y1: 0.68,
        sx: 1.12,
        sz: 0.15,
        roof: red,
        wallA: redDark,
        wallB: redDark,
        border: black,
        lineW: 0.9,
      );

      if (!staticMode) {
        // Tiny swimming 1-bit pixel koi.
        for (int k = 0; k < 2; k++) {
          final ang = simTime * 0.85 + k * math.pi + idx * 1.2;
          final fx = kx + math.cos(ang) * 0.38;
          final fy = ky + math.sin(ang * 2.0) * 0.24;
          final zKoi = cam.cameraZ(fx, fy, -0.27) - 0.01;
          queue.add(DrawQueueItem(zKoi, () {
            final kp = proj(fx, fy, -0.27);
            NoirCityEnvironment._fillPaint.color = k == 0 ? white : red;
            canvas.drawRect(
              Rect.fromCenter(center: kp, width: 4.5, height: 2.2),
              NoirCityEnvironment._fillPaint,
            );
          }));
        }

        // Expanding white water ripples in the ink pond.
        final age = (simTime + idx * 1.25) % 2.5;
        final zRing = cam.cameraZ(kx, ky, -0.28) + 0.01;
        queue.add(DrawQueueItem(zRing, () {
          final rp = proj(kx, ky, -0.28);
          final rs = cam.scaleAt(kx, ky, -0.28);
          final alpha = (1.0 - age / 2.5).clamp(0.0, 1.0) * 0.78;
          final rad = (0.12 + age * 0.28) * rs;
          NoirCityEnvironment._strokePaint
            ..color = white.withValues(alpha: alpha)
            ..strokeWidth = 1.0;
          canvas.drawOval(
            Rect.fromCenter(
                center: rp, width: rad * 2, height: rad * 2 * sinEl),
            NoirCityEnvironment._strokePaint,
          );
        }));
      }
    }
  }

  static void _queueBox(
    List<DrawQueueItem> queue,
    Canvas canvas,
    BoardCamera3D cam, {
    required double bx,
    required double by,
    required double y0,
    required double y1,
    required double sx,
    required double sz,
    required Color roof,
    required Color wallA,
    required Color wallB,
    required Color border,
    double lineW = 0.8,
    bool stipple = false,
  }) {
    final midY = (y0 + y1) * 0.5;
    final vz = cam.cameraZ(bx, by, midY);
    queue.add(DrawQueueItem(vz, () {
      final hx = sx * 0.5;
      final hz = sz * 0.5;
      final t00 = cam.project(bx - hx, by - hz, y1);
      final t10 = cam.project(bx + hx, by - hz, y1);
      final t11 = cam.project(bx + hx, by + hz, y1);
      final t01 = cam.project(bx - hx, by + hz, y1);
      final b00 = cam.project(bx - hx, by - hz, y0);
      final b10 = cam.project(bx + hx, by - hz, y0);
      final b11 = cam.project(bx + hx, by + hz, y0);
      final b01 = cam.project(bx - hx, by + hz, y0);

      final sides = [
        (
          a: t00,
          b: t10,
          c: b10,
          d: b00,
          nx: 0.0,
          nz: -1.0,
          mx: bx,
          mz: by - hz,
          col: wallA
        ),
        (
          a: t10,
          b: t11,
          c: b11,
          d: b10,
          nx: 1.0,
          nz: 0.0,
          mx: bx + hx,
          mz: by,
          col: wallB
        ),
        (
          a: t11,
          b: t01,
          c: b01,
          d: b11,
          nx: 0.0,
          nz: 1.0,
          mx: bx,
          mz: by + hz,
          col: wallA
        ),
        (
          a: t01,
          b: t00,
          c: b00,
          d: b01,
          nx: -1.0,
          nz: 0.0,
          mx: bx - hx,
          mz: by,
          col: wallB
        ),
      ];

      for (final f in sides) {
        if (cam.isFaceVisible(f.nx, 0.0, f.nz, f.mx, f.mz, midY)) {
          final stippleShader = stipple
              ? (f.nx == 0.0
                  ? AusterityStipplePatterns.shaderA()
                  : AusterityStipplePatterns.shaderB())
              : null;
          if (stippleShader != null) {
            NoirCityEnvironment._polyPath
              ..reset()
              ..moveTo(f.a.dx, f.a.dy)
              ..lineTo(f.b.dx, f.b.dy)
              ..lineTo(f.c.dx, f.c.dy)
              ..lineTo(f.d.dx, f.d.dy)
              ..close();
            NoirCityEnvironment._fillPaint.shader = stippleShader;
            canvas.drawPath(
                NoirCityEnvironment._polyPath, NoirCityEnvironment._fillPaint);
            NoirCityEnvironment._fillPaint.shader = null;
            NoirCityEnvironment._strokePaint
              ..color = border
              ..strokeWidth = lineW;
            canvas.drawPath(NoirCityEnvironment._polyPath,
                NoirCityEnvironment._strokePaint);
          } else {
            _drawQuad(canvas, f.a, f.b, f.c, f.d, f.col, border, lineW: lineW);
            if (stipple) {
              _drawStippleHatch(canvas, f.a, f.b, f.c, f.d, border);
            }
          }
        }
      }
      if (cam.isFaceVisible(0.0, 1.0, 0.0, bx, by, y1)) {
        _drawQuad(canvas, t00, t10, t11, t01, roof, border, lineW: lineW);
      }
    }));
  }

  static void _drawStippleHatch(
    Canvas canvas,
    Offset a,
    Offset b,
    Offset c,
    Offset d,
    Color dotCol,
  ) {
    NoirCityEnvironment._strokePaint
      ..color = dotCol.withValues(alpha: 0.55)
      ..strokeWidth = 0.8;
    for (int i = 1; i <= 3; i++) {
      final f = i / 4.0;
      final p0 = Offset.lerp(a, d, f)!;
      final p1 = Offset.lerp(b, c, f)!;
      canvas.drawLine(p0, p1, NoirCityEnvironment._strokePaint);
    }
  }

  static void _drawQuad(
    Canvas canvas,
    Offset a,
    Offset b,
    Offset c,
    Offset d,
    Color fill,
    Color border, {
    double lineW = 0.8,
  }) {
    NoirCityEnvironment._polyPath
      ..reset()
      ..moveTo(a.dx, a.dy)
      ..lineTo(b.dx, b.dy)
      ..lineTo(c.dx, c.dy)
      ..lineTo(d.dx, d.dy)
      ..close();
    NoirCityEnvironment._fillPaint.color = fill;
    canvas.drawPath(
        NoirCityEnvironment._polyPath, NoirCityEnvironment._fillPaint);
    NoirCityEnvironment._strokePaint
      ..color = border
      ..strokeWidth = lineW;
    canvas.drawPath(
        NoirCityEnvironment._polyPath, NoirCityEnvironment._strokePaint);
  }
}
