import '../models/attack.dart';
import '../models/board.dart';
import '../models/game_state.dart';
import '../models/player.dart';
import '../models/position.dart';
import '../models/stone_color.dart';
import 'attack_system.dart';
import 'game_event.dart';
import 'go_rules.dart';
import 'player_presence.dart';
import 'scorer.dart';

// ── Action result sealed type ─────────────────────────────────────────────

sealed class ActionResult {
  const ActionResult();
}

class ActionSuccess extends ActionResult {
  final GameState newState;

  /// Optional server-log message (e.g. "CAPTURED 3 stones").
  final String? logMessage;

  /// Optional typed event describing what just happened.
  ///
  /// Null for internal chain steps (e.g. the intermediate state after a DDOS
  /// skip where another skip immediately follows). The final [ActionSuccess]
  /// emitted to callers always carries the most meaningful event.
  final GameEvent? event;

  ActionSuccess(GameState state, {this.logMessage, this.event})
      : newState = state.copyWith(sequenceId: state.sequenceId + 1);
}

class ActionFailure extends ActionResult {
  final String reason;
  const ActionFailure(this.reason);
}

// ── GameEngine ────────────────────────────────────────────────────────────

/// The main authoritative game loop.
///
/// All methods are static and pure.  The [GameState] is never mutated
/// in-place; every operation returns a new one wrapped in [ActionResult].
///
/// Intended to be called by the server on each client action, and also
/// by the Flutter app for optimistic local prediction.
class GameEngine {
  GameEngine._();

  // ── Place stone ───────────────────────────────────────────────────────────

  /// Processes a stone-placement request from [playerId] at [pos].
  static ActionResult placeStone(
    GameState state,
    String playerId,
    Position pos,
  ) {
    // ── Hijacked turn – hijacker places the victim's stone ─────────────────
    if (state.phase == GamePhase.hijackedVictimPlacement) {
      return _placeHijacked(state, playerId, pos);
    }

    // ── Normal placement ──────────────────────────────────────────────────
    if (state.phase != GamePhase.attack) {
      return const ActionFailure('NOT_YOUR_TURN');
    }
    if (state.currentPlayerId != playerId) {
      return const ActionFailure('NOT_YOUR_TURN');
    }

    // Check DDOS effect
    if (state.hasEffect(playerId, AttackType.ddos)) {
      return const ActionFailure('DDOS_ACTIVE');
    }

    final playerIndex = state.players.indexWhere((p) => p.id == playerId);
    final color = StoneColor.fromIndex(playerIndex);

    // Validate and apply Go rules in a single pass.
    final placed = GoRules.tryPlace(state.board, pos, color, state.boardHashes);
    if (placed.error != null) return ActionFailure(placed.error!);

    return _applyPlacement(state, playerId, pos, color, placed);
  }

  /// Resolves a stalled [GamePhase.hijackedVictimPlacement] (hijacker AFK or
  /// offline): places the hijacked stone on the first legal board coordinate;
  /// if no legal move exists, cancels the hijack and advances from the victim.
  static ActionResult autoResolveHijackedPlacement(GameState state) {
    if (state.phase != GamePhase.hijackedVictimPlacement) {
      return const ActionFailure('NOT_IN_HIJACK_PHASE');
    }
    final hijacker = state.currentPlayerId;
    final size = state.board.size;
    for (var x = 0; x < size; x++) {
      for (var y = 0; y < size; y++) {
        final pos = Position(x, y);
        if (state.board.isHole(pos) || state.board.at(pos) != null) continue;
        final r = placeStone(state, hijacker, pos);
        if (r is ActionSuccess) return r;
      }
    }
    // No legal placement: drop the backdoor and advance from the victim.
    String? victimId;
    for (final e in state.backdoorBy.entries) {
      if (e.value == hijacker) {
        victimId = e.key;
        break;
      }
    }
    if (victimId == null) return const ActionFailure('NO_HIJACK_EFFECT_FOUND');
    final victimIdx = state.players.indexWhere((p) => p.id == victimId);
    if (victimIdx < 0) return const ActionFailure('NO_HIJACK_EFFECT_FOUND');
    final reset = state.copyWith(
      currentPlayerIndex: victimIdx,
      phase: GamePhase.attack,
      backdoorBy: Map<String, String?>.from(state.backdoorBy)
        ..[victimId] = null,
    );
    return endAttackPhase(reset, victimId);
  }

