import 'package:flutter/material.dart';

/// Chunky 8-bit `nes_ui`-style stepped-corner container for retro HUD badges,
/// command cards, and alert banners inside the Windows XP window shell.
class XpPixelFrame extends StatelessWidget {
  final Widget child;
  final Color backgroundColor;
  final Color borderColor;
  final Color? innerHighlightColor;
  final Color? innerShadowColor;
  final double pixelSize;
  final EdgeInsetsGeometry padding;

  const XpPixelFrame({
    super.key,
    required this.child,
    required this.backgroundColor,
    required this.borderColor,
    this.innerHighlightColor,
    this.innerShadowColor,
    this.pixelSize = 2.0,
    this.padding = const EdgeInsets.all(4),
  });

  @override
  Widget build(BuildContext context) {
    final inset = pixelSize;
    return CustomPaint(
      painter: _XpPixelFramePainter(
        backgroundColor: backgroundColor,
        borderColor: borderColor,
        innerHighlightColor: innerHighlightColor,
        innerShadowColor: innerShadowColor,
        pixelSize: pixelSize,
      ),
      child: Padding(
        padding: EdgeInsets.all(inset).add(padding),
        child: child,
      ),
    );
  }
}

class _XpPixelFramePainter extends CustomPainter {
  final Color backgroundColor;
  final Color borderColor;
  final Color? innerHighlightColor;
  final Color? innerShadowColor;
  final double pixelSize;

  const _XpPixelFramePainter({
    required this.backgroundColor,
    required this.borderColor,
    this.innerHighlightColor,
    this.innerShadowColor,
    required this.pixelSize,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final p = pixelSize;
    if (size.width <= p * 2 || size.height <= p * 2) return;

    final w = size.width;
    final h = size.height;

    final bgPaint = Paint()
      ..color = backgroundColor
      ..isAntiAlias = false;

    // Crisp 90-degree squared interior.
    canvas.drawRect(Rect.fromLTWH(p, p, w - p * 2, h - p * 2), bgPaint);

    // Optional Win32 inner bevel highlights inside the squared perimeter.
    if (innerHighlightColor != null) {
      final hiPaint = Paint()
        ..color = innerHighlightColor!
        ..isAntiAlias = false;
      canvas.drawRect(Rect.fromLTWH(p, p, w - p * 2, 1), hiPaint);
      canvas.drawRect(Rect.fromLTWH(p, p, 1, h - p * 2), hiPaint);
    }
    if (innerShadowColor != null) {
      final shPaint = Paint()
        ..color = innerShadowColor!
        ..isAntiAlias = false;
      canvas.drawRect(
        Rect.fromLTWH(p, h - p - 1, w - p * 2, 1),
        shPaint,
      );
      canvas.drawRect(
        Rect.fromLTWH(w - p - 1, p, 1, h - p * 2),
        shPaint,
      );
    }

    final borderPaint = Paint()
      ..color = borderColor
      ..isAntiAlias = false;

    // Crisp 90-degree squared outer border.
    canvas.drawRect(Rect.fromLTWH(0, 0, w, p), borderPaint);
    canvas.drawRect(Rect.fromLTWH(0, h - p, w, p), borderPaint);
    canvas.drawRect(Rect.fromLTWH(0, p, p, h - p * 2), borderPaint);
    canvas.drawRect(Rect.fromLTWH(w - p, p, p, h - p * 2), borderPaint);
  }

  @override
  bool shouldRepaint(_XpPixelFramePainter oldDelegate) =>
      oldDelegate.backgroundColor != backgroundColor ||
      oldDelegate.borderColor != borderColor ||
      oldDelegate.innerHighlightColor != innerHighlightColor ||
      oldDelegate.innerShadowColor != innerShadowColor ||
      oldDelegate.pixelSize != pixelSize;
}
