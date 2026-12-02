import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_engine/go_engine.dart';

import '../../../../core/localization/app_localizations.dart';
import '../../../../core/theme/cyberpunk_colors.dart';

// ── GameStatusStrip ───────────────────────────────────────────────────────

/// Top status bar displaying action buttons (PASS, SAVE, UNDO, EXIT),
/// active turn indicator, turn counter, and synchronized countdown timer.
class GameStatusStrip extends ConsumerWidget {
  final GameState state;
  final String localPlayerId;
  final VoidCallback? onPass;
  final VoidCallback? onSave;
  final VoidCallback? onExit;
  final VoidCallback? onUndo;
  final int turnSecondsLeft;

  const GameStatusStrip({
    super.key,
    required this.state,
    required this.localPlayerId,
    this.onPass,
    this.onSave,
    this.onExit,
    this.onUndo,
    this.turnSecondsLeft = 15,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lang = ref.watch(localeProvider);
    final isMyTurn = state.currentPlayerId == localPlayerId;
    // The active playing phase is always `attack` (placement + optional attacks).
    final canPass = isMyTurn && state.phase == GamePhase.attack;
    final isActive = state.phase != GamePhase.scoring;
    final urgentSeconds = turnSecondsLeft <= 5;

    return Container(
      decoration: const BoxDecoration(
        color: Color(0xFF040709),
        border: Border(
          bottom: BorderSide(color: Color(0xFF0D1A18), width: 1),
        ),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      child: Row(
        children: [
          if (canPass && onPass != null) ...[
            _StripButton(
              label: AppStrings.tr(lang, 'pass'),
              color: CyberpunkColors.amber,
              onTap: onPass!,
            ),
            const SizedBox(width: 8),
          ],
          if (isActive && onSave != null) ...[
            _StripButton(
              label: AppStrings.tr(lang, 'save'),
              color: CyberpunkColors.green,
              onTap: onSave!,
            ),
            const SizedBox(width: 8),
          ],
          if (onUndo != null) ...[
            _StripButton(
              label: AppStrings.tr(lang, 'undo'),
              color: CyberpunkColors.magenta,
              onTap: onUndo!,
            ),
            const SizedBox(width: 8),
          ],
          Text(
            isMyTurn
                ? '◉ ${state.currentPlayer.displayName}'
                : '○  SIGNAL WAIT',
            style: TextStyle(
              color: isMyTurn
                  ? CyberpunkColors.cyan.withValues(alpha: 0.95)
                  : CyberpunkColors.textSecondary.withValues(alpha: 0.75),
              fontSize: 9.5,
              letterSpacing: 1.2,
              fontFamily: 'monospace',
            ),
          ),
          const Spacer(),
          // ── Move counter ─────────────────────────
          Text(
            'T:${state.turnNumber}',
            style: TextStyle(
              color: CyberpunkColors.cyanDim.withValues(alpha: 0.70),
              fontSize: 9,
              letterSpacing: 1,
              fontFamily: 'monospace',
            ),
          ),
          const SizedBox(width: 8),
          // ── Turn countdown ───────────────────────
          if (isActive)
            Text(
              '${turnSecondsLeft}s',
              style: TextStyle(
                color: urgentSeconds
                    ? CyberpunkColors.magenta
                    : Colors.white.withValues(alpha: 0.90),
                fontSize: 9,
                letterSpacing: 1,
                fontFamily: 'monospace',
                fontWeight: urgentSeconds ? FontWeight.bold : FontWeight.normal,
              ),
            ),
          const SizedBox(width: 8),
          if (onExit != null)
            _StripButton(
              label: AppStrings.tr(lang, 'exit'),
              color: Colors.white,
              onTap: onExit!,
            ),
        ],
      ),
    );
  }
}

// ── AsciiChip ─────────────────────────────────────────────────────────────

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
        letterSpacing: 1.0,
        fontFamily: 'monospace',
      ),
    );
  }
}

// ── _StripButton ──────────────────────────────────────────────────────────

/// Small tappable ASCII-styled button used in the status strip.
class _StripButton extends StatelessWidget {
  final String label;
  final Color color;
  final VoidCallback onTap;

  const _StripButton({
    required this.label,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      child: GestureDetector(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
          decoration: BoxDecoration(
            border: Border.all(color: color, width: 1),
            color: color.withValues(alpha: 0.18),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: color,
              fontSize: 9,
              letterSpacing: 1.2,
              fontFamily: 'monospace',
            ),
          ),
        ),
      ),
    );
  }
}
