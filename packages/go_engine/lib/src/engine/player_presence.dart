import '../models/game_state.dart';
import '../models/position.dart';
import '../models/stone_color.dart';

/// Pure state transforms for players going offline, coming back, and being
/// eliminated after their reconnect grace. Wrapped by the `GameEngine`
/// presence methods, which validate inputs and increment `sequenceId`.
abstract final class PlayerPresence {
  /// Records that [playerId] may reconnect until [graceEndsAt] (UTC).
  static GameState markOffline(
    GameState state,
    String playerId,
    DateTime graceEndsAt,
  ) =>
      state.copyWith(
        offlineUntil: {
          ...state.offlineUntil,
          playerId: graceEndsAt.toUtc(),
        },
      );

  /// Clears the offline marker of [playerId].
  static GameState markOnline(GameState state, String playerId) =>
      state.copyWith(
        offlineUntil: Map<String, DateTime>.from(state.offlineUntil)
          ..remove(playerId),
      );

  /// Moves [playerId] to [GameState.eliminatedPlayerIds].
  ///
  /// With [purgeStones], also frees the board for the remaining players:
  /// - every stone of the player's colour is removed (no capture credit);
  /// - their subnets and PATCH shields drop to zero;
  /// - effects targeting them are dropped, which includes their own
  ///   KNIGHTS_EYE traps (a trap's target is its owner), so a trap can never
  ///   fire on an empty or re-occupied point;
  /// - every MITM hijack involving them is cancelled. If the match is in the
  ///   hijacked placement phase because of them, the turn returns to the
  ///   victim in the normal attack phase, so the eliminated colour can never
  ///   be placed again.
  ///
  /// Debuffs the player cast on others (DDOS, PSYCHE) stay: they were paid
  /// for and expire on their own. The superko history is left alone because
  /// a purge is not a move.
  static ({GameState state, Set<Position> purged}) eliminate(
    GameState state,
    String playerId, {
    required bool purgeStones,
  }) {
    final idx = state.players.indexWhere((p) => p.id == playerId);
    final base = state.copyWith(
      eliminatedPlayerIds: {...state.eliminatedPlayerIds, playerId},
      offlineUntil: Map<String, DateTime>.from(state.offlineUntil)
        ..remove(playerId),
    );
    if (!purgeStones || idx < 0) return (state: base, purged: const {});

    final color = StoneColor.fromIndex(idx);
    final purged = {
      for (final e in base.board.stones.entries)
        if (e.value == color) e.key,
    };

    var next = base.copyWith(
      board: base.board.remove(purged),
      subnets: {...base.subnets, playerId: 0},
      patchShields: {...base.patchShields, playerId: 0},
      activeEffects: base.activeEffects
          .where((e) => e.targetPlayerId != playerId)
          .toList(),
    );

    next = _cancelHijacksInvolving(next, playerId);
    return (state: next, purged: purged);
  }

  static GameState _cancelHijacksInvolving(GameState state, String playerId) {
    var next = state;
    if (state.phase == GamePhase.hijackedVictimPlacement) {
      final hijackerId = state.currentPlayerId;
      String? victimId;
      for (final e in state.backdoorBy.entries) {
        if (e.value == hijackerId) {
          victimId = e.key;
          break;
        }
      }
      if (victimId != null &&
          (victimId == playerId || hijackerId == playerId)) {
        final victimIdx = state.players.indexWhere((p) => p.id == victimId);
        next = next.copyWith(
          currentPlayerIndex: victimIdx < 0 ? null : victimIdx,
          phase: GamePhase.attack,
        );
      }
    }
    final backdoorBy = {
      for (final e in next.backdoorBy.entries)
        e.key: (e.key == playerId || e.value == playerId) ? null : e.value,
    };
    return next.copyWith(backdoorBy: backdoorBy);
  }
}
