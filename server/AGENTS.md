# `server/` — Package Rules

`server/` is GoHackMe's authoritative Dart Shelf HTTP + WebSocket game server for "The Wired" multiplayer mode (compiled to an AOT binary via the root `Dockerfile`). Use the `wired-server-hardening` skill for guard limits and hardening checklists.

## Module Map

- `bin/server.dart`: Env config, `serve(buildServerHandler(...))`, SIGTERM graceful shutdown (`RoomManager.dispose()`).
- `lib/src/server_app.dart`: `buildServerHandler()` — middleware pipeline and routes (`/ws`, `/health`, `/stats`, `/rooms`). Tests serve it in-process on an ephemeral port.
- `lib/src/server_support.dart`: `serverLog`, per-boot `Random.secure()` secrets, and `ephemeralIpKey` IP hashing shared by all modules.
- `lib/src/http_middleware.dart`: CORS, security headers, per-IP HTTP rate limiter with stale-entry eviction (capped at `4096` tracked IP buckets), and optional Bearer-token auth for `/stats` (`STATS_TOKEN`).
- `lib/src/ws_handler.dart`: WebSocket upgrade, connection/size/burst/chat guards, ping/pong liveness, UUID v4 / RoomId validation, and routing to `GameRoom`.
- `lib/src/room_manager.dart`: In-memory `Map<String, GameRoom>`, hard active-room cap, periodic idle sweep (`sweepIdleRooms()` every 5 min closes rooms idle for 2 h via `GameRoom.close()`), and `/rooms` summary projection.
- `lib/src/game_room.dart`: Authoritative `GameState` owner, host-only `startGame`/`restoreGame`, turn timing delegated to the shared `RoomTurnController` from `go_engine` (`15s` default / `5s` under `PSYCHE`, synced via UTC `turnStartedAt`; expired turns pass), pre-game host disconnect dissolution (`ROOM_CLOSED`), and mid-game 45-second reconnect window (`RoomTurnController.defaultReconnectGrace`; expiry forfeits with 2 players or purges the dropped player's stones with 3–4) authenticated via per-player secret `reconnectToken` (`INVALID_RECONNECT_TOKEN`).
- `lib/src/geo_service.dart`: Peer-gated, right-to-left hop-counted IP extraction (`TRUSTED_PROXY_HOPS`, `TRUST_CF_HEADER`, and automatic Render `RENDER=true` detection; zero-trust default).
- `lib/src/chat_filter.dart`: Lightweight word-boundary UGC content filter applied to Wired chat messages and display names.

## Security & Privacy Invariants

1. **Zero external geolocation calls & zero plaintext IP logging**: Never add outbound HTTP requests to IP geolocation APIs (`ipapi.co`, `ip-api.com`, etc.), never expose exact city or raw IP in `/rooms`, and never log raw client IPs to stdout. Hash IPs transiently in RAM with a per-boot `Random.secure()` HMAC-SHA256 key for rate-limiting and per-IP caps.
2. **Never trust client identity on actions**: After `joinRoom`, always pass the socket-bound `connectedPlayerId` — never `message.playerId` — into `GameRoom` action handlers. Gate host-only commands (`forceStart`, `restoreFromSave`) on `_hostPlayerId` (`NOT_HOST`).
3. **Preserve all transport guards** in `ws_handler.dart` and `http_middleware.dart`: global (`200`) and per-IP (`12`) WebSocket caps, global (`50`) and per-IP (`5`) room caps, 64 KB message size limit, per-connection & chat rate limits, UUID v4 + RoomId regex validation, single-room-per-socket (`ALREADY_CONNECTED`), and per-IP HTTP rate limit (`429` + `Retry-After`).
4. **Clamp and sanitize inputs**: Clamp numeric payloads (`boardSize.clamp(9, 19)`, `maxPlayers.clamp(2, 4)`), validate restored `GameState` bounds, filter/sanitize display names & chat text, and never leak stack traces in WebSocket error frames or HTTP responses.
5. **Timer & memory hygiene**: Every timer or per-connection/per-IP/per-owner map entry MUST be cancelled or evicted on disconnect/reap/expiry so long-running Docker/Render instances never leak memory.
6. **HTTP security headers**: Keep `X-Content-Type-Options: nosniff`, `Cache-Control: no-store`, `Strict-Transport-Security`, and suppressed `X-Powered-By`.

## Docker & Runtime Contract

- Root `Dockerfile` compiles `server/bin/server.dart` with `dart compile exe` using `packages/go_engine/` as a path dependency, and runs the runtime image as non-root user `gohackme` (UID `10001`).
- Keep `server/pubspec.yaml` runtime `dependencies` minimal (test-only packages belong in `dev_dependencies`).
- Read port strictly from `Platform.environment['PORT'] ?? '8080'`.

## Required Verification

```bash
cd server && dart analyze --fatal-infos && dart test --reporter=expanded
```
