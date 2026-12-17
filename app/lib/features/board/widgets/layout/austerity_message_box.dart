import 'package:flutter/material.dart';

import '../../../../core/theme/xp_luna_theme.dart';

/// Pokémon/Undertale-style monochrome pixel dialogue box for Austerity world
/// citations, spanning the full board viewport width with multi-line wrapping.
class AusterityMessageBox extends StatelessWidget {
  final String message;
  final double width;
  final double maxHeight;
  final VoidCallback onAdvance;
  final VoidCallback onDismiss;

  const AusterityMessageBox({
    super.key,
    required this.message,
    required this.width,
    required this.maxHeight,
    required this.onAdvance,
    required this.onDismiss,
  });

  /// Computes the message box width: the full [boardWidth] minus the 10px
  /// left/right margins, so the dialogue spans the whole board viewport.
  static double computeWidth(double boardWidth) {
    const horizontalMargin = 20.0; // 10px left + 10px right
    return (boardWidth - horizontalMargin).clamp(0.0, double.infinity);
  }

  /// Message font size: compact on narrow (mobile) boards so the citation
  /// doesn't eat the viewport, slightly larger on wide boards.
  static double messageFontSize(double boxWidth) =>
      boxWidth < 600.0 ? 10.5 : 12.0;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      button: true,
      label: 'Austerity message: $message. Tap for next message.',
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onAdvance,
          child: SizedBox(
            width: width,
            child: XpPixelFrame(
              pixelSize: 2.5,
              backgroundColor: const Color(0xF2000000),
              borderColor: Colors.white,
              padding: const EdgeInsets.all(2.5),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minHeight: 44,
                  maxHeight: maxHeight,
                ),
                child: Container(
                  decoration: BoxDecoration(
                    border: Border.all(
                      color: const Color(0xFFD8D8D8),
                      width: 1.4,
                    ),
                  ),
                  padding: const EdgeInsets.fromLTRB(10, 7, 8, 5),
                  child: SingleChildScrollView(
                    physics: const ClampingScrollPhysics(),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Text(
                                message,
                                softWrap: true,
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: messageFontSize(width),
                                  fontFamily: XpLunaColors.monoFontFamily,
                                  height: 1.38,
                                  letterSpacing: 0.25,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Semantics(
                              button: true,
                              label: 'Dismiss austerity message',
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onTap: onDismiss,
                                child: const Padding(
                                  padding: EdgeInsets.fromLTRB(4, 0, 2, 4),
                                  child: Text(
                                    '[×]',
                                    style: TextStyle(
                                      color: Color(0xFFB8B8B8),
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.bold,
                                      fontFamily: XpLunaColors.monoFontFamily,
                                      height: 1.1,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 3),
                        const Align(
                          alignment: Alignment.bottomRight,
                          child: ExcludeSemantics(
                            child: Text(
                              '▼',
                              style: TextStyle(
                                color: Colors.white,
                                fontSize: 9.5,
                                fontFamily: XpLunaColors.monoFontFamily,
                                height: 1.0,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