  /// Hijacked turn: [playerId] (the hijacker) places a stone using the
  /// victim's colour.  The hijacker already placed their own stone during
  /// their normal attack phase; this is the second stone they control.
  static ActionResult _placeHijacked(
    GameState state,
    String playerId, // the hijacker
    Position pos,
  ) {
    if (state.currentPlayerId != playerId) {
      return const ActionFailure('NOT_YOUR_TURN');
    }

    // Find which victim this hijacker is controlling via backdoorBy.
    // victimId = the player whose turn was hijacked.
    String? victimId;
    for (final entry in state.backdoorBy.entries) {
      if (entry.value == playerId) {
        victimId = entry.key;
        break;
      }
    }
    if (victimId == null) return const ActionFailure('NO_HIJACK_EFFECT_FOUND');

    final victimIdx = state.players.indexWhere((p) => p.id == victimId);
    final color = StoneColor.fromIndex(victimIdx);

    // Validate and apply Go rules using the victim's colour.
    final placed = GoRules.tryPlace(state.board, pos, color, state.boardHashes);
    if (placed.error != null) return ActionFailure(placed.error!);

    // Subnets and captures are credited to the hijacker (they control the stone).
    final c = _commitPlacement(state, playerId, pos, placed);
    final log = c.captureCount > 0
        ? '>> MITM :: HIJACK_NODE (${c.captureCount} captured) [+${c.earned} SN]${c.honeypotSuffix}'
        : '>> MITM :: HIJACK_NODE [+${c.earned} SN]${c.honeypotSuffix}';

    // Clear the hijack entry for the victim.
    final newBackdoorBy = Map<String, String?>.from(state.backdoorBy)
      ..[victimId] = null;

    // Advance turn from the victim's position (not the hijacker's).
    final nextIndex = (victimIdx + 1) % state.players.length;
    final nextPlayerId = state.players[nextIndex].id;
    var nextState = c.state.copyWith(
      backdoorBy: newBackdoorBy,
      currentPlayerIndex: nextIndex,
      turnNumber: state.turnNumber + 1,
    );
    nextState = AttackSystem.tickEffectsForPlayer(nextState, nextPlayerId);
    // Emit hijacked placement event before chaining auto-resolve.
    final hijackPlaceEvent = StonePlacedEvent(
      playerId: playerId,
      pos: pos,
      color: color,
      isHijacked: true,
    );
    final resolved = _autoResolveEffects(nextState, log);
    return ActionSuccess(
      resolved.state,
      logMessage: resolved.logMessage,
      event: hijackPlaceEvent,
    );
  }

  // ── Pass ──────────────────────────────────────────────────────────────────

  /// Processes a pass from [playerId].
  static ActionResult pass(GameState state, String playerId) {
    if (state.phase != GamePhase.attack) {
      return const ActionFailure('NOT_YOUR_TURN');
    }
    if (state.currentPlayerId != playerId) {
      return const ActionFailure('NOT_YOUR_TURN');
    }

    final newPasses = state.consecutivePasses + 1;
    final gameEnds = newPasses >= state.players.length;

    if (gameEnds) {
      return ActionSuccess(
        state.copyWith(
          consecutivePasses: newPasses,
          phase: GamePhase.scoring,
        ),
        logMessage: '>> LAYER_RESOLVED :: ALL ENTITIES PASSED',
        event: PlayerPassedEvent(playerId: playerId),
      );
    }

    // Pass → immediately advance to next player; tick their effects.
    final nextIndex = (state.currentPlayerIndex + 1) % state.players.length;
    final nextPlayerId = state.players[nextIndex].id;
    var nextState = state.copyWith(
      consecutivePasses: newPasses,
      currentPlayerIndex: nextIndex,
      turnNumber: state.turnNumber + 1,
      phase: GamePhase.attack,
    );
    nextState = AttackSystem.tickEffectsForPlayer(nextState, nextPlayerId);
    final resolved = _autoResolveEffects(nextState, '>> IDLE_PROTOCOL :: PASS');
    return ActionSuccess(
      resolved.state,
      logMessage: resolved.logMessage,
      event: PlayerPassedEvent(playerId: playerId),
    );
  }

