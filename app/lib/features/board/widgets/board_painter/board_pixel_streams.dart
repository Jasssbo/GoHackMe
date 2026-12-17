part of '../board_painter.dart';

/// Purged-stone pixel streams and the "signal lost" look of offline stones.
extension _BoardPixelStreams on BoardPainter {
  /// Enqueues every live [StonePixelStream]: square pixels in the stone's own
  /// shade bands, laid out on the stone's footprint, peeling off and
  /// streaming away (see [StonePixelStreamController.sample]).
  void _queuePixelStreams(List<DrawQueueItem> queue, Canvas canvas) {
    final streams = dynamics?.pixelStreams.streams;
    if (staticAtmosphere || streams == null || streams.isEmpty) return;

    for (final stream in streams) {
      if (stream.age < 0) continue;
      final bx = stream.pos.x.toDouble();
      final by = stream.pos.y.toDouble();
      final style = _worldMap.stoneStyle(stream.color);
      final tones = [
        _q(style.bandLo),
        _q(style.bandMid),
        _q(style.bandHi),
        _q(style.capFill),
      ];
      final surf = _elev(bx, by);
      final z = _cam.cameraZ(bx, by, 0.1) - 0.06;
      queue.add(DrawQueueItem(z, () {
        final cellPx = stream.cell * _scaleAt(bx, by, surf);
        for (final p in stream.pixels) {
          final s = StonePixelStreamController.sample(stream, p);
          if (s == null || s.alpha <= 0.02) continue;
          final c = _proj(bx + s.x, by + s.y, surf + s.z);
          final side = math.max(1.0, cellPx * s.size);
          BoardPainter._fillPaint.color =
              tones[p.tone].withValues(alpha: s.alpha);
          // Pixel-snapped squares keep the retro / 1-bit look crisp.
          canvas.drawRect(
            Rect.fromLTWH(
              (c.dx - side / 2).roundToDouble(),
              (c.dy - side / 2).roundToDouble(),
              side.roundToDouble(),
              side.roundToDouble(),
            ),
            BoardPainter._fillPaint,
          );
        }
      }));
    }
  }

  /// Whether the stone of [color] is drawn this frame. Offline players'
  /// stones drop out on a fast irregular rhythm, like a failing signal;
  /// with animations off they are always drawn (the scanlines from
  /// [_drawSignalLostScanlines] carry the state instead).
  bool _isStoneVisibleThisFrame(Position pos, StoneColor color) {
    if (!offlineColors.contains(color) || staticAtmosphere) return true;
    final t = _effectiveSimTime;
    final seed = (pos.x * 7 + pos.y * 13) * 0.37;
    final wave = math.sin(t * 11.0 + seed) + 0.6 * math.sin(t * 23.0 - seed);
    return wave > -0.9;
  }

  /// Dark horizontal scanlines over an offline player's stone at [top]
  /// (projected cap centre) with half-width [rx], in every graphics mode.
  void _drawSignalLostScanlines(
    Canvas canvas,
    StoneColor color,
    Offset top,
    double rx,
  ) {
    if (!offlineColors.contains(color)) return;
    final drift = staticAtmosphere ? 0.0 : (_effectiveSimTime * 6.0) % 3.0;
    BoardPainter._fillPaint.color =
        _q(const Color(0xFF000000)).withValues(alpha: 0.55);
    final w = rx * 1.5;
    final lineH = math.max(1.0, rx * 0.12);
    for (var i = -2; i <= 2; i++) {
      final y = top.dy + (i * 3.0 + drift) * lineH;
      canvas.drawRect(
        Rect.fromLTWH(
          (top.dx - w / 2).roundToDouble(),
          y.roundToDouble(),
          w.roundToDouble(),
          lineH.roundToDouble(),
        ),
        BoardPainter._fillPaint,
      );
    }
  }
}
