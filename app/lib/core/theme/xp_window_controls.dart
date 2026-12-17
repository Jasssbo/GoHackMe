import 'package:flutter/material.dart';

/// Standard Windows XP Luna titlebar caption button glyphs.
enum XpCaptionIcon {
  minimize,
  maximize,
  close,
}

/// Glossy Windows XP Luna titlebar caption button (`_`, `□`, or `×`) with
/// crisp white rim, hover highlight, pressed inversion, and pixel-sharp glyph.
class XpCaptionButton extends StatefulWidget {
  final XpCaptionIcon icon;
  final VoidCallback? onTap;
  final String? semanticsLabel;
  final double size;

  const XpCaptionButton({
    super.key,
    required this.icon,
    this.onTap,
    this.semanticsLabel,
    this.size = 20,
  });

  @override
  State<XpCaptionButton> createState() => _XpCaptionButtonState();
}

class _XpCaptionButtonState extends State<XpCaptionButton> {
  bool _hovered = false;
  bool _pressed = false;

  String get _defaultLabel {
    switch (widget.icon) {
      case XpCaptionIcon.minimize:
        return 'Minimize';
      case XpCaptionIcon.maximize:
        return 'Maximize';
      case XpCaptionIcon.close:
        return 'Close';
    }
  }

  @override
  Widget build(BuildContext context) {
    final isClose = widget.icon == XpCaptionIcon.close;
    final fillColor = isClose
        ? (_pressed
            ? const Color(0xFFB82E14)
            : _hovered
                ? const Color(0xFFF05638)
                : const Color(0xFFE04324))
        : (_pressed
            ? const Color(0xFF174AB8)
            : _hovered
                ? const Color(0xFF3B7BF6)
                : const Color(0xFF2567E8));
    final enabled = widget.onTap != null;

    return Semantics(
      button: true,
      enabled: enabled,
      label: widget.semanticsLabel ?? _defaultLabel,
      child: MouseRegion(
        cursor: enabled ? SystemMouseCursors.click : SystemMouseCursors.basic,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() {
          _hovered = false;
          _pressed = false;
        }),
        child: GestureDetector(
          onTap: widget.onTap,
          onTapDown: enabled ? (_) => setState(() => _pressed = true) : null,
          onTapUp: enabled ? (_) => setState(() => _pressed = false) : null,
          onTapCancel: enabled ? () => setState(() => _pressed = false) : null,
          child: Container(
            width: widget.size,
            height: widget.size,
            decoration: BoxDecoration(
              color: fillColor,
              borderRadius: BorderRadius.zero,
              border: Border.all(
                color: Colors.white,
                width: 1,
              ),
            ),
            child: CustomPaint(
              painter: _XpCaptionGlyphPainter(icon: widget.icon),
            ),
          ),
        ),
      ),
    );
  }
}

class _XpCaptionGlyphPainter extends CustomPainter {
  final XpCaptionIcon icon;

  const _XpCaptionGlyphPainter({required this.icon});

