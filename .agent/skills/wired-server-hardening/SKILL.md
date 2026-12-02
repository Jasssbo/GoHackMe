---
name: wired-server-hardening
description: >-
  Guides development, security auditing, and resilience testing of the authoritative
  Dart Shelf WebSocket server in server/. Use when modifying HTTP routes, middleware,
  WebSocket handlers, rate limiting, room lifecycle, reconnect timers, LAN UDP
  discovery, or the root Docker AOT build.
---

# Wired Server Development & Hardening (`server/`)

The Dart Shelf server (`server/`) powers internet multiplayer ("The Wired") on Render.com.

Consult [security-checklist.md](./references/security-checklist.md) for active guard limits before modifying `bin/server.dart`, `http_middleware.dart`, `ws_handler.dart`, `room_manager.dart`, `game_room.dart`, or `geo_service.dart`.

## Server-Specific Procedures

### 1. Transport & Identity Guards
- **HTTP (`http_middleware.dart`, `bin/server.dart`)**: Keep security headers (`X-Content-Type-Options: nosniff`, `Cache-Control: no-store`, `Strict-Transport-Security`, empty `X-Powered-By`), periodic stale-IP eviction in `httpRateLimitMiddleware`, optional constant-time Bearer auth on `/stats` (`STATS_TOKEN`), and `extractIp()` in `geo_service.dart`.
- **WebSocket (`ws_handler.dart`)**: Preserve all connection/size/burst/chat/format/single-room guards and pass socket-bound `connectedPlayerId` (never `message.playerId`) into `GameRoom`. Keep `cleanup()` idempotent.

### 2. Room Lifecycle & Timer Sync (`game_room.dart`, `room_manager.dart`)
- **Pre-game host departure**: Dissolve the room immediately, notify guests with `ROOM_CLOSED`, and remove it from `RoomManager`.
- **Mid-game disconnect**: Open the 30-second reconnect window (`_reconnectTimers`), restore full `GameState` on rejoin, and cancel all timers on room reap.
- **Turn timer sync**: Reset `_turnTimer` / UTC `_turnStartedAt` *before* `_broadcastState()`, attach `turnStartedAt` (epoch ms) to `gameStateUpdate`, use `_psycheTurnTimeout` (5s) when `AttackType.psyche` is active, and auto-pass (`GameEngine.pass`) on timeout so AFK games resolve into `scoring`.
- **Host-only commands**: Gate `startGame` and `restoreGame` on verified host identity (`NOT_HOST` otherwise).

### 3. Zero-Data & Deployment
- Never add outbound IP geolocation HTTP calls or expose raw IPs / exact cities in `/rooms`.
- Keep test-only packages in `dev_dependencies` (root `Dockerfile` AOT-compiles `server/bin/server.dart`).

## Validation

```bash
cd server && dart analyze --fatal-infos && dart test --reporter=expanded
```

When touching `Dockerfile` or `server/pubspec.yaml`:

```bash
docker build -t gohackme-server .
```
