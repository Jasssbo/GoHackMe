import 'dart:math';

import '../models/attack.dart';
import '../models/board.dart';
import '../models/game_state.dart';
import '../models/position.dart';
import '../models/stone_color.dart';
import 'go_rules.dart';
import 'scorer.dart';

// ── Difficulty ────────────────────────────────────────────────────────────

/// How smart the local bot plays.
enum BotDifficulty {
  /// Picks any random legal move (or passes).
  beginner,

  /// Heuristic priority: capture atari → save own atari → avoid self-atari → random.
  intermediate,

  /// Territory-influence evaluation: scores each candidate move by the change
  /// in controlled empty intersections; also uses a smarter attack selection
  /// that considers PATCH, TROJAN, and BACKDOOR in addition to DDOS.
  advanced,
}

// ── BotPlayer ─────────────────────────────────────────────────────────────

/// Pure-function bot that selects moves for a local single-player game.
///
/// All methods are static and side-effect free.  The [Random] instance must
/// be supplied by the caller so that tests can seed it deterministically.
class BotPlayer {
  BotPlayer._();

  // ─────────────────────────────────────────────────────────────────────────
  // Public API
  // ─────────────────────────────────────────────────────────────────────────

  /// Returns the [Position] the bot wants to play, or null to pass.
  ///
  /// Runs synchronously and is fast enough for boards up to 19×19 without
  /// needing an isolate.
  static Position? pickMove(
    GameState state,
    String botPlayerId,
    BotDifficulty difficulty, {
    Random? rng,
  }) {
    final rand = rng ?? Random();
    final playerIndex = state.players.indexWhere((p) => p.id == botPlayerId);
    final botColor = StoneColor.fromIndex(playerIndex);
    final legal = _legalMoves(state, botColor);

    if (legal.isEmpty) return null; // forced pass

    switch (difficulty) {
      case BotDifficulty.beginner:
        return _pickRandom(legal, rand).pos;

      case BotDifficulty.intermediate:
        return _pickHeuristic(state.board, botColor, legal, rand);

      case BotDifficulty.advanced:
        return _pickAdvanced(state.board, botColor, legal, rand);
    }
  }

  /// Returns the [AttackAction] the bot wants to perform, or null to skip.
  ///
  /// At beginner level the bot always skips.
  /// At intermediate level it launches a DDOS if it can afford it and the
  /// player has more subnets than the bot.
  static AttackAction? pickAttack(
    GameState state,
    String botPlayerId,
    String targetPlayerId,
    BotDifficulty difficulty, {
    Random? rng,
  }) {
    if (difficulty == BotDifficulty.beginner) return null;

    if (difficulty == BotDifficulty.advanced) {
      return _pickAdvancedAttack(state, botPlayerId, targetPlayerId,
          rng ?? Random());
    }

    // intermediate: DDOS if target is richer
    final botSubnets = state.subnetsOf(botPlayerId);
    final ddosCost = AttackCard.forType(AttackType.ddos).subnetCost;

    if (botSubnets >= ddosCost &&
        state.subnetsOf(targetPlayerId) > botSubnets) {
      return AttackAction(
        type: AttackType.ddos,
        attackerPlayerId: botPlayerId,
        targetPlayerId: targetPlayerId,
      );
    }
    return null;
  }

  // ─────────────────────────────────────────────────────────────────────────
  // Legal move generation
  // ─────────────────────────────────────────────────────────────────────────

  /// Enumerates all intersections and returns every legal placement together
  /// with its resulting board, so heuristics never re-run capture resolution.
  ///
  /// Superko lookups use a hash [Set] (O(1)) instead of the history list.
  static List<_Candidate> _legalMoves(GameState state, StoneColor color) {
    final board = state.board;
    final size = board.size;
    final hashes = state.boardHashes.toSet();

    final legal = <_Candidate>[];
    for (int y = 0; y < size; y++) {
      for (int x = 0; x < size; x++) {
        final pos = Position(x, y);
        if (board.isHole(pos) || board.at(pos) != null) continue;
        final placed = GoRules.tryPlace(board, pos, color, hashes);
        if (placed.error == null) {
          legal.add(_Candidate(pos, placed.board, placed.captured));
        }
      }
    }
    return legal;
  }

  // ─────────────────────────────────────────────────────────────────────────
  // Difficulty: beginner
  // ─────────────────────────────────────────────────────────────────────────

  static T _pickRandom<T>(List<T> items, Random rand) =>
      items[rand.nextInt(items.length)];

  // ─────────────────────────────────────────────────────────────────────────
  // Difficulty: intermediate  (priority-based heuristics)
  //
  // Priorities based on classical computer Go heuristics (Sensei's Library):
  //   1. Capture – play the last liberty of any opponent group in atari
  //   2. Save    – play the last liberty of an own group in atari
  //   3. Avoid self-atari – filter moves that leave our group with 1 liberty
  //   4. Center-biased random fallback
  // ─────────────────────────────────────────────────────────────────────────

