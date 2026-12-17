import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:gohackme/core/performance/performance_provider.dart';
import 'package:gohackme/core/router/app_router.dart';
import 'package:gohackme/features/demo/demo_controller.dart';
import 'package:gohackme/features/demo/demo_progress_store.dart';
import 'package:gohackme/features/demo/demo_screen.dart';
import 'package:gohackme/features/lobby/screens/lobby_screen.dart';
import 'package:gohackme/services/audio_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  Widget lobbyApp() {
    final router = GoRouter(
      initialLocation: Routes.lobby,
      routes: [
        GoRoute(path: Routes.lobby, builder: (_, __) => const LobbyScreen()),
        GoRoute(
          path: Routes.demo,
          builder: (_, __) => const Scaffold(body: Text('DEMO_STUB')),
        ),
      ],
    );
    addTearDown(router.dispose);
    return ProviderScope(
      overrides: [audioServiceProvider.overrideWithValue(_SilentAudio())],
      child: MaterialApp.router(routerConfig: router),
    );
  }

  Future<void> settleLobby(WidgetTester tester) async {
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pump(const Duration(milliseconds: 200));
    }
  }

  testWidgets('first lobby visit opens the demo once, then never again',
      (tester) async {
    SharedPreferences.setMockInitialValues({});

    await tester.pumpWidget(lobbyApp());
    await settleLobby(tester);
    expect(find.text('DEMO_STUB'), findsOneWidget);
    expect(await const DemoProgressStore().hasSeen(), isTrue);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpWidget(lobbyApp());
    await settleLobby(tester);
    expect(find.text('DEMO_STUB'), findsNothing);
    expect(find.byType(LobbyScreen), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 400));
  });

  testWidgets('DemoScreen runs a script from the EXECUTE key', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    final container = ProviderContainer(
      overrides: [audioServiceProvider.overrideWithValue(_SilentAudio())],
    );
    addTearDown(container.dispose);
    container
        .read(performanceModeProvider.notifier)
        .setMode(PerformanceMode.powerSave);

    await tester.pumpWidget(UncontrolledProviderScope(
      container: container,
      child: const MaterialApp(home: DemoScreen()),
    ));
    await tester.pump();

    expect(find.text('NAVI://demo'), findsOneWidget);
    expect(find.textContaining('present day. present time.'), findsOneWidget);

    final ctrl = container.read(demoControllerProvider.notifier);
    while (container.read(demoControllerProvider).lesson.id != 'BACKDOOR.sh') {
      ctrl.next();
    }
    await tester.pump();

    final execute = find.textContaining('EXECUTE BACKDOOR.sh');
    expect(execute, findsOneWidget);
    await tester.tap(execute);
    await tester.pump();

    expect(container.read(demoControllerProvider).stepIndex, 1);
    expect(find.textContaining('EXECUTE BACKDOOR.sh'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 100));
  });
}

/// Audio stand-in: every SFX call is a completed no-op.
class _SilentAudio implements AudioService {
  @override
  bool get muted => true;

  @override
  dynamic noSuchMethod(Invocation invocation) => Future<void>.value();
}