  @override
  void paint(Canvas canvas, Size size) {
    final shadowPaint = Paint()
      ..color = const Color(0xAA00124A)
      ..isAntiAlias = false;
    final fgPaint = Paint()
      ..color = Colors.white
      ..isAntiAlias = false;

    final w = size.width;
    final h = size.height;

    switch (icon) {
      case XpCaptionIcon.minimize:
        final barW = (w * 0.44).roundToDouble();
        final left = ((w - barW) * 0.5).floorToDouble();
        final top = (h * 0.65).floorToDouble();
        canvas.drawRect(Rect.fromLTWH(left + 1, top + 1, barW, 2), shadowPaint);
        canvas.drawRect(Rect.fromLTWH(left, top, barW, 2), fgPaint);

      case XpCaptionIcon.maximize:
        final box = (w * 0.50).roundToDouble();
        final left = ((w - box) * 0.5).floorToDouble();
        final top = ((h - box) * 0.5).floorToDouble();
        // Top thick window titlebar line + thin frame.
        void drawBox(double dx, double dy, Paint p) {
          canvas.drawRect(Rect.fromLTWH(left + dx, top + dy, box, 2.5), p);
          canvas.drawRect(
            Rect.fromLTWH(left + dx, top + dy + box - 1.5, box, 1.5),
            p,
          );
          canvas.drawRect(Rect.fromLTWH(left + dx, top + dy, 1.5, box), p);
          canvas.drawRect(
            Rect.fromLTWH(left + dx + box - 1.5, top + dy, 1.5, box),
            p,
          );
        }

        drawBox(1, 1, shadowPaint);
        drawBox(0, 0, fgPaint);

      case XpCaptionIcon.close:
        final pad = (w * 0.28).floorToDouble();
        final stroke = Paint()
          ..color = Colors.white
          ..strokeWidth = 2.0
          ..strokeCap = StrokeCap.square
          ..isAntiAlias = false;
        final shadowStroke = Paint()
          ..color = const Color(0xAA3A0600)
          ..strokeWidth = 2.0
          ..strokeCap = StrokeCap.square
          ..isAntiAlias = false;
        canvas.drawLine(
          Offset(pad + 1, pad + 1),
          Offset(w - pad + 1, h - pad + 1),
          shadowStroke,
        );
        canvas.drawLine(
          Offset(w - pad + 1, pad + 1),
          Offset(pad + 1, h - pad + 1),
          shadowStroke,
        );
        canvas.drawLine(Offset(pad, pad), Offset(w - pad, h - pad), stroke);
        canvas.drawLine(Offset(w - pad, pad), Offset(pad, h - pad), stroke);
    }
  }

  @override
  bool shouldRepaint(_XpCaptionGlyphPainter oldDelegate) =>
      oldDelegate.icon != icon;
}

/// Crisp 8-bit pixel-art GoHackMe board/node emblem painted without anti-aliasing
/// for the Windows XP titlebar and taskbar active-window tab.
class XpWindowIcon extends StatelessWidget {
  final double size;

  const XpWindowIcon({super.key, this.size = 16});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: const CustomPaint(
        painter: _XpWindowIconPainter(),
      ),
    );
  }
}

class _XpWindowIconPainter extends CustomPainter {
  const _XpWindowIconPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final u = size.width / 8.0;
    final bg = Paint()
      ..color = const Color(0xFF0C1428)
      ..isAntiAlias = false;
    final border = Paint()
      ..color = Colors.white
      ..isAntiAlias = false;
    final grid = Paint()
      ..color = const Color(0xFF2858A8)
      ..isAntiAlias = false;
    final cyanNode = Paint()
      ..color = const Color(0xFF38C8D8)
      ..isAntiAlias = false;
    final violetNode = Paint()
      ..color = const Color(0xFFB840E0)
      ..isAntiAlias = false;
    final greenNode = Paint()
      ..color = const Color(0xFF57D94A)
      ..isAntiAlias = false;

    // Outer white frame + dark board interior.
    canvas.drawRect(Rect.fromLTWH(0, 0, size.width, size.height), border);
    canvas.drawRect(
      Rect.fromLTWH(u, u, size.width - u * 2, size.height - u * 2),
      bg,
    );

    // 2x2 pixel board trace lines.
    canvas.drawRect(Rect.fromLTWH(u * 2.5, u, u * 0.6, u * 6), grid);
    canvas.drawRect(Rect.fromLTWH(u * 4.9, u, u * 0.6, u * 6), grid);
    canvas.drawRect(Rect.fromLTWH(u, u * 2.5, u * 6, u * 0.6), grid);
    canvas.drawRect(Rect.fromLTWH(u, u * 4.9, u * 6, u * 0.6), grid);

    // Three 2x2 pixel Go nodes.
    canvas.drawRect(Rect.fromLTWH(u * 1.8, u * 1.8, u * 1.8, u * 1.8), cyanNode);
    canvas.drawRect(
      Rect.fromLTWH(u * 4.4, u * 4.4, u * 1.8, u * 1.8),
      violetNode,
    );
    canvas.drawRect(
      Rect.fromLTWH(u * 4.4, u * 1.8, u * 1.8, u * 1.8),
      greenNode,
    );
  }

  @override
  bool shouldRepaint(_XpWindowIconPainter oldDelegate) => false;
}