  // ── End attack phase / advance turn ──────────────────────────────────────

  /// Called when [playerId] finishes their attack phase (or skips it).
  static ActionResult endAttackPhase(GameState state, String playerId) {
    if (state.phase != GamePhase.attack) {
      return const ActionFailure('NOT_IN_ATTACK_PHASE');
    }
    if (state.currentPlayerId != playerId) {
      return const ActionFailure('NOT_YOUR_TURN');
    }

    // Advance to the next player; tick incoming player's effects at turn start.
    // Use attack phase (not placement) so the next player can place a stone.
    final nextIndex = (state.currentPlayerIndex + 1) % state.players.length;
    final nextPlayerId = state.players[nextIndex].id;
    var nextState = state.copyWith(
      currentPlayerIndex: nextIndex,
      turnNumber: state.turnNumber + 1,
      phase: GamePhase.attack,
    );
    nextState = AttackSystem.tickEffectsForPlayer(nextState, nextPlayerId);
    final resolved =
        _autoResolveEffects(nextState, '>> LAYER::T${state.turnNumber} ADVANCE');
    return ActionSuccess(
      resolved.state,
      logMessage: resolved.logMessage,
      event: resolved.event,
    );
  }

  // ── Launch attack ─────────────────────────────────────────────────────────

  /// Processes an attack action during the placement or attack phase.
  ///
  /// If the target has an active [AttackType.patch] effect, the attack cost is
  /// still paid but the attack is blocked (one patch is consumed), except for
  /// [AttackType.psyche] which is unblockable and bypasses all PATCH shields.
  static ActionResult launchAttack(
    GameState state,
    AttackAction action, {
    DateTime? now,
  }) {
    final cleaned = AttackSystem.pruneExpiredEffects(state, now: now);
    final error = AttackSystem.validateAttack(cleaned, action);
    if (error != null) return ActionFailure(error);

    final card = AttackCard.forType(action.type);

    // Deduct the attacker's cost first.
    final costDeducted = cleaned.copyWith(
      subnets: {
        ...cleaned.subnets,
        action.attackerPlayerId:
            cleaned.subnetsOf(action.attackerPlayerId) - card.subnetCost,
      },
    );

    // PATCH intercept: block one incoming attack if the target is shielded.
    // Self-applied / broadcast attacks (PATCH, BACKDOOR, KNIGHTS_EYE) never
    // consume the attacker's own PATCH shield, and PSYCHE is unblockable and
    // bypasses all PATCH shields regardless of targetPlayerId.
    if (action.type != AttackType.patch &&
        action.type != AttackType.psyche &&
        action.targetPlayerId != action.attackerPlayerId &&
        AttackSystem.isPatched(costDeducted, action.targetPlayerId)) {
      final blocked =
          AttackSystem.consumePatch(costDeducted, action.targetPlayerId);
      final targetName = cleaned.players
          .firstWhere((p) => p.id == action.targetPlayerId,
              orElse: () =>
                  Player(id: action.targetPlayerId, displayName: '???'))
          .displayName;
      return ActionSuccess(
        blocked,
        logMessage:
            '>> PATCH_BLOCKED :: ${card.terminalName} DEFLECTED BY $targetName',
        event: AttackLaunchedEvent(
          type: action.type,
          attackerPlayerId: action.attackerPlayerId,
          targetPlayerId: action.targetPlayerId,
          wasBlocked: true,
        ),
      );
    }

    // Apply the attack effect on the cost-already-deducted state.
    // applyAttack no longer deducts cost itself (SRP: cost is owned here).
    final newState =
        AttackSystem.applyAttack(costDeducted, action, now: now);

    final targetName = cleaned.players
        .firstWhere((p) => p.id == action.targetPlayerId,
            orElse: () =>
                Player(id: action.targetPlayerId, displayName: '???'))
        .displayName;

    // Worm: the replacement stone may enclose adjacent enemy groups that now
    // have 0 liberties – resolve those captures and credit subnets.
    if (action.type == AttackType.worm) {
      final wormPos = action.targetPosition!;
      final attackerColor = state.currentPlayerColor(action.attackerPlayerId);
      final (boardAfterWorm, wormCaptures) =
          GoRules.applyCapturesAfterPlacement(newState.board, wormPos, attackerColor);

      final resolvedState = wormCaptures.isEmpty
          ? newState
          : newState.copyWith(
              board: boardAfterWorm,
              subnets: {
                ...newState.subnets,
                action.attackerPlayerId:
                    newState.subnetsOf(action.attackerPlayerId) +
                        wormCaptures.length,
              },
              captureCount: {
                ...newState.captureCount,
                action.attackerPlayerId:
                    (newState.captureCount[action.attackerPlayerId] ?? 0) +
                        wormCaptures.length,
              },
            );
      final wormLog = wormCaptures.isNotEmpty
          ? '>> ATTACK_VECTOR :: ${card.terminalName} >> $targetName | NODE_CAPTURE: ${wormCaptures.length} [+${wormCaptures.length} SN]'
          : '>> ATTACK_VECTOR :: ${card.terminalName} >> $targetName';
      return ActionSuccess(resolvedState,
          logMessage: wormLog,
          event: AttackLaunchedEvent(
            type: action.type,
            attackerPlayerId: action.attackerPlayerId,
            targetPlayerId: action.targetPlayerId,
          ));
    }

    return ActionSuccess(
      newState,
      logMessage: '>> ATTACK_VECTOR :: ${card.terminalName} >> $targetName',
      event: AttackLaunchedEvent(
        type: action.type,
        attackerPlayerId: action.attackerPlayerId,
        targetPlayerId: action.targetPlayerId,
      ),
    );
  }

