# `go_engine` Rules, Invariants & Edge-Case Reference

## Architecture Layers (`packages/go_engine/lib/src/`)

| Layer | Files | Responsibility |
|---|---|---|
| Models | `position.dart`, `stone_color.dart`, `board.dart`, `zobrist_table.dart`, `player.dart`, `attack.dart`, `game_state.dart` | Immutable value objects, 62-bit Zobrist hashing, JSON serialization |
| Rules & Scoring | `engine/go_rules.dart`, `engine/scorer.dart` | Group flood-fill, liberties, captures, superko validation, Chinese area scoring, `territoryRegions()` |
| Combat & Loop | `engine/attack_system.dart`, `engine/game_engine.dart`, `engine/game_event.dart` | Subnet economy, attack validation/effects, turn progression, honeypot/knights-eye traps, `ActionResult` |
| AI | `engine/bot_player.dart` | `beginner` (random legal), `intermediate` (capture/save heuristics), `advanced` (30-candidate territory + capture eval & multi-attack priority) |
| Protocol | `messages/game_message.dart` | Shared client/server wire envelope (`v: 1`) |
| Room flow | `room/room_turn_controller.dart` | Shared multiplayer turn driver for server `GameRoom` + app `LanHostService`: turn timeout (15 s / 5 s Psyche) → pass (or `autoResolveHijackedPlacement` in hijack phase), psyche expiry, 45 s reconnect grace (`offlineUntil`), forfeit to scoring when ≤1 non-eliminated player remains, otherwise purge of the eliminated player |
| Presence | `engine/player_presence.dart` | Pure transforms behind `GameEngine.markPlayerOffline` / `markPlayerOnline` / `eliminatePlayer` |

---

## Go Rules & Multi-Player Capture Semantics (`GoRules`)

- **Players & Colors**: Supports **2–4 players** (`StoneColor.p1`..`p4` mapped by index in `GameState.players`).
- **Orthogonal adjacency**: Groups are 4-connected (up/down/left/right) stones of the same `StoneColor`. Liberties are distinct empty intersections orthogonally adjacent to any stone in the group.
- **Placement validation order (`tryPlace`, wrapped by `validatePlacement`)** — `tryPlace` returns a `PlacementResult` record `(error, board, captured)` in one pass so callers never rebuild the board:
  1. Bounds check (`0 <= x, y < board.size`) → `OUT_OF_BOUNDS`.
  2. Empty intersection check → `INTERSECTION_OCCUPIED`.
  3. **Capture-before-suicide**: Tentatively place the stone, then remove every adjacent **opponent** group (across all other colors) that drops to `0` liberties.
  4. **Suicide check**: After captures are removed, the placed stone's own group must have `>= 1` liberty → `SUICIDE_NOT_ALLOWED`.
  5. **Positional Superko**: Resulting `board.zobristHash` (62-bit) must not exist in `boardHashes` → `KO_VIOLATION`.
- **History recording**: Pre-move `state.board.zobristHash` is appended to `boardHashes` on every completed placement (normal or hijacked).

---

## Area Scoring & Subnet Economy (`Scorer`)

- **Endgame trigger**: Game transitions to `GamePhase.scoring` when `consecutivePasses >= state.players.length`. Any stone placement (normal or hijacked) resets `consecutivePasses` to `0`; `endAttackPhase` and `DDOS` skips advance turns without incrementing `consecutivePasses`.
- **Chinese-style Area Score (`Scorer.areaScore`)**:
  - `score(color) = live_stones(color) + enclosed_empty_intersections(color)`
  - An empty flood-filled region belongs to `color` **only** if `borderColors.length == 1` (`borderColors.first == color`).
  - Contested/neutral regions bordered by `>= 2` colors (*dame*) score `0` for all players. No komi is applied.
- **Subnet income on placement (`Scorer.subnetsForPlacement`)**:
  - `earned = 1 (base) + captureCount + starPointBonus`
  - `starPointBonus = 1` if `pos` is a star point: `{2, 4, 6}` on `9×9`, `{3, 6, 9}` on `13×13`, `{3, 9, 15}` on `19×19` (`0` on non-standard sizes).

---

## `GamePhase` State Machine & Turn Lifecycle

