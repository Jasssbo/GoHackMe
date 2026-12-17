import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_engine/go_engine.dart';

import '../../../../core/graphics/graphics_settings_provider.dart';
import '../../../../core/localization/app_localizations.dart';
import '../../../../core/theme/xp_luna_theme.dart';
import 'austerity_message_box.dart';

/// Windows XP `.xp-sunken` viewport container (`#7F9DB9` border on `#000000`)
/// framing the Go board canvas with floating world-specific overlays matching
/// the Windows XP Luna shell.
class GlowingBoardBorder extends ConsumerStatefulWidget {
  final bool isMyTurn;
  final Color turnColor;
  final GameState? gameState;
  final Widget child;

  const GlowingBoardBorder({
    super.key,
    required this.isMyTurn,
    required this.turnColor,
    this.gameState,
    required this.child,
  });

  @override
  ConsumerState<GlowingBoardBorder> createState() => _GlowingBoardBorderState();
}

class _GlowingBoardBorderState extends ConsumerState<GlowingBoardBorder> {
  bool _showUndertaleBox = true;
  int _citationIndex = 0;
  String? _eventOverrideKey;
  String? _eventCapturerName;
  int _eventCaptureCount = 0;

  @override
  void didUpdateWidget(GlowingBoardBorder oldWidget) {
    super.didUpdateWidget(oldWidget);
    final prev = oldWidget.gameState;
    final next = widget.gameState;
    if (next == null || prev == null) return;

    final stateChanged = next.sequenceId != prev.sequenceId ||
        next.turnNumber != prev.turnNumber ||
        next.phase != prev.phase ||
        !identical(next.board, prev.board);
    if (!stateChanged) return;

    // 1. New game reset
    if (next.turnNumber == 1 &&
        next.board.stones.isEmpty &&
        prev.board.stones.isNotEmpty) {
      _citationIndex = 0;
      _eventOverrideKey = null;
      _eventCapturerName = null;
      _eventCaptureCount = 0;
      return;
    }

    // 2. Game finished / scoring
    if (next.phase == GamePhase.scoring && prev.phase != next.phase) {
      _eventOverrideKey = 'austerity_msg_finished';
      _eventCapturerName = null;
      return;
    }

    // 3. Stone capture
    for (final p in next.players) {
      final delta = next.capturesOf(p.id) - prev.capturesOf(p.id);
      if (delta > 0) {
        _eventOverrideKey = null;
        _eventCapturerName = p.displayName;
        _eventCaptureCount = delta;
        return;
      }
    }

    // 4. Cyberattack / hijack
    final prevBackdoors = prev.backdoorBy.values.whereType<String>().length;
    final nextBackdoors = next.backdoorBy.values.whereType<String>().length;
    if ((next.phase == GamePhase.hijackedVictimPlacement &&
            prev.phase != GamePhase.hijackedVictimPlacement) ||
        next.activeEffects.length > prev.activeEffects.length ||
        nextBackdoors > prevBackdoors) {
      _eventOverrideKey = 'austerity_msg_attack';
      _eventCapturerName = null;
      return;
    }

    // 5. Pass
    if (next.consecutivePasses > prev.consecutivePasses) {
      _eventOverrideKey = 'austerity_msg_pass';
      _eventCapturerName = null;
      return;
    }

    // 6. Normal stone placement turn advance
    if (next.turnNumber > prev.turnNumber) {
      _eventOverrideKey = null;
      _eventCapturerName = null;
      if (next.turnNumber.isOdd) {
        _citationIndex =
            (_citationIndex + 1) % AppStrings.austerityAmbientKeys.length;
      }
    }
  }

  void _advanceCitation() {
    setState(() {
      if (_eventCapturerName != null || _eventOverrideKey != null) {
        _eventCapturerName = null;
        _eventOverrideKey = null;
      }
      _citationIndex =
          (_citationIndex + 1) % AppStrings.austerityAmbientKeys.length;
    });
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<GraphicsSettings>(graphicsSettingsProvider, (prev, next) {
      if (prev?.worldStyle != BoardWorldStyle.austerityIso &&
          next.worldStyle == BoardWorldStyle.austerityIso &&
          !_showUndertaleBox) {
        setState(() => _showUndertaleBox = true);
      }
    });

    final graphics = ref.watch(graphicsSettingsProvider);
    final lang = ref.watch(localeProvider);
    final isIso = graphics.worldStyle == BoardWorldStyle.austerityIso;
    final color = widget.turnColor;

    final String currentMessage;
    if (_eventCapturerName != null) {
      currentMessage = AppStrings.austerityCapture(
        lang,
        _eventCapturerName!,
        _eventCaptureCount,
      );
    } else if (_eventOverrideKey != null) {
      currentMessage = AppStrings.tr(lang, _eventOverrideKey!);
    } else {
      currentMessage =
          AppStrings.tr(lang, AppStrings.austerityAmbientKeys[_citationIndex]);
    }

    return Container(
      decoration: BoxDecoration(
        color: Colors.black,
        border: Border.all(
          color: XpLunaColors.sunkenBorder,
          width: 1,
        ),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final showWorldOverlay =
              constraints.maxHeight >= 220 && constraints.maxWidth >= 240;
          return Stack(
            children: [
              ClipRect(child: widget.child),
              if (widget.isMyTurn)
                Positioned(
                  top: 6,
                  left: 8,
                  child: XpPixelFrame(
                    pixelSize: 2.0,
                    backgroundColor: XpLunaColors.titleBlue,
                    borderColor: Colors.white,
                    innerHighlightColor: XpLunaColors.titleBlueHighlight,
                    innerShadowColor: XpLunaColors.titleBlueDeep,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.zero,
                            color: color,
                            border: Border.all(color: Colors.white, width: 1),
                          ),
                        ),
                        const SizedBox(width: 5),
                        const Text(
                          'YOUR TURN',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 8.5,
                            letterSpacing: 1.0,
                            fontWeight: FontWeight.bold,
                            fontFamily: XpLunaColors.xpTitleFontFamily,
                            fontFamilyFallback:
                                XpLunaColors.xpTitleFontFallback,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              if (showWorldOverlay && isIso && _showUndertaleBox)
                Positioned(
                  bottom: 10,
                  left: 10,
                  right: 10,
                  child: Align(
                    alignment: Alignment.bottomLeft,
                    child: AusterityMessageBox(
                      message: currentMessage,
                      width: AusterityMessageBox.computeWidth(
                          constraints.maxWidth),
                      maxHeight: (constraints.maxHeight - 44.0)
                          .clamp(64.0, double.infinity),
                      onAdvance: _advanceCitation,
                      onDismiss: () =>
                          setState(() => _showUndertaleBox = false),
                    ),
                  ),
                )
              else if (showWorldOverlay && !isIso)
                Positioned(
                  bottom: 8,
                  left: 8,
                  child: IgnorePointer(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 260),
                      child: XpPixelFrame(
                        pixelSize: 2.0,
                        backgroundColor: const Color(0xE00F1119),
                        borderColor: const Color(0xFF3C445C),
                        innerHighlightColor: const Color(0xFF5A6588),
                        innerShadowColor: const Color(0xFF07080D),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 3,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 6,
                              height: 6,
                              color: XpLunaColors.noirNeonRed,
                            ),
                            const SizedBox(width: 6),
                            const Flexible(
                              child: Text(
                                'BACKSTREET NOIR // 3D',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: Colors.white,
                                  fontSize: 8.5,
                                  letterSpacing: 0.6,
                                  fontWeight: FontWeight.bold,
                                  fontFamily: XpLunaColors.monoFontFamily,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}
