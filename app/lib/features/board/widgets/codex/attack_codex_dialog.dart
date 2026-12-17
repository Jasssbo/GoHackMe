import 'package:flutter/material.dart';
import 'package:go_engine/go_engine.dart';

import '../../../../core/theme/xp_luna_theme.dart';

/// Windows XP Help-style reference panel listing all attack payloads and effects.
class AttackCodex extends StatefulWidget {
  final EdgeInsetsGeometry padding;

  const AttackCodex({
    super.key,
    this.padding = const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
  });

  /// Opens the fullscreen Windows XP Attack Codex modal.
  static void showModal(BuildContext context) {
    showGeneralDialog(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Close ATTACK_CODEX',
      barrierColor: Colors.black.withValues(alpha: 0.65),
      transitionDuration: const Duration(milliseconds: 160),
      transitionBuilder: (ctx, anim, _, child) => FadeTransition(
        opacity: anim,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.97, end: 1.0).animate(anim),
          child: child,
        ),
      ),
      pageBuilder: (ctx, _, __) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Material(
              color: Colors.transparent,
              child: XpDialogShell(
                title: '// ATTACK_CODEX',
                closeLabel: '[X]',
                onClose: () => Navigator.of(ctx).pop(),
                child: Flexible(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const XpPanelHeader(
                        'HELP_INDEX :: PAYLOAD_SPECIFICATIONS',
                      ),
                      Expanded(
                        child: Container(
                          color: XpLunaColors.surfaceBeige,
                          padding: const EdgeInsets.all(10),
                          child: Container(
                            decoration: BoxDecoration(
                              color: Colors.white,
                              border: Border.all(
                                color: XpLunaColors.sunkenBorder,
                                width: 1,
                              ),
                            ),
                            child: SingleChildScrollView(
                              padding: const EdgeInsets.all(10),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: AttackCard.all.map((card) {
                                  return Container(
                                    margin: const EdgeInsets.only(bottom: 8),
                                    padding: const EdgeInsets.fromLTRB(
                                        12, 10, 12, 10),
                                    decoration: BoxDecoration(
                                      color: XpLunaColors.surfaceBeigeLight,
                                      border: Border.all(
                                        color: XpLunaColors.panelBorder,
                                        width: 1,
                                      ),
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            Container(
                                              width: 8,
                                              height: 8,
                                              margin: const EdgeInsets.only(
                                                  right: 8),
                                              color: XpLunaColors.selectionBlue,
                                            ),
                                            Expanded(
                                              child: Text(
                                                card.terminalName,
                                                style: const TextStyle(
                                                  color: XpLunaColors.headerText,
                                                  fontSize: 13,
                                                  letterSpacing: 0.6,
                                                  fontFamily: XpLunaColors
                                                      .xpTitleFontFamily,
                                                  fontFamilyFallback: XpLunaColors
                                                      .xpTitleFontFallback,
                                                  fontWeight: FontWeight.bold,
                                                ),
                                              ),
                                            ),
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                      horizontal: 6,
                                                      vertical: 2),
                                              decoration: BoxDecoration(
                                                color: Colors.white,
                                                border: Border.all(
                                                  color: XpLunaColors
                                                      .sunkenBorder,
                                                ),
                                              ),
                                              child: Text(
                                                '${card.subnetCost} SN',
                                                style: const TextStyle(
                                                  color:
                                                      XpLunaColors.textPrimary,
                                                  fontSize: 11,
                                                  fontFamily: XpLunaColors
                                                      .xpTitleFontFamily,
                                                  fontFamilyFallback: XpLunaColors
                                                      .xpTitleFontFallback,
                                                  fontWeight: FontWeight.bold,
                                                ),
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 6),
                                        Text(
                                          card.description,
                                          style: const TextStyle(
                                            color: XpLunaColors.textPrimary,
                                            fontSize: 11.5,
                                            letterSpacing: 0.2,
                                            height: 1.5,
                                            fontFamily:
                                                XpLunaColors.xpFontFamily,
                                            fontFamilyFallback:
                                                XpLunaColors.xpFontFallback,
                                          ),
                                        ),
                                      ],
                                    ),
                                  );
                                }).toList(),
                              ),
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
        );
      },
    );
  }

  @override
  State<AttackCodex> createState() => _AttackCodexState();
}

class _AttackCodexState extends State<AttackCodex> {
  void _openFullscreen(BuildContext context) {
    AttackCodex.showModal(context);
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: widget.padding,
      child: XpButton(
        label: '// ATTACK_CODEX',
        icon: Icons.menu_book_rounded,
        variant: XpButtonVariant.green,
        onTap: () => _openFullscreen(context),
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 6),
        fontSize: 9.5,
      ),
    );
  }
}
