import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../performance/performance_provider.dart';
import 'ui_scale.dart';
import 'xp_luna_theme.dart';

/// Authentic Windows XP Luna bottom taskbar with glossy green `start` capsule,
/// depressed active window tab, and cyan-blue system tray.
class XpTaskbar extends StatelessWidget {
  final String activeWindowTitle;
  final String statusLabel;
  final bool isMuted;
  final VoidCallback onToggleMute;
  final VoidCallback onStartTap;
  final VoidCallback? onWindowTabTap;
  final int? turnNumber;

  const XpTaskbar({
    super.key,
    required this.activeWindowTitle,
    required this.statusLabel,
    required this.isMuted,
    required this.onToggleMute,
    required this.onStartTap,
    this.onWindowTabTap,
    this.turnNumber,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      height: context.s(30),
      decoration: const BoxDecoration(
        color: Color(0xFF245EDC),
        border: Border(
          top: BorderSide(color: Color(0xFF4792F5), width: 1),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _XpStartButton(onTap: onStartTap),
          const SizedBox(width: 6),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 3),
              child: _XpWindowTab(
                title: turnNumber != null
                    ? '$activeWindowTitle · T:$turnNumber'
                    : activeWindowTitle,
                onTap: onWindowTabTap,
              ),
            ),
          ),
          const SizedBox(width: 6),
          _XpSystemTray(
            statusLabel: statusLabel,
            isMuted: isMuted,
            onToggleMute: onToggleMute,
          ),
        ],
      ),
    );
  }
}

class _XpStartButton extends StatefulWidget {
  final VoidCallback onTap;

  const _XpStartButton({required this.onTap});

  @override
  State<_XpStartButton> createState() => _XpStartButtonState();
}

