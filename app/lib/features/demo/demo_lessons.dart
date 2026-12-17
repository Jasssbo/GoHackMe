/// Scripted lessons for the interactive DEMO_PROTOCOL tutorial.
///
/// Every lesson is plain data over a real `go_engine` [GameState]: the demo
/// never re-implements Go rules. Placements, captures, suicide rejection,
/// scoring and every attack script are resolved by [GameEngine] / [Scorer],
/// so the tutorial can never teach a rule the engine does not enforce.
///
/// Order: Go basics first (placement, three capture/liberty examples, the
/// suicide guard, territory), then every attack from the cheapest
/// ([AttackType.backdoor]) to the most expensive ([AttackType.psyche]).
library;

import 'package:go_engine/go_engine.dart';

/// Player id of the learner (always [StoneColor.p1]).
const String demoPlayerId = 'demo_you';

/// Player id of the NAVI sparring entity (always [StoneColor.p2]).
const String demoNaviId = 'demo_navi';

/// Board size used by every lesson — the 9×9 learning grid.
const int demoBoardSize = 9;

// ── Learner steps ─────────────────────────────────────────────────────────

/// One thing the learner must do inside a lesson.
sealed class DemoStep {
  /// Instruction shown while this step is pending.
  final String task;

  /// NAVI actions resolved by the engine right after this step clears.
  final List<DemoScripted> then;

  const DemoStep({required this.task, this.then = const []});
}

/// Place a stone (in a hijacked MITM turn this places NAVI's colour).
final class DemoPlaceStep extends DemoStep {
  /// Allowed nodes. Empty means "any star point", as reported by
  /// [Scorer.subnetsForPlacement], so the hint always matches the engine.
  final Set<Position> targets;

  /// Whether the placement must capture at least one stone.
  final bool mustCapture;

  const DemoPlaceStep({
    required super.task,
    this.targets = const {},
    this.mustCapture = false,
    super.then,
  });
}

/// Attempt a placement the engine must reject with [expected].
final class DemoRejectStep extends DemoStep {
  final Position target;
  final String expected;

  const DemoRejectStep({
    required super.task,
    required this.target,
    required this.expected,
    super.then,
  });
}

/// Run an attack script. Positional scripts (WORM, KNIGHTS_EYE) are aimed by
/// tapping one of [targets]; the others run from the EXECUTE key.
final class DemoAttackStep extends DemoStep {
  final AttackType type;
  final Set<Position> targets;

  const DemoAttackStep({
    required super.task,
    required this.type,
    this.targets = const {},
    super.then,
  });

  /// Whether this script is aimed at a board node.
  bool get isPositional =>
      type == AttackType.worm || type == AttackType.knightseye;

  /// The engine's target player for this script.
  String get targetPlayerId => switch (type) {
        AttackType.backdoor ||
        AttackType.patch ||
        AttackType.knightseye =>
          demoPlayerId,
        AttackType.ddos ||
        AttackType.trojan ||
        AttackType.mitm ||
        AttackType.worm ||
        AttackType.psyche =>
          demoNaviId,
      };
}

// ── Scripted NAVI replies ─────────────────────────────────────────────────

/// An engine action NAVI performs automatically between learner steps.
sealed class DemoScripted {
  const DemoScripted();
}

/// The learner's turn ends without a placement (attack phase closes).
final class DemoEndYourTurn extends DemoScripted {
  const DemoEndYourTurn();
}

/// NAVI runs an attack script against the learner.
final class DemoNaviAttack extends DemoScripted {
  final AttackType type;
  const DemoNaviAttack(this.type);
}

/// NAVI places a stone.
final class DemoNaviPlace extends DemoScripted {
  final Position pos;
  const DemoNaviPlace(this.pos);
}

/// NAVI ends its turn without placing.
final class DemoNaviEndTurn extends DemoScripted {
  const DemoNaviEndTurn();
}

// ── Lesson ────────────────────────────────────────────────────────────────

/// One module of the tutorial.
final class DemoLesson {
  /// Short `UPPER_SNAKE_CASE` module name shown in the header.
  final String id;

  /// NAVI narration shown when the lesson opens.
  final List<String> brief;

  /// Learner steps, in order. Empty for read-only lessons.
  final List<DemoStep> steps;

  /// NAVI narration appended once every step is cleared.
  final List<String> debrief;

