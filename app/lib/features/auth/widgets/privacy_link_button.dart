import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../core/localization/app_localizations.dart';
import '../../../core/privacy/privacy_dialog.dart';
import '../../../core/theme/cyberpunk_colors.dart';

/// Small top-right link on the auth terminal that opens the public privacy
/// policy in the system browser.
///
/// Falls back to the in-app [PrivacyNoticeDialog] when no browser can be
/// launched (offline kiosk, sandboxed desktop, etc.), so the policy is always
/// reachable before the player enters a name.
class PrivacyLinkButton extends ConsumerStatefulWidget {
  const PrivacyLinkButton({super.key});

  @override
  ConsumerState<PrivacyLinkButton> createState() => _PrivacyLinkButtonState();
}

class _PrivacyLinkButtonState extends ConsumerState<PrivacyLinkButton> {
  bool _hover = false;

  void _setHover(bool value) => setState(() => _hover = value);

  Future<void> _open() async {
    bool launched;
    try {
      launched = await launchUrl(
        Uri.parse(kPrivacyPolicyUrl),
        mode: LaunchMode.externalApplication,
      );
    } catch (_) {
      launched = false;
    }
    if (!launched && mounted) {
      await PrivacyNoticeDialog.show(context);
    }
  }

  @override
  Widget build(BuildContext context) {
    final lang = ref.watch(localeProvider);
    final label = AppStrings.tr(lang, 'auth_privacy_link');
    final color = _hover ? CyberpunkColors.cyan : CyberpunkColors.cyanDim;
    return Semantics(
      link: true,
      button: true,
      label: label,
      excludeSemantics: true,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => _setHover(true),
        onExit: (_) => _setHover(false),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: _open,
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Text(
              '[?] $label',
              textAlign: TextAlign.end,
              style: TextStyle(
                color: color.withValues(alpha: _hover ? 0.95 : 0.60),
                fontSize: 9,
                letterSpacing: 1.2,
                fontFamily: 'monospace',
                decoration: TextDecoration.underline,
                decorationColor: color.withValues(alpha: 0.40),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
