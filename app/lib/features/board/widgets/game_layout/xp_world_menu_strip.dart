part of '../game_layout.dart';

class _XpWorldMenuStrip extends ConsumerWidget {
  final bool showMapPath;
  final VoidCallback? onFileTap;
  final VoidCallback? onHelpTap;

  const _XpWorldMenuStrip({
    required this.showMapPath,
    this.onFileTap,
    this.onHelpTap,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final graphics = ref.watch(graphicsSettingsProvider);
    final worldMap = WorldMapRegistry.forStyle(graphics.worldStyle);
    return XpMenuBar(
      showMapPath: showMapPath,
      mapPath: worldMap.winPath,
      onFileTap: () {
        ref.read(audioServiceProvider).playMenuSelect();
        onFileTap?.call();
      },
      onWorldTap: () {
        ref.read(audioServiceProvider).playMenuSelect();
        ref.read(graphicsSettingsProvider.notifier).cyclePreset();
      },
      onViewTap: () {
        ref.read(audioServiceProvider).playMenuSelect();
        PresetSwitchButton.showModal(context);
      },
      onHelpTap: () {
        ref.read(audioServiceProvider).playMenuSelect();
        onHelpTap?.call();
      },
    );
  }
}
