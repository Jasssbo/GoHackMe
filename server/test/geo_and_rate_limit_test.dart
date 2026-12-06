import 'dart:convert';
import 'dart:io';

import 'package:gohackme_server/gohackme_server.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

class _FakeConnectionInfo implements HttpConnectionInfo {
  @override
  final InternetAddress remoteAddress;

  @override
  int get remotePort => 54321;

  @override
  int get localPort => 8080;

  _FakeConnectionInfo(String ip) : remoteAddress = InternetAddress(ip);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  group('defaultTrustedProxyHops & defaultTrustCloudflareHeaders', () {
    test('defaults to zero-trust when no proxy or Render env vars are set', () {
      expect(defaultTrustedProxyHops(env: const {}), 0);
      expect(defaultTrustCloudflareHeaders(env: const {}), isFalse);
    });

    test('auto-detects Render platform (RENDER=true) with 2 hops + CF header',
        () {
      const renderEnv = {'RENDER': 'true'};
      expect(defaultTrustedProxyHops(env: renderEnv), 2);
      expect(defaultTrustCloudflareHeaders(env: renderEnv), isTrue);

      // Explicit TRUSTED_PROXY_HOPS=0 overrides even RENDER=true.
      const disabledEnv = {'RENDER': 'true', 'TRUSTED_PROXY_HOPS': '0'};
      expect(defaultTrustedProxyHops(env: disabledEnv), 0);
      expect(defaultTrustCloudflareHeaders(env: disabledEnv), isFalse);
    });

    test('honours explicit TRUSTED_PROXY_HOPS and legacy TRUST_PROXY=1', () {
      expect(defaultTrustedProxyHops(env: const {'TRUSTED_PROXY_HOPS': '1'}), 1);
      expect(
        defaultTrustCloudflareHeaders(env: const {'TRUSTED_PROXY_HOPS': '1'}),
        isFalse,
      );
      expect(
        defaultTrustCloudflareHeaders(
          env: const {'TRUSTED_PROXY_HOPS': '2', 'TRUST_CF_HEADER': '1'},
        ),
        isTrue,
      );
      expect(defaultTrustedProxyHops(env: const {'TRUST_PROXY': '1'}), 1);
    });
  });

  group('extractIp hop-counted & peer-gated extraction', () {
    test('ignores all forwarding headers by default (trustedProxyHops: 0)', () {
      final ip = extractIp(
        const {
          'cf-connecting-ip': '203.0.113.10',
          'true-client-ip': '203.0.113.11',
          'x-real-ip': '198.51.100.2',
          'x-forwarded-for': '192.0.2.5',
        },
        _FakeConnectionInfo('198.51.100.99'),
        trustedProxyHops: 0,
      );
      expect(ip, '198.51.100.99');
    });

    test(
        'defense-in-depth: ignores headers when direct TCP peer is public even if hops > 0',
        () {
      final ip = extractIp(
        const {
          'cf-connecting-ip': '203.0.113.10',
          'x-forwarded-for': '203.0.113.10',
        },
        _FakeConnectionInfo('198.51.100.77'),
        trustedProxyHops: 2,
        trustCloudflareHeaders: true,
      );
      expect(ip, '198.51.100.77');
    });

    test('single proxy (1 hop): walks XFF right-to-left defeating left-side spoofing',
        () {
      // Attacker sends fake XFF "1.1.1.1, 8.8.8.8"; Nginx appends real IP
      // "203.0.113.50" and connects over internal Docker network 172.18.0.2.
      final ip = extractIp(
        const {
          'cf-connecting-ip': '9.9.9.9', // must be ignored when trustCf is false!
          'x-forwarded-for': '1.1.1.1, 8.8.8.8, 203.0.113.50',
        },
        _FakeConnectionInfo('172.18.0.2'),
        trustedProxyHops: 1,
        trustCloudflareHeaders: false,
      );
      expect(ip, '203.0.113.50');
    });

    test('Render / CDN chain (2 hops): skips internal LB + 1 public edge hop from right',
        () {
      // Attacker sends "1.1.1.1"; Cloudflare appends real client "203.0.113.50";
      // Render LB sees Cloudflare egress "172.70.1.2" and appends internal "10.20.30.40".
      final ip = extractIp(
        const {
          'x-forwarded-for': '1.1.1.1, 203.0.113.50, 172.70.1.2, 10.20.30.40',
        },
        _FakeConnectionInfo('100.64.5.10'), // RFC 6598 cloud internal mesh
        trustedProxyHops: 2,
        trustCloudflareHeaders: false,
      );
      expect(ip, '203.0.113.50');
    });

    test('prioritizes CF-Connecting-IP / True-Client-IP when trustCloudflareHeaders is true',
        () {
      final cfIp = extractIp(
        const {
          'cf-connecting-ip': '203.0.113.10',
          'x-real-ip': '198.51.100.2',
          'x-forwarded-for': '192.0.2.5, 172.70.1.2',
        },
        _FakeConnectionInfo('10.0.0.5'),
        trustedProxyHops: 2,
        trustCloudflareHeaders: true,
      );
      expect(cfIp, '203.0.113.10');

      // Falls back to True-Client-IP when CF-Connecting-IP is absent/private.
      final trueClientIp = extractIp(
        const {
          'cf-connecting-ip': '10.0.0.5',
          'true-client-ip': '198.51.100.42',
        },
        _FakeConnectionInfo('::ffff:127.0.0.1'),
        trustedProxyHops: 2,
        trustCloudflareHeaders: true,
      );
      expect(trueClientIp, '198.51.100.42');
    });

    test('skips private IPv4/IPv6 ranges, normalizes ::ffff:, and rejects garbage',
        () {
      expect(
        extractIp(
          const {'x-forwarded-for': '::ffff:172.32.0.1'},
          null,
          trustedProxyHops: 1,
        ),
        '172.32.0.1',
      );

      expect(
        extractIp(
          const {
            'x-forwarded-for':
                '127.0.0.1, 10.1.2.3, 172.16.5.4, 172.31.255.1, 192.168.1.5, fe80::1, fc00::1',
            'x-real-ip': 'not-an-ip-address',
          },
          null,
          trustedProxyHops: 1,
        ),
        isEmpty,
      );
    });
  });

