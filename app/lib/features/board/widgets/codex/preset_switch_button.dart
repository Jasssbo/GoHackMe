import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/graphics/graphics_settings_provider.dart';
import '../../../../core/theme/xp_luna_theme.dart';
import '../../../../core/widgets/display_preset_dialog.dart';
import '../../../../services/audio_service.dart';

/// Compact Windows XP amber button placed beside [AttackCodex] in [GameLayout]
/// so players can switch visual presets mid-match without leaving the game.
class PresetSwitchButton extends ConsumerWidget {
  const PresetSwitchButton({super.key});

  /// Opens the in-game [DisplayPresetDialog].
  static void showModal(BuildContext context) =>
      DisplayPresetDialog.show(context);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final graphics = ref.watch(graphicsSettingsProvider);
    final label = graphics.matchingPreset.shortLabel;

    return XpButton(
      label: label,
      icon: Icons.tune_rounded,
      variant: XpButtonVariant.amber,
      onTap: () {
        ref.read(audioServiceProvider).playMenuSelect();
        showModal(context);
      },
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      fontSize: 9.5,
      semanticsLabel: 'Switch visual preset (${graphics.activePresetLabel})',
    );
  }
}