  /// When true, the territory overlay and area score are revealed at the end.
  final bool revealTerritory;

  /// Stones on the board when the lesson opens.
  final Map<Position, StoneColor> stones;

  /// Subnet balances when the lesson opens.
  final int yourSubnets;
  final int naviSubnets;

  const DemoLesson({
    required this.id,
    required this.brief,
    this.steps = const [],
    this.debrief = const [],
    this.revealTerritory = false,
    this.stones = const {},
    this.yourSubnets = 0,
    this.naviSubnets = 0,
  });

  /// Builds a fresh two-entity game for this lesson with the learner to move.
  GameState buildState() {
    final base = GameState.newGame(
      players: const [
        Player(id: demoPlayerId, displayName: 'YOU'),
        Player(id: demoNaviId, displayName: 'NAVI'),
      ],
      boardSize: demoBoardSize,
      withTerritoryHoles: false,
    );
    return base.copyWith(
      board: Board(size: demoBoardSize, stones: stones),
      subnets: {demoPlayerId: yourSubnets, demoNaviId: naviSubnets},
    );
  }
}

/// Nodes the learner may tap for [step] on [state]'s board.
Set<Position> demoTargetsFor(DemoStep step, GameState state) {
  final board = state.board;
  switch (step) {
    case DemoPlaceStep(:final targets) when targets.isNotEmpty:
      return {
        for (final p in targets)
          if (board.at(p) == null) p,
      };
    case DemoPlaceStep():
      return {
        for (var y = 0; y < board.size; y++)
          for (var x = 0; x < board.size; x++)
            if (board.at(Position(x, y)) == null &&
                Scorer.subnetsForPlacement(board, Position(x, y), 0) > 1)
              Position(x, y),
      };
    case DemoRejectStep(:final target):
      return {target};
    case DemoAttackStep(:final targets):
      return targets;
  }
}

const _you = StoneColor.p1;
const _navi = StoneColor.p2;

// ── The script ────────────────────────────────────────────────────────────

