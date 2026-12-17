import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/localization/app_localizations.dart';
import 'package:go_engine/go_engine.dart';

import '../../../../core/theme/cyberpunk_colors.dart';
import '../../../../core/theme/ui_scale.dart';
import '../../../../core/theme/xp_luna_theme.dart';
import 'player_signal_badge.dart';
import 'terminal_log_severity.dart';

export 'terminal_log_severity.dart';

/// Windows XP Luna explorer-style HUD panel displaying entities (players +
/// subnet balances), dark `cmd.exe` terminal logs, and chat input.
class TerminalHudWidget extends ConsumerWidget {
  final GameState state;
  final String localPlayerId;
  final List<String> logLines;
  final void Function(String)? onChatSend;
  final bool isChatMuted;
  final VoidCallback? onToggleChatMute;
  final void Function(String senderName)? onBlockSender;
  final void Function(String senderName)? onReportSender;
  final List<Color>? playerColors;
  final bool fillWidth;

  const TerminalHudWidget({
    super.key,
    required this.state,
    required this.localPlayerId,
    required this.logLines,
    this.onChatSend,
    this.isChatMuted = false,
    this.onToggleChatMute,
    this.onBlockSender,
    this.onReportSender,
    this.playerColors,
    this.fillWidth = false,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lang = ref.watch(localeProvider);
    final localName = state.players
        .where((p) => p.id == localPlayerId)
        .map((p) => p.displayName.trim().toUpperCase())
        .firstOrNull;
    return Container(
      width: fillWidth ? null : context.s(188),
      color: XpLunaColors.surfaceBeige,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          PanelHeader(AppStrings.tr(lang, 'entities')),
          Padding(
            padding: const EdgeInsets.fromLTRB(5, 4, 5, 4),
            child: Container(
              decoration: BoxDecoration(
                color: Colors.white,
                border: Border.all(
                  color: XpLunaColors.sunkenBorder,
                  width: 1,
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: _playerRows(lang),
              ),
            ),
          ),
          const PanelDivider(),
          PanelHeader(
            AppStrings.tr(lang, 'logs'),
            trailing: onToggleChatMute == null
                ? null
                : XpButton(
                    label: isChatMuted ? 'MUTED' : 'MUTE',
                    variant: isChatMuted
                        ? XpButtonVariant.amber
                        : XpButtonVariant.standard,
                    onTap: onToggleChatMute,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                    fontSize: 8,
                    semanticsLabel: isChatMuted ? 'Unmute chat' : 'Mute chat',
                  ),
          ),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(5, 4, 5, 4),
              child: XpSunkenContainer(
                backgroundColor: XpLunaColors.consoleBg,
                child: GameTerminalLog(
                  lines: logLines,
                  localPlayerName: localName,
                  onBlockSender: onBlockSender,
                  onReportSender: onReportSender,
                ),
              ),
            ),
          ),
          if (onChatSend != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(5, 0, 5, 5),
              child: _ChatInput(onSend: onChatSend!, isMuted: isChatMuted),
            ),
        ],
      ),
    );
  }

  List<Widget> _playerRows(AppLanguage lang) {
    const defaultColors = [
      CyberpunkColors.stoneP1,
      CyberpunkColors.stoneP2,
      CyberpunkColors.stoneP3,
      CyberpunkColors.stoneP4,
    ];
    final colors = (playerColors != null && playerColors!.isNotEmpty)
        ? playerColors!
        : defaultColors;
    return state.players.map((p) {
      final isCurrent = state.currentPlayerId == p.id;
      final isLocal = p.id == localPlayerId;
      final idx = state.players.indexOf(p);
      final color = colors[idx % colors.length];
      final eliminated = state.isEliminated(p.id);
      final graceEndsAt = state.offlineUntilOf(p.id);
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        decoration: BoxDecoration(
          color: isCurrent ? const Color(0xFFD8E8FA) : Colors.white,
          border: Border(
            left: BorderSide(
              color: isCurrent ? XpLunaColors.selectionBlue : color,
              width: 3,
            ),
            bottom: const BorderSide(
              color: XpLunaColors.surfaceBeigeDark,
              width: 1,
            ),
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 7,
              height: 7,
              margin: const EdgeInsets.only(right: 5),
              decoration: BoxDecoration(
                color: color,
                border: Border.all(
                  color: XpLunaColors.textPrimary,
                  width: 1,
                ),
              ),
            ),
            Expanded(
              child: Text(
                '${p.displayName}${isLocal ? ' [YOU]' : ''}',
                style: TextStyle(
                  color: XpLunaColors.textPrimary,
                  fontSize: 9.5,
                  letterSpacing: 0.2,
                  fontWeight: isCurrent ? FontWeight.bold : FontWeight.normal,
                  decoration: eliminated ? TextDecoration.lineThrough : null,
                  fontFamily: XpLunaColors.xpFontFamily,
                  fontFamilyFallback: XpLunaColors.xpFontFallback,
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (eliminated || graceEndsAt != null)
              PlayerSignalBadge(
                lang: lang,
                graceEndsAt: graceEndsAt,
                eliminated: eliminated,
              )
            else
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                decoration: BoxDecoration(
                  color: XpLunaColors.surfaceBeigeLight,
                  border: Border.all(
                    color: XpLunaColors.panelBorder,
                    width: 1,
                  ),
                ),
                child: Text(
                  'SN:${state.subnetsOf(p.id)}',
                  style: const TextStyle(
                    color: XpLunaColors.headerText,
                    fontSize: 8.5,
                    fontWeight: FontWeight.bold,
                    fontFamily: XpLunaColors.xpFontFamily,
                    fontFamilyFallback: XpLunaColors.xpFontFallback,
                  ),
                ),
              ),
          ],
        ),
      );
    }).toList();
  }
}

