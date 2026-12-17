import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:gohackme/services/lan_line_framer.dart';

void main() {
  group('LanLineFramer', () {
    test('reassembles a multi-byte code point split across chunks', () {
      final framer = LanLineFramer(maxLineBytes: 1024);
      final bytes = utf8.encode('{"name":"Zoë 🐉"}\n');
      // Split inside the 4-byte emoji sequence.
      final cut = bytes.length - 3;
      expect(framer.feed(bytes.sublist(0, cut)), isEmpty);
      expect(framer.feed(bytes.sublist(cut)), ['{"name":"Zoë 🐉"}']);
    });

    test('emits several lines from one chunk and skips blank lines', () {
      final framer = LanLineFramer(maxLineBytes: 1024);
      expect(framer.feed(utf8.encode('a\n\n  \nb\nc')), ['a', 'b']);
      expect(framer.feed(utf8.encode('d\n')), ['cd']);
    });

    test('returns null when a pending or complete line exceeds the cap', () {
      final pending = LanLineFramer(maxLineBytes: 8);
      expect(pending.feed(utf8.encode('123456789')), isNull);

      final complete = LanLineFramer(maxLineBytes: 8);
      expect(complete.feed(utf8.encode('123456789\n')), isNull);

      final ok = LanLineFramer(maxLineBytes: 8);
      expect(ok.feed(utf8.encode('12345678\n')), ['12345678']);
    });

    test('clear drops a partial message', () {
      final framer = LanLineFramer(maxLineBytes: 64);
      framer.feed(utf8.encode('partial'));
      framer.clear();
      expect(framer.feed(utf8.encode('next\n')), ['next']);
    });
  });
}
