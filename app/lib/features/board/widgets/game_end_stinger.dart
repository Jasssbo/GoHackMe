import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_engine/go_engine.dart';

import '../../../services/audio_service.dart';

/// Plays the win / game-over stinger exactly once when a game-over panel is
/// mounted, then renders [child] unchanged.
///
/// Every game screen swaps `GameLayout` for its game-over panel in the same
/// frame that [GameState.phase] becomes [GamePhase.scoring], so the
/// transition is never observable from inside `GameLayout`. Wrapping the panel
/// here keeps the stinger tied to the moment the result is shown.
class GameEndStinger extends ConsumerStatefulWidget {
  const GameEndStinger({
    super.key,
    required this.state,
    required this.localPlayerId,
    required this.child,
  });

  final GameState state;
  final String localPlayerId;
  final Widget child;

  @override
  ConsumerState<GameEndStinger> createState() => _GameEndStingerState();
}

class _GameEndStingerState extends ConsumerState<GameEndStinger> {
  @override
  void initState() {
    super.initState();
    final audio = ref.read(audioServiceProvider);
    if (localPlayerWon(widget.state, widget.localPlayerId)) {
      audio.playGameWin();
    } else {
      audio.playGameOver();
    }
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// True when [localPlayerId] holds the highest (or tied-highest) area score.
///
/// Mirrors the ranking used by the game-over panels (`Scorer.areaScore`).
@visibleForTesting
bool localPlayerWon(GameState state, String localPlayerId) {
  final scores = Scorer.areaScore(state.board);
  final myScore = scores[state.currentPlayerColor(localPlayerId)] ?? 0;
  final maxScore =
      scores.values.isEmpty ? 0 : scores.values.reduce((a, b) => a > b ? a : b);
  return myScore >= maxScore;
}
