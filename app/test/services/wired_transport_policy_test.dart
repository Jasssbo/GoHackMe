import 'package:flutter_test/flutter_test.dart';
import 'package:gohackme/services/wired_server_service.dart';

void main() {
  group('WiredServerService.isTransportAllowed', () {
    bool ok(String u) => WiredServerService.isTransportAllowed(Uri.parse(u));

    test('allows https hosts', () {
      expect(ok('https://example.onrender.com'), isTrue);
    });

    test('allows http only for localhost / 127.0.0.1', () {
      expect(ok('http://localhost:8080'), isTrue);
      expect(ok('http://127.0.0.1:8080'), isTrue);
    });

    test('rejects cleartext http on remote hosts and other schemes', () {
      expect(ok('http://example.com'), isFalse);
      expect(ok('ftp://localhost'), isFalse);
      expect(ok('example.com'), isFalse);
    });
  });
}