class _XpStartButtonState extends State<_XpStartButton> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final fillColor = _pressed
        ? const Color(0xFF2D7A21)
        : _hovered
            ? const Color(0xFF48AD39)
            : const Color(0xFF3C9D2E);

    return Semantics(
      button: true,
      label: 'Start menu',
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() {
          _hovered = false;
          _pressed = false;
        }),
        child: GestureDetector(
          onTap: widget.onTap,
          onTapDown: (_) => setState(() => _pressed = true),
          onTapUp: (_) => setState(() => _pressed = false),
          onTapCancel: () => setState(() => _pressed = false),
          child: Container(
            decoration: BoxDecoration(
              color: fillColor,
              borderRadius: BorderRadius.zero,
              border: Border.all(color: const Color(0xFF1A5212), width: 1),
            ),
            child: Container(
              padding: const EdgeInsets.only(left: 8, right: 12),
              decoration: const BoxDecoration(
                border: Border(
                  top: BorderSide(color: Color(0xFF76C866), width: 1),
                ),
              ),
              child: const Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: 14,
                    height: 14,
                    child: CustomPaint(painter: _XpStartFlagPainter()),
                  ),
                  SizedBox(width: 5),
                  Text(
                    'start',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.bold,
                      fontStyle: FontStyle.italic,
                      fontFamily: XpLunaColors.xpTitleFontFamily,
                      fontFamilyFallback: XpLunaColors.xpTitleFontFallback,
                      letterSpacing: 0.3,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _XpStartFlagPainter extends CustomPainter {
  const _XpStartFlagPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final halfW = (size.width - 2) * 0.5;
    final halfH = (size.height - 2) * 0.5;

    final panes = <(Rect, Color)>[
      (Rect.fromLTWH(0, 0, halfW, halfH), const Color(0xFFF1511B)),
      (Rect.fromLTWH(halfW + 2, 0, halfW, halfH), const Color(0xFF80CC28)),
      (Rect.fromLTWH(0, halfH + 2, halfW, halfH), const Color(0xFF00ADEF)),
      (
        Rect.fromLTWH(halfW + 2, halfH + 2, halfW, halfH),
        const Color(0xFFFBBC09),
      ),
    ];

    for (final (rect, color) in panes) {
      canvas.drawRect(
        rect,
        Paint()
          ..color = color
          ..isAntiAlias = false,
      );
    }
  }

  @override
  bool shouldRepaint(_XpStartFlagPainter oldDelegate) => false;
}

class _XpWindowTab extends StatelessWidget {
  final String title;
  final VoidCallback? onTap;

  const _XpWindowTab({
    required this.title,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: onTap != null,
      label: 'Active window: $title',
      child: GestureDetector(
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 320),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
            decoration: const BoxDecoration(
              color: Color(0xFF1941A5),
              border: Border(
                top: BorderSide(color: Color(0xFF0E2C6E), width: 1),
                left: BorderSide(color: Color(0xFF0E2C6E), width: 1),
                right: BorderSide(color: Color(0xFF4984E8), width: 1),
                bottom: BorderSide(color: Color(0xFF4984E8), width: 1),
              ),
            ),
            child: Row(
              children: [
                const XpWindowIcon(size: 13),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 9.5,
                      fontWeight: FontWeight.bold,
                      fontFamily: XpLunaColors.xpTitleFontFamily,
                      fontFamilyFallback: XpLunaColors.xpTitleFontFallback,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _XpSystemTray extends StatelessWidget {
  final String statusLabel;
  final bool isMuted;
  final VoidCallback onToggleMute;

  const _XpSystemTray({
    required this.statusLabel,
    required this.isMuted,
    required this.onToggleMute,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        border: Border(
          left: BorderSide(color: Color(0xFF0B3B82), width: 1),
        ),
      ),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        decoration: const BoxDecoration(
          color: Color(0xFF0F7AD4),
          border: Border(
            left: BorderSide(color: Color(0xFF40B0FA), width: 1),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Semantics(
              button: true,
              label: isMuted ? 'Unmute audio' : 'Mute audio',
              child: InkWell(
                onTap: onToggleMute,
                child: Padding(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 3, vertical: 4),
                  child: Icon(
                    isMuted
                        ? Icons.volume_off_rounded
                        : Icons.volume_up_rounded,
                    size: 14,
                    color: isMuted ? XpLunaColors.noirAmber : Colors.white,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 6),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 120),
              child: Text(
                statusLabel,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 9.5,
                  fontWeight: FontWeight.bold,
                  fontFamily: XpLunaColors.xpFontFamily,
                  fontFamilyFallback: XpLunaColors.xpFontFallback,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Authentic two-column Windows XP Luna Start Menu dialog anchored above
/// the bottom-left `start` button.
class XpStartMenuDialog extends ConsumerWidget {
  final String playerName;
  final Color playerColor;
  final String worldTitle;
  final String presetLabel;
  final int boardSize;
  final int playerCount;
  final String statusLabel;
  final bool isMuted;
  final VoidCallback onOpenCodex;
  final VoidCallback onOpenPresets;
  final VoidCallback onToggleMute;
  final VoidCallback? onPass;
  final VoidCallback? onUndo;
  final VoidCallback? onSave;
  final VoidCallback? onExit;

  const XpStartMenuDialog({
    super.key,
    required this.playerName,
    required this.playerColor,
    required this.worldTitle,
    required this.presetLabel,
    required this.boardSize,
    required this.playerCount,
    required this.statusLabel,
    required this.isMuted,
    required this.onOpenCodex,
    required this.onOpenPresets,
    required this.onToggleMute,
    this.onPass,
    this.onUndo,
    this.onSave,
    this.onExit,
  });

  /// Shows the Start Menu dialog anchored to the bottom-left above [XpTaskbar].
  static Future<void> show(
    BuildContext context, {
    required String playerName,
    required Color playerColor,
    required String worldTitle,
    required String presetLabel,
    required int boardSize,
    required int playerCount,
    required String statusLabel,
    required bool isMuted,
    required VoidCallback onOpenCodex,
    required VoidCallback onOpenPresets,
    required VoidCallback onToggleMute,
    VoidCallback? onPass,
    VoidCallback? onUndo,
    VoidCallback? onSave,
    VoidCallback? onExit,
  }) {
    return showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Close Start menu',
      barrierColor: Colors.black.withValues(alpha: 0.35),
      transitionDuration: const Duration(milliseconds: 120),
      pageBuilder: (ctx, _, __) => SafeArea(
        child: Align(
          alignment: Alignment.bottomLeft,
          child: Padding(
            padding: const EdgeInsets.only(left: 4, right: 12, bottom: 34),
            child: Material(
              color: Colors.transparent,
              child: XpStartMenuDialog(
                playerName: playerName,
                playerColor: playerColor,
                worldTitle: worldTitle,
                presetLabel: presetLabel,
                boardSize: boardSize,
                playerCount: playerCount,
                statusLabel: statusLabel,
                isMuted: isMuted,
                onOpenCodex: onOpenCodex,
                onOpenPresets: onOpenPresets,
                onToggleMute: onToggleMute,
                onPass: onPass,
                onUndo: onUndo,
                onSave: onSave,
                onExit: onExit,
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _runAndClose(BuildContext context, VoidCallback action) {
    Navigator.of(context).pop();
    action();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final perfMode = ref.watch(performanceModeProvider);

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 320),
      child: Container(
        decoration: BoxDecoration(
          color: XpLunaColors.surfaceBeige,
          borderRadius: BorderRadius.zero,
          border: Border.all(color: XpLunaColors.windowBorder, width: 2),
          boxShadow: const [
            BoxShadow(
              color: Color(0x88000000),
              blurRadius: 0,
              offset: Offset(2, 2),
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // ── Top Luna User Banner ────────────────────────────────────
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: const BoxDecoration(
                color: XpLunaColors.titleBlue,
              ),
              child: Row(
                children: [
                  Container(
                    width: 30,
                    height: 30,
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: XpLunaColors.consoleBg,
                      borderRadius: BorderRadius.zero,
                      border: Border.all(color: Colors.white, width: 1.5),
                    ),
                    child: Container(
                      decoration: BoxDecoration(
                        color: playerColor,
                        border: Border.all(
                          color: Colors.white,
                          width: 1,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      playerName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        fontFamily: XpLunaColors.xpTitleFontFamily,
                        fontFamilyFallback: XpLunaColors.xpTitleFontFallback,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Container(height: 2, color: XpLunaColors.buttonHoverOrange),

            // ── Two-Column Body ─────────────────────────────────────────
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    flex: 6,
                    child: Container(
                      color: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 4),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _StartMenuItem(
                            icon: Icons.menu_book_rounded,
                            iconColor: XpLunaColors.greenStart,
                            label: 'Attack Codex',
                            onTap: () => _runAndClose(context, onOpenCodex),
                          ),
                          _StartMenuItem(
                            icon: Icons.tune_rounded,
                            iconColor: XpLunaColors.titleBlue,
                            label: 'Display Presets',
                            onTap: () => _runAndClose(context, onOpenPresets),
                          ),
                          if (onPass != null)
                            _StartMenuItem(
                              icon: Icons.skip_next_rounded,
                              iconColor: XpLunaColors.buttonHoverOrange,
                              label: 'Pass Turn',
                              onTap: () => _runAndClose(context, onPass!),
                            ),
                          if (onUndo != null)
                            _StartMenuItem(
                              icon: Icons.undo_rounded,
                              iconColor: XpLunaColors.headerText,
                              label: 'Undo Move',
                              onTap: () => _runAndClose(context, onUndo!),
                            ),
                          if (onSave != null)
                            _StartMenuItem(
                              icon: Icons.save_rounded,
                              iconColor: XpLunaColors.greenStartBot,
                              label: 'Save Snapshot',
                              onTap: () => _runAndClose(context, onSave!),
                            ),
                          _StartMenuItem(
                            icon: isMuted
                                ? Icons.volume_off_rounded
                                : Icons.volume_up_rounded,
                            iconColor: isMuted
                                ? XpLunaColors.closeRed
                                : XpLunaColors.titleBlue,
                            label: isMuted ? 'Audio: MUTED' : 'Audio: ON',
                            onTap: () => _runAndClose(context, onToggleMute),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Expanded(
                    flex: 5,
                    child: Container(
                      decoration: const BoxDecoration(
                        color: Color(0xFFD3E5FA),
                        border: Border(
                          left: BorderSide(
                            color: Color(0xFF95BDEE),
                            width: 1,
                          ),
                        ),
                      ),
                      padding: const EdgeInsets.all(8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Text(
                            'SESSION',
                            style: TextStyle(
                              color: XpLunaColors.headerText,
                              fontSize: 9,
                              fontWeight: FontWeight.bold,
                              letterSpacing: 0.6,
                              fontFamily: XpLunaColors.xpTitleFontFamily,
                              fontFamilyFallback:
                                  XpLunaColors.xpTitleFontFallback,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            worldTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: XpLunaColors.textPrimary,
                              fontSize: 9.5,
                              fontWeight: FontWeight.bold,
                              fontFamily: XpLunaColors.xpFontFamily,
                              fontFamilyFallback: XpLunaColors.xpFontFallback,
                            ),
                          ),
                          Text(
                            '$presetLabel\n${boardSize}x$boardSize · ${playerCount}P\n$statusLabel',
                            style: const TextStyle(
                              color: XpLunaColors.textMuted,
                              fontSize: 9,
                              height: 1.35,
                              fontFamily: XpLunaColors.xpFontFamily,
                              fontFamilyFallback: XpLunaColors.xpFontFallback,
                            ),
                          ),
                          const SizedBox(height: 8),
                          const Text(
                            'POWER',
                            style: TextStyle(
                              color: XpLunaColors.headerText,
                              fontSize: 9,
                              fontWeight: FontWeight.bold,
                              letterSpacing: 0.6,
                              fontFamily: XpLunaColors.xpTitleFontFamily,
                              fontFamilyFallback:
                                  XpLunaColors.xpTitleFontFallback,
                            ),
                          ),
                          const SizedBox(height: 4),
                          XpButton(
                            label: perfMode == PerformanceMode.high
                                ? 'HIGH'
                                : 'POWER_SAVE',
                            variant: XpButtonVariant.activeBlue,
                            fontSize: 8.5,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 3,
                            ),
                            onTap: () {
                              final next = perfMode == PerformanceMode.high
                                  ? PerformanceMode.powerSave
                                  : PerformanceMode.high;
                              ref
                                  .read(performanceModeProvider.notifier)
                                  .setMode(next);
                            },
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // ── Bottom Luna Footer ──────────────────────────────────────
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              decoration: const BoxDecoration(
                color: XpLunaColors.titleBlue,
                border: Border(
                  top: BorderSide(
                    color: XpLunaColors.titleBlueHighlight,
                    width: 1,
                  ),
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  if (onExit != null) ...[
                    XpButton(
                      label: 'EXIT',
                      variant: XpButtonVariant.red,
                      fontSize: 9,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 4,
                      ),
                      onTap: () => _runAndClose(context, onExit!),
                    ),
                    const SizedBox(width: 6),
                  ],
                  XpButton(
                    label: 'CLOSE',
                    variant: XpButtonVariant.standard,
                    fontSize: 9,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 4,
                    ),
                    onTap: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StartMenuItem extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String label;
  final VoidCallback onTap;

  const _StartMenuItem({
    required this.icon,
    required this.iconColor,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      child: InkWell(
        onTap: onTap,
        hoverColor: const Color(0xFFE8F1FC),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Row(
            children: [
              Icon(icon, size: 15, color: iconColor),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: XpLunaColors.textPrimary,
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    fontFamily: XpLunaColors.xpFontFamily,
                    fontFamilyFallback: XpLunaColors.xpFontFallback,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
