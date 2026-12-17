import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_engine/go_engine.dart';
import 'package:gohackme/core/graphics/graphics_settings_provider.dart';
import 'package:gohackme/core/localization/app_localizations.dart';
import 'package:gohackme/core/performance/performance_provider.dart';
import 'package:gohackme/core/theme/cyberpunk_colors.dart';
import 'package:gohackme/core/widgets/glitch_overlay.dart';
import 'package:gohackme/features/auth/utils/display_name_validator.dart';
import 'package:gohackme/features/board/widgets/layout/game_status_strip.dart';
import 'package:gohackme/features/board/widgets/layout/glowing_board_border.dart';
import 'package:gohackme/features/lobby/widgets/navi_command_parser.dart';

void main() {
  group('DisplayNameValidator', () {
    test('accepts clean handles up to 20 chars including international scripts',
        () {
      expect(DisplayNameValidator.validate('Lain'), isNull);
      expect(DisplayNameValidator.validate('Node_01-Alpha'), isNull);
      expect(DisplayNameValidator.validate('José_99'), isNull);
      expect(DisplayNameValidator.validate('玲音'), isNull);
      expect(DisplayNameValidator.validate('a' * 20), isNull);
    });

    test('rejects empty, overly long, and control-character handles', () {
      expect(DisplayNameValidator.validate('   '), isNotNull);
      expect(DisplayNameValidator.validate('a' * 21), isNotNull);
      expect(DisplayNameValidator.validate('bad\x00name'), isNotNull);
      expect(DisplayNameValidator.validate('line\nbreak'), isNotNull);
    });

    test(
        'liveWarning warns on non-Latin/emoji and oversized names without blocking CJK',
        () {
      expect(DisplayNameValidator.liveWarning('Lain'), isNull);
      expect(DisplayNameValidator.liveWarning('Lain🔥'), isNotNull);
      expect(DisplayNameValidator.liveWarning('玲音'), isNotNull);
      expect(DisplayNameValidator.liveWarning('a' * 25), isNotNull);
    });
  });

  group('parseNaviCommand & naviResponses', () {
    test('parses built-in dynamic commands with and without arguments', () {
      expect(parseNaviCommand('EXIT'), isA<NaviExitCommand>());
      expect(parseNaviCommand('privacy'), isA<NaviPrivacyCommand>());

      final locQuery = parseNaviCommand('loc United States');
      expect(locQuery, isA<NaviLocationCommand>());
      expect((locQuery as NaviLocationCommand).query, 'united states');

      final locView = parseNaviCommand('location');
      expect((locView as NaviLocationCommand).query, isNull);

      final langSet = parseNaviCommand('lang ja');
      expect((langSet as NaviLangCommand).code, 'ja');
      expect((parseNaviCommand('lang') as NaviLangCommand).code, isNull);

      final perfSet = parseNaviCommand('perf save');
      expect((perfSet as NaviPerfCommand).modeCode, 'save');
      expect((parseNaviCommand('perf') as NaviPerfCommand).modeCode, isNull);

      final gfxView = parseNaviCommand('gfx');
      expect(gfxView, isA<NaviGfxCommand>());
      expect((gfxView as NaviGfxCommand).subcommand, isNull);

      final gfxPreset = parseNaviCommand('gfx preset crunchy');
      expect((gfxPreset as NaviGfxCommand).subcommand, 'preset');
      expect(gfxPreset.value, 'crunchy');
    });

    test(
        'GraphicsSettingsNotifier updates bits, options, presets, and quantizeColor',
        () {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      final notifier = container.read(graphicsSettingsProvider.notifier);

      expect(
          container.read(graphicsSettingsProvider), const GraphicsSettings());
      expect(container.read(graphicsSettingsProvider).bitDepth,
          ColorBitDepth.bit6);
      expect(container.read(graphicsSettingsProvider).showFractal, isTrue);

      notifier.setBitDepth(ColorBitDepth.bit2);
      expect(container.read(graphicsSettingsProvider).bitDepth,
          ColorBitDepth.bit2);

      expect(notifier.setOption('rain', false), isTrue);
      expect(container.read(graphicsSettingsProvider).showRain, isFalse);
      expect(notifier.setOption('fractal', false), isTrue);
      expect(container.read(graphicsSettingsProvider).showFractal, isFalse);
      notifier.setShowFractal(true);
      expect(container.read(graphicsSettingsProvider).showFractal, isTrue);
      expect(notifier.setOption('unknown_flag', true), isFalse);

      expect(notifier.applyPreset('austerity'), isTrue);
      final austerity = container.read(graphicsSettingsProvider);
      expect(austerity.worldStyle, BoardWorldStyle.austerityIso);
      expect(austerity.bitDepth, ColorBitDepth.bit6);
      expect(austerity.showCity, isFalse);
      expect(austerity.showFractal, isFalse);
      expect(austerity.showDither, isTrue);

      expect(notifier.setOption('menger', true), isTrue);
      expect(container.read(graphicsSettingsProvider).showFractal, isTrue);

      // Switching back restores retro's remembered tweaks, not its defaults.
      expect(notifier.applyPreset('retro'), isTrue);
      expect(container.read(graphicsSettingsProvider).bitDepth,
          ColorBitDepth.bit2);

      notifier.reset();
      expect(
          container.read(graphicsSettingsProvider), const GraphicsSettings());

      final q2 = quantizeColor(const Color(0xFF884422), ColorBitDepth.bit2);
      expect(q2.r == 0.0 || q2.r == 1.0, isTrue);
      expect(q2.g == 0.0 || q2.g == 1.0, isTrue);
      expect(q2.b == 0.0 || q2.b == 1.0, isTrue);
    });

    test('resolves static help topics and reports unknown commands', () {
      final help = parseNaviCommand('help');
      expect(help, isA<NaviStaticResponseCommand>());
      expect(
        (help as NaviStaticResponseCommand)
            .lines
            .any((l) => l.contains('[perf]')),
        isTrue,
      );
      expect(
        help.lines.any((l) => l.contains('[gfx]')),
        isTrue,
      );

      final unknown = parseNaviCommand('sudo rm -rf /');
      expect(unknown, isA<NaviUnknownCommand>());
    });

    test('credits page lists the licence and every bundled font family', () {
      final credits = parseNaviCommand('credits');
      expect(credits, isA<NaviStaticResponseCommand>());
      final text = (credits as NaviStaticResponseCommand).lines.join('\n');
      expect(text, contains('GNU Affero General Public License'));
      expect(text, contains('https://github.com/Jasssbo/GoHackMe_Flutter'));
      expect(text, contains('CC BY-SA 3.0'));

      // Adding a font to pubspec.yaml without crediting it fails here.
      final families = RegExp(r'^\s*- family:\s*(\S+)', multiLine: true)
          .allMatches(File('pubspec.yaml').readAsStringSync())
          .map((m) => m.group(1)!)
          .toList();
      expect(families, isNotEmpty);
      for (final family in families) {
        final shown = family == 'ShareTechMono' ? 'Share Tech Mono' : family;
        expect(text, contains(shown), reason: '$family is not credited');
      }
      expect(
        naviResponses['help']!.any((l) => l.contains('[credits]')),
        isTrue,
      );
    });

    test('attack codex text in topic [3] matches go_engine AttackCard costs',
        () {
      final codexText = naviResponses['3']!.join('\n');
      for (final card in AttackCard.all) {
        expect(
          codexText,
          contains(card.terminalName),
          reason: 'Missing ${card.terminalName} in NAVI topic [3]',
        );
        expect(
          codexText,
          contains('${card.subnetCost} SN'),
          reason: 'Cost mismatch for ${card.terminalName}',
        );
      }
    });
  });

  group('GlitchOverlay accessibility & power-save', () {
    testWidgets(
        'wraps decorative scanlines in ExcludeSemantics and respects powerSave',
        (tester) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      container
          .read(performanceModeProvider.notifier)
          .setMode(PerformanceMode.powerSave);

      final burst = ValueNotifier<int>(0);
      addTearDown(burst.dispose);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: GlitchOverlay(
              burstSignal: burst,
              child: const Text('CORE_NODE'),
            ),
          ),
        ),
      );

      final overlayExclude = find.descendant(
        of: find.byType(GlitchOverlay),
        matching: find.byType(ExcludeSemantics),
      );
      expect(find.text('CORE_NODE'), findsOneWidget);
      expect(overlayExclude, findsOneWidget);

      // Triggering an attack burst in powerSave must not spawn glitch strips.
      burst.value++;
      await tester.pump();
      expect(overlayExclude, findsOneWidget);

      // Disabling scanlines removes the scanline ExcludeSemantics layer.
      container
          .read(graphicsSettingsProvider.notifier)
          .setOption('scanlines', false);
      await tester.pump();
      expect(overlayExclude, findsNothing);

      // Even in high performance mode, disabling glitch suppresses bursts.
      container
          .read(performanceModeProvider.notifier)
          .setMode(PerformanceMode.high);
      container
          .read(graphicsSettingsProvider.notifier)
          .setOption('glitch', false);
      await tester.pump();
      burst.value++;
      await tester.pump();
      expect(overlayExclude, findsNothing);
    });
  });

  group('GlowingBoardBorder & GameStatusStrip', () {
    testWidgets(
        'GlowingBoardBorder renders static YOUR TURN frame in powerSave',
        (tester) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      container
          .read(performanceModeProvider.notifier)
          .setMode(PerformanceMode.powerSave);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: GlowingBoardBorder(
              isMyTurn: true,
              turnColor: CyberpunkColors.signalP1,
              child: SizedBox(width: 100, height: 100),
            ),
          ),
        ),
      );

      expect(find.text('YOUR TURN'), findsOneWidget);
      // Should settle immediately in powerSave with zero repeating tickers.
      await tester.pumpAndSettle();
    });

    testWidgets('GameStatusStrip localizes action buttons from localeProvider',
        (tester) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      container.read(localeProvider.notifier).setLanguage(AppLanguage.es);

      final state = GameState.newGame(
        players: const [
          Player(id: 'p1', displayName: 'Alice'),
          Player(id: 'p2', displayName: 'Bob'),
        ],
        boardSize: 9,
      );

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: Scaffold(
              body: GameStatusStrip(
                state: state,
                localPlayerId: 'p1',
                onPass: () {},
                onSave: () {},
                onUndo: () {},
                onExit: () {},
              ),
            ),
          ),
        ),
      );

      expect(find.text('PASAR'), findsOneWidget);
      expect(find.text('GUARDAR'), findsOneWidget);
      expect(find.text('DESHACER'), findsOneWidget);
      expect(find.text('SALIR'), findsOneWidget);
    });
  });
}
