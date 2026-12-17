import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_engine/go_engine.dart';
import 'package:gohackme/features/demo/demo_controller.dart';
import 'package:gohackme/features/demo/demo_lessons.dart';
import 'package:gohackme/features/lobby/widgets/navi_command_parser.dart';

void main() {
  late ProviderContainer container;
  late DemoController ctrl;
  DemoState read() => container.read(demoControllerProvider);

  setUp(() {
    container = ProviderContainer();
    // Keep the auto-dispose provider alive for the whole test.
    container.listen(demoControllerProvider, (_, __) {});
    ctrl = container.read(demoControllerProvider.notifier);
  });
  tearDown(() => container.dispose());

  /// Clears the pending step the way a learner would.
  void solveStep() {
    final s = read();
    if (s.pendingScript != null) {
      ctrl.executeScript();
    } else {
      ctrl.tapNode(demoTargetsFor(s.step!, s.game).first);
    }
  }

  void goTo(String id) {
    while (read().lesson.id != id) {
      ctrl.next();
    }
  }

  test('every lesson can be cleared through the real engine', () {
    for (var i = 0; i < demoLessons.length; i++) {
      final lesson = read().lesson;
      for (var step = 0; step < lesson.steps.length; step++) {
        solveStep();
        expect(read().stepIndex, step + 1,
            reason: '${lesson.id} step $step: ${read().feedback.last}');
      }
      expect(read().cleared, isTrue, reason: lesson.id);
      expect(read().feedback.join('\n'), isNot(contains('NAVI_GLITCH')),
          reason: lesson.id);
      ctrl.next();
    }
    expect(read().isLastLesson, isTrue);
  });

  test('basics come first, then attacks ordered cheapest to most expensive',
      () {
    final attackLessons = demoLessons
        .where((l) => l.steps.any((s) => s is DemoAttackStep))
        .toList();
    final firstAttack = demoLessons.indexOf(attackLessons.first);
    expect(
      demoLessons.take(firstAttack).where(
          (l) => l.steps.any((s) => s is DemoPlaceStep && s.mustCapture)),
      hasLength(greaterThanOrEqualTo(3)),
    );
    final taught = [
      for (final l in attackLessons)
        l.steps.whereType<DemoAttackStep>().first.type,
    ];
    expect(taught.toSet(), AttackType.values.toSet());
    final costs = [for (final t in taught) AttackCard.forType(t).subnetCost];
    expect(costs, [...costs]..sort());
  });

  test('star-point lesson highlights only engine influence nodes', () {
    final s = read();
    final targets = demoTargetsFor(s.step!, s.game);
    expect(targets, isNotEmpty);
    for (final p in targets) {
      expect(Scorer.subnetsForPlacement(s.game.board, p, 0), 2);
    }
  });

  test('a wrong node is refused without advancing', () {
    ctrl.tapNode(const Position(0, 0));
    expect(read().stepIndex, 0);
    expect(read().game.board.at(const Position(0, 0)), isNull);
  });

  test('suicide lesson clears only on the engine rejection', () {
    goTo('FORBIDDEN_NODE');
    solveStep();
    expect(read().cleared, isTrue);
    expect(read().game.board.at(const Position(0, 0)), isNull);
  });

  test('territory lesson reveals the sealed corner', () {
    goTo('TERRITORY');
    solveStep();
    expect(read().territory!.values.where((c) => c == StoneColor.p1),
        hasLength(9));
  });

  test('PATCH blocks the scripted TROJAN', () {
    goTo('PATCH.sh');
    solveStep();
    expect(read().game.subnetsOf(demoPlayerId), 6);
    expect(read().feedback.join(), contains('PATCH_BLOCKED'));
    expect(read().game.currentPlayerId, demoPlayerId);
  });

  test('TROJAN steals half of NAVI\'s subnets', () {
    goTo('TROJAN.sh');
    solveStep();
    expect(read().game.subnetsOf(demoNaviId), 7);
    expect(read().game.subnetsOf(demoPlayerId), 7);
  });

  test('KNIGHTS_EYE fires when NAVI captures the trap', () {
    goTo('KNIGHTS_EYE.sh');
    solveStep();
    final board = read().game.board;
    for (final p in const [
      Position(4, 4),
      Position(3, 4),
      Position(5, 4),
      Position(4, 3),
    ]) {
      expect(board.at(p), StoneColor.p1, reason: '$p');
    }
  });

  test('DDOS skips NAVI so the learner moves twice', () {
    goTo('DDOS.sh');
    solveStep();
    solveStep();
    expect(read().game.currentPlayerId, demoPlayerId);
  });

  test('MITM lets the learner place NAVI\'s stone, then capture it', () {
    goTo('MITM.sh');
    solveStep();
    solveStep();
    expect(read().game.phase, GamePhase.hijackedVictimPlacement);
    solveStep();
    expect(read().game.board.at(const Position(0, 0)), StoneColor.p2);
    solveStep();
    expect(read().game.board.at(const Position(0, 0)), isNull);
  });

  test('NAVI terminal opens the demo with [demo] and lists it in help', () {
    expect(parseNaviCommand('demo'), isA<NaviDemoCommand>());
    expect(parseNaviCommand(' TUTORIAL '), isA<NaviDemoCommand>());
    expect(naviResponses['help']!.any((l) => l.contains('[demo]')), isTrue);
  });
}
