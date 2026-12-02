# `go_engine`

Pure-Dart authoritative rules engine shared by GoHackMe's Flutter client (`app/`) and Dart server (`server/`).

## Contents

- **Models**: `Position`, `StoneColor`, `Board` (with 62-bit Zobrist hashing), `Player`, `AttackType`, `AttackCard`, `AttackAction`, `ActiveEffect`, `GameState` (with monotonic `sequenceId`).
- **Engine**: `GoRules`, `Scorer` (Chinese area scoring + territory regions), `AttackSystem`, `GameEngine` (`ActionSuccess` / `ActionFailure`), `GameEvent`, `BotPlayer` (`beginner`, `intermediate`, `advanced`).
- **Wire Protocol**: `GameMessage` (`v: 1`) shared between client and server.

## Dependencies

Zero external runtime dependencies (pure Dart `^3.5.0` standard library only).

## Verification

```bash
dart pub get
dart analyze --fatal-infos
dart test
```
