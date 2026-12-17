# Wired Server Security & Hardening Checklist

## Active Guard Parameters

| Guard | Location | Limit | Error / Status |
|---|---|---|---:|
| Concurrent WS connections | `ws_handler.dart` (`_kMaxConnections`) | `200` | `SERVER_FULL` + close |
| Per-IP WS connections | `ws_handler.dart` (`_kMaxConnectionsPerIp`) | `12` / ephemeral IP hash | `TOO_MANY_CONNECTIONS` + close |
| Per-IP room creation | `ws_handler.dart` (`_kMaxRoomsPerIp`) | `5` rooms / ephemeral IP hash | `TOO_MANY_ROOMS` |
| Active rooms cap | `room_manager.dart` (`_kDefaultMaxRooms`) | `50` rooms | `SERVER_FULL` + close |
| Inactive room reap | `room_manager.dart` (`_kRoomTimeout`, `_kSweepInterval`) | `2` hours idle, swept every `5` min | `GameRoom.close()` + evicted |
| WS message size | `ws_handler.dart` (`_kMaxMessageBytes`) | `65536` bytes (64 KB) | `MESSAGE_TOO_LARGE` + close |
| WS message burst | `ws_handler.dart` (`_kRateLimitPerSecond`) | `20` msg/s | `RATE_LIMITED` + close |
| WS chat flood & UGC filter | `ws_handler.dart` / `chat_filter.dart` | `100` msgs / 5 min + term mask | `CHAT_RATE_LIMITED` / `***` |
| Keep-alive liveness | `ws_handler.dart` (`_kPingInterval` / `_kMaxMissedPongs`) | 30 s × 2 missed pongs | Force close + cleanup |
| HTTP per-IP rate limit | `http_middleware.dart` (`kDefaultHttpRateLimit` / `kMaxTrackedIps`) | `120` req / 1 min, max `4096` IP buckets | HTTP `429` + `Retry-After: 60` |
| Proxy IP extraction | `geo_service.dart` (`extractIp`) | Direct-peer gate + right-to-left `TRUSTED_PROXY_HOPS` (`0` default; auto on `RENDER=true`) | Defeats XFF / CF header spoofing |
| `/stats` auth | `http_middleware.dart` (`buildStatsHandler`) | Optional `STATS_TOKEN` env var | HTTP `401` on mismatch |
| Player ID format | `ws_handler.dart` (`_kUuidPattern`) | Strict UUID v4 regex | `INVALID_PLAYER_ID_FORMAT` |
| Room ID format | `ws_handler.dart` (`_kRoomIdPattern`) | `^[A-Za-z0-9\-]{4,64}$` | `INVALID_ROOM_ID_FORMAT` |
| Single room per socket | `ws_handler.dart` | 1 `joinRoom` per WS | `ALREADY_CONNECTED` |
| Host-only `restoreGame` | `game_room.dart` (`restoreFromSave`) | Host identity + state bounds | `NOT_HOST` / `INVALID_RESTORE_STATE` |
| Identity binding | `ws_handler.dart` | Always uses `connectedPlayerId` | Prevents spoofing |
| Mid-game reconnect auth | `game_room.dart` (`_reconnectTokens`) | Per-player `Random.secure()` token | `INVALID_RECONNECT_TOKEN` |
| Reconnect grace | `room_turn_controller.dart` (`defaultReconnectGrace`) | `45` s, then forfeit (2 players) or purge (3–4) | `playerLeft` `TIMED_OUT`; rejoin → `PLAYER_ELIMINATED` |
| Zero raw IP logging | `server_support.dart` (`ephemeralIpKey`) | Per-boot `Random.secure()` HMAC-SHA256 | Never logs/stores plaintext IPs |
| Container privilege | `Dockerfile` (`USER gohackme`) | Non-root UID `10001` | Drops UID 0 in runtime image |
