import '../models/attack.dart';
import '../models/board.dart';
import '../models/game_state.dart';
import '../models/position.dart';
import 'go_rules.dart';

/// Resolves attack actions and manages active effects.
///
/// All methods are static and pure – they return new [GameState] instances.
class AttackSystem {
  AttackSystem._();

  /// Sentinel value for [ActiveEffect.turnsRemaining] that means "persist
  /// indefinitely until explicitly consumed" (used by [AttackType.knightseye]).
  static const int permanentEffectTurns = 999;
  static const _kEffectPermanent = permanentEffectTurns;

  /// Wall-clock duration for [AttackType.psyche].
  static const psycheDuration = AttackCard.psycheDuration;

  // ── Attack validation ─────────────────────────────────────────────────────

  /// Returns null if [action] is valid in the current [state], or an error
  /// string if it is not.
  static String? validateAttack(GameState state, AttackAction action) {
    // Attacks are allowed during the attack phase only.
    if (state.phase != GamePhase.attack) {
      return 'NOT_IN_ATTACK_PHASE';
    }
    if (state.currentPlayerId != action.attackerPlayerId) {
      return 'NOT_YOUR_TURN';
    }

    // PATCH, KNIGHTS_EYE, PSYCHE, and BACKDOOR are self-applied/broadcast;
    // all other attacks must target a different player.
    if (action.type != AttackType.patch &&
        action.type != AttackType.knightseye &&
        action.type != AttackType.psyche &&
        action.type != AttackType.backdoor) {
      if (action.attackerPlayerId == action.targetPlayerId) {
        return 'CANNOT_ATTACK_SELF';
      }
      if (!state.players.any((p) => p.id == action.targetPlayerId)) {
        return 'TARGET_PLAYER_NOT_FOUND';
      }
      // A MITM on an eliminated player would let the hijacker place their
      // purged colour again; nothing else is worth attacking either.
      if (state.isEliminated(action.targetPlayerId)) {
        return 'TARGET_ELIMINATED';
      }
    }

    // Sufficient subnets
    final card = AttackCard.forType(action.type);
    final available = state.subnetsOf(action.attackerPlayerId);
    if (available < card.subnetCost) {
      return 'INSUFFICIENT_SUBNETS';
    }

    // Type-specific validation
    switch (action.type) {
      case AttackType.worm:
        if (action.targetPosition == null) return 'POSITION_REQUIRED';
        if (state.board.isHole(action.targetPosition!)) {
          return 'INTERSECTION_BLOCKED';
        }
        if (!state.board.isInBounds(action.targetPosition!)) {
          return 'POSITION_OUT_OF_BOUNDS';
        }
        final stoneAt = state.board.at(action.targetPosition!);
        final targetColor =
            state.currentPlayerColor(action.targetPlayerId);
        if (stoneAt != targetColor) return 'NO_ENEMY_STONE_AT_POSITION';
        // Suicide check: simulate removing the enemy stone first, then verify
        // that placing the attacker's stone at that position would not be a
        // suicide (the group must have at least one liberty after captures).
        final wormAttackerColor =
            state.currentPlayerColor(action.attackerPlayerId);
        final boardMinusEnemy =
            state.board.remove({action.targetPosition!});
        final wormSuicideCheck = GoRules.validatePlacement(
          boardMinusEnemy,
          action.targetPosition!,
          wormAttackerColor,
          const [], // no superko check for attack moves
        );
        if (wormSuicideCheck == 'SUICIDE_NOT_ALLOWED') {
          return 'WORM_WOULD_SUICIDE';
        }

      case AttackType.knightseye:
        if (action.targetPosition == null) return 'POSITION_REQUIRED';
        if (state.board.isHole(action.targetPosition!)) {
          return 'INTERSECTION_BLOCKED';
        }
        if (!state.board.isInBounds(action.targetPosition!)) {
          return 'POSITION_OUT_OF_BOUNDS';
        }
        if (state.board.at(action.targetPosition!) != null) {
          return 'POSITION_OCCUPIED';
        }
        // Suicide check: the honeypot stone must have at least one liberty
        // after placement (skip KO – honeypot bypasses normal turn history).
        final honeypotColor =
            state.currentPlayerColor(action.attackerPlayerId);
        // Bounds, holes and occupancy are checked above and KO is skipped,
        // so the only remaining rejection is a suicidal trap placement.
        final suicideError = GoRules.validatePlacement(
          state.board,
          action.targetPosition!,
          honeypotColor,
          const [], // no KO check for honeypot
        );
        if (suicideError != null) return 'HONEYPOT_WOULD_SUICIDE';

      case AttackType.mitm:
        // No stacking: reject if target already has an active mitm.
        if (state.backdoorBy[action.targetPlayerId] != null) {
          return 'MITM_ALREADY_ACTIVE';
        }

      case AttackType.backdoor:
        // Self-applied: no stacking.
        if (state.hasEffect(action.attackerPlayerId, AttackType.backdoor)) {
          return 'BACKDOOR_ALREADY_ACTIVE';
        }

      default:
        break;
    }

    return null;
  }

