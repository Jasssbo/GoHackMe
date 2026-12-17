import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_engine/go_engine.dart';
import 'package:go_router/go_router.dart';

import '../../core/localization/app_localizations.dart';
import '../../core/router/app_router.dart';
import '../../core/theme/cyberpunk_colors.dart';
import '../../services/audio_service.dart';
import '../board/widgets/board_widget.dart';
import 'demo_controller.dart';
import 'demo_lessons.dart';
import 'demo_panel.dart';

// ── DemoScreen ─────────────────────────────────────────────────────────────

/// Interactive DEMO_PROTOCOL tutorial: NAVI walks the player through Go
/// basics and then every attack script on a live 9×9 sandbox board.
///
/// Opened automatically the first time a player reaches the lobby, and on
/// demand by typing `demo` in the NAVI terminal. See [Routes.demo].
class DemoScreen extends ConsumerWidget {
  const DemoScreen({super.key});

  void _exit(BuildContext context, WidgetRef ref) {
    ref.read(audioServiceProvider).playMenuSelect();
    if (context.canPop()) {
      context.pop();
    } else {
      context.go(Routes.lobby);
    }
  }

  void _playBot(BuildContext context, WidgetRef ref) {
    ref.read(audioServiceProvider).playMenuSelect();
    context.pushReplacement(Routes.solo, extra: {
      'boardSize': demoBoardSize,
      'difficulty': BotDifficulty.beginner.name,
      'botCount': 1,
    });
  }

  /// Plays the matching SFX whenever a step clears.
  void _onStateChange(WidgetRef ref, DemoState? prev, DemoState next) {
    if (prev == null ||
        prev.lessonIndex != next.lessonIndex ||
        next.stepIndex <= prev.stepIndex) {
      return;
    }
    final audio = ref.read(audioServiceProvider);
    final cleared = prev.step;
    if (cleared is DemoAttackStep) {
      audio.playAttack(cleared.type);
    } else if (next.game.capturesOf(demoPlayerId) >
        prev.game.capturesOf(demoPlayerId)) {
      audio.playCapture();
    } else {
      audio.playPlaceNode();
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen(demoControllerProvider, (p, n) => _onStateChange(ref, p, n));
    final s = ref.watch(demoControllerProvider);
    final ctrl = ref.read(demoControllerProvider.notifier);
    final lang = ref.watch(localeProvider);

    final board = Semantics(
      label: 'Demo board, lesson ${s.lesson.id}. '
          '${s.step?.task ?? 'Lesson cleared.'}',
      child: RepaintBoundary(
        child: BoardWidget(
          board: s.game.board,
          boardSize: s.game.board.size,
          lastPlaced: s.lastPlaced,
          activePlayerColor: s.cleared ? null : StoneColor.p1,
          scoringTerritory: s.highlights,
          onTap: s.cleared || s.pendingScript != null ? null : ctrl.tapNode,
        ),
      ),
    );

    final panel = DemoPanel(
      state: s,
      lang: lang,
      onExecute: () => ctrl.executeScript(),
      onPrev: () {
        ref.read(audioServiceProvider).playMenuSelect();
        ctrl.previous();
      },
      onRetry: () {
        ref.read(audioServiceProvider).playMenuSelect();
        ctrl.retry();
      },
      onNext: () {
        ref.read(audioServiceProvider).playMenuSelect();
        ctrl.next();
      },
      onPlayBot: () => _playBot(context, ref),
      onExit: () => _exit(context, ref),
    );

    return Scaffold(
      backgroundColor: CyberpunkColors.background,
      body: SafeArea(
        child: Column(
          children: [
            DemoHeader(
              state: s,
              skipLabel: AppStrings.tr(lang, 'demo_skip'),
              onClose: () => _exit(context, ref),
            ),
            Expanded(
              child: LayoutBuilder(
                builder: (context, c) {
                  if (c.maxWidth >= 840) {
                    return Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(flex: 3, child: board),
                        SizedBox(width: 380, child: panel),
                      ],
                    );
                  }
                  return Column(
                    children: [
                      Expanded(flex: 5, child: board),
                      Expanded(flex: 5, child: panel),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
