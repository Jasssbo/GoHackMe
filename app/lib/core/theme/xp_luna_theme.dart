import 'package:flutter/material.dart';

export 'xp_pixel_frame.dart';
export 'xp_progress_bar.dart';
export 'xp_taskbar.dart';
export 'xp_window_controls.dart';

/// Authentic Windows XP Luna design tokens and Noir City 3D board palette.
class XpLunaColors {
  XpLunaColors._();

  // ── Typography ───────────────────────────────────────────────────────────
  static const xpFontFamily = 'XpSans';
  static const xpTitleFontFamily = 'XpTitle';
  static const monoFontFamily = 'ShareTechMono';
  static const xpFontFallback = <String>[monoFontFamily];
  static const xpTitleFontFallback = <String>[xpFontFamily, monoFontFamily];

  // ── Windows XP Luna Titlebar & Window Borders ────────────────────────────
  // Flat (non-gradient) Luna tokens: one value per role, aliases for reuse.
  static const titleBlue = Color(0xFF0054E3);
  static const titleBlueHighlight = Color(0xFF3D95FF);
  static const titleBlueDeep = Color(0xFF0038A8);
  static const windowBorder = titleBlue;
  static const windowInnerLo = titleBlueDeep;
  static const desktopBlue = Color(0xFF3A6EA5);

  // ── Classic Win32 Bevel Tokens ───────────────────────────────────────────
  static const bevelHi = Colors.white;
  static const bevelShadow = Color(0xFF808080);
  static const bevelDarkShadow = Color(0xFF404040);

  // ── Windows XP Luna Surfaces ─────────────────────────────────────────────
  static const surfaceBeige = Color(0xFFECE9D8);
  static const surfaceBeigeLight = Color(0xFFF3F2EB);
  static const surfaceBeigeDark = Color(0xFFD6D2C2);
  static const buttonPressedFace = Color(0xFFE3E0D1);
  static const panelBorder = Color(0xFFACA899);
  static const sunkenBorder = Color(0xFF7F9DB9);

  // ── Explorer Subheader & Selection Tokens ────────────────────────────────
  static const headerText = Color(0xFF0046D5);
  static const selectionBlue = Color(0xFF316AC5);

  // ── Tactile XP Buttons ───────────────────────────────────────────────────
  static const buttonBorder = Color(0xFF003C74);
  static const buttonDefaultRim = Color(0xFF6996E3);
  static const buttonHoverOrange = Color(0xFFE59700);

  static const greenStart = Color(0xFF3C9D2E);
  static const greenStartBot = Color(0xFF2D7A21);
  static const greenBorder = Color(0xFF1A5212);

  static const closeRed = Color(0xFFE04324);
  static const closeRedBorder = Color(0xFF8A1B0C);

  static const amberBtnBorder = buttonBorder;

  // ── Alerts & Console ─────────────────────────────────────────────────────
  static const infoYellow = Color(0xFFFFFFE1);
  static const consoleYellow = Color(0xFFFFD84D);
  static const consoleBg = Color(0xFF0C1018);
  static const textPrimary = Color(0xFF000000);
  static const textMuted = Color(0xFF3A3830);
  static const textDisabled = Color(0xFF808080);

  // ── Noir City 3D Board Tokens ────────────────────────────────────────────
  static const noirSkyTop = Color(0xFF07060D);
  static const noirSkyMid = Color(0xFF151224);
  static const noirSkyBot = Color(0xFF261B30);
  static const noirStreet = Color(0xFF0E1018);
  static const noirPlazaTop = Color(0xFFA4A8B0);
  static const noirPlazaAlt = Color(0xFFA4A8B0);
  static const noirPlazaSideA = Color(0xFF6A6E78);
  static const noirPlazaSideB = Color(0xFF4E525C);
  static const noirPlazaEdge = Color(0xFF2A2E38);
  static const noirSocketBrass = Color(0xFFD8B468);
  static const noirNeonRed = Color(0xFFFF2448);
  static const noirNeonMint = Color(0xFF24E0B8);
  static const noirAmber = Color(0xFFFFB84D);
}

/// Visual variants for [XpButton].
enum XpButtonVariant {
  standard,
  green,
  red,
  activeBlue,
  amber,
}

/// Squared flat Windows XP titlebar (`#0054E3`) with crisp 1px top/bottom edges.
class XpTitleBar extends StatelessWidget {
  final String title;
  final Widget? leading;
  final List<Widget> trailing;
  final EdgeInsetsGeometry padding;
  final BorderRadiusGeometry borderRadius;

