# GoHackMe Monorepo — Agent Rules

GoHackMe is a cyberpunk/hacking-themed multiplayer Go variant (GNU AGPL-3.0-or-later) built as a three-package Dart/Flutter monorepo.

## Monorepo Topology

| Path | Role | Dependencies |
|---|---|---|
| `packages/go_engine/` | Pure-Dart rules engine, scoring, attacks, bot AI, and `GameMessage` wire protocol | Zero runtime deps (pure Dart stdlib) |
| `server/` | Authoritative Dart Shelf HTTP + WebSocket server ("The Wired") | `go_engine` (path dep) |
| `app/` | Flutter client (Android, iOS, Linux, macOS, Windows, Web) with Riverpod + `go_router` | `go_engine` (path dep) |
| `Dockerfile` | Multi-stage AOT build for `server/` (repo root is build context) | `packages/go_engine/` + `server/` |
| `render.yaml` | Render.com blueprint for the Wired server (proxy-hop + `/stats` token env) | `Dockerfile` |
| `scripts/` | Release, version-bump (`bump_version.sh`), audio-loudness and packaging scripts, plus their tests | — |
| `docs/` | Public GitHub Pages site & privacy policy (`docs/privacy.html`) | — |
| `.agent/` | Agent skills, the privacy/secret guard hook and its shared patterns; `.claude/` wires the same files into Claude Code | — |
| `CHANGELOG.md` | Release notes, one entry per minor/major version | — |

Scoped rules live in `packages/go_engine/AGENTS.md`, `server/AGENTS.md`, and `app/AGENTS.md`. Follow them whenever working inside those packages.

## Non-Negotiable Architectural Invariants

1. **Single Source of Truth (`go_engine`)**
   - Never duplicate Go rules, capture logic, scoring, attack validation, or wire message schemas in `app/` or `server/`.
   - `packages/go_engine` MUST remain 100% pure Dart (zero `package:flutter/*`, `dart:ui`, or `dart:io` imports).
   - Every mutation passes through static pure methods on `GameEngine` and returns `sealed class ActionResult` (`ActionSuccess` auto-increments `GameState.sequenceId`; `ActionFailure` carries a stable `UPPER_SNAKE_CASE` reason code).

2. **Server-Authoritative Multiplayer**
   - The server is the sole authority: validate transport guards, bind identity from the socket session (`connectedPlayerId`), execute `GameEngine`, and broadcast full `GameState` snapshots.
   - Never trust client-supplied `playerId` on action messages or accept partial state diffs from clients.

3. **Zero-Data Privacy Protocol**
   - Zero third-party analytics, crash reporters, advertising SDKs, or external IP geolocation APIs (`ipapi.co`, `ip-api.com`, etc.). Country node locations are self-reported locally by the player.
   - Zero runtime font downloads from external CDNs: bundle `ShareTechMono` locally in `app/assets/fonts/` and keep `GoogleFonts.config.allowRuntimeFetching = false` in `app/lib/main.dart`.
   - Server state is strictly transient in RAM (auto-reaped on room close / 2h inactivity); local saves/preferences stay strictly on-device with user erasure capability.

4. **Secrets & Build Configuration Hygiene**
   - Never hardcode `WIRED_SERVER_URL` in Dart source; inject via `--dart-define=WIRED_SERVER_URL=...` (`AppConfig.wiredServerUrl`).
   - Never commit `key.properties`, `*.keystore`, `*.jks`, `.env`, or `secrets.dart`.
   - Maintain `cleartextTrafficPermitted="false"` in Android `network_security_config.xml` (only `localhost`/`127.0.0.1` whitelisted).

5. **CI Parity & Verification Gate**
   - Match `.github/workflows/ci.yml` before concluding any code change — run in dependency order (`go_engine` → `server` / `app`):
     - `bash .agent/skills/monorepo-quality-gate/scripts/verify_all.sh`
     - `bash .agent/skills/privacy-and-release/scripts/privacy_audit.sh` (whenever touching privacy, networking, build configs, or versions)

6. **Documentation Truthfulness**
   - When changing wire protocol (`GameMessage`), attack definitions, server endpoints, or app architecture, update affected docs (`README.md`, `CODEBASE.md`, `CHANGELOG.md`, and relevant `.agent/skills/*/references/`) so documentation never drifts behind the code.
   - Preserve existing comments and docstrings unrelated to your changes.

7. **Version Synchronization Before Releases**
   - All 7 version files carry the same plain `X.Y.Z` (no `+N`). Change them only through `bash scripts/bump_version.sh [X.Y.Z]`, when preparing a release or when the user asks. `privacy_audit.sh` enforces parity; the file list and release procedure are in the `privacy-and-release` skill.

## Workspace Skills (`.agent/skills/`)

The same skill folders are read by Antigravity (`.agent/skills/`) and by Claude Code (`.claude/skills` is a symlink). Activate the relevant skill before non-trivial work in these domains:

| Skill | When to use |
|---|---|
| `go-engine-dev` | Modifying Go rules, Zobrist superko, scoring, attacks, Bot AI, or `GameMessage` protocol |
| `wired-server-hardening` | Working on `server/` WebSocket/HTTP handlers, middleware, rate limits, room lifecycle, security, or Docker |
| `flutter-ui-performance` | Building/refactoring Flutter screens, `BoardPainter`, XP theme, graphics presets, shaders, noir city, demo tutorial, animations, power-save, audio, i18n, or accessibility |
| `monorepo-quality-gate` | Running the CI-equivalent gate (`verify_all.sh`), writing tests, or diagnosing CI failures |
| `privacy-and-release` | Running zero-data privacy audits, store compliance checks, version bumps, or Android/Linux/Docker release builds |
