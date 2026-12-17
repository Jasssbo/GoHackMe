import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gohackme/core/graphics/graphics_settings_provider.dart';
import 'package:gohackme/core/widgets/display_preset_dialog.dart';
import 'package:gohackme/features/demo/demo_progress_store.dart';
import 'package:gohackme/features/lobby/screens/lobby_screen.dart';
import 'package:gohackme/features/lobby/screens/navi_terminal_screen.dart';
import 'package:gohackme/features/lobby/widgets/navi_command_parser.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Lets the notifier's async SharedPreferences load complete.
Future<void> _settle() async {
  for (var i = 0; i < 5; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('GraphicsPreset model', () {
    test('tryParse resolves built-in retro and austerity presets only', () {
      expect(
        GraphicsPreset.values,
        const [GraphicsPreset.retro, GraphicsPreset.austerity],
      );
      expect(GraphicsPreset.tryParse('retro'), GraphicsPreset.retro);
      expect(GraphicsPreset.tryParse('noir'), GraphicsPreset.retro);
      expect(GraphicsPreset.tryParse('DEFAULT'), GraphicsPreset.retro);
      expect(GraphicsPreset.tryParse('austerity'), GraphicsPreset.austerity);
      expect(GraphicsPreset.tryParse('ISO'), GraphicsPreset.austerity);
      expect(GraphicsPreset.tryParse('undertale'), GraphicsPreset.austerity);
      expect(GraphicsPreset.tryParse('crunchy'), isNull);
      expect(GraphicsPreset.tryParse('unknown'), isNull);
    });

    test('a tweaked preset keeps its identity (no CUSTOM preset)', () {
      final tweaked =
          GraphicsPreset.austerity.settings.copyWith(showDither: false);
      expect(tweaked.matchingPreset, GraphicsPreset.austerity);
      expect(tweaked.activePresetLabel, 'AUSTERITY_ISO');
      expect(tweaked.isTweaked, isTrue);
      expect(GraphicsPreset.austerity.settings.isTweaked, isFalse);
    });
  });

  group('GraphicsSettingsNotifier per-preset memory', () {
    test('each preset remembers its own tweaks when switching', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier = container.read(graphicsSettingsProvider.notifier);
      await _settle();

      notifier.selectPreset(GraphicsPreset.austerity);
      notifier.setOption('dither', false);
      notifier.setBitDepth(ColorBitDepth.bit2);

      notifier.selectPreset(GraphicsPreset.retro);
      notifier.setOption('rain', false);
      expect(
        container.read(graphicsSettingsProvider),
        GraphicsPreset.retro.settings.copyWith(showRain: false),
      );

      notifier.selectPreset(GraphicsPreset.austerity);
      expect(
        container.read(graphicsSettingsProvider),
        GraphicsPreset.austerity.settings.copyWith(
          showDither: false,
          bitDepth: ColorBitDepth.bit2,
        ),
      );
      expect(
        notifier.savedFor(GraphicsPreset.retro),
        GraphicsPreset.retro.settings.copyWith(showRain: false),
      );

      notifier.cyclePreset();
      expect(container.read(graphicsSettingsProvider).showRain, isFalse);

      // reset() restores only the active preset's factory defaults.
      notifier.reset();
      expect(
        container.read(graphicsSettingsProvider),
        GraphicsPreset.retro.settings,
      );
      expect(notifier.savedFor(GraphicsPreset.austerity).showDither, isFalse);
    });

    test('tweaks and active preset persist into a new session', () async {
      final first = ProviderContainer();
      final n1 = first.read(graphicsSettingsProvider.notifier);
      await _settle();
      n1.selectPreset(GraphicsPreset.retro);
      n1.setBitDepth(ColorBitDepth.bit2);
      n1.selectPreset(GraphicsPreset.austerity);
      n1.setOption('scanlines', false);
      await _settle();
      first.dispose();

      final second = ProviderContainer();
      addTearDown(second.dispose);
      final n2 = second.read(graphicsSettingsProvider.notifier);
      await _settle();

      expect(
        second.read(graphicsSettingsProvider),
        GraphicsPreset.austerity.settings.copyWith(showScanlines: false),
      );
      n2.selectPreset(GraphicsPreset.retro);
      expect(
          second.read(graphicsSettingsProvider).bitDepth, ColorBitDepth.bit2);
    });

    test('migrates legacy single-slot settings into the active preset',
        () async {
      SharedPreferences.setMockInitialValues({
        'gfx_world_style': 'iso',
        'gfx_resolution': '3x',
        'gfx_bit_depth': 'full',
        'gfx_show_glitch': false,
      });
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier = container.read(graphicsSettingsProvider.notifier);
      await _settle();

      final s = container.read(graphicsSettingsProvider);
      expect(s.matchingPreset, GraphicsPreset.austerity);
      expect(s.bitDepth, ColorBitDepth.full);
      expect(s.showGlitch, isFalse);
      expect(notifier.savedFor(GraphicsPreset.retro),
          GraphicsPreset.retro.settings);
    });
  });

  group('Settings access', () {
    testWidgets('LobbyScreen has no settings button', (tester) async {
      for (final size in const [Size(390, 844), Size(720, 420)]) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1.0;

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              demoProgressStoreProvider
                  .overrideWithValue(const _SeenDemoStore()),
            ],
            child: const MaterialApp(home: LobbyScreen()),
          ),
        );
        // Clear LobbyScreen.initState's 300ms greeting delay cleanly.
        await tester.pump(const Duration(milliseconds: 350));

        expect(find.text('// talk_to_your_navi'), findsOneWidget);
        expect(find.text('[SETTINGS]'), findsNothing);
        expect(find.byType(DisplayPresetDialog), findsNothing);
        expect(tester.takeException(), isNull);
      }

      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    test('NAVI gfx parser only carries preset switching', () {
      final preset = parseNaviCommand('gfx preset austerity');
      expect((preset as NaviGfxCommand).subcommand, 'preset');
      expect(preset.value, 'austerity');
      expect(parseNaviCommand('res 2x'), isA<NaviUnknownCommand>());
      expect(parseNaviCommand('bits 6bit'), isA<NaviUnknownCommand>());
    });

    testWidgets(
        'NAVI switches preset but cannot open the dialog or tweak settings',
        (tester) async {
      tester.view.physicalSize = const Size(420, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      final container = ProviderContainer();
      addTearDown(container.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: NaviTerminalScreen()),
        ),
      );
      // Step through NAVI greeting typewriter timers so input becomes active.
      for (int i = 0; i < 22; i++) {
        await tester.pump(const Duration(milliseconds: 60));
      }

      Future<void> send(String cmd) async {
        await tester.enterText(find.byType(TextField), cmd);
        await tester.testTextInput.receiveAction(TextInputAction.done);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 220));
      }

      await send('gfx preset austerity');
      expect(
        container.read(graphicsSettingsProvider),
        GraphicsPreset.austerity.settings,
      );

      await send('gfx ui');
      expect(find.byType(DisplayPresetDialog), findsNothing);

      await send('gfx scanlines off');
      await send('gfx res 3x');
      expect(
        container.read(graphicsSettingsProvider),
        GraphicsPreset.austerity.settings,
      );

      await send('gfx retro');
      expect(
        container.read(graphicsSettingsProvider).matchingPreset,
        GraphicsPreset.retro,
      );
      expect(tester.takeException(), isNull);
    });
  });
}

/// Pretends the first-run demo was already shown so the lobby stays put.
class _SeenDemoStore extends DemoProgressStore {
  const _SeenDemoStore();

  @override
  Future<bool> hasSeen() async => true;

  @override
  Future<void> markSeen() async {}
}