  const XpTitleBar({
    super.key,
    required this.title,
    this.leading,
    this.trailing = const [],
    this.padding = const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    this.borderRadius = BorderRadius.zero,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: XpLunaColors.titleBlue,
        borderRadius: borderRadius,
        border: const Border(
          top: BorderSide(color: XpLunaColors.titleBlueHighlight, width: 1),
          bottom: BorderSide(color: XpLunaColors.windowInnerLo, width: 1),
        ),
      ),
      child: Row(
        children: [
          if (leading != null) ...[
            leading!,
            const SizedBox(width: 6),
          ],
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 11,
                fontWeight: FontWeight.bold,
                fontFamily: XpLunaColors.xpTitleFontFamily,
                fontFamilyFallback: XpLunaColors.xpTitleFontFallback,
                letterSpacing: 0.2,
              ),
            ),
          ),
          ...trailing,
        ],
      ),
    );
  }
}

/// Squared flat Windows XP push-button with crisp 1px Win32 bevels and accessible semantics.
class XpButton extends StatefulWidget {
  final String label;
  final VoidCallback? onTap;
  final XpButtonVariant variant;
  final IconData? icon;
  final EdgeInsetsGeometry padding;
  final double fontSize;
  final String? semanticsLabel;

  const XpButton({
    super.key,
    required this.label,
    this.onTap,
    this.variant = XpButtonVariant.standard,
    this.icon,
    this.padding = const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    this.fontSize = 10,
    this.semanticsLabel,
  });

  @override
  State<XpButton> createState() => _XpButtonState();
}