  group('httpRateLimitMiddleware', () {
    test('caps tracked IP buckets and cannot be bypassed by rotating headers',
        () async {
      final now = DateTime.utc(2026, 7, 1, 12);
      final untrusted = const Pipeline()
          .addMiddleware(httpRateLimitMiddleware(
            maxRequests: 2,
            clock: () => now,
            trustedProxyHops: 0,
          ))
          .addHandler((_) => Response.ok('ok'));
      Request spoof(String ip) => Request(
            'GET',
            Uri.parse('http://localhost/rooms'),
            headers: {'cf-connecting-ip': ip, 'x-forwarded-for': ip},
          );
      // Rotating spoofed headers all collapse into one bucket -> limited.
      expect((await untrusted(spoof('203.0.113.1'))).statusCode, 200);
      expect((await untrusted(spoof('203.0.113.2'))).statusCode, 200);
      expect((await untrusted(spoof('203.0.113.3'))).statusCode, 429);

      // Behind a 1-hop proxy, rotating fake leftmost XFF entries with the same
      // real rightmost client IP still hits the rate limit!
      final oneHop = const Pipeline()
          .addMiddleware(httpRateLimitMiddleware(
            maxRequests: 2,
            clock: () => now,
            trustedProxyHops: 1,
          ))
          .addHandler((_) => Response.ok('ok'));
      Request spoofLeftXff(String fakeIp) => Request(
            'GET',
            Uri.parse('http://localhost/rooms'),
            headers: {'x-forwarded-for': '$fakeIp, 203.0.113.88'},
          );
      expect((await oneHop(spoofLeftXff('1.1.1.1'))).statusCode, 200);
      expect((await oneHop(spoofLeftXff('2.2.2.2'))).statusCode, 200);
      expect((await oneHop(spoofLeftXff('3.3.3.3'))).statusCode, 429);

      // With distinct legitimate IPs, the map never exceeds maxTrackedIps.
      final capped = const Pipeline()
          .addMiddleware(httpRateLimitMiddleware(
            maxRequests: 2,
            clock: () => now,
            maxTrackedIps: 4,
            trustedProxyHops: 1,
          ))
          .addHandler((_) => Response.ok('ok'));
      for (var i = 0; i < 50; i++) {
        final req = Request(
          'GET',
          Uri.parse('http://localhost/rooms'),
          headers: {'x-forwarded-for': '203.0.113.${i + 1}'},
        );
        expect((await capped(req)).statusCode, 200);
      }
    });

    test('enforces maxRequests per IP and returns 429 with Retry-After', () async {
      var now = DateTime.utc(2026, 7, 1, 12, 0, 0);
      final handler = const Pipeline()
          .addMiddleware(httpRateLimitMiddleware(
            maxRequests: 3,
            window: const Duration(seconds: 60),
            clock: () => now,
            trustedProxyHops: 1,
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
          .addMiddleware(
            httpRateLimitMiddleware(maxRequests: 1, trustedProxyHops: 1),
          )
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
