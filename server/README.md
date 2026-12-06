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

For production deployment, build the multi-stage AOT container from the **repository root** (runs as non-root user `gohackme`, UID `10001`, with ephemeral per-boot IP hashing and zero plaintext IP logging):

```bash
docker build -t gohackme-server .
docker run -p 8080:8080 -e STATS_TOKEN=your-secret gohackme-server
```

## Security Guards

- Global & per-IP limits: `200` concurrent WebSockets (`12` / IP), `50` active rooms (`5` / IP), `120` HTTP req/min per IP, `20` WS msg/s burst, `100` chat msgs / 5 min, `64 KB` max frame size.
- Zero plaintext IP logging: client IPs are hashed in RAM using a per-boot `Random.secure()` HMAC-SHA256 key strictly for rate limiting and anti-DoS caps.
- Host-only, bounds-validated `restoreGame` (`NOT_HOST`, `RESTORE_ALREADY_SEEDED`, `INVALID_RESTORE_STATE`) and socket-bound player identity on all actions.
- Server-side chat & display name UGC filtering (`lib/src/chat_filter.dart`).

## Reverse Proxy & Client IP Extraction

Client IP resolution (`lib/src/geo_service.dart`) enforces defense-in-depth so spoofed HTTP headers cannot bypass rate or capacity limits:

1. **Direct-peer gate:** If the TCP peer itself is a public routable IP, all forwarding headers are ignored regardless of configuration.
2. **Zero-trust default (`TRUSTED_PROXY_HOPS=0`):** Self-hosted/direct Docker deployments ignore `X-Forwarded-For`, `X-Real-IP`, and `CF-Connecting-IP` by default.
3. **Render.com auto-detection (`RENDER=true`) & Blueprint (`render.yaml`):** Render injects `RENDER=true` automatically, enabling 2-hop proxy resolution (Cloudflare edge → Render load balancer) and Cloudflare edge headers (`CF-Connecting-IP` / `True-Client-IP`) without manual setup. Use the root `render.yaml` Blueprint for reproducible deploys.
4. **Custom reverse proxies:**
   - Single Nginx / Caddy / Traefik: set `TRUSTED_PROXY_HOPS=1` (`X-Forwarded-For` is walked **right-to-left**, ignoring fake client-prepended entries, and `CF-Connecting-IP` remains untrusted).
   - Cloudflare → custom reverse proxy: set `TRUSTED_PROXY_HOPS=2` and `TRUST_CF_HEADER=1`.
5. **Bounded limiter memory:** `httpRateLimitMiddleware` caps tracked IP buckets at `4096`, sweeping expired entries and evicting oldest buckets when full.
