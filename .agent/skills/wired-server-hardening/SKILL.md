---
name: wired-server-hardening
description: >-
  Procedures for developing, security-auditing and resilience-testing the
  authoritative Dart Shelf WebSocket server in server/ ("The Wired"). Use when
  changing HTTP routes, middleware, CORS/security headers, WebSocket handlers,
  rate limits, per-IP caps, IP hashing or proxy-hop extraction, room
  lifecycle, reconnect timers, the chat filter, render.yaml, or the root
  Docker AOT build.
---

# Wired Server Development & Hardening (`server/`)

The invariants (identity binding, guards, input clamping, timer hygiene, zero raw IPs, headers, Docker contract) and the module map live in [`server/AGENTS.md`](../../../server/AGENTS.md). Every guard's limit and error code is in [security-checklist.md](./references/security-checklist.md). Read it before you change any limit.

## Procedures

### 1. Adding a WebSocket message or HTTP route
1. Add the message type to `GameMessage` in `go_engine` (see the `go-engine-dev` skill), not in the server.
2. Route it in `ws_handler.dart` after `joinRoom`, passing the socket-bound `connectedPlayerId`. Validate and clamp every payload field. Return a stable error code and never a stack trace.
3. New HTTP routes go in `server_app.dart` behind the existing middleware pipeline (rate limit, security headers, CORS).
4. Add an in-process test to `server/test/` (see the `monorepo-quality-gate` skill), and update `server/README.md` and `CODEBASE.md` §3.

### 2. Changing room lifecycle or timing
- Turn timing belongs to `go_engine`'s `RoomTurnController`. Commit engine results through `_game!.commit(...)`, which restarts the clock *before* `onState` broadcasts. Attach `turnStartedAt` (epoch ms) to `gameStateUpdate`.
- Pre-game host departure dissolves the room (`ROOM_CLOSED`). A mid-game disconnect opens the reconnect window (`RoomTurnController.defaultReconnectGrace`, 45 s) and calls `markDisconnected` / `markReconnected` / `markEliminated`; the controller owns the forfeit-or-purge rule (see `CODEBASE.md` §3.4.1), never the room. `GameRoom.close()` cancels every timer and must stay re-entrant: it sets `_closed` first and snapshots `_connections` before closing sinks.
- Every player-driven entry point calls `_touch()` so the 5-minute `sweepIdleRooms()` (2 h idle) never reaps a live room.

### 3. Changing a guard or limit
Change the constant, the matching row in [security-checklist.md](./references/security-checklist.md), and the test that covers it, all in one change.

## Validation

Run `bash .agent/skills/monorepo-quality-gate/scripts/verify_all.sh --package server`. When you touch `Dockerfile`, `.dockerignore` or `server/pubspec.yaml`, also run `docker build -t gohackme-server .` from the repo root.
