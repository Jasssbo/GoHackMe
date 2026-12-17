import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../services/audio_service.dart';
import '../graphics/graphics_fx_toggles.dart';
import '../graphics/graphics_settings_provider.dart';
import '../performance/performance_provider.dart';
import '../theme/xp_luna_theme.dart';

/// One labelled row of mutually exclusive QUICK_TUNE options.
class _TuneRow {
  const _TuneRow(this.label, this.options);
  final String label;
  final List<_TuneOption> options;
}

class _TuneOption {
  const _TuneOption(this.label, {required this.selected, required this.onTap});
  final String label;
  final bool selected;
  final VoidCallback onTap;
}

/// In-game (Windows XP Luna) modal for switching between the built-in visual
/// presets and fine-tuning power mode, color bit depth, the
/// fractal void and per-effect toggles.
///
/// Only reachable from a game with a board. Tweaks are remembered per preset
/// on-device (see [GraphicsSettingsNotifier]); players cannot create presets.
class DisplayPresetDialog extends ConsumerWidget {
  const DisplayPresetDialog({super.key});

  /// Opens the dialog as a centered modal overlay.
  static void show(BuildContext context) {
    showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Close DISPLAY_PRESETS',
      barrierColor: Colors.black.withValues(alpha: 0.65),
      transitionDuration: const Duration(milliseconds: 160),
      transitionBuilder: (ctx, anim, _, child) => FadeTransition(
        opacity: anim,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.97, end: 1.0).animate(anim),
          child: child,
        ),
      ),
      pageBuilder: (ctx, _, __) => const DisplayPresetDialog(),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final graphics = ref.watch(graphicsSettingsProvider);
    final perfMode = ref.watch(performanceModeProvider);
    final activePreset = graphics.matchingPreset;
    final settings = ref.read(graphicsSettingsProvider.notifier);
    final audio = ref.read(audioServiceProvider);
    const s = _XpSkin();

    final rows = [
      _TuneRow('POWER_MODE', [
        for (final (mode, label) in const [
          (PerformanceMode.high, 'HIGH'),
          (PerformanceMode.powerSave, 'POWER_SAVE'),
        ])
          _TuneOption(
            label,
            selected: perfMode == mode,
            onTap: () =>
                ref.read(performanceModeProvider.notifier).setMode(mode),
          ),
      ]),
      _TuneRow('COLOR_BITS', [
        for (final (depth, label) in const [
          (ColorBitDepth.full, '24B'),
          (ColorBitDepth.bit8, '8B'),
          (ColorBitDepth.bit6, '6B'),
          (ColorBitDepth.bit2, '2B'),
        ])
          _TuneOption(
            label,
            selected: graphics.bitDepth == depth,
            onTap: () => settings.setBitDepth(depth),
          ),
      ]),
      _TuneRow('FRACTAL_VOID', [
        for (final (on, label) in const [(true, 'ON'), (false, 'OFF')])
          _TuneOption(
            label,
            selected: graphics.showFractal == on,
            onTap: () => settings.setShowFractal(on),
          ),
      ]),
    ];

    final body = <Widget>[
      ...s.presetsHeader(),
      for (final preset in GraphicsPreset.values) ...[
        s.presetCard(
          preset,
          summary: settings.savedFor(preset).specSummary,
          selected: activePreset == preset,
          onTap: () {
            audio.playMenuSelect();
            settings.selectPreset(preset);
          },
        ),
        const SizedBox(height: 6),
      ],
      SizedBox(height: s.sectionGap - 2),
      s.sectionLabel('// QUICK_TUNE'),
      for (final row in rows) ...[
        s.rowLabel(row.label),
        const SizedBox(height: 4),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [for (final o in row.options) s.option(o)],
        ),
        SizedBox(height: s.sectionGap - 2),
      ],
      s.rowLabel('EFFECTS'),
      const SizedBox(height: 6),
      Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final fx in kGraphicsFxToggles)
            s.fxToggle(
              fx.label,
              enabled: fx.read(graphics),
              onTap: () {
                audio.playMenuSelect();
                settings.setOption(fx.key, !fx.read(graphics));
              },
            ),
        ],
      ),
      ...s.footnote(),
    ];

    return s.shell(
      context,
      body: body,
      onClose: () => Navigator.of(context).pop(),
      onNextPreset: () {
        audio.playMenuSelect();
        settings.cyclePreset();
      },
    );
  }
}

// ── Skins ─────────────────────────────────────────────────────────────────

abstract class _Skin {
  const _Skin();

  double get sectionGap;
  List<Widget> presetsHeader();
  Widget sectionLabel(String text);
  Widget rowLabel(String text);
  Widget option(_TuneOption o);
  Widget fxToggle(String label,
      {required bool enabled, required VoidCallback onTap});
  Widget presetCard(GraphicsPreset preset,
      {required String summary,
      required bool selected,
      required VoidCallback onTap});
  List<Widget> footnote();
  Widget shell(
    BuildContext context, {
    required List<Widget> body,
    required VoidCallback onClose,
    required VoidCallback onNextPreset,
  });
}

class _XpSkin extends _Skin {
  const _XpSkin();

  static const _titleFont = TextStyle(
    fontFamily: XpLunaColors.xpTitleFontFamily,
    fontFamilyFallback: XpLunaColors.xpTitleFontFallback,
    fontWeight: FontWeight.bold,
  );
  static const _bodyFont = TextStyle(
    fontFamily: XpLunaColors.xpFontFamily,
    fontFamilyFallback: XpLunaColors.xpFontFallback,
  );

