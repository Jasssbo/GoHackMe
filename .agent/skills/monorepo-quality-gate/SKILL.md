---
name: monorepo-quality-gate
description: >-
  Runs the CI-equivalent gate (verify_all.sh) across privacy, audio,
  packages/go_engine, server and app, and defines the test-harness conventions
  for each package. Use before finishing any code change or opening a PR, when
  writing new tests, or when diagnosing a CI failure.
---

# Monorepo Quality Gate (`verify_all.sh`)

`verify_all.sh` mirrors [`.github/workflows/ci.yml`](../../../.github/workflows/ci.yml) job for job. If you change one, change the other.

## Run the gate

```bash
bash .agent/skills/monorepo-quality-gate/scripts/verify_all.sh                    # everything
bash .agent/skills/monorepo-quality-gate/scripts/verify_all.sh --package server   # one gate
bash .agent/skills/monorepo-quality-gate/scripts/verify_all.sh --skip-pub-get     # deps already resolved
```

| Gate (`--package`) | Runs | Needs |
|---|---|---|
| `privacy` | `privacy_audit.sh` + `scripts/test_bump_version.sh` | bash, git, python3 |
| `audio` | `scripts/check_audio_loudness.py --strict-categories` + its unit tests | python3, ffmpeg, ffprobe |
| `engine` | purity grep → `dart analyze --fatal-infos` → `dart test` | dart |
| `server` | `dart analyze --fatal-infos` → `dart test --reporter=expanded` → `dart compile exe` | dart |
| `app` | `flutter analyze --fatal-infos` → `flutter test` | flutter |

`all` runs them in that order. The script finds Flutter through `app/android/local.properties` when it is not on `PATH`. The Docker image build runs in CI only (`docker build -t gohackme-server .` locally when you touch `Dockerfile`).

## Test-harness conventions

- **`packages/go_engine/test/`**: pure `package:test`. Seed `BotPlayer` with `Random(seed)` and give `RoomTurnController` an injected `clock`.
- **`server/test/`**:
  - End-to-end tests serve `buildServerHandler()` in-process on an ephemeral loopback port (`server_test.dart`, `game_room_test.dart`). Never spawn `bin/server.dart` or hardcode ports.
  - Unit tests use the in-memory `WebSocketChannel` fake (`room_manager_and_restore_test.dart`) and the injectable `GameRoom` durations (`turnTimeout`, `psycheTurnTimeout`, `reconnectGrace`) and middleware `clock`.
  - Close servers, sockets and rooms in `addTearDown`.
- **`app/test/`**:
  - Test notifiers through `ProviderContainer` with a hand-written fake `IGameTransport`.
  - Test widgets under `ProviderScope` overrides, for example `audioServiceProvider.overrideWithValue(...)`, so tests never touch audio hardware, real disks or the network.
