import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:shelf/shelf.dart';

import 'geo_service.dart';
import 'room_manager.dart';

/// Default per-IP HTTP rate limit (OWASP A04 — Resource Exhaustion).
/// Sized at 120 req/min so up to ~20 concurrent lobby browsers behind a shared
/// NAT/CGNAT IP (polling /rooms every 10 s) stay well under the threshold.
const kDefaultHttpRateLimit = 120;

/// Default sliding window for per-IP HTTP rate limiting.
const kDefaultHttpRateWindow = Duration(minutes: 1);

/// CORS middleware that accepts any origin.
///
/// The server is public-facing (Render.com) so requests arrive from any
/// network.  Security is enforced at the application layer (room codes,
/// input validation, rate limiting) — not at the HTTP origin level.
Middleware corsMiddleware() => (innerHandler) => (request) async {
      if (request.method == 'OPTIONS') {
        return Response.ok('', headers: _corsHeaders());
      }
      final response = await innerHandler(request);
      return response.change(headers: _corsHeaders());
    };

Map<String, String> _corsHeaders() => const {
      'Access-Control-Allow-Origin': '*',
      'Access-Control-Allow-Methods': 'GET, POST, OPTIONS',
      'Access-Control-Allow-Headers': 'Origin, Content-Type, Authorization',
    };

/// Security headers applied to every HTTP response.
///
/// These protect the JSON API endpoints (/health, /stats, /rooms) against
/// MIME-sniffing and caching of live game data by intermediate proxies.
Middleware securityHeadersMiddleware() => (innerHandler) => (request) async {
      final response = await innerHandler(request);
      return response.change(headers: {
        'X-Content-Type-Options': 'nosniff',
        'Cache-Control': 'no-store',
        // HSTS: instruct clients to always use HTTPS for the next year.
        'Strict-Transport-Security': 'max-age=31536000; includeSubDomains',
        // Remove stack fingerprint — no need to advertise the framework.
        'X-Powered-By': '',
      });
    };

/// Per-IP sliding-window rate limiter for HTTP endpoints (OWASP A04).
///
/// Allows up to [maxRequests] requests per [window] per unique IP address.
/// WebSocket upgrades are excluded (they have their own per-connection limits
/// in `ws_handler.dart`).
///
/// Periodically sweeps stale IP buckets so long-running deployments cannot
/// accumulate unbounded memory from one-off client IPs.
/// Maximum number of distinct IP buckets kept by [httpRateLimitMiddleware].
const kMaxTrackedIps = 4096;

Middleware httpRateLimitMiddleware({
  int maxRequests = kDefaultHttpRateLimit,
  Duration window = kDefaultHttpRateWindow,
  DateTime Function()? clock,
  int maxTrackedIps = kMaxTrackedIps,
  int? trustedProxyHops,
  bool? trustCloudflareHeaders,
  bool? trustProxy,
}) {
  final nowFn = clock ?? DateTime.now;
  final counters = <String, List<DateTime>>{};
  final rng = Random.secure();
  final ipHashKey = List<int>.generate(32, (_) => rng.nextInt(256));
  var requestCounter = 0;

  String hashIp(String raw) {
    final source = raw.isNotEmpty ? raw : 'unknown';
    return Hmac(sha256, ipHashKey)
        .convert(utf8.encode(source))
        .bytes
        .take(8)
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join();
  }

  void sweepExpired(DateTime now) {
    counters.removeWhere((_, timestamps) {
      timestamps.removeWhere((t) => now.difference(t) > window);
      return timestamps.isEmpty;
    });
  }

  return (innerHandler) => (request) async {
        // Only rate-limit non-WebSocket HTTP requests.
        if (request.headers['upgrade']?.toLowerCase() == 'websocket') {
          return innerHandler(request);
        }

        // Reuse the same proxy-aware IP extraction as ws_handler, then hash
        // with a process-ephemeral key so raw IPs are never retained in RAM.
        final connInfo = request.context['shelf.io.connection_info']
            as HttpConnectionInfo?;
        final rawIp = extractIp(
          request.headers,
          connInfo,
          trustedProxyHops: trustedProxyHops,
          trustCloudflareHeaders: trustCloudflareHeaders,
          trustProxy: trustProxy,
        );
        final ip = hashIp(rawIp);

        final now = nowFn();

        // Periodically purge stale IP entries from earlier windows.
        requestCounter++;
        if (requestCounter % 256 == 0) {
          sweepExpired(now);
        }

        final existing = counters[ip];
        if (existing != null) {
          existing.removeWhere((t) => now.difference(t) > window);
          if (existing.isEmpty) {
            counters.remove(ip);
          } else if (existing.length >= maxRequests) {
            return Response(
              429,
              body: '{"error":"RATE_LIMITED"}',
              headers: {
                'content-type': 'application/json',
                'Retry-After': '${window.inSeconds}',
              },
            );
          }
        }

        // Hard cap on tracked keys: sweep stale first, then evict the oldest
        // inserted bucket so spoofed/rotating IPs cannot grow memory unbounded.
        if (!counters.containsKey(ip) && counters.length >= maxTrackedIps) {
          sweepExpired(now);
          while (counters.length >= maxTrackedIps) {
            counters.remove(counters.keys.first);
          }
        }
        counters.putIfAbsent(ip, () => <DateTime>[]).add(now);
        return innerHandler(request);
      };
}

/// Builds the `GET /stats` handler.
///
/// If [statsToken] is non-empty (e.g. configured via `STATS_TOKEN` env var in
/// production), callers must present `Authorization: Bearer <statsToken>`.
/// When [statsToken] is null or empty, the endpoint stays open for local dev
/// and backward compatibility.
Handler buildStatsHandler(RoomManager roomManager, {String? statsToken}) {
  final token = statsToken?.trim();
  final requireAuth = token != null && token.isNotEmpty;

  return (Request request) {
    if (requireAuth) {
      final authHeader = request.headers['authorization'] ?? '';
      if (!_constantTimeEquals(authHeader, 'Bearer $token')) {
        return Response(
          401,
          body: '{"error":"UNAUTHORIZED"}',
          headers: {'content-type': 'application/json'},
        );
      }
    }

    return Response.ok(
      '{"activeRooms":${roomManager.activeRoomCount}}',
      headers: {'content-type': 'application/json'},
    );
  };
}

bool _constantTimeEquals(String a, String b) {
  if (a.length != b.length) return false;
  var diff = 0;
  for (var i = 0; i < a.length; i++) {
    diff |= a.codeUnitAt(i) ^ b.codeUnitAt(i);
  }
  return diff == 0;
}