/// Explorer-style Windows XP subheader bar used inside HUD panels.
class PanelHeader extends StatelessWidget {
  final String text;
  final Widget? trailing;
  const PanelHeader(this.text, {super.key, this.trailing});

  @override
  Widget build(BuildContext context) {
    return XpPanelHeader(text, trailing: trailing);
  }
}

/// Crisp beveled Windows XP horizontal divider.
class PanelDivider extends StatelessWidget {
  const PanelDivider({super.key});

  @override
  Widget build(BuildContext context) {
    return const Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Divider(height: 1, thickness: 1, color: XpLunaColors.panelBorder),
        Divider(height: 1, thickness: 1, color: Colors.white),
      ],
    );
  }
}

/// Classic dark `cmd.exe` scrolling log view with tap-to-moderate chat lines.
class GameTerminalLog extends StatelessWidget {
  final List<String> lines;
  final String? localPlayerName;
  final void Function(String senderName)? onBlockSender;
  final void Function(String senderName)? onReportSender;

  const GameTerminalLog({
    super.key,
    required this.lines,
    this.localPlayerName,
    this.onBlockSender,
    this.onReportSender,
  });

  void _showModerationDialog(BuildContext context, String senderName) {
    showDialog<void>(
      context: context,
      builder: (dialogCtx) => Dialog(
        backgroundColor: Colors.transparent,
        elevation: 0,
        child: XpDialogShell(
          title: '// CHAT_MODERATION :: $senderName',
          maxWidth: 340,
          onClose: () => Navigator.of(dialogCtx).pop(),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: XpLunaColors.infoYellow,
                    border: Border.all(color: XpLunaColors.panelBorder),
                  ),
                  child: const Text(
                    'Hide messages from this entity or flag abusive conduct for this session.',
                    style: TextStyle(
                      color: XpLunaColors.textPrimary,
                      fontSize: 9.5,
                      height: 1.45,
                      fontFamily: XpLunaColors.xpFontFamily,
                      fontFamilyFallback: XpLunaColors.xpFontFallback,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  alignment: WrapAlignment.end,
                  children: [
                    if (onBlockSender != null)
                      XpButton(
                        label: '[BLOCK]',
                        variant: XpButtonVariant.amber,
                        onTap: () {
                          Navigator.of(dialogCtx).pop();
                          onBlockSender!(senderName);
                        },
                      ),
                    if (onReportSender != null)
                      XpButton(
                        label: '[REPORT & BLOCK]',
                        variant: XpButtonVariant.red,
                        onTap: () {
                          Navigator.of(dialogCtx).pop();
                          onReportSender!(senderName);
                        },
                      ),
                    XpButton(
                      label: '[CANCEL]',
                      variant: XpButtonVariant.standard,
                      onTap: () => Navigator.of(dialogCtx).pop(),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final canModerate = onBlockSender != null || onReportSender != null;
    return Container(
      color: XpLunaColors.consoleBg,
      padding: const EdgeInsets.fromLTRB(7, 4, 5, 4),
      child: ListView.builder(
        reverse: true,
        itemCount: lines.length,
        itemBuilder: (_, i) {
          final line = lines[lines.length - 1 - i];
          final isRecent = i == 0;

          final contentIdx = line.indexOf('] ');
          final content =
              contentIdx >= 0 ? line.substring(contentIdx + 2) : line;
          if (content.startsWith('CHAT>')) {
            final afterPrefix = content.substring(5);
            final sepIdx = afterPrefix.indexOf('>');
            if (sepIdx >= 0) {
              final senderName = afterPrefix.substring(0, sepIdx);
              final text = afterPrefix.substring(sepIdx + 1);
              final timestamp =
                  contentIdx >= 0 ? line.substring(0, contentIdx + 1) : '';
              final isSelf = localPlayerName != null &&
                  senderName.trim().toUpperCase() == localPlayerName;
              final richLine = Text.rich(
                TextSpan(
                  style: const TextStyle(
                    fontSize: 8.5,
                    fontFamily: XpLunaColors.monoFontFamily,
                    height: 1.55,
                  ),
                  children: [
                    TextSpan(
                      text: '$timestamp ',
                      style: TextStyle(
                        color: CyberpunkColors.green.withValues(alpha: 0.55),
                      ),
                    ),
                    TextSpan(
                      text: '[$senderName]',
                      style: const TextStyle(
                        color: XpLunaColors.noirNeonMint,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    TextSpan(
                      text: ': $text',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.88),
                        letterSpacing: 0.2,
                      ),
                    ),
                  ],
                ),
              );
              if (canModerate && !isSelf) {
                return GestureDetector(
                  onTap: () => _showModerationDialog(context, senderName),
                  child: richLine,
                );
              }
              return richLine;
            }
          }

          return Text(
            line,
            style: TextStyle(
              color: terminalLogColor(
                line,
                normalColor: CyberpunkColors.green.withValues(
                  alpha: isRecent ? 0.95 : (0.95 - i * 0.04).clamp(0.55, 0.95),
                ),
              ),
              fontSize: 8.5,
              letterSpacing: 0.3,
              fontFamily: XpLunaColors.monoFontFamily,
              height: 1.55,
            ),
          );
        },
      ),
    );
  }
}

class _ChatInput extends ConsumerStatefulWidget {
  final void Function(String) onSend;
  final bool isMuted;
  const _ChatInput({required this.onSend, this.isMuted = false});

  @override
  ConsumerState<_ChatInput> createState() => _ChatInputState();
}

class _ChatInputState extends ConsumerState<_ChatInput> {
  final _ctrl = TextEditingController();

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _send() {
    final text = _ctrl.text.trim();
    if (text.isEmpty) return;
    _ctrl.clear();
    widget.onSend(text);
  }

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
            decoration: BoxDecoration(
              color: Colors.white,
              border: Border.all(
                color: XpLunaColors.sunkenBorder,
                width: 1,
              ),
            ),
            child: Row(
              children: [
                const Text(
                  '>>',
                  style: TextStyle(
                    color: XpLunaColors.headerText,
                    fontSize: 8.5,
                    fontFamily: XpLunaColors.xpFontFamily,
                    fontFamilyFallback: XpLunaColors.xpFontFallback,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: TextField(
                    controller: _ctrl,
                    style: const TextStyle(
                      color: XpLunaColors.textPrimary,
                      fontSize: 9,
                      fontFamily: XpLunaColors.xpFontFamily,
                      fontFamilyFallback: XpLunaColors.xpFontFallback,
                    ),
                    decoration: InputDecoration(
                      hintText: widget.isMuted
                          ? 'MUTED (/unmute)...'
                          : AppStrings.tr(ref.watch(localeProvider), 'say'),
                      hintStyle: const TextStyle(
                        color: XpLunaColors.textDisabled,
                        fontSize: 8.5,
                        fontFamily: XpLunaColors.xpFontFamily,
                        fontFamilyFallback: XpLunaColors.xpFontFallback,
                      ),
                      isDense: true,
                      filled: false,
                      contentPadding: EdgeInsets.zero,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                    ),
                    onSubmitted: (_) => _send(),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 4),
        XpButton(
          label: 'SEND',
          variant: XpButtonVariant.activeBlue,
          onTap: _send,
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          fontSize: 8.5,
          semanticsLabel: 'Send chat message',
        ),
      ],
    );
  }
}
