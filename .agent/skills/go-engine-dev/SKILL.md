---
name: go-engine-dev
description: >-
  Procedures for developing, balancing and testing the pure-Dart GoHackMe game
  engine in packages/go_engine. Use when adding or changing Go rules, Zobrist
  superko, territory holes, Chinese area scoring, cyberattacks
  (AttackType/AttackSystem), BotPlayer AI, GameState fields, GameEvent, save
  restore validation, the shared RoomTurnController turn flow, or the
  GameMessage wire protocol.
---

# GoHackMe Engine Development (`packages/go_engine`)

The invariants (pure Dart, immutability, `GameEngine` as the only mutation entry point, `sequenceId`, superko and protocol rules) live in [`packages/go_engine/AGENTS.md`](../../../packages/go_engine/AGENTS.md). Game rules, formulas, attack edge cases and the wire contract are in [engine-invariants.md](./references/engine-invariants.md).

## Procedures

### 1. Adding or changing an engine action
1. Implement it as a static method on `GameEngine` that returns `ActionResult`. Give failures a new `UPPER_SNAKE_CASE` code.
2. Emit a typed `GameEvent` on `ActionSuccess` so `app/` can drive audio, haptics and animation without parsing log strings.
3. If the action changes multiplayer turn flow (timeouts, disconnects, forfeit), put that logic in `lib/src/room/room_turn_controller.dart` so the server `GameRoom` and app `LanHostService` stay identical.
4. If it adds `GameState` fields, update `toJson`/`fromJson` defensively and extend `SaveRestore.isValid` bounds.

### 2. Changing the wire protocol
Keep `GameMessage.version` at `1` with optional fields. For a breaking change, bump it and add receiver guards in `server/lib/src/ws_handler.dart` and `app/lib/services/` (Wired + LAN transports). Update the contract section of [engine-invariants.md](./references/engine-invariants.md#wire-protocol-gamemessage-contract), `README.md` and `CODEBASE.md` §2.5.

### 3. Cross-package parity checklist
When changing `AttackType`, `BotDifficulty`, `GamePhase` or a reason code, touch every consumer:
1. `packages/go_engine`: `models/attack.dart` (`AttackCard.all` sorted ascending by `subnetCost`), `engine/attack_system.dart`, `engine/game_engine.dart`, `engine/bot_player.dart`, `room/room_turn_controller.dart`.
2. `server/`: `lib/src/game_room.dart`, and `lib/src/ws_handler.dart` for new payloads or phases.
3. `app/`: `AudioService.playAttack`, `AttackDeckWidget`, `AttackCodexDialog`, `app_router.dart` (`parseBotDifficulty`), `BoardPainter`, the demo lessons (`features/demo/demo_lessons.dart`) and `AppStrings`.

### 4. Tests
Pass a seeded `Random(seed)` to `BotPlayer` and an injected `clock` to `RoomTurnController`. Add a regression test in `packages/go_engine/test/` for every rule edge case you touch.

## Validation

The engine is upstream of both consumers, so run the full gate: `bash .agent/skills/monorepo-quality-gate/scripts/verify_all.sh --package engine`, then `--package server` and `--package app`.
