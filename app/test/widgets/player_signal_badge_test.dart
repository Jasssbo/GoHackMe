import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_engine/go_engine.dart';
import 'package:gohackme/core/localization/app_localizations.dart';
import 'package:gohackme/core/performance/performance_provider.dart';
import 'package:gohackme/features/board/widgets/game_layout.dart';
import 'package:gohackme/features/board/widgets/layout/player_signal_badge.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('PlayerSignalBadge', () {
    testWidgets('counts down the reconnect grace and stops at zero',
        (tester) async {
      var now = DateTime.utc(2030, 1, 1, 12);
      final end = now.add(const Duration(seconds: 45));
      await tester.pumpWidget(MaterialApp(
        home: PlayerSignalBadge(
          lang: AppLanguage.en,
          graceEndsAt: end,
          clock: () => now,
        ),
      ));
      expect(find.text('SIGNAL LOST 0:45'), findsOneWidget);
      expect(
        find.bySemanticsLabel('Signal lost. Seconds left to reconnect: 45'),
        findsOneWidget,
      );

      now = now.add(const Duration(seconds: 13));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('SIGNAL LOST 0:32'), findsOneWidget);

      now = end.add(const Duration(seconds: 2));
      await tester.pump(const Duration(seconds: 1));
      expect(find.text('SIGNAL LOST 0:00'), findsOneWidget);
      // The ticker is cancelled once the grace is over.
      await tester.pump(const Duration(seconds: 5));
      expect(tester.binding.hasScheduledFrame, isFalse);
    });

    testWidgets('shows a static PURGED badge for eliminated players, localized',
        (tester) async {
      for (final (lang, label) in const [
        (AppLanguage.en, 'PURGED'),
        (AppLanguage.es, 'PURGADO'),
        (AppLanguage.ja, '消去済み'),
        (AppLanguage.zh, '已清除'),
      ]) {
        await tester.pumpWidget(MaterialApp(
          home: PlayerSignalBadge(lang: lang, eliminated: true),
        ));
        expect(find.text(label), findsOneWidget);
      }
    });
  });

  testWidgets('GameLayout HUD shows offline and purged players', (tester) async {
    final base = GameState.newGame(
      players: const [
        Player(id: 'p1', displayName: 'Alice'),
        Player(id: 'p2', displayName: 'Bob'),
        Player(id: 'p3', displayName: 'Carol'),
      ],
      boardSize: 9,
    );
    final state = base.copyWith(
      board: base.board.place(const Position(3, 3), StoneColor.p2),
      offlineUntil: {'p2': DateTime.now().toUtc().add(const Duration(seconds: 30))},
      eliminatedPlayerIds: {'p3'},
    );

    final container = ProviderContainer();
    addTearDown(container.dispose);
    container
        .read(performanceModeProvider.notifier)
        .setMode(PerformanceMode.powerSave);
    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(size: Size(1024, 700)),
          child: Scaffold(
            body: GameLayout(
              state: state,
              localPlayerId: 'p1',
              statusLabel: 'LAN',
              lastPlaced: null,
              logLines: const [],
              onPlace: (_) {},
              onAttack: (_) {},
              onPass: () {},
              onExit: () {},
            ),
          ),
        ),
      ),
    ));
    await tester.pump();

    expect(find.textContaining('SIGNAL LOST 0:'), findsOneWidget);
    expect(find.text('PURGED'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
