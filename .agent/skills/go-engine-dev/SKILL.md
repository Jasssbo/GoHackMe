---
name: go-engine-dev
description: >-
  Guides development, balancing, and testing of the pure-Dart GoHackMe game engine
  in packages/go_engine. Use when adding or modifying Go rules, Zobrist superko,
  Chinese area scoring, cyberattacks (AttackType/AttackSystem), BotPlayer AI,
  GameState fields, or the shared GameMessage wire protocol.
---

# GoHackMe Engine Development (`packages/go_engine`)

`packages/go_engine` is the authoritative, pure-Dart game core shared by `server/` and `app/`.

Consult [engine-invariants.md](./references/engine-invariants.md) for Go rules, scoring/subnet formulas, `GamePhase` transitions, attack stacking edge cases, and the `GameMessage` wire contract.

## Engine-Specific Procedures

### 1. State Mutations & Events
- Keep `packages/go_engine` free of `package:flutter/*`, `dart:ui`, and `dart:io`.
- Route all mutations through static methods on `GameEngine` returning `sealed class ActionResult` (`ActionSuccess` auto-increments `GameState.sequenceId`).
- Emit a typed `GameEvent` on terminal `ActionSuccess` results so `app/` triggers audio/haptics/animations without parsing log strings.

### 2. Superko & Wire Protocol
- Record pre-move `state.board.zobristHash` in `boardHashes`; never serialize `boardHashes` in `GameState.toJson()`.
- Keep `GameMessage.version` (`"v"`) backwards-compatible at `1`, or bump `version` with receiver guards in `server/lib/src/ws_handler.dart` and `app/lib/services/`.

### 3. Cross-Package Parity Checklist
When modifying `AttackType`, `BotDifficulty`, or `GamePhase`:
1. `packages/go_engine`: `lib/src/models/attack.dart` (`AttackCard.all` sorted ascending by `subnetCost`), `attack_system.dart`, `game_engine.dart`, `bot_player.dart`.
2. `server/`: `game_room.dart`, `ws_handler.dart` (if new message payloads, timers, or phases are added).
3. `app/`: `AudioService.playAttack`, `AttackDeckWidget`, `AttackCodexDialog`, `app_router.dart`, `BoardPainter`.

## Validation

```bash
cd packages/go_engine && dart analyze --fatal-infos && dart test
cd ../../server && dart analyze --fatal-infos && dart test
cd ../app && flutter analyze --fatal-infos && flutter test
```