  static Position _pickHeuristic(
    Board board,
    StoneColor botColor,
    List<_Candidate> legal,
    Random rand,
  ) {
    // ── 1. Capture: find moves that complete a capture ──────────────────
    final captureMoves = _captureMoves(legal);
    if (captureMoves.isNotEmpty) {
      return _pickRandom(captureMoves, rand).pos;
    }

    // ── 2. Save own groups in atari ──────────────────────────────────
    final saveMoves = _saveMoves(board, botColor, legal);
    if (saveMoves.isNotEmpty) {
      return _pickRandom(saveMoves, rand).pos;
    }

    // ── 3. Filter self-atari moves (unless no other option) ─────────────
    final nonSelfAtari = legal.where((c) => !_isSelfAtari(c)).toList();
    final candidates = nonSelfAtari.isNotEmpty ? nonSelfAtari : legal;

    // ── 4. Center-biased random ─────────────────────────────────────────
    return _centerBiasedRandom(
      [for (final c in candidates) c.pos],
      board.size,
      rand,
    );
  }

  // ─────────────────────────────────────────────────────────────────────────
  // Heuristic helpers
  // ─────────────────────────────────────────────────────────────────────────

  /// Returns all moves in [legal] that capture at least one opponent group.
  static List<_Candidate> _captureMoves(List<_Candidate> legal) =>
      legal.where((c) => c.captured.isNotEmpty).toList();

  /// Returns all moves in [legal] that rescue an own group currently in atari
  /// (1 liberty) by giving it at least 2 liberties after the placement.
  ///
  /// Own atari groups are found once per board (O(stones)); a move can only
  /// rescue one if it fills that group's last liberty.
  static List<_Candidate> _saveMoves(
    Board board,
    StoneColor botColor,
    List<_Candidate> legal,
  ) {
    final atariLiberties = _ownAtariLiberties(board, botColor);
    if (atariLiberties.isEmpty) return const [];
    return legal.where((c) {
      if (!atariLiberties.contains(c.pos)) return false;
      final merged = GoRules.findGroup(c.board, c.pos);
      return GoRules.libertiesOf(c.board, merged).length >= 2;
    }).toList();
  }

  /// Last-liberty positions of every [color] group currently in atari.
  static Set<Position> _ownAtariLiberties(Board board, StoneColor color) {
    final result = <Position>{};
    final seen = <Position>{};
    for (final entry in board.stones.entries) {
      if (entry.value != color || seen.contains(entry.key)) continue;
      final group = GoRules.findGroup(board, entry.key);
      seen.addAll(group);
      final libs = GoRules.libertiesOf(board, group);
      if (libs.length == 1) result.add(libs.first);
    }
    return result;
  }

  /// Returns true if the placement leaves the resulting group in atari
  /// (1 liberty) after resolving any captures.
  static bool _isSelfAtari(_Candidate c) {
    final group = GoRules.findGroup(c.board, c.pos);
    return GoRules.libertiesOf(c.board, group).length == 1;
  }

  /// Picks a random move but gives higher weight to intersections closer to
  /// the centre of the board (encourages influence plays over edge clinging).
  static Position _centerBiasedRandom(
    List<Position> candidates,
    int boardSize,
    Random rand,
  ) {
    if (candidates.isEmpty) throw StateError('no candidates');

    // Weight = max(1, boardSize/2 - distance_to_center)
    final cx = (boardSize - 1) / 2.0;
    final cy = (boardSize - 1) / 2.0;

    final weights = candidates.map((pos) {
      final dist = sqrt(pow(pos.x - cx, 2) + pow(pos.y - cy, 2));
      return (boardSize / 2.0 - dist).clamp(1.0, boardSize / 2.0);
    }).toList();

    final totalWeight = weights.fold(0.0, (a, b) => a + b);
    var pick = rand.nextDouble() * totalWeight;

    for (int i = 0; i < candidates.length; i++) {
      pick -= weights[i];
      if (pick <= 0) return candidates[i];
    }
    return candidates.last;
  }

  // ─────────────────────────────────────────────────────────────────────────
  // Difficulty: advanced  (territory-influence evaluation)
  //
  // For each candidate move (up to 30 sampled randomly to keep it fast):
  //   score = bot_territory_after - bot_territory_before + captured * 2
  // Falls back to the intermediate heuristics for captures / saves so the
  // bot never misses obvious tactical responses.
  // ─────────────────────────────────────────────────────────────────────────

