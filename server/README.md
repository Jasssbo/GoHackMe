# `gohackme_server`

Authoritative Dart Shelf HTTP + WebSocket game server for GoHackMe's **The Wired** online multiplayer mode (plus LAN UDP auto-discovery beacon).

## Endpoints

| Route | Description |
|---|---|
| `GET /ws` | WebSocket game transport (`GameMessage` JSON frames) |
| `GET /health` | Health check (`{"status":"ok"}`) |
| `GET /rooms` | Open / reconnecting rooms list for the lobby browser |
| `GET /stats` | Active room count (requires `Authorization: Bearer <STATS_TOKEN>` when `STATS_TOKEN` is set) |

## Libraries

- Runtime: `shelf`, `shelf_router`, `shelf_web_socket`, `web_socket_channel`, `crypto`, `go_engine` (path dependency).
- Dev/Test: `http`, `lints`, `test`.

## Running & Testing

```bash
# Local development (listens on PORT or 8080)
dart pub get
dart run bin/server.dart

# Analyze & test
dart analyze --fatal-infos
dart test --reporter=expanded
```

For production deployment, build the multi-stage AOT container from the **repository root**:

```bash
docker build -t gohackme-server .
docker run -p 8080:8080 -e STATS_TOKEN=your-secret gohackme-server
```
