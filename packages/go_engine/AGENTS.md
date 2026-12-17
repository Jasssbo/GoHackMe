# `packages/go_engine` — Package Rules

`packages/go_engine` is the pure-Dart authoritative game core shared by both `server/` and `app/`. Use the `go-engine-dev` skill for full attack-catalogue parity checklists and wire-protocol details.

## Core Invariants

- **Pure Dart only**: Never import `flutter`, `dart:ui`, `dart:io`, or platform-specific packages. Keep zero external runtime dependencies (pure Dart stdlib only).
- **Strict immutability**: Every model (`Position`, `Board`, `Player`, `AttackAction`, `ActiveEffect`, `GameState`) is immutable. Copy collections before mutating — never mutate maps or lists in place.
- **Pure static engine API**: `GameEngine`, `GoRules`, `Scorer`, `AttackSystem`, and `BotPlayer` expose pure static methods with zero hidden state or singletons. `BotPlayer` methods MUST accept an explicit `Random` parameter for deterministic testing.
- **`RoomTurnController` is the only stateful class**: it owns turn/psyche timers (`dart:async` only) for multiplayer hosts (server `GameRoom`, app `LanHostService`) and takes an injectable `clock`. It never mutates state itself — it commits `GameEngine` results. Put shared turn-flow rules here, not in either host.
- **`GameEngine` is the sole entry point**: Downstream callers only mutate state through `GameEngine.*` returning `sealed class ActionResult`.
  - Every `ActionSuccess` automatically increments `GameState.sequenceId` (never bypass this; `WiredGameNotifier` relies on monotonic `sequenceId` to drop stale packets).
  - Every `ActionFailure` uses a stable `UPPER_SNAKE_CASE` reason code (e.g., `NOT_YOUR_TURN`, `SUICIDE_NOT_ALLOWED`, `KO_VIOLATION`, `INSUFFICIENT_SUBNETS`).

## Superko & Wire Protocol Discipline

- **Zobrist superko**: `GameState.boardHashes` stores 62-bit Zobrist hashes on the authority device only. NEVER serialize `boardHashes` in `GameState.toJson()` or send it over the network.
- **`GameMessage` versioning**: `GameMessage.version` (wire key `"v"`) defaults to `1`. Keep missing optional fields backwards-compatible; bump `version` with receiver guards in `server/` and `app/` for breaking changes.
- **Defensive deserialization**: `fromJson` factories (`GameMessage`, `AttackAction`, `ActiveEffect`, `GameState`) must validate types safely so malformed network payloads never throw uncaught `TypeError`s into WebSocket stream handlers.

## Required Verification

```bash
cd packages/go_engine && dart analyze --fatal-infos && dart test
```