  @override
  double get sectionGap => 8;

  @override
  List<Widget> presetsHeader() => const [];

  @override
  Widget sectionLabel(String text) => Padding(
        padding: const EdgeInsets.only(bottom: 6),
        child: Text(
          text,
          style: _titleFont.copyWith(
            color: XpLunaColors.headerText,
            fontSize: 10,
            letterSpacing: 0.5,
          ),
        ),
      );

  @override
  Widget rowLabel(String text) => Text(
        text,
        style: _titleFont.copyWith(
          color: XpLunaColors.textMuted,
          fontSize: 8.5,
          letterSpacing: 0.4,
        ),
      );

  @override
  Widget option(_TuneOption o) => XpButton(
        label: o.label,
        variant:
            o.selected ? XpButtonVariant.activeBlue : XpButtonVariant.standard,
        onTap: o.onTap,
        fontSize: 9,
      );

  @override
  Widget fxToggle(String label,
          {required bool enabled, required VoidCallback onTap}) =>
      XpButton(
        label: label,
        icon:
            enabled ? Icons.check_box_outlined : Icons.check_box_outline_blank,
        variant:
            enabled ? XpButtonVariant.activeBlue : XpButtonVariant.standard,
        onTap: onTap,
        fontSize: 9,
        semanticsLabel: 'Toggle $label (${enabled ? "ON" : "OFF"})',
      );

  @override
  Widget presetCard(GraphicsPreset preset,
          {required String summary,
          required bool selected,
          required VoidCallback onTap}) =>
      Semantics(
        button: true,
        selected: selected,
        label: '${preset.label}: ${preset.tagline}',
        child: InkWell(
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
            decoration: BoxDecoration(
              color: selected
                  ? const Color(0xFFE8F1FC)
                  : XpLunaColors.surfaceBeigeLight,
              border: Border.all(
                color: selected
                    ? XpLunaColors.selectionBlue
                    : XpLunaColors.panelBorder,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 12,
                      height: 12,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        border: Border.all(color: const Color(0xFF1C5180)),
                      ),
                      child: selected
                          ? Container(
                              width: 6,
                              height: 6,
                              color: const Color(0xFF21A121),
                            )
                          : null,
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: _PresetTitle(
                        preset,
                        titleStyle: _titleFont.copyWith(
                          color: XpLunaColors.headerText,
                          fontSize: 11,
                          letterSpacing: 0.3,
                        ),
                        pathStyle: _bodyFont.copyWith(
                          color: XpLunaColors.textMuted,
                          fontSize: 8.5,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    border: Border.all(color: XpLunaColors.sunkenBorder),
                  ),
                  child: Text(
                    summary,
                    style: _bodyFont.copyWith(
                      color: XpLunaColors.textPrimary,
                      fontSize: 8.5,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  preset.tagline,
                  style: _bodyFont.copyWith(
                    color: XpLunaColors.textPrimary,
                    fontSize: 9.5,
                  ),
                ),
              ],
            ),
          ),
        ),
      );

  @override
  List<Widget> footnote() => [
        const SizedBox(height: 4),
        Text(
          'Changes are saved to the active preset on this device and kept '
          'for future games.',
          style: _bodyFont.copyWith(
            color: XpLunaColors.textMuted,
            fontSize: 8.5,
          ),
        ),
      ];

  @override
  Widget shell(
    BuildContext context, {
    required List<Widget> body,
    required VoidCallback onClose,
    required VoidCallback onNextPreset,
  }) =>
      SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Material(
              color: Colors.transparent,
              child: XpDialogShell(
                title: '// DISPLAY_PRESETS',
                closeLabel: '[X]',
                maxWidth: 460,
                onClose: onClose,
                child: Flexible(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const XpPanelHeader('GRAPHICS_CONFIG :: VISUAL_PRESETS'),
                      Flexible(
                        child: Container(
                          color: XpLunaColors.surfaceBeige,
                          padding: const EdgeInsets.all(10),
                          child: Container(
                            decoration: BoxDecoration(
                              color: Colors.white,
                              border:
                                  Border.all(color: XpLunaColors.sunkenBorder),
                            ),
                            child: SingleChildScrollView(
                              padding: const EdgeInsets.all(10),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: body,
                              ),
                            ),
                          ),
                        ),
                      ),
                      Container(
                        color: XpLunaColors.surfaceBeige,
                        padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
                        child: Row(
                          children: [
                            XpButton(
                              label: 'NEXT PRESET >>',
                              variant: XpButtonVariant.amber,
                              onTap: onNextPreset,
                              fontSize: 9.5,
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 6),
                            ),
                            const Spacer(),
                            XpButton(
                              label: 'DONE',
                              variant: XpButtonVariant.green,
                              onTap: onClose,
                              fontSize: 9.5,
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 14, vertical: 6),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
}

/// Preset label + map path (shared by both skins' cards).
class _PresetTitle extends StatelessWidget {
  const _PresetTitle(
    this.preset, {
    required this.titleStyle,
    required this.pathStyle,
  });

  final GraphicsPreset preset;
  final TextStyle titleStyle;
  final TextStyle pathStyle;

  @override
  Widget build(BuildContext context) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            preset.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: titleStyle,
          ),
          Text(
            preset.mapPath,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: pathStyle,
          ),
        ],
      );
}
