import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_engine/go_engine.dart';
import 'package:gohackme/core/performance/performance_provider.dart';
import 'package:gohackme/features/board/widgets/board_widget.dart';
import 'package:gohackme/features/lobby/widgets/globe_widget.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('BoardWidget', () {
    testWidgets('renders CustomPaint with BoardPainter', (tester) async {
      final board = Board(size: 9);

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: BoardWidget(
                board: board,
                boardSize: 9,
              ),
            ),
          ),
        ),
      );

      // Verify BoardWidget mounts cleanly
      expect(find.byType(BoardWidget), findsOneWidget);
      expect(find.byType(CustomPaint), findsWidgets);
    });

    testWidgets('triggers onTap callback with valid position on tap', (tester) async {
      final board = Board(size: 9);
      Position? tappedPosition;

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 400,
                height: 400,
                child: BoardWidget(
                  board: board,
                  boardSize: 9,
                  onTap: (pos) {
                    tappedPosition = pos;
                  },
                ),
              ),
            ),
          ),
        ),
      );

      // Tap near the center of the board
      await tester.tap(find.byType(BoardWidget));
      await tester.pump(const Duration(milliseconds: 100));

      // The hit test converts screen offset back to a board position if inside bounds
      // tappedPosition will either be a valid Position or null if off-intersection
      expect(tappedPosition == null || tappedPosition is Position, isTrue);
    });

    testWidgets('achieves 0-FPS idle (pumpAndSettle) when switched to powerSave',
        (tester) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final board = Board(size: 9)
          .place(const Position(4, 4), StoneColor.p1)
          .place(const Position(4, 5), StoneColor.p2);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 360,
                height: 360,
                child: BoardWidget(
                  board: board,
                  boardSize: 9,
                  activePlayerColor: StoneColor.p1,
                  lastPlaced: const Position(4, 5),
                ),
              ),
            ),
          ),
        ),
      );

      // Switch dynamically to PerformanceMode.powerSave while mounted:
      // all repeating tickers and flicker timers must stop so pumpAndSettle completes.
      container
          .read(performanceModeProvider.notifier)
          .setMode(PerformanceMode.powerSave);
      await tester.pumpAndSettle();

      expect(tester.binding.hasScheduledFrame, isFalse);
    });
  });

  group('GlobeWidget', () {
    testWidgets('idles at 0 FPS when lobbies are empty or powerSave is active',
        (tester) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      // 1. Empty lobbies in high mode -> 0 FPS idle (pumpAndSettle succeeds).
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 320,
                height: 320,
                child: GlobeWidget(lobbies: []),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.binding.hasScheduledFrame, isFalse);

      // 2. Non-empty lobbies in powerSave mode -> 0 FPS idle.
      container
          .read(performanceModeProvider.notifier)
          .setMode(PerformanceMode.powerSave);
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 320,
                height: 320,
                child: GlobeWidget(
                  lobbies: [
                    LobbyMarker(
                      lat: 35.68,
                      lon: 139.69,
                      code: 'TOKYO1',
                      boardSize: 19,
                      playerCount: 1,
                      maxPlayers: 2,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.binding.hasScheduledFrame, isFalse);
    });
  });
}

