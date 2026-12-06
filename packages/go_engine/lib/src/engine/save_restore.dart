import '../models/attack.dart';
import '../models/game_state.dart';
import '../models/player.dart';

/// Shared validation and slot-remapping for restoring a saved [GameState]
/// into a multiplayer room (used by the Wired server and the LAN host).
abstract final class SaveRestore {
  static const _kMaxResource = 500;
  static const _kMaxEffects = 32;
  static const _kMaxEffectTurns = 20;
  static const _kMaxTurnNumber = 10000;

  /// Validates that an untrusted client-supplied [savedState] obeys server
  /// invariants before seeding a restore room.
  static bool isValid(GameState state) {
    if (state.board.size < 9 || state.board.size > 19) return false;
    if (state.players.length < 2 || state.players.length > 4) return false;

    final playerIds = <String>{};
    for (final p in state.players) {
      if (p.id.isEmpty || !playerIds.add(p.id)) return false;
    }

    if (state.currentPlayerIndex < 0 ||
        state.currentPlayerIndex >= state.players.length) {
      return false;
    }
    if (state.phase != GamePhase.attack &&
        state.phase != GamePhase.hijackedVictimPlacement) {
      return false;
    }
    if (state.turnNumber < 1 || state.turnNumber > _kMaxTurnNumber) {
      return false;
    }
    if (state.consecutivePasses < 0 ||
        state.consecutivePasses >= state.players.length) {
      return false;
    }

    for (final pos in state.board.stones.keys) {
      if (!state.board.isInBounds(pos)) return false;
    }

    bool validResourceMap(Map<String, int> map) {
      if (map.length > state.players.length) return false;
      for (final e in map.entries) {
        if (!playerIds.contains(e.key)) return false;
        if (e.value < 0 || e.value > _kMaxResource) return false;
      }
      return true;
    }

    if (!validResourceMap(state.subnets)) return false;
    if (!validResourceMap(state.captureCount)) return false;
    if (!validResourceMap(state.patchShields)) return false;

    if (state.backdoorBy.length > state.players.length) return false;
    for (final e in state.backdoorBy.entries) {
      if (!playerIds.contains(e.key)) return false;
      if (e.value != null && !playerIds.contains(e.value)) return false;
    }

    if (state.activeEffects.length > _kMaxEffects) return false;
    for (final ef in state.activeEffects) {
      if (!playerIds.contains(ef.targetPlayerId)) return false;
      if (ef.turnsRemaining < 0 ||
          ef.turnsRemaining > _kMaxEffectTurns) {
        return false;
      }
      if (ef.anchorPosition != null &&
          !state.board.isInBounds(ef.anchorPosition!)) {
        return false;
      }
      if (ef.hijackedByPlayerId != null &&
          !playerIds.contains(ef.hijackedByPlayerId)) {
        return false;
      }
    }

    return true;
  }

  /// Builds a [GameState] from [saved] where each claimed slot's original
  /// player id is replaced by the new id in [claimedSlots] (newPlayerId →
  /// slot index). Display names are sanitised.
  static GameState remap(GameState saved, Map<String, int> claimedSlots) {
    final idRemap = <String, String>{};
    for (final entry in claimedSlots.entries) {
      idRemap[saved.players[entry.value].id] = entry.key;
    }

    String remapId(String id) => idRemap[id] ?? id;
    String? remapNullable(String? id) => id == null ? null : remapId(id);

    final newPlayers = List.generate(saved.players.length, (i) {
      final oldPlayer = saved.players[i];
      final newId = idRemap[oldPlayer.id] ?? oldPlayer.id;
      final cleanName =
          oldPlayer.displayName.replaceAll(RegExp(r'[\x00-\x1F\x7F]'), '');
      final safeName =
          cleanName.length > 32 ? cleanName.substring(0, 32) : cleanName;
      return Player(id: newId, displayName: safeName.isEmpty ? 'Unknown' : safeName);
    });

    return saved.copyWith(
      players: newPlayers,
      subnets: {for (final e in saved.subnets.entries) remapId(e.key): e.value},
      captureCount: {for (final e in saved.captureCount.entries) remapId(e.key): e.value},
      patchShields: {for (final e in saved.patchShields.entries) remapId(e.key): e.value},
      backdoorBy: {
        for (final e in saved.backdoorBy.entries)
          remapId(e.key): remapNullable(e.value)
      },
      activeEffects: saved.activeEffects.map((ef) => ActiveEffect(
        type: ef.type,
        targetPlayerId: remapId(ef.targetPlayerId),
        turnsRemaining: ef.turnsRemaining,
        anchorPosition: ef.anchorPosition,
        hijackedByPlayerId: remapNullable(ef.hijackedByPlayerId),
      )).toList(),
    );
  }
}
