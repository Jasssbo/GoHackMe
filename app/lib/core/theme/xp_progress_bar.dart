import 'package:flutter/material.dart';

/// Color variants for [XpProgressBar] modeled on Windows XP Luna `luna.msstyles`.
enum XpProgressVariant {
  green,
  amber,
  red,
}

/// Authentic squared Windows XP segmented progress bar with recessed white track
/// and flat rectangular pixel chunks.
class XpProgressBar extends StatelessWidget {
  final double value;
  final XpProgressVariant variant;
  final double height;
  final double? width;
  final double chunkWidth;
  final double chunkGap;
  final String? semanticsLabel;

  const XpProgressBar({
    super.key,
    required this.value,
    this.variant = XpProgressVariant.green,
    this.height = 13,
    this.width,
    this.chunkWidth = 7,
    this.chunkGap = 2,
    this.semanticsLabel,
  });

  @override
  Widget build(BuildContext context) {
    final clamped = value.clamp(0.0, 1.0);
    final track = Container(
      width: width,
      height: height,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.zero,
        border: Border.all(color: const Color(0xFF686868), width: 1),
      ),
      child: Container(
        padding: const EdgeInsets.all(2),
        decoration: const BoxDecoration(
          border: Border(
            top: BorderSide(color: Color(0xFFBEBEBE), width: 1),
            left: BorderSide(color: Color(0xFFBEBEBE), width: 1),
            right: BorderSide(color: Color(0xFFFFFFFF), width: 1),
            bottom: BorderSide(color: Color(0xFFFFFFFF), width: 1),
          ),
        ),
        child: CustomPaint(
          painter: _XpProgressChunkPainter(
            value: clamped,
            variant: variant,
            chunkWidth: chunkWidth,
            chunkGap: chunkGap,
          ),
          child: const SizedBox.expand(),
        ),
      ),
    );

    return Semantics(
      label: semanticsLabel ?? 'Progress',
      value: '${(clamped * 100).round()}%',
      child: track,
    );
  }
}

class _XpProgressChunkPainter extends CustomPainter {
  final double value;
  final XpProgressVariant variant;
  final double chunkWidth;
  final double chunkGap;

  const _XpProgressChunkPainter({
    required this.value,
    required this.variant,
    required this.chunkWidth,
    required this.chunkGap,
  });

  @override
  void paint(Canvas canvas, Size size) {
    if (size.width <= 0 || size.height <= 0 || value <= 0) return;

    final step = chunkWidth + chunkGap;
    if (step <= 0) return;

    final totalSlots = ((size.width + chunkGap) / step).floor().clamp(1, 120);
    final filledSlots = (value * totalSlots).round().clamp(1, totalSlots);

    final (fillColor, edgeColor, highlightColor) = _paletteFor(variant);

    final bodyPaint = Paint()
      ..color = fillColor
      ..isAntiAlias = false;
    final edgePaint = Paint()
      ..color = edgeColor
      ..isAntiAlias = false;
    final highlightPaint = Paint()
      ..color = highlightColor
      ..isAntiAlias = false;

    for (int i = 0; i < filledSlots; i++) {
      final left = i * step;
      if (left >= size.width) break;
      final right = (left + chunkWidth).clamp(0.0, size.width);
      final w = right - left;
      if (w < 1.5) break;

      final rect = Rect.fromLTWH(left, 0, w, size.height);
      canvas.drawRect(rect, bodyPaint);

      // Crisp 1px top & left highlight.
      canvas.drawRect(Rect.fromLTWH(left, 0, w, 1), highlightPaint);
      canvas.drawRect(Rect.fromLTWH(left, 0, 1, size.height), highlightPaint);

      // Crisp 1px dark right & bottom shadow edge.
      canvas.drawRect(
        Rect.fromLTWH(right - 1, 0, 1, size.height),
        edgePaint,
      );
      canvas.drawRect(
        Rect.fromLTWH(left, size.height - 1, w, 1),
        edgePaint,
      );
    }
  }

  (Color, Color, Color) _paletteFor(XpProgressVariant v) {
    switch (v) {
      case XpProgressVariant.green:
        return (
          const Color(0xFF28A828),
          const Color(0xFF1A731A),
          const Color(0xFF66D166),
        );
      case XpProgressVariant.amber:
        return (
          const Color(0xFFD98A00),
          const Color(0xFF8F5E00),
          const Color(0xFFF7C948),
        );
      case XpProgressVariant.red:
        return (
          const Color(0xFFD42C18),
          const Color(0xFF7D1105),
          const Color(0xFFF06D5E),
        );
    }
  }

  @override
  bool shouldRepaint(_XpProgressChunkPainter oldDelegate) =>
      oldDelegate.value != value ||
      oldDelegate.variant != variant ||
      oldDelegate.chunkWidth != chunkWidth ||
      oldDelegate.chunkGap != chunkGap;
}
