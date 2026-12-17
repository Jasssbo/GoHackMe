import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_engine/go_engine.dart';

import '../../../../core/localization/app_localizations.dart';
import '../../../../core/theme/cyberpunk_colors.dart';
import '../../../../core/theme/xp_luna_theme.dart';

/// Interactive Windows XP Luna deck of attack command buttons.
class AttackDeckWidget extends StatelessWidget {
  final int subnets;
  final List<Player> players;
  final String localPlayerId;
  final void Function(AttackAction) onAttack;
  final void Function(AttackAction partial) onPickPosition;
  final List<Color>? playerColors;

  const AttackDeckWidget({
    super.key,
    required this.subnets,
    required this.players,
    required this.localPlayerId,
    required this.onAttack,
    required this.onPickPosition,
    this.playerColors,
  });

  Future<void> _pick(BuildContext context, AttackCard card) async {
    // PATCH is a self-buff – no target selection needed.
    if (card.type == AttackType.patch) {
      onAttack(AttackAction(
        type: card.type,
        attackerPlayerId: localPlayerId,
        targetPlayerId: localPlayerId,
      ));
      return;
    }

    // HONEYPOT: board-targeted, no player selection.
    if (card.type == AttackType.knightseye) {
      onPickPosition(AttackAction(
        type: card.type,
        attackerPlayerId: localPlayerId,
        targetPlayerId: localPlayerId,
      ));
      return;
    }

    // WORM: board-targeted – target player derived from tapped stone.
    if (card.type == AttackType.worm) {
      onPickPosition(AttackAction(
        type: card.type,
        attackerPlayerId: localPlayerId,
        targetPlayerId: localPlayerId,
      ));
      return;
    }

    // BACKDOOR is self-applied – no target selection needed.
    if (card.type == AttackType.backdoor) {
      onAttack(AttackAction(
        type: card.type,
        attackerPlayerId: localPlayerId,
        targetPlayerId: localPlayerId,
      ));
      return;
    }

    final targets = players.where((p) => p.id != localPlayerId).toList();
    if (targets.isEmpty) return;

    // DDOS: auto-targets next player in turn order.
    if (card.type == AttackType.ddos) {
      final myIndex = players.indexWhere((p) => p.id == localPlayerId);
      final target = players[(myIndex + 1) % players.length];
      onAttack(AttackAction(
        type: card.type,
        attackerPlayerId: localPlayerId,
        targetPlayerId: target.id,
      ));
      return;
    }

    // TIMEBOMB: broadcast – targets all opponents simultaneously.
    if (card.type == AttackType.psyche) {
      onAttack(AttackAction(
        type: card.type,
        attackerPlayerId: localPlayerId,
        targetPlayerId: localPlayerId,
      ));
      return;
    }

    // TROJAN and MITM: require explicit target selection.
    final Player target;
    if (targets.length == 1) {
      target = targets.first;
    } else {
      final selected = await showDialog<Player>(
        context: context,
        builder: (_) => AsciiTargetDialog(
          card: card,
          targets: targets,
          allPlayers: players,
          playerColors: playerColors,
        ),
      );
      if (selected == null) return;
      target = selected;
    }

    onAttack(AttackAction(
      type: card.type,
      attackerPlayerId: localPlayerId,
      targetPlayerId: target.id,
    ));
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 5, 6, 6),
      child: Container(
        color: Colors.white,
        padding: const EdgeInsets.all(4),
        foregroundDecoration: BoxDecoration(
          border: Border.all(color: XpLunaColors.sunkenBorder, width: 1),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            ...AttackCard.all.map((card) {
              final enabled = subnets >= card.subnetCost;
              return Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: _AttackCommandButton(
                  card: card,
                  enabled: enabled,
                  onTap: enabled ? () => _pick(context, card) : null,
                ),
              );
            }),
          ],
        ),
      ),
    );
  }
}

class _AttackCommandButton extends StatefulWidget {
  final AttackCard card;
  final bool enabled;
  final VoidCallback? onTap;

