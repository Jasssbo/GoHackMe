import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_engine/go_engine.dart';

import '../../../../core/localization/app_localizations.dart';
import '../../../../core/theme/xp_luna_theme.dart';

// ── GameStatusStrip ───────────────────────────────────────────────────────

/// Windows XP Luna top titlebar & action strip displaying localized actions
/// (PASS, SAVE, UNDO, EXIT), active turn indicator, turn countdown, and
/// active PSYCHE duration timer.
class GameStatusStrip extends ConsumerWidget {
  final GameState state;
  final String localPlayerId;
  final VoidCallback? onPass;
  final VoidCallback? onSave;
  final VoidCallback? onExit;
  final VoidCallback? onUndo;
  final int turnSecondsLeft;
  final int? psycheSecondsLeft;

  const GameStatusStrip({
    super.key,
    required this.state,
    required this.localPlayerId,
    this.onPass,
    this.onSave,
    this.onExit,
    this.onUndo,
    this.turnSecondsLeft = 15,
    this.psycheSecondsLeft,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lang = ref.watch(localeProvider);
    final isMyTurn = state.currentPlayerId == localPlayerId;
    final canPass = isMyTurn && state.phase == GamePhase.attack;
    final isActive = state.phase != GamePhase.scoring;
    final urgentSeconds = turnSecondsLeft <= 5;
    final timerVariant = turnSecondsLeft <= 3
        ? XpProgressVariant.red
        : urgentSeconds
            ? XpProgressVariant.amber
            : XpProgressVariant.green;
    final timerProgress = (turnSecondsLeft / 15).clamp(0.0, 1.0);

    return LayoutBuilder(
      builder: (context, constraints) {
        final showInlineTimerBar = isActive && constraints.maxWidth >= 560;
        final showWindowCaptions = constraints.maxWidth >= 660;

        return Container(
          decoration: const BoxDecoration(
            color: XpLunaColors.titleBlue,
            border: Border(
              top: BorderSide(color: XpLunaColors.titleBlueHighlight, width: 1),
              bottom: BorderSide(color: XpLunaColors.windowInnerLo, width: 1),
            ),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
                child: Row(
                  children: [
                    const XpWindowIcon(size: 16),
                    const SizedBox(width: 6),
                    if (canPass && onPass != null) ...[
                      XpButton(
                        label: AppStrings.tr(lang, 'pass'),
                        variant: XpButtonVariant.amber,
                        onTap: onPass,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 3,
                        ),
                        fontSize: 9,
                      ),
                      const SizedBox(width: 6),
                    ],
                    if (isActive && onSave != null) ...[
                      XpButton(
                        label: AppStrings.tr(lang, 'save'),
                        variant: XpButtonVariant.green,
                        onTap: onSave,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 3,
                        ),
                        fontSize: 9,
                      ),
                      const SizedBox(width: 6),
                    ],
                    if (onUndo != null) ...[
                      XpButton(
                        label: AppStrings.tr(lang, 'undo'),
                        variant: XpButtonVariant.standard,
                        onTap: onUndo,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 3,
                        ),
                        fontSize: 9,
                      ),
                      const SizedBox(width: 6),
                    ],
                    Expanded(
                      child: Row(
                        children: [
                          Container(
                            width: 6,
                            height: 6,
                            margin: const EdgeInsets.only(right: 5),
                            decoration: BoxDecoration(
                              color:
                                  isMyTurn ? Colors.white : Colors.transparent,
                              border: Border.all(
                                color: Colors.white,
                                width: 1,
                              ),
                            ),
                          ),
                          Expanded(
                            child: Text(
                              isMyTurn
                                  ? state.currentPlayer.displayName
                                  : 'SIGNAL WAIT',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: isMyTurn
                                    ? Colors.white
                                    : const Color(0xFFD6E4FF),
                                fontSize: 10.5,
                                letterSpacing: 0.3,
                                fontWeight: isMyTurn
                                    ? FontWeight.bold
                                    : FontWeight.normal,
                                fontFamily: XpLunaColors.xpTitleFontFamily,
                                fontFamilyFallback:
                                    XpLunaColors.xpTitleFontFallback,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (isActive) ...[
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: const BoxDecoration(
                          color: Color(0xFF0A4C8E),
                          border: Border(
                            top: BorderSide(color: Color(0xFF042652), width: 1),
                            left:
                                BorderSide(color: Color(0xFF042652), width: 1),
                            right:
                                BorderSide(color: Color(0xFF6996E3), width: 1),
                            bottom:
                                BorderSide(color: Color(0xFF6996E3), width: 1),
                          ),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (showInlineTimerBar) ...[
                              XpProgressBar(
                                value: timerProgress,
                                variant: timerVariant,
                                width: 54,
                                height: 11,
                                chunkWidth: 5,
                                chunkGap: 1.5,
                                semanticsLabel: 'Turn time remaining',
                              ),
                              const SizedBox(width: 5),
                            ],
                            if (psycheSecondsLeft != null &&
                                psycheSecondsLeft! > 0) ...[
                              Semantics(
                                container: true,
                                excludeSemantics: true,
                                label: 'Psyche duration remaining',
                                value: '${psycheSecondsLeft}s',
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 4,
                                    vertical: 0.5,
                                  ),
                                  decoration: BoxDecoration(
                                    color: XpLunaColors.consoleBg,
                                    border: Border.all(
                                      color: XpLunaColors.noirNeonRed,
                                      width: 1,
                                    ),
                                  ),
                                  child: Text(
                                    '${psycheSecondsLeft}s',
                                    style: const TextStyle(
                                      color: XpLunaColors.noirNeonRed,
                                      fontSize: 9.5,
                                      letterSpacing: 0.4,
                                      fontFamily: XpLunaColors.xpFontFamily,
                                      fontFamilyFallback:
                                          XpLunaColors.xpFontFallback,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 5),
                            ],
                            Text(
                              '${turnSecondsLeft}s',
                              style: TextStyle(
                                color: urgentSeconds
                                    ? XpLunaColors.noirAmber
                                    : Colors.white,
                                fontSize: 9.5,
                                letterSpacing: 0.4,
                                fontFamily: XpLunaColors.xpFontFamily,
                                fontFamilyFallback: XpLunaColors.xpFontFallback,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    if (showWindowCaptions) ...[
                      const SizedBox(width: 6),
                      const XpCaptionButton(
                        icon: XpCaptionIcon.minimize,
                        size: 19,
                        semanticsLabel: 'Minimize window',
                      ),
                      const SizedBox(width: 3),
                      const XpCaptionButton(
                        icon: XpCaptionIcon.maximize,
                        size: 19,
                        semanticsLabel: 'Maximize window',
                      ),
                    ],
                    if (onExit != null) ...[
                      const SizedBox(width: 4),
                      XpButton(
                        label: AppStrings.tr(lang, 'exit'),
                        variant: XpButtonVariant.red,
                        onTap: onExit,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 3,
                        ),
                        fontSize: 9,
                      ),
                    ],
                  ],
                ),
              ),
              if (isActive && !showInlineTimerBar)
                Container(
                  padding: const EdgeInsets.fromLTRB(7, 2, 7, 3),
                  decoration: const BoxDecoration(
                    color: Color(0xFF08397A),
                    border: Border(
                      top: BorderSide(color: Color(0xFF042652), width: 1),
                    ),
                  ),
                  child: XpProgressBar(
                    value: timerProgress,
                    variant: timerVariant,
                    height: 8,
                    chunkWidth: 6,
                    chunkGap: 2,
                    semanticsLabel: 'Turn time remaining',
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

// ── AsciiChip ─────────────────────────────────────────────────────────────

/// Compact XP-styled tag chip used across status surfaces.
class AsciiChip extends StatelessWidget {
  final String text;
  final Color color;

  const AsciiChip(this.text, {super.key, required this.color});

  @override
  Widget build(BuildContext context) {
    return Text(
      '[$text]',
      style: TextStyle(
        color: color,
        fontSize: 10,
        letterSpacing: 0.6,
        fontFamily: XpLunaColors.xpFontFamily,
        fontFamilyFallback: XpLunaColors.xpFontFallback,
      ),
    );
  }
}
