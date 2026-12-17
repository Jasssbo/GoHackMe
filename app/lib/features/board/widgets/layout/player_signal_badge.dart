import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../core/localization/app_localizations.dart';
import '../../../../core/theme/xp_luna_theme.dart';

/// HUD badge for a player whose connection dropped.
///
/// While [graceEndsAt] is in the future it shows `SIGNAL LOST m:ss` and
/// ticks once per second; once [eliminated] it shows a static `PURGED`.
/// State is carried by text and icon as well as colour.
class PlayerSignalBadge extends StatefulWidget {
  final AppLanguage lang;
  final DateTime? graceEndsAt;
  final bool eliminated;

  /// Injectable for tests; defaults to [DateTime.now].
  final DateTime Function() clock;

  const PlayerSignalBadge({
    super.key,
    required this.lang,
    this.graceEndsAt,
    this.eliminated = false,
    this.clock = DateTime.now,
  });

  @override
  State<PlayerSignalBadge> createState() => _PlayerSignalBadgeState();
}

class _PlayerSignalBadgeState extends State<PlayerSignalBadge> {
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    _syncTicker();
  }

  @override
  void didUpdateWidget(PlayerSignalBadge oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.graceEndsAt != widget.graceEndsAt ||
        oldWidget.eliminated != widget.eliminated) {
      _syncTicker();
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  int get _secondsLeft {
    final end = widget.graceEndsAt;
    if (end == null) return 0;
    final ms = end.difference(widget.clock().toUtc()).inMilliseconds;
    return ms <= 0 ? 0 : (ms / 1000).ceil();
  }

  void _syncTicker() {
    _ticker?.cancel();
    _ticker = null;
    if (widget.eliminated || _secondsLeft == 0) return;
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) => _onTick());
  }

  void _onTick() {
    if (!mounted) return;
    setState(() {});
    if (_secondsLeft == 0) {
      _ticker?.cancel();
      _ticker = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final purged = widget.eliminated;
    final left = _secondsLeft;
    final label = purged
        ? AppStrings.tr(widget.lang, 'node_purged')
        : '${AppStrings.tr(widget.lang, 'signal_lost')} '
            '${left ~/ 60}:${(left % 60).toString().padLeft(2, '0')}';
    final a11y = purged
        ? AppStrings.tr(widget.lang, 'node_purged_a11y')
        : '${AppStrings.tr(widget.lang, 'signal_lost_a11y')} $left';
    final fg = purged ? XpLunaColors.textMuted : XpLunaColors.closeRedBorder;
    final bg = purged ? XpLunaColors.surfaceBeigeDark : XpLunaColors.infoYellow;

    return Semantics(
      label: a11y,
      excludeSemantics: true,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
        decoration: BoxDecoration(
          color: bg,
          border: Border.all(color: XpLunaColors.panelBorder, width: 1),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              purged ? Icons.link_off : Icons.wifi_off,
              size: 9,
              color: fg,
            ),
            const SizedBox(width: 3),
            Text(
              label,
              style: TextStyle(
                color: fg,
                fontSize: 8.5,
                fontWeight: FontWeight.bold,
                fontFamily: XpLunaColors.xpFontFamily,
                fontFamilyFallback: XpLunaColors.xpFontFallback,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
