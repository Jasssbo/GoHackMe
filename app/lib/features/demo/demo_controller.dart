import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_engine/go_engine.dart';

import 'demo_lessons.dart';

/// Immutable view state of the DEMO_PROTOCOL tutorial.
final class DemoState {
  /// Index into [lessons] of the lesson on screen.
  final int lessonIndex;

  /// Index into the current lesson's steps of the pending step;
  /// equal to the step count once the lesson is cleared.
  final int stepIndex;

  /// Engine state of the current lesson's sandbox board.
  final GameState game;

  /// Most recently placed node, for the board's last-move marker.
  final Position? lastPlaced;

  /// Engine/NAVI feedback lines for the current lesson (newest last).
  final List<String> feedback;

  /// Revealed territory after a scoring lesson; null otherwise.
  final Map<Position, StoneColor>? territory;

  /// The scripted lessons this state walks through.
  final List<DemoLesson> lessons;

  const DemoState({
    required this.lessonIndex,
    required this.stepIndex,
    required this.game,
    required this.lastPlaced,
    required this.feedback,
    required this.territory,
    required this.lessons,
  });

  /// Opening state of lesson [index].
  factory DemoState.forLesson(List<DemoLesson> lessons, int index) => DemoState(
        lessonIndex: index,
        stepIndex: 0,
        game: lessons[index].buildState(),
        lastPlaced: null,
        feedback: const [],
        territory: null,
        lessons: lessons,
      );

  /// The lesson on screen.
  DemoLesson get lesson => lessons[lessonIndex];

  /// Whether every step of the current lesson is done.
  bool get cleared => stepIndex >= lesson.steps.length;

  /// The pending step, or null once [cleared].
  DemoStep? get step => cleared ? null : lesson.steps[stepIndex];

  /// Whether the current lesson is the last one.
  bool get isLastLesson => lessonIndex == lessons.length - 1;

  /// The pending script, when it runs from the EXECUTE key (not a board tap).
  DemoAttackStep? get pendingScript => switch (step) {
        final DemoAttackStep s when !s.isPositional => s,
        _ => null,
      };

  /// Nodes to highlight: the pending step's targets, then (once cleared)
  /// the revealed territory, if any.
  Map<Position, StoneColor>? get highlights {
    final s = step;
    if (s == null) return territory;
    final targets = demoTargetsFor(s, game);
    if (targets.isEmpty) return null;
    return {for (final p in targets) p: StoneColor.p1};
  }

  DemoState _advance({
    required GameState game,
    required List<String> feedback,
    Position? lastPlaced,
    Map<Position, StoneColor>? territory,
  }) =>
      DemoState(
        lessonIndex: lessonIndex,
        stepIndex: stepIndex + 1,
        game: game,
        lastPlaced: lastPlaced ?? this.lastPlaced,
        feedback: feedback,
        territory: territory,
        lessons: lessons,
      );

  DemoState _withFeedback(List<String> feedback) => DemoState(
        lessonIndex: lessonIndex,
        stepIndex: stepIndex,
        game: game,
        lastPlaced: lastPlaced,
        feedback: feedback,
        territory: territory,
        lessons: lessons,
      );
}

/// Drives the tutorial: every board interaction and every scripted NAVI
/// reply is resolved by [GameEngine]; nothing here re-implements a rule.
class DemoController extends AutoDisposeNotifier<DemoState> {
  DemoController([List<DemoLesson>? lessons])
      : _lessons = lessons ?? demoLessons;

  final List<DemoLesson> _lessons;

  @override
  DemoState build() => DemoState.forLesson(_lessons, 0);

  /// Handles a tap on board node [pos] for the pending step.
  void tapNode(Position pos) {
    final s = state;
    final step = s.step;
    if (step == null) return;

    if (step is DemoAttackStep && !step.isPositional) {
      _say('  ✗ run the script first. the [EXECUTE] key. it is waiting.');
      return;
    }
    final targets = demoTargetsFor(step, s.game);
    if (targets.isNotEmpty && !targets.contains(pos)) {
      _say('  ✗ not there. the node you want is glowing.');
      return;
    }

    switch (step) {
      case DemoPlaceStep(:final mustCapture):
        _place(s, pos, mustCapture: mustCapture);
      case DemoRejectStep(:final expected):
        _reject(s, pos, expected);
      case DemoAttackStep():
        _attack(s, step, pos);
    }
  }

  /// Runs the pending non-positional script (the EXECUTE key).
  void executeScript() {
    final s = state;
    final step = s.pendingScript;
    if (step == null) return;
    _attack(s, step, null);
  }

