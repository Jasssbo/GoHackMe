import 'dart:convert';
import 'dart:math';

import 'package:crypto/crypto.dart';

/// Prints a UTC-timestamped, tagged server log line.
void serverLog(String tag, String msg) {
  final ts = DateTime.now().toUtc().toIso8601String();
  print('[$ts][$tag] $msg');
}

/// Generates a fresh 32-byte secret for [ephemeralIpKey]. Keep it in RAM only
/// (never persisted) so hashed identifiers cannot be reversed after restart.
List<int> newEphemeralSecret() {
  final rng = Random.secure();
  return List<int>.generate(32, (_) => rng.nextInt(256));
}

/// Computes a non-reversible, per-process ephemeral client identifier from a
/// raw IP address so raw IPs are never persisted in logs or long-lived maps.
String ephemeralIpKey(List<int> secretKey, String rawIp) {
  final source = rawIp.isNotEmpty ? rawIp : 'unknown';
  final mac = Hmac(sha256, secretKey).convert(utf8.encode(source));
  return mac.bytes
      .take(8)
      .map((b) => b.toRadixString(16).padLeft(2, '0'))
      .join();
}