  static Position _pickAdvanced(
    Board board,
    StoneColor botColor,
    List<_Candidate> legal,
    Random rand,
  ) {
    // Keep capture / save as top priority so advanced never blunders tactically.
    final captureMoves = _captureMoves(legal);
    if (captureMoves.isNotEmpty) return _pickRandom(captureMoves, rand).pos;

    final saveMoves = _saveMoves(board, botColor, legal);
    if (saveMoves.isNotEmpty) return _pickRandom(saveMoves, rand).pos;

    final candidates = legal.where((c) => !_isSelfAtari(c)).toList();
    if (candidates.isEmpty) return _pickRandom(legal, rand).pos;

    return _pickByTerritoryScore(board, botColor, candidates, rand);
  }

  /// Scores each sampled candidate by territory gain, picks the best.
  static Position _pickByTerritoryScore(
    Board board,
    StoneColor botColor,
    List<_Candidate> candidates,
    Random rand,
  ) {
    // Sample at most 30 to keep evaluation O(sample × board) not O(n²).
    final sample = candidates.length > 30
        ? (List<_Candidate>.from(candidates)..shuffle(rand)).take(30).toList()
        : candidates;

    // Baseline territory owned by the bot.
    final baseline = Scorer.territoryRegions(board);
    final baseScore =
        baseline.values.where((c) => c == botColor).length;

    var bestScore = -1;
    final bestMoves = <Position>[];

    for (final c in sample) {
      final regions = Scorer.territoryRegions(c.board);
      final score = regions.values.where((col) => col == botColor).length
          - baseScore
          + c.captured.length * 2; // captures count double (removes enemy + gains territory)

      if (score > bestScore) {
        bestScore = score;
        bestMoves
          ..clear()
          ..add(c.pos);
      } else if (score == bestScore) {
        bestMoves.add(c.pos);
      }
    }

    return _pickRandom(bestMoves, rand);
  }

  /// Advanced attack selection:
  ///   1. PATCH  – pre-shield when unshielded and target can afford TROJAN/DDOS.
  ///   2. TROJAN – steal subnets if target is richer than us.
  ///   3. BACKDOOR – free second placement when game is close (≤ board/3 stones apart) and not already active.
  ///   4. DDOS   – fallback crowd-control.
  ///   5. null   – skip (insufficient subnets).
  static AttackAction? _pickAdvancedAttack(
    GameState state,
    String botPlayerId,
    String targetPlayerId,
    Random rand,
  ) {
    final botSubnets    = state.subnetsOf(botPlayerId);
    final targetSubnets = state.subnetsOf(targetPlayerId);

    // 1. PATCH: raise a shield when unshielded and target can launch blockable
    // attacks (TROJAN/DDOS/MITM). PSYCHE bypasses PATCH shields.
    final patchCost = AttackCard.forType(AttackType.patch).subnetCost;
    final trojanCost = AttackCard.forType(AttackType.trojan).subnetCost;
    final isUnshielded = (state.patchShields[botPlayerId] ?? 0) == 0;
    if (isUnshielded &&
        targetSubnets >= trojanCost &&
        botSubnets >= patchCost) {
      return AttackAction(
        type: AttackType.patch,
        attackerPlayerId: botPlayerId,
        targetPlayerId: botPlayerId,
      );
    }

    // 2. TROJAN: target has more subnets — steal half.
    if (botSubnets >= trojanCost && targetSubnets > botSubnets) {
      return AttackAction(
        type: AttackType.trojan,
        attackerPlayerId: botPlayerId,
        targetPlayerId: targetPlayerId,
      );
    }

    // 3. BACKDOOR: close game → place two stones for tempo advantage.
    final backdoorCost = AttackCard.forType(AttackType.backdoor).subnetCost;
    final botColor    = state.currentPlayerColor(botPlayerId);
    final targetColor = state.currentPlayerColor(targetPlayerId);
    final botStones = state.board.stones.values
        .where((c) => c == botColor)
        .length;
    final targetStones = state.board.stones.values
        .where((c) => c == targetColor)
        .length;
    if (botSubnets >= backdoorCost &&
        !state.hasEffect(botPlayerId, AttackType.backdoor) &&
        (targetStones - botStones).abs() <= state.board.size ~/ 3) {
      return AttackAction(
        type: AttackType.backdoor,
        attackerPlayerId: botPlayerId,
        targetPlayerId: botPlayerId,
      );
    }

    // 4. DDOS fallback.
    final ddosCost = AttackCard.forType(AttackType.ddos).subnetCost;
    if (botSubnets >= ddosCost) {
      return AttackAction(
        type: AttackType.ddos,
        attackerPlayerId: botPlayerId,
        targetPlayerId: targetPlayerId,
      );
    }

    return null;
  }
}

/// A legal placement with its precomputed outcome (board after captures).
class _Candidate {
  const _Candidate(this.pos, this.board, this.captured);

  final Position pos;
  final Board board;
  final Set<Position> captured;
}
