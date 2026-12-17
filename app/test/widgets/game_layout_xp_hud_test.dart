import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_engine/go_engine.dart';
import 'package:gohackme/core/widgets/display_preset_dialog.dart';
import 'package:gohackme/core/graphics/graphics_settings_provider.dart';
import 'package:gohackme/core/performance/performance_provider.dart';
import 'package:gohackme/core/theme/xp_luna_theme.dart';
import 'package:gohackme/features/board/widgets/codex/preset_switch_button.dart';
import 'package:gohackme/features/board/widgets/game_layout.dart';
import 'package:gohackme/services/audio_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  GameState buildFourPlayerState() {
    final base = GameState.newGame(
      players: const [
        Player(id: 'p1', displayName: 'Alice'),
        Player(id: 'p2', displayName: 'Bob'),
        Player(id: 'p3', displayName: 'Carol'),
        Player(id: 'p4', displayName: 'Dave'),
      ],
      boardSize: 9,
    );
    final board = base.board
        .place(const Position(3, 3), StoneColor.p1)
        .place(const Position(4, 3), StoneColor.p1)
        .place(const Position(2, 5), StoneColor.p2)
        .place(const Position(5, 5), StoneColor.p3)
        .place(const Position(6, 5), StoneColor.p4);
    return base.copyWith(
      board: board,
      subnets: const {'p1': 10, 'p2': 6, 'p3': 4, 'p4': 4},
    );
  }

  Widget wrapLayout(GameState state, {required Size screenSize}) {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    container
        .read(performanceModeProvider.notifier)
        .setMode(PerformanceMode.powerSave);

    return UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(size: screenSize),
          child: Scaffold(
            body: GameLayout(
              state: state,
              localPlayerId: 'p1',
              statusLabel: 'LOCAL',
              lastPlaced: const Position(4, 3),
              logLines: const [
                '[12:00] NODE_PLACED D4',
                '[12:01] CHAT>Bob>hello noir world',
              ],
              onPlace: (_) {},
              onAttack: (_) {},
              onPass: () {},
              onSave: () {},
              onUndo: () {},
              onExit: () {},
              onChatSend: (_) {},
              onToggleChatMute: () {},
            ),
          ),
        ),
      ),
    );
  }

  group('XP Luna GameLayout & Noir City 3D HUD', () {
    testWidgets('renders XP HUD, attack deck, codex, and chat in landscape without overflow',
        (tester) async {
      final state = buildFourPlayerState();
      await tester.pumpWidget(
        wrapLayout(state, screenSize: const Size(1024, 700)),
      );
      await tester.pumpAndSettle();

      expect(find.text('PASS'), findsOneWidget);
      expect(find.text('SAVE'), findsOneWidget);
      expect(find.text('UNDO'), findsOneWidget);
      expect(find.text('EXIT'), findsOneWidget);
      expect(find.text('// ATTACK_VECTOR'), findsOneWidget);
      expect(find.text('View'), findsOneWidget);
      expect(find.text('ATTACK_CODEX'), findsOneWidget);
      expect(find.text('// ATTACK_CODEX'), findsNothing);
      expect(find.byType(PresetSwitchButton), findsNothing);
      expect(find.text('// ENTITIES'), findsOneWidget);
      expect(find.text('// LOGS'), findsOneWidget);
      expect(find.text('SEND'), findsOneWidget);
      expect(find.textContaining('NOIR_CITY.3D'), findsOneWidget);
      expect(find.textContaining('noir_alley_3d.map'), findsOneWidget);
    });

    testWidgets('renders XP HUD cleanly in portrait without overflow',
        (tester) async {
      final state = buildFourPlayerState();
      await tester.pumpWidget(
        wrapLayout(state, screenSize: const Size(420, 820)),
      );
      await tester.pumpAndSettle();

      expect(find.text('YOUR TURN'), findsOneWidget);
      expect(find.text('ATTACK_CODEX'), findsOneWidget);
      expect(find.byType(PresetSwitchButton), findsNothing);
      expect(find.text('SEND'), findsOneWidget);
    });

    testWidgets('opens XP target dialog when tapping multi-target attack',
        (tester) async {
      final state = buildFourPlayerState();
      await tester.pumpWidget(
        wrapLayout(state, screenSize: const Size(1024, 700)),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('TROJAN.sh'));
      await tester.pumpAndSettle();

      expect(find.text('> SELECT_TARGET'), findsOneWidget);
      expect(find.text('[X] ABORT'), findsOneWidget);

      await tester.tap(find.text('[X] ABORT'));
      await tester.pumpAndSettle();

      expect(find.text('> SELECT_TARGET'), findsNothing);
    });

    testWidgets('renders cleanly with retro and austerity graphics presets in powerSave',
        (tester) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      container
          .read(performanceModeProvider.notifier)
          .setMode(PerformanceMode.powerSave);
      container.read(graphicsSettingsProvider.notifier).applyPreset('retro');

      final state = buildFourPlayerState();
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: MediaQuery(
              data: const MediaQueryData(size: Size(1024, 700)),
              child: Scaffold(
                body: GameLayout(
                  state: state,
                  localPlayerId: 'p1',
                  statusLabel: 'LOCAL',
                  lastPlaced: const Position(4, 3),
                  onPlace: (_) {},
                  onAttack: (_) {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.binding.hasScheduledFrame, isFalse);

      container.read(graphicsSettingsProvider.notifier).applyPreset('austerity');
      await tester.pumpAndSettle();
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    testWidgets(
        'exposes ATTACK_CODEX and View in top menu bar after removing bottom panel buttons',
        (tester) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      container
          .read(performanceModeProvider.notifier)
          .setMode(PerformanceMode.powerSave);

      final state = buildFourPlayerState();
      for (final size in const [Size(420, 820), Size(1024, 700)]) {
        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              home: MediaQuery(
                data: MediaQueryData(size: size),
                child: Scaffold(
                  body: GameLayout(
                    state: state,
                    localPlayerId: 'p1',
                    statusLabel: 'LOCAL',
                    lastPlaced: const Position(4, 3),
                    onPlace: (_) {},
                    onAttack: (_) {},
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('// ATTACK_CODEX'), findsNothing);
        expect(find.byType(PresetSwitchButton), findsNothing);
        expect(find.text('Help'), findsNothing);
        expect(find.text('View'), findsOneWidget);
        expect(find.text('ATTACK_CODEX'), findsOneWidget);
        expect(tester.takeException(), isNull);
      }

      // Open Attack Codex from the top menu bar's ATTACK_CODEX button.
      await tester.tap(find.text('ATTACK_CODEX'));
      await tester.pumpAndSettle();
      expect(find.text('// ATTACK_CODEX'), findsOneWidget);
      expect(find.text('[X]'), findsOneWidget);
      await tester.tap(find.text('[X]'));
      await tester.pumpAndSettle();
      expect(find.text('// ATTACK_CODEX'), findsNothing);

      // Open DisplayPresetDialog from the top menu bar's View button.
      await tester.tap(find.text('View'));
      await tester.pumpAndSettle();

      expect(find.byType(DisplayPresetDialog), findsOneWidget);
      expect(find.text('// DISPLAY_PRESETS'), findsOneWidget);

      await tester.ensureVisible(find.text('AUSTERITY_ISO'));
      await tester.tap(find.text('AUSTERITY_ISO'));
      await tester.pumpAndSettle();

      expect(
        container.read(graphicsSettingsProvider),
        GraphicsPreset.austerity.settings,
      );
      expect(container.read(graphicsSettingsProvider).showFractal, isFalse);

      await tester.ensureVisible(find.text('FRACTAL_VOID'));
      expect(find.text('FRACTAL_VOID'), findsOneWidget);
      await tester.ensureVisible(find.text('ON'));
      await tester.tap(find.text('ON'));
      await tester.pumpAndSettle();
      expect(container.read(graphicsSettingsProvider).showFractal, isTrue);

      await tester.tap(find.text('OFF'));
      await tester.pumpAndSettle();
      expect(container.read(graphicsSettingsProvider).showFractal, isFalse);

      for (final label in const [
        'RAIN',
        'SCANLINES',
        'GLITCH',
        'DITHER',
        'SOCKETS',
      ]) {
        await tester.ensureVisible(find.text(label));
        await tester.tap(find.text(label));
        await tester.pumpAndSettle();
      }
      final fxState = container.read(graphicsSettingsProvider);
      // Austerity starts with rain=false, others=true, so all 5 flip cleanly.
      expect(fxState.showRain, isTrue);
      expect(fxState.showScanlines, isFalse);
      expect(fxState.showGlitch, isFalse);
      expect(fxState.showDither, isFalse);
      expect(fxState.showSockets, isFalse);

      // Restore Austerity preset before closing.
      await tester.ensureVisible(find.text('AUSTERITY_ISO'));
      await tester.tap(find.text('AUSTERITY_ISO'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('DONE'));
      await tester.pumpAndSettle();

      expect(find.byType(DisplayPresetDialog), findsNothing);
      expect(find.textContaining('AUSTERITY.ISO'), findsOneWidget);
      expect(find.textContaining('austerity_iso.map'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'renders XpTaskbar, XpProgressBar, and XpPixelFrame across portrait & landscape with zero idle frames',
        (tester) async {
      final state = buildFourPlayerState();
      for (final size in const [Size(420, 820), Size(1024, 700)]) {
        await tester.pumpWidget(wrapLayout(state, screenSize: size));
        await tester.pumpAndSettle();

        expect(find.byType(XpTaskbar), findsOneWidget);
        expect(find.byType(XpProgressBar), findsWidgets);
        expect(find.byType(XpPixelFrame), findsWidgets);
        expect(find.text('start'), findsOneWidget);
        expect(find.text('SN: 10/10'), findsOneWidget);
        expect(tester.binding.hasScheduledFrame, isFalse);
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets(
        'opens Start Menu from taskbar, displays local player, and launches Attack Codex',
        (tester) async {
      final state = buildFourPlayerState();
      await tester.pumpWidget(
        wrapLayout(state, screenSize: const Size(1024, 700)),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('start'));
      await tester.pumpAndSettle();

      expect(find.byType(XpStartMenuDialog), findsOneWidget);
      expect(find.text('Alice'), findsWidgets);

      await tester.tap(find.text('Attack Codex'));
      await tester.pumpAndSettle();

      expect(find.byType(XpStartMenuDialog), findsNothing);
      expect(find.text('[X]'), findsOneWidget);

      await tester.tap(find.text('[X]'));
      await tester.pumpAndSettle();
      expect(find.text('[X]'), findsNothing);
    });

    testWidgets('toggles AudioService.muted from XpTaskbar system tray icon',
        (tester) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      container
          .read(performanceModeProvider.notifier)
          .setMode(PerformanceMode.powerSave);

      final state = buildFourPlayerState();
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: MediaQuery(
              data: const MediaQueryData(size: Size(1024, 700)),
              child: Scaffold(
                body: GameLayout(
                  state: state,
                  localPlayerId: 'p1',
                  statusLabel: 'LOCAL',
                  lastPlaced: const Position(4, 3),
                  onPlace: (_) {},
                  onAttack: (_) {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final audio = container.read(audioServiceProvider);
      expect(audio.muted, isFalse);

      await tester.tap(find.byIcon(Icons.volume_up_rounded));
      await tester.pumpAndSettle();

      expect(audio.muted, isTrue);
      expect(find.byIcon(Icons.volume_off_rounded), findsOneWidget);
    });

    testWidgets('renders PSYCHE banner with red XpProgressBar when timebomb is active',
        (tester) async {
      final base = buildFourPlayerState();
      final psyched = base.copyWith(
        activeEffects: const [
          ActiveEffect(
            type: AttackType.psyche,
            targetPlayerId: 'p1',
            turnsRemaining: 1,
          ),
        ],
      );

      await tester.pumpWidget(
        wrapLayout(psyched, screenSize: const Size(1024, 700)),
      );
      await tester.pump();

      expect(find.text('>> PSYCHE  ·  ACT_OR_SKIP'), findsOneWidget);
      expect(
        find.bySemanticsLabel('Psyche timebomb countdown'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'hides turn count in GameStatusStrip while keeping it in XpTaskbar and hides PSYCHE timer when inactive',
        (tester) async {
      final state = buildFourPlayerState();
      await tester.pumpWidget(
        wrapLayout(state, screenSize: const Size(1024, 700)),
      );
      await tester.pumpAndSettle();

      // Turn count removed from GameStatusStrip, but still present in XpTaskbar.
      expect(
        find.descendant(
          of: find.byType(GameStatusStrip),
          matching: find.text('T:1'),
        ),
        findsNothing,
      );
      expect(
        find.descendant(
          of: find.byType(XpTaskbar),
          matching: find.textContaining('T:1'),
        ),
        findsOneWidget,
      );
      expect(find.bySemanticsLabel('Psyche duration remaining'), findsNothing);
    });

    testWidgets(
        'shows distinct-color PSYCHE duration timer to the left of turn seconds when active',
        (tester) async {
      final base = buildFourPlayerState();
      final exp = DateTime.now().toUtc().add(const Duration(seconds: 20));
      // Active on opponent p2 so timebomb banner does not conflict, testing
      // both portrait and landscape viewports cleanly.
      final psyched = base.copyWith(
        activeEffects: [
          ActiveEffect(
            type: AttackType.psyche,
            targetPlayerId: 'p2',
            turnsRemaining: 1,
            expiresAt: exp,
          ),
        ],
      );

      for (final size in const [Size(420, 820), Size(1024, 700)]) {
        await tester.pumpWidget(wrapLayout(psyched, screenSize: size));
        await tester.pump();

        final psycheFinder =
            find.bySemanticsLabel('Psyche duration remaining');
        expect(psycheFinder, findsOneWidget);

        final psycheTextFinder = find.descendant(
          of: psycheFinder,
          matching: find.byType(Text),
        );
        expect(psycheTextFinder, findsOneWidget);
        final psycheTextWidget = tester.widget<Text>(psycheTextFinder);
        expect(psycheTextWidget.style?.color, XpLunaColors.noirNeonRed);
        expect(
          int.tryParse((psycheTextWidget.data ?? '').replaceAll('s', '')),
          inInclusiveRange(18, 20),
        );

        final turnSecondsFinder = find.descendant(
          of: find.byType(GameStatusStrip),
          matching: find.text('15s'),
        );
        expect(turnSecondsFinder, findsOneWidget);

        // PSYCHE duration timer must be strictly to the left of turn seconds.
        expect(
          tester.getCenter(psycheFinder).dx,
          lessThan(tester.getCenter(turnSecondsFinder).dx),
        );
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets(
        'board view buttons, attack/codex tiles use XpTitle while descriptions and HUD body use XpSans with zero idle frames',
        (tester) async {
      final state = buildFourPlayerState();
      await tester.pumpWidget(
        wrapLayout(state, screenSize: const Size(1024, 700)),
      );
      await tester.pumpAndSettle();

      // Board HUD buttons must use XpLunaColors.xpTitleFontFamily.
      for (final label in const ['PASS', 'SAVE', 'UNDO', 'EXIT', 'SEND']) {
        final btnText = tester.widget<Text>(find.text(label));
        expect(btnText.style?.fontFamily, XpLunaColors.xpTitleFontFamily,
            reason: 'Button "$label" should use XpTitle');
      }

      // General HUD readouts & menu items must use XpLunaColors.xpFontFamily.
      expect(
        tester.widget<Text>(find.text('SN: 10/10')).style?.fontFamily,
        XpLunaColors.xpFontFamily,
      );
      expect(
        tester.widget<Text>(find.text('View')).style?.fontFamily,
        XpLunaColors.xpFontFamily,
      );

      // Every attack deck tile header uses XpTitle; its description uses XpSans.
      for (final card in AttackCard.all) {
        final nameText = tester.widget<Text>(find.text(card.terminalName));
        expect(nameText.style?.fontFamily, XpLunaColors.xpTitleFontFamily,
            reason: 'Attack "${card.terminalName}" tile title should use XpTitle');
        final descText = tester.widget<Text>(find.text(card.description));
        expect(descText.style?.fontFamily, XpLunaColors.xpFontFamily,
            reason:
                'Attack "${card.terminalName}" description should use XpSans');
      }
      for (final costFinder in find.textContaining('SN').evaluate()) {
        final w = costFinder.widget as Text;
        final isHudReadout = w.data?.startsWith('SN:') == true;
        expect(
          w.style?.fontFamily,
          isHudReadout
              ? XpLunaColors.xpFontFamily
              : XpLunaColors.xpTitleFontFamily,
          reason: 'SN readout "${w.data}" font mismatch',
        );
      }

      expect(tester.binding.hasScheduledFrame, isFalse);

      // AttackCodex tile headers use XpTitle and descriptions use XpSans.
      await tester.tap(find.text('ATTACK_CODEX'));
      await tester.pumpAndSettle();
      for (final card in AttackCard.all) {
        final codexTitle =
            tester.widget<Text>(find.text(card.terminalName).last);
        expect(codexTitle.style?.fontFamily, XpLunaColors.xpTitleFontFamily);
        final codexCost =
            tester.widget<Text>(find.text('${card.subnetCost} SN').last);
        expect(codexCost.style?.fontFamily, XpLunaColors.xpTitleFontFamily);
        final codexDesc =
            tester.widget<Text>(find.text(card.description).last);
        expect(codexDesc.style?.fontFamily, XpLunaColors.xpFontFamily);
      }
      expect(tester.takeException(), isNull);
    });
  });
}