- `attack` — Active player may launch `0..N` attacks (spending subnets) and then must place a stone or pass (or `endAttackPhase` / timeout).
- `hijackedVictimPlacement` — Triggered by `MITM` (`backdoorBy[victimId] == hijackerId`). `currentPlayerIndex` temporarily points to the **hijacker**, who places 1 stone using the **victim's `StoneColor`**. Subnets and captures are credited to the **hijacker**, `backdoorBy[victimId]` is cleared, and turn order advances from `(victimIdx + 1) % players.length`.
- `scoring` — Terminal phase: consecutive passes reached (or forfeit win); `Scorer.areaScore()` and `Scorer.territoryRegions()` evaluate territory. Lobby state lives in the hosts (`GameRoom` / `LanHostService`), not in `GamePhase`.

*(Note: `GamePhase.placement` was removed; do not re-introduce it without a full UI/server phase redesign.)*

---

## Attack Catalogue (`AttackCard.all`, sorted ascending by cost)

| `AttackType` | Cost | Target | Core Effect |
|---|---:|---|---|
| `backdoor` | 3 | Self | Place 2 stones this turn instead of 1 |
| `patch` | 3 | Self | Stack `+1` firewall shield (`patchShields`) blocking next incoming attack (except `psyche`) |
| `worm` | 4 | Enemy stone (`targetPosition`) | Overwrite an enemy-occupied intersection with attacker's stone |
| `trojan` | 5 | Opponent | Steal `floor(targetSubnets / 2)` subnets (`targetHas ~/ 2`) |
| `knightseye` | 6 | Empty intersection (`targetPosition`) | Plant trap stone; if captured, reclaims node & orthogonal neighbors |
| `ddos` | 7 | Opponent | Target skips next placement (`ActiveEffect`, `turnsRemaining: 2`) |
| `mitm` | 8 | Opponent | Hijack target's next turn (`hijackedVictimPlacement`) |
| `psyche` | 10 | All opponents | Opponents get 5s turn timer for 25s (`expiresAt`); bypasses `patch` |

---

## Effect Stacking, Ordering & Multi-Player Edge Cases

Verify these invariants whenever modifying `GameEngine` or `AttackSystem`:

1. **`PATCH` Shield Interception (`GameEngine.launchAttack`)**:
   - Attacker's subnet cost is **always deducted first** (even if blocked).
   - `PATCH` intercepts **only** when `action.type != AttackType.patch && action.type != AttackType.psyche && action.targetPlayerId != action.attackerPlayerId && AttackSystem.isPatched(state, action.targetPlayerId)`.
   - Self-applied/broadcast attacks (`patch`, `backdoor`, `knightseye`, `psyche`) **never** consume any player's `PATCH` shield, and `psyche` is explicitly unblockable by `PATCH`.
   - `PATCH` shields stack uncapped (`patchShields[id] += 1`) and consume 1 stack per blocked incoming attack.
2. **Non-Stacking Restrictions (`AttackSystem.validateAttack`)**:
   - `backdoor`: Rejected (`BACKDOOR_ALREADY_ACTIVE`) if the attacker already has an active `backdoor` effect this turn.
   - `mitm`: Rejected (`MITM_ALREADY_ACTIVE`) if `backdoorBy[targetPlayerId] != null` (prevents two players in a 3–4 player match from simultaneously hijacking the same victim).
3. **`WORM` Placement Rules**:
   - Target intersection must hold a stone matching `targetPlayerId`'s color (`NO_ENEMY_STONE_AT_POSITION`).
   - Checks suicide (simulates removing enemy stone first, then checks liberties after captures; `WORM_WOULD_SUICIDE`), but **skips superko** (`const []`).
   - `GameEngine.launchAttack` runs `GoRules.applyCapturesAfterPlacement` after the overwrite and credits `wormCaptures.length` to both `captureCount` and `subnets` (no base +1 or star-point bonus).
4. **`KNIGHTS_EYE` (Honeypot) Trap Rules**:
   - Placed on an empty non-suicide intersection (skips superko). Stored with `turnsRemaining: 999` (`_kEffectPermanent`) so `tickEffectsForPlayer` **never** expires it.
   - When captured during a normal or hijacked placement (`_resolveHoneypots`), the pre-capture owner's stone is placed back at `pos` plus all in-bounds orthogonal neighbors (overwriting enemy stones, crediting `+1` capture & `+1` subnet per overwritten enemy stone), then `GoRules.applyCapturesAfterPlacement` runs for every explosion stone (crediting additional captures `+1` each), and the fired `knightseye` effect is removed.
   - **Edge case to watch**: If a `knightseye` stone is overwritten by `WORM` (not captured via liberties), `_resolveHoneypots` does not fire.
