---
name: monorepo-quality-gate
description: >-
  Runs full-monorepo static analysis and tests via verify_all.sh and defines
  GoHackMe-specific test harness conventions across packages/go_engine, server,
  and app. Use before finishing feature work, opening PRs, or diagnosing CI failures.
---

# Monorepo Quality Gate (`verify_all.sh`)

GoHackMe enforces `--fatal-infos` across all three packages (mirroring `.github/workflows/ci.yml`).

## Run the Automated Gate

```bash
bash .agent/skills/monorepo-quality-gate/scripts/verify_all.sh
```

Options:
- `--package engine|server|app` — run checks for a single package.
- `--skip-pub-get` — skip `pub get` when dependencies are already resolved.

Dependency order:
1. `packages/go_engine`: `dart analyze --fatal-infos` → `dart test`
2. `server`: `dart analyze --fatal-infos` → `dart test --reporter=expanded`
3. `app`: `flutter analyze --fatal-infos` → `flutter test`

## Package Test Harness Conventions

- **`packages/go_engine/test/`**: Pass a seeded `Random(seed)` to `BotPlayer` for determinism.
- **`server/test/`**: Use isolated ports (`1808x`) for process tests or mock `WebSocketChannel` sinks + injectable `GameRoom` durations (`turnTimeout`, `psycheTurnTimeout`, `reconnectGrace`) for fast deterministic unit tests. Register `addTearDown` to close sockets/processes.
- **`app/test/`**: Test `Notifier`s via `ProviderContainer` with fake `IGameTransport`s; test widgets with `ProviderScope` overrides and mocked `AudioService` / `SavedGameService` so tests never touch audio hardware or real disks.