class _XpButtonState extends State<XpButton> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    final isActive = widget.variant == XpButtonVariant.activeBlue;
    final isDefaultRim = widget.variant == XpButtonVariant.green;
    final faceColor = !enabled
        ? XpLunaColors.surfaceBeige
        : isActive
            ? XpLunaColors.selectionBlue
            : _pressed
                ? XpLunaColors.buttonPressedFace
                : XpLunaColors.surfaceBeigeLight;
    final outerBorderColor =
        !enabled ? XpLunaColors.panelBorder : XpLunaColors.buttonBorder;
    final textColor = !enabled
        ? XpLunaColors.textDisabled
        : isActive
            ? Colors.white
            : XpLunaColors.textPrimary;

    final BoxBorder innerBorder;
    if (!enabled) {
      innerBorder = Border.all(color: Colors.transparent, width: 1);
    } else if (_hovered && !isActive) {
      innerBorder = Border.all(color: XpLunaColors.buttonHoverOrange, width: 1);
    } else if (_pressed) {
      innerBorder = const Border(
        top: BorderSide(color: XpLunaColors.panelBorder, width: 1),
        left: BorderSide(color: XpLunaColors.panelBorder, width: 1),
        right: BorderSide(color: Colors.white, width: 1),
        bottom: BorderSide(color: Colors.white, width: 1),
      );
    } else if (isDefaultRim) {
      innerBorder = Border.all(color: XpLunaColors.buttonDefaultRim, width: 1);
    } else if (isActive) {
      innerBorder = Border.all(color: const Color(0xFF5B8EE6), width: 1);
    } else {
      innerBorder = const Border(
        top: BorderSide(color: Colors.white, width: 1),
        left: BorderSide(color: Colors.white, width: 1),
        right: BorderSide(color: XpLunaColors.surfaceBeigeDark, width: 1),
        bottom: BorderSide(color: XpLunaColors.surfaceBeigeDark, width: 1),
      );
    }

    return Semantics(
      button: true,
      enabled: enabled,
      label: widget.semanticsLabel ?? widget.label,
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
              border: Border.all(color: outerBorderColor, width: 1),
            ),
            child: Container(
              padding: widget.padding,
              decoration: BoxDecoration(border: innerBorder),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (widget.icon != null) ...[
                    Icon(widget.icon,
                        size: widget.fontSize + 3, color: textColor),
                    const SizedBox(width: 5),
                  ],
                  Flexible(
                    child: Text(
                      widget.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: textColor,
                        fontSize: widget.fontSize,
                        fontFamily: XpLunaColors.xpTitleFontFamily,
                        fontFamilyFallback: XpLunaColors.xpTitleFontFallback,
                        fontWeight:
                            isActive ? FontWeight.bold : FontWeight.normal,
                        letterSpacing: 0.2,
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
  }
}

/// Classic Windows XP flat group/section header strip (`#ECE9D8` with royal blue label).
class XpPanelHeader extends StatelessWidget {
  final String text;
  final Widget? trailing;

  const XpPanelHeader(this.text, {super.key, this.trailing});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: const BoxDecoration(
        color: XpLunaColors.surfaceBeige,
        border: Border(
          top: BorderSide(color: Colors.white, width: 1),
          bottom: BorderSide(color: XpLunaColors.panelBorder, width: 1),
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 5,
            height: 5,
            margin: const EdgeInsets.only(right: 6),
            color: XpLunaColors.headerText,
          ),
          Expanded(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: XpLunaColors.headerText,
                fontSize: 10,
                fontWeight: FontWeight.bold,
                letterSpacing: 0.4,
                fontFamily: XpLunaColors.xpTitleFontFamily,
                fontFamilyFallback: XpLunaColors.xpTitleFontFallback,
              ),
            ),
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

/// Authentic sharp Win32 sunken container with `#808080` top/left and white bottom/right bevel.
class XpSunkenContainer extends StatelessWidget {
  final Widget child;
  final Color backgroundColor;
  final EdgeInsetsGeometry? padding;

  const XpSunkenContainer({
    super.key,
    required this.child,
    this.backgroundColor = Colors.white,
    this.padding,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: backgroundColor,
        border: const Border(
          top: BorderSide(color: XpLunaColors.bevelShadow, width: 1),
          left: BorderSide(color: XpLunaColors.bevelShadow, width: 1),
          right: BorderSide(color: XpLunaColors.bevelHi, width: 1),
          bottom: BorderSide(color: XpLunaColors.bevelHi, width: 1),
        ),
      ),
      child: child,
    );
  }
}

/// Compact Windows XP simulator menu strip displaying classic
/// File/World/View/ATTACK_CODEX entries and an optional active `.map` path
/// readout on wide layouts.
class XpMenuBar extends StatelessWidget {
  final String? mapPath;
  final bool showMapPath;
  final String helpLabel;
  final VoidCallback? onFileTap;
  final VoidCallback? onWorldTap;
  final VoidCallback? onViewTap;
  final VoidCallback? onHelpTap;

  const XpMenuBar({
    super.key,
    this.mapPath,
    this.showMapPath = false,
    this.helpLabel = 'ATTACK_CODEX',
    this.onFileTap,
    this.onWorldTap,
    this.onViewTap,
    this.onHelpTap,
  });

  Widget _menuItem(String label, {VoidCallback? onTap}) {
    final child = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      child: Text(
        label,
        style: const TextStyle(
          color: XpLunaColors.textPrimary,
          fontSize: 10,
          fontFamily: XpLunaColors.xpFontFamily,
          fontFamilyFallback: XpLunaColors.xpFontFallback,
        ),
      ),
    );
    if (onTap == null) return child;
    return InkWell(
      onTap: onTap,
      child: child,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
      decoration: const BoxDecoration(
        color: XpLunaColors.surfaceBeige,
        border: Border(
          bottom: BorderSide(color: XpLunaColors.panelBorder, width: 1),
        ),
      ),
      child: Row(
        children: [
          _menuItem('File', onTap: onFileTap),
          _menuItem('World', onTap: onWorldTap),
          _menuItem('View', onTap: onViewTap),
          _menuItem(helpLabel, onTap: onHelpTap),
          if (showMapPath && mapPath != null) ...[
            const SizedBox(width: 8),
            Expanded(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(
                  color: Colors.white,
                  border: Border.all(
                    color: XpLunaColors.sunkenBorder,
                    width: 1,
                  ),
                ),
                child: Text(
                  mapPath!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.right,
                  style: const TextStyle(
                    color: XpLunaColors.textMuted,
                    fontSize: 9,
                    fontFamily: XpLunaColors.xpFontFamily,
                    fontFamilyFallback: XpLunaColors.xpFontFallback,
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Reusable squared Windows XP dialog frame with flat `#0054E3` titlebar and `#ECE9D8` body.
class XpDialogShell extends StatelessWidget {
  final String title;
  final Widget child;
  final VoidCallback? onClose;
  final String closeLabel;
  final double? maxWidth;

  const XpDialogShell({
    super.key,
    required this.title,
    required this.child,
    this.onClose,
    this.closeLabel = 'X',
    this.maxWidth,
  });

  @override
  Widget build(BuildContext context) {
    final content = Container(
      constraints:
          maxWidth != null ? BoxConstraints(maxWidth: maxWidth!) : null,
      decoration: BoxDecoration(
        color: XpLunaColors.surfaceBeige,
        borderRadius: BorderRadius.zero,
        border: Border.all(color: XpLunaColors.windowBorder, width: 2),
        boxShadow: const [
          BoxShadow(
            color: Color(0x66000000),
            blurRadius: 0,
            offset: Offset(2, 2),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          XpTitleBar(
            title: title,
            trailing: [
              if (onClose != null)
                Semantics(
                  button: true,
                  label: 'Close $title',
                  child: MouseRegion(
                    cursor: SystemMouseCursors.click,
                    child: GestureDetector(
                      onTap: onClose,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: XpLunaColors.closeRed,
                          borderRadius: BorderRadius.zero,
                          border: Border.all(color: Colors.white, width: 1),
                        ),
                        child: Text(
                          closeLabel,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 9.5,
                            fontWeight: FontWeight.bold,
                            fontFamily: XpLunaColors.xpTitleFontFamily,
                            fontFamilyFallback:
                                XpLunaColors.xpTitleFontFallback,
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          child,
        ],
      ),
    );
    return content;
  }
}