  // ── Attack application ────────────────────────────────────────────────────

  /// Applies [action]'s board and effect changes to [state] and returns the
  /// new state.
  ///
  /// Assumes [validateAttack] returned null **and** that the attacker's subnet
  /// cost has already been deducted by the caller (i.e. [state] already
  /// reflects the reduced subnet count).  This keeps cost-deduction
  /// responsibility in [GameEngine.launchAttack] (SRP).
  static GameState applyAttack(
    GameState state,
    AttackAction action, {
    DateTime? now,
  }) {
    // Subnet adjustments for effect-side transfers (e.g. spyware steal).
    final newSubnets = Map<String, int>.from(state.subnets);
    final newPatchShields = Map<String, int>.from(state.patchShields);
    final newBackdoorBy = Map<String, String?>.from(state.backdoorBy);

    Board newBoard = state.board;
    List<ActiveEffect> newEffects = List.from(state.activeEffects);

    switch (action.type) {
      // ── Instant effects ───────────────────────────────────────────────────

      case AttackType.trojan:
        // Steal half the target's subnets (floor division).
        final targetHas = (newSubnets[action.targetPlayerId] ?? 0);
        final actualSteal = targetHas ~/ 2;
        newSubnets[action.targetPlayerId] = targetHas - actualSteal;
        newSubnets[action.attackerPlayerId] =
            (newSubnets[action.attackerPlayerId] ?? 0) + actualSteal;

      case AttackType.worm:
        // Remove the enemy stone, replace with attacker's stone.
        final attackerColor =
            state.currentPlayerColor(action.attackerPlayerId);
        newBoard = newBoard
            .remove({action.targetPosition!})
            .place(action.targetPosition!, attackerColor);

      // ── Persisted effects ─────────────────────────────────────────────────

      case AttackType.ddos:
        // turnsRemaining: 2 so that after the incoming-turn tick (2→1) the
        // effect is still active and detectable before placement.
        newEffects.add(ActiveEffect(
          type: AttackType.ddos,
          targetPlayerId: action.targetPlayerId,
          turnsRemaining: 2,
        ));

      case AttackType.mitm:
        // Mark the victim as hijacked by the attacker.
        newBackdoorBy[action.targetPlayerId] = action.attackerPlayerId;

      case AttackType.backdoor:
        // Self-exploit: attacker earns an extra stone placement this turn.
        newEffects.add(ActiveEffect(
          type: AttackType.backdoor,
          targetPlayerId: action.attackerPlayerId,
          turnsRemaining: 1,
        ));
      case AttackType.patch:
        // Increment the attacker's shield stack by 1.
        newPatchShields[action.attackerPlayerId] =
            (newPatchShields[action.attackerPlayerId] ?? 0) + 1;

      case AttackType.knightseye:
        // Place attacker's stone; track it as a honeypot via an active effect.
        final attackerColor =
            state.currentPlayerColor(action.attackerPlayerId);
        newBoard = newBoard.place(action.targetPosition!, attackerColor);
        newEffects.add(ActiveEffect(
          type: AttackType.knightseye,
          targetPlayerId: action.attackerPlayerId, // owner of the trap
          turnsRemaining: _kEffectPermanent, // persists until the trap fires or stone is gone
          anchorPosition: action.targetPosition,
        ));

      case AttackType.psyche:
        // Time-based broadcast: 25 seconds for all opponents, unaffected by
        // turn progression. Re-casting refreshes the 25s expiration cleanly.
        final expiresAt = (now ?? DateTime.now()).toUtc().add(psycheDuration);
        newEffects.removeWhere(
          (e) =>
              e.type == AttackType.psyche &&
              e.targetPlayerId != action.attackerPlayerId,
        );
        for (final player in state.players) {
          if (player.id == action.attackerPlayerId) continue;
          newEffects.add(ActiveEffect(
            type: AttackType.psyche,
            targetPlayerId: player.id,
            turnsRemaining: 1,
            expiresAt: expiresAt,
          ));
        }
    }

    return state.copyWith(
      board: newBoard,
      subnets: newSubnets,
      patchShields: newPatchShields,
      backdoorBy: newBackdoorBy,
      activeEffects: newEffects,
    );
  }

