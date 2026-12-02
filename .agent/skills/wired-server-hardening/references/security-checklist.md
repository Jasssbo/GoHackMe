# Wired Server Security & Hardening Checklist

## Active Guard Parameters

| Guard | Location | Limit | Error / Status |
|---|---|---|---:|
| Concurrent WS connections | `ws_handler.dart` (`_kMaxConnections`) | `200` | `SERVER_FULL` + close |
| Active rooms cap | `room_manager.dart` (`_kDefaultMaxRooms`) | `50` rooms | `SERVER_FULL` + close |
| Inactive room reap | `room_manager.dart` (`_kRoomTimeout`) | `2` hours | Room disposed & evicted |
| WS message size | `ws_handler.dart` (`_kMaxMessageBytes`) | `65536` bytes (64 KB) | `MESSAGE_TOO_LARGE` + close |
| WS message burst | `ws_handler.dart` (`_kRateLimitPerSecond`) | `20` msg/s | `RATE_LIMITED` + close |
| WS chat flood | `ws_handler.dart` (`kMaxChatMsgs`) | `100` msgs / 5 min | Rate-limit error |
| Keep-alive liveness | `ws_handler.dart` (`_kPingInterval` / `_kMaxMissedPongs`) | 30 s × 2 missed pongs | Force close + cleanup |
| HTTP per-IP rate limit | `http_middleware.dart` (`kDefaultHttpRateLimit`) | `120` req / 1 min | HTTP `429` + `Retry-After: 60` |
| `/stats` auth | `http_middleware.dart` (`buildStatsHandler`) | Optional `STATS_TOKEN` env var | HTTP `401` on mismatch |
| Player ID format | `ws_handler.dart` (`_kUuidPattern`) | Strict UUID v4 regex | `INVALID_PLAYER_ID_FORMAT` |
| Room ID format | `ws_handler.dart` (`_kRoomIdPattern`) | `^[A-Za-z0-9\-]{4,64}$` | `INVALID_ROOM_ID_FORMAT` |
| Single room per socket | `ws_handler.dart` | 1 `joinRoom` per WS | `ALREADY_CONNECTED` |
| Identity binding | `ws_handler.dart` | Always uses `connectedPlayerId` | Prevents spoofing |