  // ── Private helpers ───────────────────────────────────────────────────────

  /// Resolves any chained DDOS skips and BACKDOOR hijacks after a turn
  /// advance.  Called at the end of [_applyPlacement], [pass], [endAttackPhase],
  /// and [_placeHijacked] so that callers never need to handle these effects
  /// externally without double-incrementing [GameState.sequenceId].
  static ({GameState state, String? logMessage, GameEvent? event})
      _autoResolveEffects(GameState state, String? baseLog) {
    final logs = <String>[
      if (baseLog != null && baseLog.isNotEmpty) baseLog,
    ];

    // Guard against infinite loops (e.g. everyone DDOS'd simultaneously).
    int guard = 0;
    while (guard <= state.players.length) {
      guard++;
      final currentId = state.currentPlayerId;

      // BACKDOOR: hijacker places the victim's stone this turn.
      final hijackerId = state.backdoorBy[currentId];
      if (hijackerId != null) {
        final hijackerIndex =
            state.players.indexWhere((p) => p.id == hijackerId);
        final hijackerName = state.players
            .firstWhere((p) => p.id == hijackerId,
                orElse: () => Player(id: hijackerId, displayName: '???'))
            .displayName;
        final victimName = state.players
            .firstWhere((p) => p.id == currentId,
                orElse: () => Player(id: currentId, displayName: '???'))
            .displayName;
        logs.add('>> MITM :: $hijackerName HIJACKED $victimName UPLINK');
        return (
          state: state.copyWith(
            currentPlayerIndex: hijackerIndex,
            phase: GamePhase.hijackedVictimPlacement,
          ),
          logMessage: logs.join(' | '),
          event: HijackActivatedEvent(
            hijackerPlayerId: hijackerId,
            victimPlayerId: currentId,
          ),
        );
      }

      // DDOS: skip this player's placement.
      if (state.hasEffect(currentId, AttackType.ddos)) {
        final name = state.players
            .firstWhere((p) => p.id == currentId,
                orElse: () => Player(id: currentId, displayName: '???'))
            .displayName;
        // Second tick on the victim consumes the DDOS (turnsRemaining 1 → 0).
        var ticked = AttackSystem.tickEffectsForPlayer(state, currentId);
        final nextIndex =
            (state.currentPlayerIndex + 1) % state.players.length;
        final nextId = state.players[nextIndex].id;
        state = ticked.copyWith(
          currentPlayerIndex: nextIndex,
          turnNumber: state.turnNumber + 1,
          phase: GamePhase.attack,
        );
        state = AttackSystem.tickEffectsForPlayer(state, nextId);
        logs.add('>> DDoS_ACTIVE :: $name SIGNAL BLOCKED');
        continue;
      }

      break; // Normal turn — no special effects.
    }

    return (
      state: state,
      logMessage: logs.isNotEmpty ? logs.join(' | ') : null,
      event: null,
    );
  }

