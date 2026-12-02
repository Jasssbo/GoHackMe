# `go_engine` Rules, Invariants & Edge-Case Reference

## Architecture Layers (`packages/go_engine/lib/src/`)

| Layer | Files | Responsibility |
|---|---|---|
| Models | `position.dart`, `stone_color.dart`, `board.dart`, `zobrist_table.dart`, `player.dart`, `attack.dart`, `game_state.dart` | Immutable value objects, 62-bit Zobrist hashing, JSON serialization |
| Rules & Scoring | `engine/go_rules.dart`, `engine/scorer.dart` | Group flood-fill, liberties, captures, superko validation, Chinese area scoring, `territoryRegions()` |
| Combat & Loop | `engine/attack_system.dart`, `engine/game_engine.dart`, `engine/game_event.dart` | Subnet economy, attack validation/effects, turn progression, honeypot/knights-eye traps, `ActionResult` |
| AI | `engine/bot_player.dart` | `beginner` (random legal), `intermediate` (capture/save heuristics), `advanced` (30-candidate territory + capture eval & multi-attack priority) |
| Protocol | `messages/game_message.dart` | Shared client/server wire envelope (`v: 1`) |

---

## Go Rules & Multi-Player Capture Semantics (`GoRules`)

- **Players & Colors**: Supports **2–4 players** (`StoneColor.p1`..`p4` mapped by index in `GameState.players`).
- **Orthogonal adjacency**: Groups are 4-connected (up/down/left/right) stones of the same `StoneColor`. Liberties are distinct empty intersections orthogonally adjacent to any stone in the group.
- **Placement validation order (`validatePlacement`)**:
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

- `lobby` — Room waiting for players before game start.
- `attack` — Active player may launch `0..N` attacks (spending subnets) and then must place a stone or pass (or `endAttackPhase` / timeout).
- `hijackedVictimPlacement` — Triggered by `MITM` (`backdoorBy[victimId] == hijackerId`). `currentPlayerIndex` temporarily points to the **hijacker**, who places 1 stone using the **victim's `StoneColor`**. Subnets and captures are credited to the **hijacker**, `backdoorBy[victimId]` is cleared, and turn order advances from `(victimIdx + 1) % players.length`.
- `scoring` — Consecutive passes reached (or forfeit win); `Scorer.areaScore()` and `Scorer.territoryRegions()` evaluate territory.
- `finished` — Match concluded.

*(Note: `GamePhase.placement` was removed; do not re-introduce it without a full UI/server phase redesign.)*

---

## Attack Catalogue (`AttackCard.all`, sorted ascending by cost)

| `AttackType` | Cost | Target | Core Effect |
|---|---:|---|---|
| `backdoor` | 3 | Self | Place 2 stones this turn instead of 1 |
| `patch` | 3 | Self | Stack `+1` firewall shield (`patchShields`) blocking next incoming attack |
| `worm` | 4 | Enemy stone (`targetPosition`) | Overwrite an enemy-occupied intersection with attacker's stone |
| `trojan` | 5 | Opponent | Steal `floor(targetSubnets / 2)` subnets (`targetHas ~/ 2`) |
| `knightseye` | 6 | Empty intersection (`targetPosition`) | Plant trap stone; if captured, reclaims node & orthogonal neighbors |
| `ddos` | 7 | Opponent | Target skips next placement (`ActiveEffect`, `turnsRemaining: 2`) |
| `mitm` | 8 | Opponent | Hijack target's next turn (`hijackedVictimPlacement`) |
| `psyche` | 10 | All opponents | Opponents get 5s turn timer for 3 turns (`turnsRemaining: 3`) |

---

## Effect Stacking, Ordering & Multi-Player Edge Cases

Verify these invariants whenever modifying `GameEngine` or `AttackSystem`:

1. **`PATCH` Shield Interception (`GameEngine.launchAttack`)**:
   - Attacker's subnet cost is **always deducted first** (even if blocked).
   - `PATCH` intercepts **only** when `action.type != AttackType.patch && action.targetPlayerId != action.attackerPlayerId && AttackSystem.isPatched(state, action.targetPlayerId)`.
   - Self-applied/broadcast attacks (`patch`, `backdoor`, `knightseye`, `psyche`) **never** consume the attacker's own `PATCH` shield.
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
7. **`PSYCHE` Multi-Player Broadcast**:
   - Creates one `ActiveEffect(type: AttackType.psyche, turnsRemaining: 3)` per opponent (`player.id != attackerPlayerId`). Each opponent's 3-turn counter ticks down independently at the start of their own turns.

---

## Wire Protocol (`GameMessage`) Contract

- Envelope keys: `type`, `playerId` (optional), `roomId` (optional), `payload` (map), `v` (int, default `1`).
- **Client → Server**: `joinRoom`, `placeStone`, `pass`, `performAttack`, `endAttackPhase`, `startGame`, `chat`, `restoreGame`, `claimSlot`, `ping`, `pong`.
- **Server → Client**: `gameStateUpdate` (includes full `GameState` + UTC `turnStartedAt` ms), `playerJoined`, `playerLeft`, `chat`, `error`, `gameOver`, `ping`, `pong`.
- **Full-snapshot policy**: Server always broadcasts the complete `GameState`; clients replace local state only if `incoming.sequenceId > current.sequenceId` (or on fresh room join/restore).