  // ── Effect resolution on turn start ──────────────────────────────────────

  /// Removes all time-based [ActiveEffect]s that have expired at [now].
  static GameState pruneExpiredEffects(GameState state, {DateTime? now}) {
    final effectiveNow = (now ?? DateTime.now()).toUtc();
    final remaining = state.activeEffects
        .where((e) => !e.isExpiredAt(effectiveNow))
        .toList();
    if (remaining.length == state.activeEffects.length) return state;
    return state.copyWith(activeEffects: remaining);
  }

  /// Called at the start of [playerId]'s turn to tick down and resolve
  /// any expiring effects.
  ///
  /// [knightseye] (honeypot) effects are excluded from ticking — they use
  /// [_kEffectPermanent] as a sentinel and are consumed when a stone is
  /// placed on the trap (see `GameEngine`). [psyche] effects expire strictly by wall-clock
  /// [ActiveEffect.expiresAt] and are never decremented by turn count.
  static GameState tickEffectsForPlayer(
    GameState state,
    String playerId, {
    DateTime? now,
  }) {
    final effectiveNow = (now ?? DateTime.now()).toUtc();
    final stillActive = <ActiveEffect>[];

    for (final effect in state.activeEffects) {
      if (effect.isExpiredAt(effectiveNow)) {
        continue;
      }
      if (effect.targetPlayerId != playerId) {
        stillActive.add(effect);
        continue;
      }
      // knightseye (honeypot) effects are excluded from ticking —
      // they use _kEffectPermanent as a sentinel and are consumed
      // explicitly by the honeypot-explosion path.
      // psyche effects are strictly time-based (expiresAt) and never tick on turns.
      if (effect.type == AttackType.knightseye ||
          effect.type == AttackType.psyche) {
        stillActive.add(effect);
        continue;
      }
      final remaining = effect.turnsRemaining - 1;
      if (remaining > 0) {
        stillActive.add(effect.withTurnsRemaining(remaining));
      }
      // remaining == 0 → effect expires, not re-added.
    }

    return state.copyWith(activeEffects: stillActive);
  }

  // ── Patch helpers ─────────────────────────────────────────────────────────

  /// Returns true if [playerId] has at least one stacked PATCH shield.
  static bool isPatched(GameState state, String playerId) =>
      (state.patchShields[playerId] ?? 0) > 0;

  /// Decrements [playerId]'s PATCH shield count by 1 and returns the new
  /// state.  Call only after confirming [isPatched] is true.
  static GameState consumePatch(GameState state, String playerId) {
    final shields = Map<String, int>.from(state.patchShields);
    final current = shields[playerId] ?? 0;
    if (current > 0) shields[playerId] = current - 1;
    return state.copyWith(patchShields: shields);
  }

  // ── Honeypot helpers ──────────────────────────────────────────────────────

  /// Returns true if [pos] is tracked as a honeypot owned by [ownerId].
  static bool isHoneypot(GameState state, Position pos, String ownerId) =>
      state.activeEffects.any(
        (e) =>
            e.type == AttackType.knightseye &&
            e.targetPlayerId == ownerId &&
            e.anchorPosition == pos,
      );
}