5. **Chained Effects (`_autoResolveEffects`)**:
   - Turn advance ticks the **incoming** player's effects (`turnsRemaining -= 1`; expires at `0`), then loops up to `players.length + 1` iterations:
     - **Priority**: `backdoorBy[currentId]` (`MITM` hijack) is checked **before** `ddos`.
     - If `ddos` is active (`turnsRemaining` went `2 → 1` at turn start), `_autoResolveEffects` ticks the victim a second time (`1 → 0`, consuming `ddos`), logs `DDoS_ACTIVE`, and advances to the next player.
     - Loop guard (`guard <= state.players.length`) prevents infinite hangs if every player in a 2–4 player game is simultaneously `DDOS`'d.
6. **`BACKDOOR` + `MITM` Interaction**:
   - `BACKDOOR` keeps `currentPlayerIndex` unchanged after the 1st stone so the player places a 2nd stone. `_autoResolveEffects` only runs after the 2nd stone (when the turn actually advances), so `MITM` on the next player triggers cleanly after both stones are placed.
7. **`PSYCHE` Multi-Player Time-Based Broadcast**:
   - Creates one `ActiveEffect(type: AttackType.psyche, turnsRemaining: 1, expiresAt: nowUtc + 25s)` per opponent (`player.id != attackerPlayerId`). Re-casting replaces existing opponent `psyche` entries with a fresh 25s `expiresAt`.
   - `tickEffectsForPlayer` does **not** decrement `psyche` on turn boundaries; instead `psyche` expires strictly when UTC wall-clock passes `expiresAt` (checked by `hasEffect`, `hasActivePsyche`, and pruned via `AttackSystem.pruneExpiredEffects` / `GameEngine.pruneExpiredEffects` and authoritative timers on `GameRoom`, `LanHostService`, and `LocalGameNotifier`).
8. **Territory Holes (`Board.holes`)**:
   - `GameState.newGame` defaults to `Board.standardTerritoryHoles(size)` (two 2×2 diagonal courtyards on 9/13/19; none on other sizes). Holes are fixed for the whole game.
   - Holes act as walls: `isInBounds` is false and `neighborsOf` excludes them (no liberties). Placement on a hole → `INTERSECTION_BLOCKED` (checked before `OUT_OF_BOUNDS`); WORM/KNIGHTS_EYE targets → same code. Never use `isWithinGrid` for legality.
   - `Scorer.territoryRegions` skips holes; they score for no one. Holes are excluded from the Zobrist superko hash but included in `Board ==`/`hashCode` via `_holesHash`.
   - JSON/save restore caps holes at 32, rejects off-grid holes and stones on holes.

9. **Dropped players (`GameEngine.eliminatePlayer`)**:
   - Purge removes every stone of the player's colour with **no** capture credit, zeroes their `subnets` and `patchShields` (deleted, never shared), drops effects whose `targetPlayerId` is them (this includes their KNIGHTS_EYE traps, whose target is the owner), and nulls every `backdoorBy` entry involving them. If the phase is `hijackedVictimPlacement` and they are the hijacker or the victim, the phase returns to `attack` with the victim as current player.
   - Debuffs they cast on others (DDOS, PSYCHE) remain. The superko history is untouched (a purge is not a move).
   - Attacks targeting an eliminated player fail with `TARGET_ELIMINATED`: a MITM would otherwise let the hijacker place the purged colour again.
   - Reason codes: `PLAYER_NOT_FOUND`, `PLAYER_ELIMINATED`, `PLAYER_NOT_OFFLINE`, `GAME_OVER`. `purgeStones: false` records the elimination without touching the board. `RoomTurnController` never purges in a 2-player game: there `_checkLastEntityStanding` forfeits to scoring first and keeps the final board.

---

## Wire Protocol (`GameMessage`) Contract

- Envelope keys: `type`, `playerId` (optional), `roomId` (optional), `payload` (map), `v` (int, default `1`).
- **Client → Server**: `joinRoom`, `placeStone`, `pass`, `performAttack`, `endAttackPhase`, `startGame`, `chat`, `restoreGame`, `claimSlot`, `ping`, `pong`.
- **Server → Client**: `gameStateUpdate` (includes full `GameState` + UTC `turnStartedAt` ms), `playerJoined`, `playerLeft`, `chat`, `error`, `gameOver`, `ping`, `pong`.
- **Optional `GameState` keys (v0.6.0)**: `eliminated` (list of player ids) and `offlineUntil` (`{playerId: epochMs}`), both omitted when empty. Unknown ids or wrong types are ignored on parse; `SaveRestore.remap` drops `offlineUntil`.
- **Full-snapshot policy**: Server always broadcasts the complete `GameState`; clients replace local state only if `incoming.sequenceId > current.sequenceId` (or on fresh room join/restore).