  /// Core placement logic shared by [placeStone] (normal turn).
  /// Shared bookkeeping for every legal placement: honeypot explosions,
  /// subnet / capture credit to [placerId], superko history and fired-trap
  /// cleanup. Returns the committed state (turn not yet advanced) plus the
  /// numbers each caller needs for its log line and event.
  static ({
    GameState state,
    int captureCount,
    int earned,
    String honeypotSuffix,
  }) _commitPlacement(
    GameState state,
    String placerId,
    Position pos,
    PlacementResult placed,
  ) {
    final capturedPositions = placed.captured;

    // Resolve any honeypot captures.
    final (finalBoard, honeypotLog, honeypotBonusCaptures) =
        _resolveHoneypots(state, placed.board, capturedPositions);

    final captureCount = capturedPositions.length;
    final earned = Scorer.subnetsForPlacement(finalBoard, pos, captureCount);

    final newCaptureCount = Map<String, int>.from(state.captureCount);
    newCaptureCount[placerId] =
        (newCaptureCount[placerId] ?? 0) + captureCount;

    final newSubnets = Map<String, int>.from(state.subnets);
    newSubnets[placerId] = (newSubnets[placerId] ?? 0) + earned;
    // Credit honeypot-owner bonus captures (1 subnet each, no base or star bonus).
    for (final entry in honeypotBonusCaptures.entries) {
      newSubnets[entry.key] = (newSubnets[entry.key] ?? 0) + entry.value;
      newCaptureCount[entry.key] =
          (newCaptureCount[entry.key] ?? 0) + entry.value;
    }

    return (
      state: state.copyWith(
        board: finalBoard,
        boardHashes: [...state.boardHashes, state.board.zobristHash],
        subnets: newSubnets,
        captureCount: newCaptureCount,
        consecutivePasses: 0,
        phase: GamePhase.attack,
        // Remove fired honeypot effects from active effects.
        activeEffects: _removeFiredHoneypots(
            state.activeEffects, state, capturedPositions),
      ),
      captureCount: captureCount,
      earned: earned,
      honeypotSuffix: honeypotLog.isNotEmpty ? ' | $honeypotLog' : '',
    );
  }

