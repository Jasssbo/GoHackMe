import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_engine/go_engine.dart';
import 'package:go_router/go_router.dart';
import 'package:gohackme/core/localization/app_localizations.dart';
import 'package:gohackme/core/performance/performance_provider.dart';
import 'package:gohackme/core/router/app_router.dart';
import 'package:gohackme/features/lobby/screens/resume_game_screen.dart';
import 'package:gohackme/services/saved_game_service.dart';

void main() {
  group('parseBotDifficulty', () {
    test('parses beginner, intermediate, and advanced case-insensitively', () {
      expect(parseBotDifficulty('beginner'), BotDifficulty.beginner);
      expect(parseBotDifficulty('INTERMEDIATE'), BotDifficulty.intermediate);
      expect(parseBotDifficulty('advanced'), BotDifficulty.advanced);
      expect(parseBotDifficulty('  Advanced  '), BotDifficulty.advanced);
    });

    test('falls back to intermediate for null or unknown values', () {
      expect(parseBotDifficulty(null), BotDifficulty.intermediate);
      expect(parseBotDifficulty(''), BotDifficulty.intermediate);
      expect(parseBotDifficulty('godmode'), BotDifficulty.intermediate);
    });
  });

  group('AppLanguage & AppStrings', () {
    test('fromCode resolves all 4 languages and falls back to English', () {
      expect(AppLanguage.fromCode('en'), AppLanguage.en);
      expect(AppLanguage.fromCode('es'), AppLanguage.es);
      expect(AppLanguage.fromCode('ja'), AppLanguage.ja);
      expect(AppLanguage.fromCode('zh'), AppLanguage.zh);
      expect(AppLanguage.fromCode('JAPANESE'), AppLanguage.ja);
      expect(AppLanguage.fromCode('unknown'), AppLanguage.en);
    });

    test('all supported languages define every core HUD translation key', () {
      const requiredKeys = [
        'your_turn',
        'awaiting_signal',
        'entities',
        'logs',
        'attack_vector',
        'select_target',
        'say',
        'pass',
        'save',
        'undo',
        'exit',
        'lang_switched',
      ];
      for (final lang in AppLanguage.values) {
        for (final key in requiredKeys) {
          final translated = AppStrings.tr(lang, key);
          expect(
            translated,
            isNot(equals(key)),
            reason: 'Missing translation for "$key" in ${lang.code}',
          );
          expect(translated.trim(), isNotEmpty);
        }
      }
    });
  });

  group('PerformanceMode', () {
    test('fromCode parses save/low/powersave and defaults to high', () {
      expect(PerformanceMode.fromCode('save'), PerformanceMode.powerSave);
      expect(PerformanceMode.fromCode('low'), PerformanceMode.powerSave);
      expect(PerformanceMode.fromCode('powersave'), PerformanceMode.powerSave);
      expect(PerformanceMode.fromCode('high'), PerformanceMode.high);
      expect(PerformanceMode.fromCode('other'), PerformanceMode.high);
    });
  });

  group('Routes.resumeGame redirect guard', () {
    SavedGame makeSave() => SavedGame(
          saveId: 'save-1',
          label: 'Test',
          savedAt: DateTime.utc(2026, 7, 1),
          boardSize: 9,
          playerCount: 2,
          saverPlayerIndex: 0,
          state: GameState.newGame(
            players: const [
              Player(id: 'p1', displayName: 'Alice'),
              Player(id: 'p2', displayName: 'Bob'),
            ],
            boardSize: 9,
          ),
        );

    test('redirects null or malformed state.extra back to lobby', () {
      expect(resumeGameRedirect(null), Routes.lobby);
      expect(resumeGameRedirect('invalid'), Routes.lobby);
      expect(resumeGameRedirect(<String, dynamic>{}), Routes.lobby);
      expect(
        resumeGameRedirect({'save': makeSave(), 'mode': 'lan'}),
        Routes.lobby,
      );
      expect(
        resumeGameRedirect({'save': 'not-a-save', 'mode': ResumeGameMode.lan}),
        Routes.lobby,
      );
    });

    test('allows valid SavedGame and ResumeGameMode extras', () {
      expect(
        resumeGameRedirect({'save': makeSave(), 'mode': ResumeGameMode.wired}),
        isNull,
      );
    });

    testWidgets('GoRouter redirects /resume without extra to /lobby cleanly',
        (tester) async {
      final router = GoRouter(
        initialLocation: Routes.resumeGame,
        routes: [
          GoRoute(
            path: Routes.lobby,
            builder: (_, __) => const Scaffold(body: Text('LOBBY_OK')),
          ),
          GoRoute(
            path: Routes.resumeGame,
            redirect: (_, state) => resumeGameRedirect(state.extra),
            builder: (_, __) => const Scaffold(body: Text('RESUME_SCREEN')),
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pumpAndSettle();

      expect(find.text('LOBBY_OK'), findsOneWidget);
      expect(find.text('RESUME_SCREEN'), findsNothing);
    });
  });
}
