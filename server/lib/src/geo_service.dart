import 'dart:io';

/// Result of player location data.
///
/// [lat] and [lon] are the geographic coordinates of the player's self-reported
/// country with jitter offset, ensuring no external IP pings are made.
class GeoResult {
  final double lat;
  final double lon;
  final String country;

  const GeoResult({
    required this.lat,
    required this.lon,
    required this.country,
  });
}

/// Resolves the number of trusted reverse-proxy hops from environment variables.
///
/// Priority:
/// 1. `TRUSTED_PROXY_HOPS` (`0` disables all proxy header trust; `1` = single
///    reverse proxy such as Nginx/Caddy; `2` = CDN + load balancer).
/// 2. `TRUST_PROXY=1` (legacy alias for `1` hop).
/// 3. `RENDER=true` (automatically injected by Render.com — defaults to `2`
///    hops for Cloudflare edge + Render load balancer).
/// 4. `0` (safe zero-trust default for direct/self-hosted deployments).
int defaultTrustedProxyHops({Map<String, String>? env}) {
  final e = env ?? Platform.environment;
  final rawHops = e['TRUSTED_PROXY_HOPS']?.trim();
  if (rawHops != null && rawHops.isNotEmpty) {
    final parsed = int.tryParse(rawHops);
    return (parsed != null && parsed > 0) ? parsed : 0;
  }
  if (e['TRUST_PROXY']?.trim() == '1') return 1;
  if (e['RENDER']?.trim().toLowerCase() == 'true') return 2;
  return 0;
}

/// Whether Cloudflare edge headers (`CF-Connecting-IP`, `True-Client-IP`)
/// are trusted as overwritten at network ingress.
///
/// Enabled when `TRUST_CF_HEADER=1` or automatically on Render.com
/// (`RENDER=true`, whose ingress edge is Cloudflare), unless proxy trust was
/// explicitly disabled via `TRUSTED_PROXY_HOPS=0`.
bool defaultTrustCloudflareHeaders({Map<String, String>? env}) {
  final e = env ?? Platform.environment;
  final rawCf = e['TRUST_CF_HEADER']?.trim().toLowerCase();
  if (rawCf != null && rawCf.isNotEmpty) {
    return rawCf == '1' || rawCf == 'true';
  }
  if (e['RENDER']?.trim().toLowerCase() == 'true') {
    return defaultTrustedProxyHops(env: e) > 0;
  }
  return false;
}