  static ActionResult _applyPlacement(
    GameState state,
    String playerId,
    Position pos,
    StoneColor color,
    PlacementResult placed,
  ) {
    final c = _commitPlacement(state, playerId, pos, placed);
    final captureCount = c.captureCount;
    final capturedPositions = placed.captured;
    final log = captureCount > 0
        ? '>> NODE_CAPTURE :: $captureCount TAKEN [+${c.earned} SN]${c.honeypotSuffix}'
        : '>> +${c.earned} SN ACQUIRED${c.honeypotSuffix}';
    final finalEffects = c.state.activeEffects;

    // BACKDOOR double-stone: if the current player has an active backdoor
    // effect, consume it and keep their turn instead of advancing.
    final backdoorActive = finalEffects.any(
      (e) => e.targetPlayerId == playerId && e.type == AttackType.backdoor,
    );
    if (backdoorActive) {
      final effectsWithoutBackdoor = finalEffects
          .where((e) =>
              !(e.targetPlayerId == playerId && e.type == AttackType.backdoor))
          .toList();
      final sameTurnState = c.state.copyWith(
        activeEffects: effectsWithoutBackdoor,
        // currentPlayerIndex stays the same — second stone this turn
      );
      final backdoorLog = log.isNotEmpty
          ? '$log | >> BACKDOOR :: DOUBLE_STONE_ACTIVE'
          : '>> BACKDOOR :: DOUBLE_STONE_ACTIVE';
      return ActionSuccess(sameTurnState,
          logMessage: backdoorLog,
          event: StonePlacedEvent(
            playerId: playerId,
            pos: pos,
            color: color,
          ));
    }

    // Placement done → immediately advance to next player.
    // Tick incoming player's effects at their turn start.
    final nextIndex =
        (state.currentPlayerIndex + 1) % state.players.length;
    final nextPlayerId = state.players[nextIndex].id;
    var nextState = c.state.copyWith(
      currentPlayerIndex: nextIndex,
      turnNumber: state.turnNumber + 1,
    );
    nextState = AttackSystem.tickEffectsForPlayer(nextState, nextPlayerId);
    // Build the primary placement event (with captures if any).
    final placeEvent = captureCount > 0
        ? StonesCapturedEvent(
            capturedByPlayerId: playerId,
            captured: capturedPositions,
          )
        : StonePlacedEvent(
            playerId: playerId,
            pos: pos,
            color: color,
          ) as GameEvent;
    final resolved = _autoResolveEffects(nextState, log);
    return ActionSuccess(
      resolved.state,
      logMessage: resolved.logMessage,
      event: placeEvent,
    );
  }

  /// After [boardAfterCaptures], explodes any honeypot stones that were
  /// captured.  Returns the updated board, a log snippet, and a map of
  /// extra captures credited to each honeypot owner (1 subnet per capture).
  ///
  /// The explosion places the owner's stone back at the captured position
  /// plus all in-bounds neighbours (overwriting enemy stones).  After
  /// placing all explosion stones, capture resolution is run for each
  /// newly placed stone so the board remains valid.
  static (Board, String, Map<String, int>) _resolveHoneypots(
    GameState state,
    Board boardAfterCaptures,
    Set<Position> capturedPositions,
  ) {
    var board = boardAfterCaptures;
    final log = StringBuffer();
    final bonusCaptures = <String, int>{};

    for (final pos in capturedPositions) {
      // The captured stone's colour is taken from the PRE-capture board.
      final capturedColor = state.board.at(pos);
      if (capturedColor == null) continue;
      final ownerId = state.players[capturedColor.index].id;

      if (!AttackSystem.isHoneypot(state, pos, ownerId)) continue;

      // Collect explosion positions BEFORE placing any stones.
      final explosionPositions = <Position>[pos, ...board.neighborsOf(pos)];

      // Place all explosion stones, counting overwritten enemy stones.
      for (final ePos in explosionPositions) {
        final existing = board.at(ePos);
        if (existing != null && existing != capturedColor) {
          bonusCaptures[ownerId] = (bonusCaptures[ownerId] ?? 0) + 1;
        }
        board = board.place(ePos, capturedColor);
      }

      // Resolve captures for each explosion stone so the board stays valid.
      for (final ePos in explosionPositions) {
        final (newBoard, triggered) =
            GoRules.applyCapturesAfterPlacement(board, ePos, capturedColor);
        board = newBoard;
        if (triggered.isNotEmpty) {
          bonusCaptures[ownerId] =
              (bonusCaptures[ownerId] ?? 0) + triggered.length;
        }
      }

      if (log.isNotEmpty) log.write(', ');
      log.write('HONEYPOT@(${pos.x},${pos.y}) exploded');
    }

    return (board, log.toString(), bonusCaptures);
  }

  /// Removes honeypot effects whose trap positions were just captured.
  static List<ActiveEffect> _removeFiredHoneypots(
    List<ActiveEffect> effects,
    GameState preState,
    Set<Position> capturedPositions,
  ) {
    return effects.where((e) {
      if (e.type != AttackType.knightseye) return true;
      if (e.anchorPosition == null) return true;
      // Keep the effect only if the trap was NOT just captured.
      return !capturedPositions.contains(e.anchorPosition);
    }).toList();
  }

