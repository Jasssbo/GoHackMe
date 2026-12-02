# `server/` — Package Rules

`server/` is GoHackMe's authoritative Dart Shelf HTTP + WebSocket game server for "The Wired" multiplayer mode (compiled to an AOT binary via the root `Dockerfile`). Use the `wired-server-hardening` skill for guard limits and hardening checklists.

## Module Map

- `bin/server.dart`: Shelf HTTP router (`/ws`, `/health`, `/stats`, `/rooms`), middleware wiring, SIGTERM graceful shutdown, and LAN UDP beacon startup.
- `lib/src/http_middleware.dart`: CORS, security headers, per-IP HTTP rate limiter with stale-entry eviction, and optional Bearer-token auth for `/stats` (`STATS_TOKEN`).
- `lib/src/ws_handler.dart`: WebSocket upgrade, connection/size/burst/chat guards, ping/pong liveness, UUID v4 / RoomId validation, and routing to `GameRoom`.
- `lib/src/room_manager.dart`: In-memory `Map<String, GameRoom>`, hard active-room cap, 2-hour inactivity reaping, and `/rooms` summary projection.
- `lib/src/game_room.dart`: Authoritative `GameState` owner, host-only `startGame`/`restoreGame`, turn timer (`15s` default / `5s` under `PSYCHE`) synced via UTC `turnStartedAt`, pre-game host disconnect dissolution (`ROOM_CLOSED`), and mid-game 30-second reconnect window.
- `lib/src/geo_service.dart`: Proxy-aware IP extraction (`CF-Connecting-IP` → `X-Real-IP` → first non-private `X-Forwarded-For` → socket remote IP) and `GeoResult` container for self-reported country coordinates.
- `lib/src/discovery_service.dart`: Optional LAN UDP discovery beacon.

## Security & Privacy Invariants

1. **Zero external geolocation calls**: Never add outbound HTTP requests to IP geolocation APIs (`ipapi.co`, `ip-api.com`, etc.). Never expose exact city or raw IP in `/rooms`.
2. **Never trust client identity on actions**: After `joinRoom`, always pass the socket-bound `connectedPlayerId` — never `message.playerId` — into `GameRoom` action handlers.
3. **Preserve all transport guards** in `ws_handler.dart` and `http_middleware.dart`: connection cap, 64 KB message size limit, per-connection & chat rate limits, UUID v4 + RoomId regex validation, single-room-per-socket (`ALREADY_CONNECTED`), and per-IP HTTP rate limit (`429` + `Retry-After`).
4. **Clamp and sanitize inputs**: Clamp numeric payloads (`boardSize.clamp(9, 19)`, `maxPlayers.clamp(2, 4)`), sanitize display names & chat text, and never leak stack traces in WebSocket error frames or HTTP responses.
5. **Timer & memory hygiene**: Every timer or per-connection/per-IP map entry MUST be cancelled or evicted on disconnect/expiry so long-running Docker/Render instances never leak memory.
6. **HTTP security headers**: Keep `X-Content-Type-Options: nosniff`, `Cache-Control: no-store`, `Strict-Transport-Security`, and suppressed `X-Powered-By`.

## Docker & Runtime Contract

- Root `Dockerfile` compiles `server/bin/server.dart` with `dart compile exe` using `packages/go_engine/` as a path dependency.
- Keep `server/pubspec.yaml` runtime `dependencies` minimal (test-only packages belong in `dev_dependencies`).
- Read port strictly from `Platform.environment['PORT'] ?? '8080'`.

## Required Verification

```bash
cd server && dart analyze --fatal-infos && dart test --reporter=expanded
```
