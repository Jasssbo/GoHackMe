import 'dart:convert';

import 'package:gohackme_server/gohackme_server.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

void main() {
  group('extractIp', () {
    test('prioritizes CF-Connecting-IP over X-Real-IP and X-Forwarded-For', () {
      final ip = extractIp({
        'cf-connecting-ip': '203.0.113.10',
        'x-real-ip': '198.51.100.2',
        'x-forwarded-for': '192.0.2.5, 10.0.0.1',
      }, null);
      expect(ip, '203.0.113.10');
    });

    test('falls back to X-Real-IP when CF-Connecting-IP is absent or private', () {
      final ip = extractIp({
        'cf-connecting-ip': '10.0.0.5',
        'x-real-ip': '198.51.100.42',
        'x-forwarded-for': '192.0.2.9',
      }, null);
      expect(ip, '198.51.100.42');
    });

    test('walks X-Forwarded-For left-to-right skipping private IPv4 and IPv6 ranges', () {
      final ip = extractIp({
        'x-forwarded-for':
            '127.0.0.1, 10.1.2.3, 172.16.5.4, 172.31.255.1, 192.168.1.5, fe80::1, fc00::1, 198.51.100.99, 203.0.113.5',
      }, null);
      expect(ip, '198.51.100.99');
    });

    test('does not misclassify public 172.x outside 172.16-31 as private', () {
      final ip = extractIp({'x-forwarded-for': '172.32.0.1'}, null);
      expect(ip, '172.32.0.1');
    });

    test('returns empty string when no public header or socket info is present', () {
      final ip = extractIp({'x-forwarded-for': '127.0.0.1, ::1'}, null);
      expect(ip, isEmpty);
    });
  });

  group('httpRateLimitMiddleware', () {
    test('enforces maxRequests per IP and returns 429 with Retry-After', () async {
      var now = DateTime.utc(2026, 7, 1, 12, 0, 0);
      final handler = const Pipeline()
          .addMiddleware(httpRateLimitMiddleware(
            maxRequests: 3,
            window: const Duration(seconds: 60),
            clock: () => now,
          ))
          .addHandler((_) => Response.ok('ok'));

      Request reqFor(String ip) => Request(
            'GET',
            Uri.parse('http://localhost/rooms'),
            headers: {'x-real-ip': ip},
          );

      // First 3 requests from IP A succeed.
      for (var i = 0; i < 3; i++) {
        final res = await handler(reqFor('203.0.113.1'));
        expect(res.statusCode, 200);
      }

      // 4th request within the same window is rate-limited (429).
      final blocked = await handler(reqFor('203.0.113.1'));
      expect(blocked.statusCode, 429);
      expect(blocked.headers['retry-after'], '60');
      expect(
        jsonDecode(await blocked.readAsString()),
        {'error': 'RATE_LIMITED'},
      );

      // Different IP B still has its own independent bucket.
      final otherIp = await handler(reqFor('203.0.113.2'));
      expect(otherIp.statusCode, 200);

      // Advancing clock past the 60s window resets IP A.
      now = now.add(const Duration(seconds: 61));
      final recovered = await handler(reqFor('203.0.113.1'));
      expect(recovered.statusCode, 200);
    });

    test('bypasses HTTP rate limit for WebSocket upgrade requests', () async {
      final handler = const Pipeline()
          .addMiddleware(httpRateLimitMiddleware(maxRequests: 1))
          .addHandler((_) => Response.ok('upgraded'));

      final wsReq = Request(
        'GET',
        Uri.parse('http://localhost/ws'),
        headers: {'upgrade': 'websocket', 'x-real-ip': '203.0.113.50'},
      );

      expect((await handler(wsReq)).statusCode, 200);
      expect((await handler(wsReq)).statusCode, 200);
    });
  });

  group('buildStatsHandler', () {
    test('returns activeRooms without auth when statsToken is not configured', () async {
      final mgr = RoomManager();
      final handler = buildStatsHandler(mgr);
      final res = await handler(Request('GET', Uri.parse('http://localhost/stats')));
      expect(res.statusCode, 200);
      expect(jsonDecode(await res.readAsString()), {'activeRooms': 0});
    });

    test('requires matching Bearer token when statsToken is configured', () async {
      final mgr = RoomManager();
      final handler = buildStatsHandler(mgr, statsToken: 'super-secret-token');

      final missing = await handler(Request('GET', Uri.parse('http://localhost/stats')));
      expect(missing.statusCode, 401);

      final wrong = await handler(Request(
        'GET',
        Uri.parse('http://localhost/stats'),
        headers: {'authorization': 'Bearer wrong-token'},
      ));
      expect(wrong.statusCode, 401);

      final valid = await handler(Request(
        'GET',
        Uri.parse('http://localhost/stats'),
        headers: {'authorization': 'Bearer super-secret-token'},
      ));
      expect(valid.statusCode, 200);
      expect(jsonDecode(await valid.readAsString()), {'activeRooms': 0});
    });
  });
}