/// Extracts the client IP address using hop-counted reverse-proxy rules.
///
/// Defense-in-depth guarantees:
/// 1. **Direct-peer gate:** If [conn] has a public routable remote IP, the
///    client connected directly to the server socket without going through a
///    local/internal reverse proxy — all HTTP forwarding headers are ignored.
/// 2. **Zero-trust default:** When effective [trustedProxyHops] is `0`, all
///    forwarding headers are ignored and the raw TCP peer address is returned.
/// 3. **Cloudflare edge headers (opt-in / Render auto-detect):** `CF-Connecting-IP`
///    and `True-Client-IP` are consulted only when [trustCloudflareHeaders] is
///    enabled, preventing header spoofing behind plain Nginx/Caddy proxies.
/// 4. **Right-to-left `X-Forwarded-For` walk:** Trailing internal load-balancer
///    IPs are stripped from the right, then at most `hops - 1` public proxy
///    egress IPs are stepped over from right to left. Any fake IPs prepended on
///    the left by the client are unreachable and ignored.
String extractIp(
  Map<String, String> headers,
  HttpConnectionInfo? conn, {
  int? trustedProxyHops,
  bool? trustCloudflareHeaders,
  bool? trustProxy,
}) {
  final rawPeer = conn?.remoteAddress.address ?? '';
  final peerIp = rawPeer.isEmpty ? '' : _stripIpv6MappedPrefix(rawPeer);

  // Never trust forwarded headers when the TCP peer itself is a public IP.
  if (peerIp.isNotEmpty && !_isInternalOrPrivateIp(peerIp)) {
    return peerIp;
  }

  final int hops;
  if (trustedProxyHops != null) {
    hops = trustedProxyHops;
  } else if (trustProxy != null) {
    hops = trustProxy ? 1 : 0;
  } else {
    hops = defaultTrustedProxyHops();
  }

  if (hops <= 0) {
    return peerIp;
  }

  final trustCf = trustCloudflareHeaders ??
      (trustProxy != null ? false : defaultTrustCloudflareHeaders());

  // 1. Verified Cloudflare edge headers (when behind Cloudflare / Render).
  if (trustCf) {
    for (final headerName in const ['cf-connecting-ip', 'true-client-ip']) {
      final raw = headers[headerName];
      if (raw != null && raw.isNotEmpty) {
        final candidate = _stripIpv6MappedPrefix(raw);
        if (_isPublicRoutableIp(candidate)) return candidate;
      }
    }
  }

  // 2. Right-to-left X-Forwarded-For traversal bounded by [hops].
  final forwarded = headers['x-forwarded-for'];
  if (forwarded != null && forwarded.isNotEmpty) {
    final parts =
        forwarded.split(',').map(_stripIpv6MappedPrefix).toList(growable: false);

    // Strip trailing internal/private load-balancer hops appended on the right.
    var rightIdx = parts.length - 1;
    while (rightIdx >= 0 && !_isPublicRoutableIp(parts[rightIdx])) {
      rightIdx--;
    }

    if (rightIdx >= 0) {
      var selected = parts[rightIdx];
      var remainingSteps = hops - 1;
      var idx = rightIdx - 1;
      while (remainingSteps > 0 && idx >= 0) {
        final candidate = parts[idx];
        if (!_isPublicRoutableIp(candidate)) break;
        selected = candidate;
        remainingSteps--;
        idx--;
      }
      return selected;
    }
  }

  // 3. Single-proxy X-Real-IP fallback (e.g. Nginx `proxy_set_header X-Real-IP`).
  final realIp = headers['x-real-ip'];
  if (realIp != null && realIp.isNotEmpty) {
    final candidate = _stripIpv6MappedPrefix(realIp);
    if (_isPublicRoutableIp(candidate)) return candidate;
  }

  return peerIp;
}

String _stripIpv6MappedPrefix(String raw) {
  final trimmed = raw.trim();
  if (trimmed.toLowerCase().startsWith('::ffff:')) {
    final v4 = trimmed.substring(7);
    if (InternetAddress.tryParse(v4)?.type == InternetAddressType.IPv4) {
      return v4;
    }
  }
  return trimmed;
}

bool _isValidIp(String ip) =>
    ip.isNotEmpty && InternetAddress.tryParse(ip) != null;

bool _isPublicRoutableIp(String ip) =>
    _isValidIp(ip) && !_isInternalOrPrivateIp(ip);

bool _isInternalOrPrivateIp(String ip) {
  if (!_isValidIp(ip)) return true;
  if (ip == '0.0.0.0' || ip == '::1' || ip == '::') return true;
  if (ip.startsWith('127.')) return true;
  if (ip.startsWith('10.')) return true;
  if (ip.startsWith('192.168.')) return true;
  if (ip.startsWith('169.254.')) return true; // RFC 3927 link-local

  // IPv6 ULA (fc00::/7) and link-local (fe80::/10).
  if (ip.contains(':')) {
    final lower = ip.toLowerCase();
    if (lower.startsWith('fc') || lower.startsWith('fd')) return true;
    if (lower.startsWith('fe8') ||
        lower.startsWith('fe9') ||
        lower.startsWith('fea') ||
        lower.startsWith('feb')) {
      return true;
    }
    return false;
  }

  final parts = ip.split('.');
  if (parts.length == 4) {
    final a = int.tryParse(parts[0]);
    final b = int.tryParse(parts[1]);
    if (a != null && b != null) {
      // RFC 1918: 172.16.0.0/12 (172.16.0.0 – 172.31.255.255)
      if (a == 172 && b >= 16 && b <= 31) return true;
      // RFC 6598: 100.64.0.0/10 shared/cloud mesh space (100.64.0.0 – 100.127.255.255)
      if (a == 100 && b >= 64 && b <= 127) return true;
    }
  }
  return false;
}