  const _AttackCommandButton({
    required this.card,
    required this.enabled,
    this.onTap,
  });

  @override
  State<_AttackCommandButton> createState() => _AttackCommandButtonState();
}

class _AttackCommandButtonState extends State<_AttackCommandButton> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.enabled;
    final card = widget.card;
    final faceColor = !enabled
        ? XpLunaColors.surfaceBeige
        : _pressed
            ? XpLunaColors.buttonPressedFace
            : XpLunaColors.surfaceBeigeLight;
    final outerBorder =
        enabled ? XpLunaColors.buttonBorder : XpLunaColors.panelBorder;
    final BoxBorder innerBevel;
    if (!enabled) {
      innerBevel = Border.all(color: Colors.transparent, width: 1);
    } else if (_hovered) {
      innerBevel = Border.all(color: XpLunaColors.buttonHoverOrange, width: 1);
    } else if (_pressed) {
      innerBevel = const Border(
        top: BorderSide(color: XpLunaColors.panelBorder, width: 1),
        left: BorderSide(color: XpLunaColors.panelBorder, width: 1),
        right: BorderSide(color: Colors.white, width: 1),
        bottom: BorderSide(color: Colors.white, width: 1),
      );
    } else {
      innerBevel = const Border(
        top: BorderSide(color: Colors.white, width: 1),
        left: BorderSide(color: Colors.white, width: 1),
        right: BorderSide(color: XpLunaColors.surfaceBeigeDark, width: 1),
        bottom: BorderSide(color: XpLunaColors.surfaceBeigeDark, width: 1),
      );
    }

    return Semantics(
      button: true,
      enabled: enabled,
      label: '${card.terminalName}, ${card.subnetCost} subnets',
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
            decoration: BoxDecoration(
              color: faceColor,
              borderRadius: BorderRadius.zero,
              border: Border.all(color: outerBorder, width: 1),
            ),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              decoration: BoxDecoration(border: innerBevel),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 6,
                        height: 6,
                        margin: const EdgeInsets.only(right: 5),
                        color: enabled
                            ? XpLunaColors.selectionBlue
                            : XpLunaColors.panelBorder,
                      ),
                      Expanded(
                        child: Text(
                          card.terminalName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: enabled
                                ? XpLunaColors.textPrimary
                                : XpLunaColors.textDisabled,
                            fontSize: 9.5,
                            letterSpacing: 0.3,
                            fontWeight: FontWeight.bold,
                            fontFamily: XpLunaColors.xpTitleFontFamily,
                            fontFamilyFallback:
                                XpLunaColors.xpTitleFontFallback,
                          ),
                        ),
                      ),
                      const SizedBox(width: 4),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 1,
                        ),
                        decoration: BoxDecoration(
                          color: enabled
                              ? Colors.white
                              : XpLunaColors.surfaceBeige,
                          border: Border.all(
                            color: enabled
                                ? XpLunaColors.sunkenBorder
                                : XpLunaColors.panelBorder,
                            width: 1,
                          ),
                        ),
                        child: Text(
                          '${card.subnetCost}SN',
                          style: TextStyle(
                            color: enabled
                                ? XpLunaColors.headerText
                                : XpLunaColors.textDisabled,
                            fontSize: 8.5,
                            fontWeight: FontWeight.bold,
                            fontFamily: XpLunaColors.xpTitleFontFamily,
                            fontFamilyFallback:
                                XpLunaColors.xpTitleFontFallback,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    card.description,
                    style: TextStyle(
                      color: enabled
                          ? XpLunaColors.textMuted
                          : XpLunaColors.textDisabled,
                      fontSize: 8.5,
                      letterSpacing: 0.1,
                      fontFamily: XpLunaColors.xpFontFamily,
                      fontFamilyFallback: XpLunaColors.xpFontFallback,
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

/// Windows XP Luna target selection modal for targeted cyberattacks.
class AsciiTargetDialog extends StatelessWidget {
  final AttackCard card;
  final List<Player> targets;
  final List<Player> allPlayers;
  final List<Color>? playerColors;

  const AsciiTargetDialog({
    super.key,
    required this.card,
    required this.targets,
    required this.allPlayers,
    this.playerColors,
  });

  static const _stoneColors = [
    CyberpunkColors.stoneP1,
    CyberpunkColors.stoneP2,
    CyberpunkColors.stoneP3,
    CyberpunkColors.stoneP4,
  ];

  Color _colorFor(Player p) {
    final palette = (playerColors != null && playerColors!.isNotEmpty)
        ? playerColors!
        : _stoneColors;
    final idx = allPlayers.indexWhere((x) => x.id == p.id);
    return palette[(idx < 0 ? 0 : idx) % palette.length];
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      child: XpDialogShell(
        title: '// ${card.terminalName}',
        maxWidth: 340,
        onClose: () => Navigator.pop(context),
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
                child: Text(
                  card.description,
                  style: const TextStyle(
                    color: XpLunaColors.textPrimary,
                    fontSize: 10,
                    fontFamily: XpLunaColors.xpFontFamily,
                    fontFamilyFallback: XpLunaColors.xpFontFallback,
                    height: 1.4,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Consumer(
                builder: (_, ref, __) => Text(
                  AppStrings.tr(ref.watch(localeProvider), 'select_target'),
                  style: const TextStyle(
                    color: XpLunaColors.headerText,
                    fontSize: 9.5,
                    letterSpacing: 0.6,
                    fontFamily: XpLunaColors.xpTitleFontFamily,
                    fontFamilyFallback: XpLunaColors.xpTitleFontFallback,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Container(
                decoration: BoxDecoration(
                  color: Colors.white,
                  border: Border.all(
                    color: XpLunaColors.sunkenBorder,
                    width: 1,
                  ),
                ),
                padding: const EdgeInsets.all(4),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: targets.map((p) {
                    final col = _colorFor(p);
                    return InkWell(
                      onTap: () => Navigator.pop(context, p),
                      child: Container(
                        margin: const EdgeInsets.symmetric(vertical: 2),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 6),
                        decoration: BoxDecoration(
                          color: XpLunaColors.surfaceBeigeLight,
                          border: Border(
                            left: BorderSide(color: col, width: 4),
                            top: const BorderSide(
                                color: XpLunaColors.panelBorder, width: 1),
                            right: const BorderSide(
                                color: XpLunaColors.panelBorder, width: 1),
                            bottom: const BorderSide(
                                color: XpLunaColors.panelBorder, width: 1),
                          ),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 8,
                              height: 8,
                              margin: const EdgeInsets.only(right: 8),
                              decoration: BoxDecoration(
                                color: col,
                                borderRadius: BorderRadius.zero,
                                border: Border.all(
                                    color: XpLunaColors.textPrimary, width: 1),
                              ),
                            ),
                            Expanded(
                              child: Text(
                                p.displayName,
                                style: const TextStyle(
                                  color: XpLunaColors.textPrimary,
                                  fontSize: 10,
                                  letterSpacing: 0.4,
                                  fontFamily: XpLunaColors.xpTitleFontFamily,
                                  fontFamilyFallback:
                                      XpLunaColors.xpTitleFontFallback,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ),
                            const Text(
                              '[>>]',
                              style: TextStyle(
                                color: XpLunaColors.headerText,
                                fontSize: 9.5,
                                fontFamily: XpLunaColors.xpTitleFontFamily,
                                fontFamilyFallback:
                                    XpLunaColors.xpTitleFontFallback,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ),
              const SizedBox(height: 10),
              Align(
                alignment: Alignment.centerRight,
                child: XpButton(
                  label: '[X] ABORT',
                  variant: XpButtonVariant.red,
                  onTap: () => Navigator.pop(context),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  fontSize: 9.5,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