  void _place(DemoState s, Position pos, {required bool mustCapture}) {
    switch (GameEngine.placeStone(s.game, demoPlayerId, pos)) {
      case ActionFailure(:final reason):
        _say('  ✗ the protocol refused :: $reason');
      case ActionSuccess(:final newState, :final logMessage):
        final captured =
            newState.capturesOf(demoPlayerId) - s.game.capturesOf(demoPlayerId);
        if (mustCapture && captured == 0) {
          _say('  ✗ it is still breathing. look again.');
          return;
        }
        _complete(s, newState, pos, [
          if (logMessage != null) logMessage,
        ]);
    }
  }

  void _reject(DemoState s, Position pos, String expected) {
    switch (GameEngine.placeStone(s.game, demoPlayerId, pos)) {
      case ActionFailure(:final reason) when reason == expected:
        _complete(s, s.game, null, ['>> REJECTED :: $reason']);
      case ActionFailure(:final reason):
        _say('  ✗ the protocol refused :: $reason');
      case ActionSuccess():
        _say('  ✗ that one was allowed. try the glowing node.');
    }
  }

  void _attack(DemoState s, DemoAttackStep step, Position? pos) {
    final action = AttackAction(
      type: step.type,
      attackerPlayerId: demoPlayerId,
      targetPlayerId: step.targetPlayerId,
      targetPosition: pos,
    );
    switch (GameEngine.launchAttack(s.game, action)) {
      case ActionFailure(:final reason):
        _say('  ✗ ${AttackCard.forType(step.type).terminalName} '
            'FAILED :: $reason');
      case ActionSuccess(:final newState, :final logMessage):
        _complete(s, newState, pos, [
          if (logMessage != null) logMessage,
        ]);
    }
  }

  /// Clears the pending step, runs its scripted NAVI replies, and appends
  /// the lesson debrief when it was the last step.
  void _complete(
    DemoState s,
    GameState game,
    Position? placed,
    List<String> lines,
  ) {
    final step = s.step!;
    var current = game;
    var lastPlaced = placed;
    final log = [...s.feedback, ...lines];

    for (final scripted in step.then) {
      final (result, pos) = _runScripted(current, scripted);
      switch (result) {
        case ActionSuccess(:final newState, :final logMessage):
          current = newState;
          if (pos != null) lastPlaced = pos;
          if (logMessage != null) log.add(logMessage);
        case ActionFailure(:final reason):
          log.add('>> NAVI_GLITCH :: $reason');
      }
    }

    log.add('   SN :: YOU ${current.subnetsOf(demoPlayerId)}'
        '  ·  NAVI ${current.subnetsOf(demoNaviId)}');

    final clearsLesson = s.stepIndex + 1 >= s.lesson.steps.length;
    Map<Position, StoneColor>? territory;
    if (clearsLesson) {
      if (s.lesson.revealTerritory) {
        territory = Scorer.territoryRegions(current.board);
        final score = Scorer.areaScore(current.board);
        log.add('>> AREA_SCORE :: YOU ${score[StoneColor.p1]}'
            '  ·  NAVI ${score[StoneColor.p2]}');
      }
      log
        ..add('')
        ..addAll(s.lesson.debrief);
    }

    state = s._advance(
      game: current,
      feedback: log,
      lastPlaced: lastPlaced,
      territory: territory,
    );
  }

  (ActionResult, Position?) _runScripted(GameState g, DemoScripted scripted) =>
      switch (scripted) {
        DemoEndYourTurn() => (GameEngine.endAttackPhase(g, demoPlayerId), null),
        DemoNaviEndTurn() => (GameEngine.endAttackPhase(g, demoNaviId), null),
        DemoNaviPlace(:final pos) => (
            GameEngine.placeStone(g, demoNaviId, pos),
            pos,
          ),
        DemoNaviAttack(:final type) => (
            GameEngine.launchAttack(
              g,
              AttackAction(
                type: type,
                attackerPlayerId: demoNaviId,
                targetPlayerId: demoPlayerId,
              ),
            ),
            null,
          ),
      };

  void _say(String line) {
    state = state._withFeedback([...state.feedback, line]);
  }

  /// Advances to the next lesson (no-op on the last one).
  void next() {
    if (state.isLastLesson) return;
    state = DemoState.forLesson(_lessons, state.lessonIndex + 1);
  }

  /// Returns to the previous lesson (no-op on the first one).
  void previous() {
    if (state.lessonIndex == 0) return;
    state = DemoState.forLesson(_lessons, state.lessonIndex - 1);
  }

  /// Resets the current lesson's board.
  void retry() {
    state = DemoState.forLesson(_lessons, state.lessonIndex);
  }
}

/// Tutorial state; disposed (and reset) whenever the demo screen closes.
final demoControllerProvider =
    AutoDisposeNotifierProvider<DemoController, DemoState>(DemoController.new);
