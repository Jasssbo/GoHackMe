import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_engine/go_engine.dart';
import 'package:gohackme/core/graphics/graphics_settings_provider.dart';
import 'package:gohackme/core/performance/performance_provider.dart';
import 'package:gohackme/core/theme/cyberpunk_colors.dart';
import 'package:gohackme/features/board/widgets/game_layout.dart';
import 'package:gohackme/features/board/widgets/layout/austerity_message_box.dart';
import 'package:gohackme/features/board/widgets/layout/glowing_board_border.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  GameState buildSampleState({
    int turnNumber = 1,
    int sequenceId = 0,
    Map<String, int> captureCount = const {'p1': 0, 'p2': 0},
  }) {
    final base = GameState.newGame(
      players: const [
        Player(id: 'p1', displayName: 'Alice'),
        Player(id: 'p2', displayName: 'Bob'),
      ],
      boardSize: 9,
    );
    return base.copyWith(
      turnNumber: turnNumber,
      sequenceId: sequenceId,
      captureCount: captureCount,
    );
  }

  group('AusterityMessageBox', () {
    test('computeWidth spans full board width minus margins', () {
      expect(AusterityMessageBox.computeWidth(1000), 980.0);
      expect(AusterityMessageBox.computeWidth(400), 380.0);
      expect(AusterityMessageBox.computeWidth(10), 0.0);
    });

    test('messageFontSize is compact on narrow boards', () {
      expect(AusterityMessageBox.messageFontSize(380), 10.5);
      expect(AusterityMessageBox.messageFontSize(980), 12.0);
    });

    testWidgets(
        'renders at full board view width with readable unwrapped text and static advance cue',
        (tester) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final container = ProviderContainer();
      addTearDown(container.dispose);
      container
          .read(performanceModeProvider.notifier)
          .setMode(PerformanceMode.powerSave);
      container
          .read(graphicsSettingsProvider.notifier)
          .applyPreset('austerity');

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  width: 1000,
                  height: 700,
                  child: GlowingBoardBorder(
                    isMyTurn: true,
                    turnColor: CyberpunkColors.signalP1,
                    gameState: buildSampleState(),
                    child: const SizedBox.expand(),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final boxFinder = find.byType(AusterityMessageBox);
      expect(boxFinder, findsOneWidget);
      final boxSize = tester.getSize(boxFinder);
      // Border width is 1.2px on each side => inner constraints.maxWidth = 997.6.
      // Full inner width minus 20px margins (~977.6).
      expect(boxSize.width, closeTo(977.6, 2.0));

      final msgFinder =
          find.text('* The board hums quietly in 1-bit stillness.');
      expect(msgFinder, findsOneWidget);
      final msgWidget = tester.widget<Text>(msgFinder);
      expect(msgWidget.maxLines, isNull);
      expect(msgWidget.overflow, isNot(TextOverflow.ellipsis));
      expect(msgWidget.style?.fontSize, 12.0);
      expect(find.text('▼'), findsOneWidget);
      expect(tester.binding.hasScheduledFrame, isFalse);
      expect(tester.takeException(), isNull);
    });

    testWidgets(
        'renders in GameLayout across portrait and desktop 1.8x text scale without overflow',
        (tester) async {
      final state = buildSampleState();
      final configs = [
        (size: const Size(420, 820), scale: 1.0),
        (size: const Size(1920, 1080), scale: 1.8),
      ];

      for (final cfg in configs) {
        final container = ProviderContainer();
        addTearDown(container.dispose);
        container
            .read(performanceModeProvider.notifier)
            .setMode(PerformanceMode.powerSave);
        container
            .read(graphicsSettingsProvider.notifier)
            .applyPreset('austerity');

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: MaterialApp(
              home: MediaQuery(
                data: MediaQueryData(
                  size: cfg.size,
                  textScaler: TextScaler.linear(cfg.scale),
                ),
                child: Scaffold(
                  body: GameLayout(
                    state: state,
                    localPlayerId: 'p1',
                    statusLabel: 'LOCAL',
                    lastPlaced: null,
                    onPlace: (_) {},
                    onAttack: (_) {},
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(AusterityMessageBox), findsOneWidget);
        expect(tester.binding.hasScheduledFrame, isFalse);
        expect(tester.takeException(), isNull);
      }
    });

    testWidgets(
        'cycles citations on tap without leaking to child, reacts to captures, and restores on preset switch',
        (tester) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      container
          .read(performanceModeProvider.notifier)
          .setMode(PerformanceMode.powerSave);
      container
          .read(graphicsSettingsProvider.notifier)
          .applyPreset('austerity');

      int underlyingTaps = 0;

      Widget buildSubject(GameState state) {
        return UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 900,
                height: 600,
                child: GlowingBoardBorder(
                  isMyTurn: true,
                  turnColor: CyberpunkColors.signalP1,
                  gameState: state,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTap: () => underlyingTaps++,
                    child: const SizedBox.expand(),
                  ),
                ),
              ),
            ),
          ),
        );
      }

      final state1 = buildSampleState(turnNumber: 1, sequenceId: 1);
      await tester.pumpWidget(buildSubject(state1));
      await tester.pumpAndSettle();

      expect(
        find.text('* The board hums quietly in 1-bit stillness.'),
        findsOneWidget,
      );

      // Tap the message box to advance to the next citation.
      await tester.tap(find.byType(AusterityMessageBox));
      await tester.pumpAndSettle();

      expect(underlyingTaps, 0);
      expect(
        find.text(
          '* White tiles float over silent ink. Every connected stone remembers its path.',
        ),
        findsOneWidget,
      );

      // Update gameState with a stone capture event.
      final state2 = buildSampleState(
        turnNumber: 2,
        sequenceId: 2,
        captureCount: const {'p1': 2, 'p2': 0},
      );
      await tester.pumpWidget(buildSubject(state2));
      await tester.pumpAndSettle();

      expect(
        find.text(
          '* Alice claimed 2 stones. The ink pond ripples without judgment.',
        ),
        findsOneWidget,
      );

      // Dismiss via [×].
      await tester.tap(find.text('[×]'));
      await tester.pumpAndSettle();
      expect(find.byType(AusterityMessageBox), findsNothing);
      expect(underlyingTaps, 0);

      // Switch to retro and back to austerity -> box restores.
      container.read(graphicsSettingsProvider.notifier).applyPreset('retro');
      await tester.pumpAndSettle();
      expect(find.byType(AusterityMessageBox), findsNothing);

      container
          .read(graphicsSettingsProvider.notifier)
          .applyPreset('austerity');
      await tester.pumpAndSettle();
      expect(find.byType(AusterityMessageBox), findsOneWidget);
    });
  });
}