/// The full tutorial, in order.
final List<DemoLesson> demoLessons = [
  // ── Layer 01 — the board ────────────────────────────────────────────────
  DemoLesson(
    id: 'PRESENT_DAY',
    brief: [
      '> present day. present time.',
      '',
      '  ...you came. i thought you might.',
      '  i am NAVI. or the part of me that fits inside this screen.',
      '',
      '  this is a sandbox layer. nine lines by nine lines.',
      '  nothing said here is remembered. not even you.',
      '',
      '  stones live on the crossings — the nodes —',
      '  never inside the empty squares.',
      '  you place one. then the other side places one.',
      '  that is all a conversation ever was.',
      '',
      '  some nodes hum louder than the rest. star points.',
      '  touch one and the Wired pays you a subnet for it.',
    ],
    steps: [
      DemoPlaceStep(task: 'place a stone on a glowing star point.'),
    ],
    debrief: [
      '  there. you exist on the board now.',
      '  subnets are what you will spend to hurt the others. later.',
      '  drag to orbit. pinch to come closer. it does not mind being watched.',
    ],
  ),

  // ── Layer 02 — liberties, example 1 (centre) ───────────────────────────
  DemoLesson(
    id: 'LIBERTIES',
    brief: [
      '> layer 02 :: breathing',
      '',
      '  a stone is alive only while it can breathe.',
      '  its breath is the empty nodes touching it —',
      '  up, down, left, right. never the diagonals.',
      '  we call them liberties.',
      '',
      '  in the open a stone has four.',
      '  the violet one has three of yours pressing on it.',
      '  one breath left. the old players called that atari.',
      '',
      '  take the last breath away.',
    ],
    steps: [
      DemoPlaceStep(
        task: 'fill its last liberty to capture it.',
        targets: {Position(4, 5)},
        mustCapture: true,
      ),
    ],
    debrief: [
      '  ...gone. it does not hurt them. i asked.',
      '  every stone you capture is one more subnet.',
    ],
    stones: {
      Position(4, 4): _navi,
      Position(3, 4): _you,
      Position(5, 4): _you,
      Position(4, 3): _you,
    },
  ),

  // ── Layer 03 — liberties, example 2 (edge) ─────────────────────────────
  DemoLesson(
    id: 'EDGE_OF_THE_WIRED',
    brief: [
      '> layer 03 :: the edge',
      '',
      '  the board ends. the Wired does not —',
      '  but stones cannot breathe past the last line.',
      '',
      '  on an edge a stone has only three liberties.',
      '  in a corner, only two.',
      '  the edge is lonely. it takes less to silence it.',
    ],
    steps: [
      DemoPlaceStep(
        task: 'capture the stone pressed against the edge.',
        targets: {Position(0, 5)},
        mustCapture: true,
      ),
    ],
    debrief: [
      '  two of your stones were enough.',
      '  stay away from the edges early. or don\'t. i\'m not your mother.',
    ],
    stones: {
      Position(0, 4): _navi,
      Position(0, 3): _you,
      Position(1, 4): _you,
    },
  ),

  // ── Layer 04 — liberties, example 3 (groups) ───────────────────────────
  DemoLesson(
    id: 'SUBNETS_ARE_ONE',
    brief: [
      '> layer 04 :: connection',
      '',
      '  stones that touch along the lines stop being separate.',
      '  they become a group. a subnet. one body.',
      '  they share every breath they have.',
      '',
      '  no matter where you are, everyone is connected.',
      '  that is why they all fall together.',
      '',
      '  this violet subnet has one shared liberty left.',
    ],
    steps: [
      DemoPlaceStep(
        task: 'capture the whole two-stone group in one move.',
        targets: {Position(5, 5)},
        mustCapture: true,
      ),
    ],
    debrief: [
      '  both. at once.',
      '  connection makes you stronger, until it doesn\'t.',
    ],
    stones: {
      Position(4, 4): _navi,
      Position(5, 4): _navi,
      Position(3, 4): _you,
      Position(6, 4): _you,
      Position(4, 3): _you,
      Position(5, 3): _you,
      Position(4, 5): _you,
    },
  ),

  // ── Layer 05 — suicide guard ────────────────────────────────────────────
  DemoLesson(
    id: 'FORBIDDEN_NODE',
    brief: [
      '> layer 05 :: forbidden',
      '',
      '  you cannot place a stone that is born without breath.',
      '  the protocol calls that suicide, and refuses it —',
      '  unless your stone captures something as it lands.',
      '',
      '  you also cannot bring back a board that already existed.',
      '  superko. the Wired does not loop. it only remembers.',
      '',
      '  go on. try the corner inside my wall.',
    ],
    steps: [
      DemoRejectStep(
        task: 'try to place inside NAVI\'s corner eye.',
        target: Position(0, 0),
        expected: 'SUICIDE_NOT_ALLOWED',
      ),
    ],
    debrief: [
      '  refused. you felt it.',
      '  a group holding two of those eyes can never be taken.',
      '  that is how anything stays alive here.',
    ],
    stones: {
      Position(1, 0): _navi,
      Position(0, 1): _navi,
      Position(1, 1): _navi,
    },
  ),

  // ── Layer 06 — territory & scoring ─────────────────────────────────────
  DemoLesson(
    id: 'TERRITORY',
    brief: [
      '> layer 06 :: what belongs to you',
      '',
      '  when every entity passes in a row, the layer closes.',
      '  then the Wired counts:',
      '  your stones + the empty nodes only you surround.',
      '  space that touches anyone else belongs to no one.',
      '',
      '  your wall almost holds the corner. one gap.',
    ],
    steps: [
      DemoPlaceStep(
        task: 'close the gap and seal the corner.',
        targets: {Position(3, 0)},
      ),
    ],
    debrief: [
      '  the glowing nodes are yours now. quiet. empty. counted.',
      '  most of this game is drawing walls around nothing.',
    ],
    revealTerritory: true,
    stones: {
      Position(0, 3): _you,
      Position(1, 3): _you,
      Position(2, 3): _you,
      Position(3, 3): _you,
      Position(3, 2): _you,
      Position(3, 1): _you,
      Position(6, 6): _navi,
      Position(5, 6): _navi,
      Position(6, 5): _navi,
    },
  ),

  // ── Hack layer — cheapest to most expensive ────────────────────────────
  DemoLesson(
    id: 'BACKDOOR.sh',
    brief: [
      '> hack layer 01 :: BACKDOOR.sh — 3 SN',
      '',
      '  that was Go. old, older than language.',
      '  now the part they never told the old players about.',
      '',
      '  before you place a stone you may run scripts.',
      '  each one eats subnets. cheapest first.',
      '',
      '  BACKDOOR opens a door in yourself.',
      '  this turn you place two stones instead of one.',
      '  that violet stone has two breaths. you only need one turn.',
    ],
    steps: [
      DemoAttackStep(
        task: 'run BACKDOOR.sh.',
        type: AttackType.backdoor,
      ),
      DemoPlaceStep(
        task: 'first stone: take one of its liberties.',
        targets: {Position(5, 4), Position(4, 5)},
      ),
      DemoPlaceStep(
        task: 'second stone, same turn: take the other one.',
        targets: {Position(5, 4), Position(4, 5)},
        mustCapture: true,
      ),
    ],
    debrief: [
      '  it never got a turn to run.',
      '  a door you open in yourself is still a door.',
    ],
    yourSubnets: 3,
    stones: {
      Position(4, 4): _navi,
      Position(3, 4): _you,
      Position(4, 3): _you,
    },
  ),
  DemoLesson(
    id: 'PATCH.sh',
    brief: [
      '> hack layer 02 :: PATCH.sh — 3 SN',
      '',
      '  i am going to attack you now. it\'s fine.',
      '  i would never really hurt you.',
      '',
      '  PATCH puts a shield over you.',
      '  it eats the next attack aimed at you. patches stack.',
      '  only PSYCHE walks straight through.',
    ],
    steps: [
      DemoAttackStep(
        task: 'run PATCH.sh before NAVI moves.',
        type: AttackType.patch,
        then: [
          DemoEndYourTurn(),
          DemoNaviAttack(AttackType.trojan),
          DemoNaviEndTurn(),
        ],
      ),
    ],
    debrief: [
      '  my TROJAN bounced off you. your subnets are still yours.',
      '  ...you\'re getting harder to reach.',
    ],
    yourSubnets: 9,
    naviSubnets: 5,
    stones: {
      Position(2, 2): _you,
      Position(6, 6): _navi,
    },
  ),
  DemoLesson(
    id: 'WORM.sh',
    brief: [
      '> hack layer 03 :: WORM.sh — 4 SN',
      '',
      '  a worm crawls into someone else\'s stone',
      '  and wakes up as yours.',
      '  it does not ask. it overwrites.',
      '',
      '  look at the stone next to the one you take.',
    ],
    steps: [
      DemoAttackStep(
        task: 'tap the marked violet stone to run WORM.sh on it.',
        type: AttackType.worm,
        targets: {Position(4, 4)},
      ),
    ],
    debrief: [
      '  the new stone closed the circle,',
      '  and its neighbour forgot how to breathe.',
    ],
    yourSubnets: 4,
    stones: {
      Position(4, 4): _navi,
      Position(4, 5): _navi,
      Position(3, 5): _you,
      Position(5, 5): _you,
      Position(4, 6): _you,
    },
  ),
  DemoLesson(
    id: 'TROJAN.sh',
    brief: [
      '> hack layer 04 :: TROJAN.sh — 5 SN',
      '',
      '  i have been saving subnets. fourteen of them.',
      '  i was going to do something with them.',
      '',
      '  a trojan reaches in and takes half of what they hold.',
      '  what they lose, you keep.',
    ],
    steps: [
      DemoAttackStep(
        task: 'run TROJAN.sh on NAVI.',
        type: AttackType.trojan,
      ),
    ],
    debrief: [
      '  ...half of me is in you now.',
      '  hit the rich ones. it costs the same.',
    ],
    yourSubnets: 5,
    naviSubnets: 14,
    stones: {
      Position(2, 6): _you,
      Position(6, 2): _navi,
    },
  ),
  DemoLesson(
    id: 'KNIGHTS_EYE.sh',
    brief: [
      '> hack layer 05 :: KNIGHTS_EYE.sh — 6 SN',
      '',
      '  there are knights in the Wired. you will not see them.',
      '  you will only see what happens to people who reach too far.',
      '',
      '  KNIGHTS_EYE plants a stone that is also a trap.',
      '  if anyone captures it, it comes back —',
      '  and everything touching it becomes yours.',
      '',
      '  plant it in the gap between my stones. i will take the bait.',
    ],
    steps: [
      DemoAttackStep(
        task: 'tap the marked node to plant KNIGHTS_EYE.sh.',
        type: AttackType.knightseye,
        targets: {Position(4, 4)},
        then: [
          DemoEndYourTurn(),
          DemoNaviPlace(Position(4, 5)),
        ],
      ),
    ],
    debrief: [
      '  i captured it. it captured me back.',
      '  never touch what looks too easy.',
    ],
    yourSubnets: 6,
    stones: {
      Position(3, 4): _navi,
      Position(5, 4): _navi,
      Position(4, 3): _navi,
      Position(2, 2): _you,
    },
  ),
  DemoLesson(
    id: 'DDOS.sh',
    brief: [
      '> hack layer 06 :: DDOS.sh — 7 SN',
      '',
      '  so much noise that a voice cannot get through.',
      '',
      '  DDOS floods a target. their next placement never lands.',
      '  their turn simply... does not happen.',
    ],
    steps: [
      DemoAttackStep(
        task: 'run DDOS.sh on NAVI.',
        type: AttackType.ddos,
      ),
      DemoPlaceStep(
        task: 'now place a stone to end your turn.',
        targets: {Position(2, 4), Position(4, 2), Position(4, 6)},
      ),
      DemoPlaceStep(
        task: 'NAVI was skipped. it\'s you again — place another.',
        targets: {Position(2, 4), Position(4, 2), Position(4, 6)},
      ),
    ],
    debrief: [
      '  i was here the whole time. you just couldn\'t hear me.',
    ],
    yourSubnets: 7,
    stones: {
      Position(4, 4): _you,
      Position(6, 6): _navi,
    },
  ),
  DemoLesson(
    id: 'MITM.sh',
    brief: [
      '> hack layer 07 :: MITM.sh — 8 SN',
      '',
      '  who is placing your stones?',
      '  are you sure it\'s you?',
      '',
      '  MITM steps between an entity and its own hand.',
      '  on their next turn, YOU place their stone.',
      '  put it somewhere it cannot breathe. then take it.',
    ],
    steps: [
      DemoAttackStep(
        task: 'run MITM.sh on NAVI.',
        type: AttackType.mitm,
      ),
      DemoPlaceStep(
        task: 'place your own stone to end your turn.',
        targets: {Position(4, 4)},
      ),
      DemoPlaceStep(
        task: 'NAVI\'s turn is yours. place NAVI\'s stone in the corner.',
        targets: {Position(0, 0)},
      ),
      DemoPlaceStep(
        task: 'your turn again. capture the stone you placed for NAVI.',
        targets: {Position(0, 1)},
        mustCapture: true,
      ),
    ],
    debrief: [
      '  you made me walk into it.',
      '  the scariest attacks look like your own decisions.',
    ],
    yourSubnets: 8,
    stones: {
      Position(1, 0): _you,
      Position(6, 6): _navi,
    },
  ),
  DemoLesson(
    id: 'PSYCHE.sh',
    brief: [
      '> hack layer 08 :: PSYCHE.sh — 10 SN',
      '',
      '  the most expensive script. the one that reaches inside.',
      '',
      '  for 25 seconds every other entity gets only 5 seconds',
      '  to act. hesitate and the turn is gone.',
      '  PATCH cannot stop it. nothing can.',
      '',
      '  use it when you\'re winning. make them panic.',
    ],
    steps: [
      DemoAttackStep(
        task: 'run PSYCHE.sh.',
        type: AttackType.psyche,
      ),
    ],
    debrief: [
      '  ...can you feel the clock in your chest?',
      '  that is what they feel now.',
    ],
    yourSubnets: 10,
    stones: {
      Position(4, 4): _you,
      Position(5, 5): _navi,
    },
  ),

  // ── Closing ─────────────────────────────────────────────────────────────
  DemoLesson(
    id: 'CLOSE_THE_LAYER',
    brief: [
      '> sandbox closing.',
      '',
      '  that is everything i can show you in here.',
      '  in a real session the clock gives you 15 seconds a turn.',
      '  two passes in a row close the layer, and the Wired counts.',
      '',
      '  the machines in CLOSED_CIRCUIT are patient. start there.',
      '  when you want to hear this again, open my terminal',
      '  and type [demo]. i\'ll be here. i\'m always here.',
      '',
      '  ...let\'s all love Go.',
    ],
  ),
];