  /// Removes expired time-based effects from [state] and increments
  /// [GameState.sequenceId] when at least one effect was pruned.
  /// Returns null when no effect has expired at [now].
  static ActionSuccess? pruneExpiredEffects(GameState state, {DateTime? now}) {
    final pruned = AttackSystem.pruneExpiredEffects(state, now: now);
    if (identical(pruned, state)) return null;
    return ActionSuccess(
      pruned,
      logMessage: '>> PSYCHE_EXPIRED',
    );
  }

  /// Transitions an active match directly to [GamePhase.scoring] on forfeit,
  /// incrementing [GameState.sequenceId] so clients never drop the packet.
  static ActionSuccess forfeitToScoring(
    GameState state, {
    String logMessage = 'GAME_OVER',
  }) {
    return ActionSuccess(
      state.copyWith(phase: GamePhase.scoring),
      logMessage: logMessage,
    );
  }

  // ── Player presence (multiplayer hosts) ──────────────────────────────────

  /// Marks [playerId] as offline but still able to reconnect until
  /// [graceEndsAt]. Turn order and the turn clock are unaffected.
  static ActionResult markPlayerOffline(
    GameState state,
    String playerId, {
    required DateTime graceEndsAt,
  }) {
    final error = _presenceError(state, playerId);
    if (error != null) return ActionFailure(error);
    return ActionSuccess(
      PlayerPresence.markOffline(state, playerId, graceEndsAt),
      logMessage: '>> SIGNAL_LOST :: ${_nameOf(state, playerId)}',
    );
  }

  /// Clears the offline marker after [playerId] reconnected in time.
  static ActionResult markPlayerOnline(GameState state, String playerId) {
    final error = _presenceError(state, playerId);
    if (error != null) return ActionFailure(error);
    if (state.offlineUntilOf(playerId) == null) {
      return const ActionFailure('PLAYER_NOT_OFFLINE');
    }
    return ActionSuccess(
      PlayerPresence.markOnline(state, playerId),
      logMessage: '>> SIGNAL_RESTORED :: ${_nameOf(state, playerId)}',
    );
  }

  /// Eliminates [playerId] after their reconnect grace expired.
  ///
  /// With [purgeStones] (3–4 player games) their stones vanish and their
  /// subnets, shields, traps and hijacks are cleared; see
  /// [PlayerPresence.eliminate] for the exact rules. Emits a
  /// [PlayerEliminatedEvent] listing the purged positions.
  static ActionResult eliminatePlayer(
    GameState state,
    String playerId, {
    bool purgeStones = true,
  }) {
    final error = _presenceError(state, playerId);
    if (error != null) return ActionFailure(error);
    final r = PlayerPresence.eliminate(
      state,
      playerId,
      purgeStones: purgeStones,
    );
    final name = _nameOf(state, playerId);
    return ActionSuccess(
      r.state,
      logMessage: r.purged.isEmpty
          ? '>> NODE_LOST :: $name'
          : '>> NODE_PURGED :: $name (${r.purged.length} nodes released)',
      event: PlayerEliminatedEvent(
        playerId: playerId,
        color: state.currentPlayerColor(playerId),
        purged: r.purged,
      ),
    );
  }

  static String? _presenceError(GameState state, String playerId) {
    if (isGameOver(state)) return 'GAME_OVER';
    if (!state.players.any((p) => p.id == playerId)) {
      return 'PLAYER_NOT_FOUND';
    }
    if (state.isEliminated(playerId)) return 'PLAYER_ELIMINATED';
    return null;
  }

  static String _nameOf(GameState state, String playerId) => state.players
      .firstWhere((p) => p.id == playerId,
          orElse: () => Player(id: playerId, displayName: playerId))
      .displayName;

  // ── Game-over check ───────────────────────────────────────────────────────

  static bool isGameOver(GameState state) => state.phase == GamePhase.scoring;
}
