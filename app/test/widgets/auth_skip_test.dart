import 'dart:io';
import 'dart:math';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_engine/go_engine.dart';
import 'package:go_router/go_router.dart';
import 'package:gohackme/core/performance/performance_provider.dart';
import 'package:gohackme/core/privacy/privacy_dialog.dart';
import 'package:gohackme/core/router/app_router.dart';
import 'package:gohackme/features/auth/providers/auth_provider.dart';
import 'package:gohackme/features/auth/screens/auth_screen.dart';
import 'package:gohackme/features/auth/widgets/privacy_link_button.dart';
import 'package:gohackme/features/lobby/screens/lobby_screen.dart';
import 'package:gohackme/services/audio_service.dart';
import 'package:gohackme/services/name_history_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _RecordingAudioService implements AudioService {
  final List<String> calls = [];
  bool _muted = false;
  bool _bootStopped = false;

  @override
  bool get muted => _muted;

  @override
  void toggleMute() => _muted = !_muted;

  @override
  int get connectBeepCount => 2;

  @override
  void beginBootSequence() {
    _bootStopped = false;
    calls.add('beginBootSequence');
  }

  @override
  Future<void> stopBootSequenceAudio() async {
    _bootStopped = true;
    calls.add('stopBootSequenceAudio');
  }

  void _recordBoot(String name) {
    if (_bootStopped) return;
    calls.add(name);
  }

  @override
  Future<void> playBootingSound() async => _recordBoot('playBootingSound');

  @override
  Future<void> playKernelLogSound() async => _recordBoot('playKernelLogSound');

  @override
  Future<void> playLoggingVoiceAndAwait() async =>
      _recordBoot('playLoggingVoiceAndAwait');

  @override
  Future<void> playUserLogSound() async => _recordBoot('playUserLogSound');

  @override
  Future<void> playWhoAreYouVoice() async => _recordBoot('playWhoAreYouVoice');

  @override
  Future<void> playConnectBeep(int index) async =>
      _recordBoot('playConnectBeep:$index');

  @override
  Future<void> playGreetings() async => calls.add('playGreetings');

  @override
  Future<void> playRandomTypingSound() async =>
      calls.add('playRandomTypingSound');

  @override
  Future<void> playDeleteTypingSound() async =>
      calls.add('playDeleteTypingSound');

  @override
  Future<void> playPlaceNode() async => calls.add('playPlaceNode');

  @override
  Future<void> playCapture() async => calls.add('playCapture');

  @override
  Future<void> playTurnStart() async => calls.add('playTurnStart');

  @override
  Future<void> playPass() async => calls.add('playPass');

  @override
  Future<void> playGameWin() async => calls.add('playGameWin');

  @override
  Future<void> playGameOver() async => calls.add('playGameOver');

  @override
  Future<void> playTimebombTick() async => calls.add('playTimebombTick');

  @override
  Future<void> playMenuSelect() async => calls.add('playMenuSelect');

  @override
  Future<void> playConnect() async => calls.add('playConnect');

  @override
  Future<void> playAttack(AttackType type) async =>
      calls.add('playAttack:${type.name}');

  @override
  void dispose() {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const pathProviderChannel = MethodChannel('plugins.flutter.io/path_provider');
  late Directory tempDir;

  setUpAll(() {
    tempDir = Directory.systemTemp.createTempSync('auth_skip_test_');
  });

  tearDownAll(() {
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  void installPathMock() {
    final historyFile = File('${tempDir.path}/name_history.txt');
    if (historyFile.existsSync()) historyFile.deleteSync();
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(pathProviderChannel, (call) async {
      return tempDir.path;
    });
  }

  tearDown(() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(pathProviderChannel, null);
  });

  Future<void> flushRealAsync(WidgetTester tester, {int rounds = 3}) async {
    for (var i = 0; i < rounds; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 15)),
      );
      await tester.pump();
    }
  }

  Future<void> pumpUntilFound(
    WidgetTester tester,
    Finder finder, {
    int maxRounds = 40,
  }) async {
    for (var i = 0; i < maxRounds; i++) {
      if (finder.evaluate().isNotEmpty) return;
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 20));
    }
  }

  Widget buildTestApp({
    required ProviderContainer container,
    Random? random,
  }) {
    final router = GoRouter(
      initialLocation: Routes.auth,
      routes: [
        GoRoute(
          path: Routes.auth,
          builder: (_, __) => AuthScreen(random: random),
        ),
        GoRoute(
          path: Routes.lobby,
          builder: (_, __) => const LobbyScreen(),
        ),
      ],
    );
    addTearDown(router.dispose);

    return UncontrolledProviderScope(
      container: container,
      child: MaterialApp.router(routerConfig: router),
    );
  }

  ProviderContainer makeContainer(_RecordingAudioService audio) {
    final container = ProviderContainer(
      overrides: [audioServiceProvider.overrideWithValue(audio)],
    );
    addTearDown(container.dispose);
    container
        .read(performanceModeProvider.notifier)
        .setMode(PerformanceMode.powerSave);
    return container;
  }

  group('AuthScreen intro skip', () {
    testWidgets(
        'first-time user with no history cannot skip by tap, mouse, or digit key',
        (tester) async {
      installPathMock();
      SharedPreferences.setMockInitialValues({});
      final audio = _RecordingAudioService();
      final container = makeContainer(audio);

      await tester.pumpWidget(buildTestApp(container: container));
      await flushRealAsync(tester);

      // Tap on screen
      await tester.tap(find.byType(AuthScreen));
      await flushRealAsync(tester);
      expect(find.byType(AuthScreen), findsOneWidget);
      expect(find.byType(LobbyScreen), findsNothing);

      // Mouse press on screen
      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(AuthScreen)),
        kind: PointerDeviceKind.mouse,
      );
      await gesture.up();
      await flushRealAsync(tester);
      expect(find.byType(AuthScreen), findsOneWidget);
      expect(find.byType(LobbyScreen), findsNothing);

      // Press digit key on keyboard
      await tester.sendKeyEvent(LogicalKeyboardKey.digit1);
      await flushRealAsync(tester);
      expect(find.byType(AuthScreen), findsOneWidget);
      expect(find.byType(LobbyScreen), findsNothing);
      expect(find.text('[TAP OR PRESS KEY TO SKIP]'), findsNothing);
      expect(audio.calls, isNot(contains('stopBootSequenceAudio')));

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });

    testWidgets(
        'returning user skips via tap/mouse, picks random used name, stops boot audio, and plays only greetings',
        (tester) async {
      installPathMock();
      const usedNames = ['Alice', 'Bob', 'Carol'];
      SharedPreferences.setMockInitialValues({
        'display_name': 'Alice',
        'name_history': usedNames,
        'demo_seen_v1': true,
      });
      final audio = _RecordingAudioService();
      final container = makeContainer(audio);

      await tester.pumpWidget(
        buildTestApp(container: container, random: Random(42)),
      );
      await flushRealAsync(tester);

      expect(find.text('[TAP OR PRESS KEY TO SKIP]'), findsOneWidget);

      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(AuthScreen)),
        kind: PointerDeviceKind.mouse,
      );
      await gesture.up();

      await pumpUntilFound(tester, find.byType(LobbyScreen));
      // Finish GoRouter transition animation + LobbyScreen's 300ms greetings delay.
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 250));
      await flushRealAsync(tester);

      expect(find.byType(LobbyScreen), findsOneWidget);
      expect(find.byType(AuthScreen), findsNothing);

      final auth = container.read(authProvider).valueOrNull;
      expect(auth, isNotNull);
      expect(usedNames, contains(auth!.displayName));

      final stopIdx = audio.calls.indexOf('stopBootSequenceAudio');
      expect(stopIdx, greaterThanOrEqualTo(0));
      expect(audio.calls.sublist(stopIdx + 1), ['playGreetings']);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });

    testWidgets(
        'returning user skips via keyboard digit and plays only greetings (ignoring modifier keys)',
        (tester) async {
      installPathMock();
      const usedNames = ['NodeA', 'NodeB'];
      SharedPreferences.setMockInitialValues({
        'name_history': usedNames,
        'demo_seen_v1': true,
      });
      final audio = _RecordingAudioService();
      final container = makeContainer(audio);

      await tester.pumpWidget(
        buildTestApp(container: container, random: Random(7)),
      );
      await flushRealAsync(tester);

      // Pure modifier key must NOT skip.
      await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await flushRealAsync(tester);
      expect(find.byType(AuthScreen), findsOneWidget);
      expect(audio.calls, isNot(contains('stopBootSequenceAudio')));

      await tester.sendKeyEvent(LogicalKeyboardKey.digit5);
      await pumpUntilFound(tester, find.byType(LobbyScreen));
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pump(const Duration(milliseconds: 250));
      await flushRealAsync(tester);

      expect(find.byType(LobbyScreen), findsOneWidget);
      expect(find.byType(AuthScreen), findsNothing);
      final auth = container.read(authProvider).valueOrNull;
      expect(auth, isNotNull);
      expect(usedNames, contains(auth!.displayName));

      final stopIdx = audio.calls.indexOf('stopBootSequenceAudio');
      expect(stopIdx, greaterThanOrEqualTo(0));
      expect(audio.calls.sublist(stopIdx + 1), ['playGreetings']);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });

    testWidgets(
        'does not intercept taps or digit keys once name TextField is active',
        (tester) async {
      installPathMock();
      SharedPreferences.setMockInitialValues({
        'name_history': ['Alice'],
      });
      final audio = _RecordingAudioService();
      final container = makeContainer(audio);

      await tester.pumpWidget(
        buildTestApp(container: container, random: Random(1)),
      );
      await flushRealAsync(tester);

      // Advance FakeAsync timers through boot & typewriter until TextField appears.
      for (var i = 0; i < 60; i++) {
        if (find.byType(TextField).evaluate().isNotEmpty) break;
        await tester.pump(const Duration(milliseconds: 250));
        await flushRealAsync(tester, rounds: 1);
      }
      expect(find.byType(TextField), findsOneWidget);
      expect(find.text('[TAP OR PRESS KEY TO SKIP]'), findsNothing);

      await tester.tap(find.byType(TextField));
      await tester.sendKeyEvent(LogicalKeyboardKey.digit7);
      await flushRealAsync(tester);

      expect(find.byType(AuthScreen), findsOneWidget);
      expect(find.byType(LobbyScreen), findsNothing);
      expect(audio.calls, isNot(contains('stopBootSequenceAudio')));

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });

    test('NameHistoryService persists and picks random names deterministically',
        () async {
      installPathMock();
      SharedPreferences.setMockInitialValues({});
      expect(await NameHistoryService.getNames(), isEmpty);

      await NameHistoryService.addName('Lain');
      await NameHistoryService.addName('Alice');
      await NameHistoryService.addName('Lain');

      final names = await NameHistoryService.getNames();
      expect(names, ['Alice', 'Lain']);
      expect(
        names,
        contains(NameHistoryService.pickRandomName(names, Random(1))),
      );
    });
    testWidgets(
        'privacy link tap does not skip the intro and falls back to the in-app notice when no browser opens',
        (tester) async {
      installPathMock();
      SharedPreferences.setMockInitialValues({
        'name_history': ['NodeA'],
        'demo_seen_v1': true,
      });
      final audio = _RecordingAudioService();
      final container = makeContainer(audio);

      await tester.pumpWidget(
        buildTestApp(container: container, random: Random(1)),
      );
      await flushRealAsync(tester);

      // Returning user: any other tap would skip straight to the lobby.
      expect(find.text('[TAP OR PRESS KEY TO SKIP]'), findsOneWidget);
      expect(find.byType(PrivacyLinkButton), findsOneWidget);

      await tester.tap(find.byType(PrivacyLinkButton));
      await flushRealAsync(tester);

      expect(find.byType(AuthScreen), findsOneWidget);
      expect(find.byType(LobbyScreen), findsNothing);
      expect(audio.calls, isNot(contains('stopBootSequenceAudio')));
      // No url_launcher platform in widget tests -> in-app policy fallback.
      expect(find.byType(PrivacyNoticeDialog), findsOneWidget);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });
  });
}
