import 'dart:convert';
import 'dart:typed_data';

/// Splits a raw TCP byte stream into newline-delimited UTF-8 messages.
///
/// Framing happens on bytes, not decoded text: the `\n` byte (0x0A) never
/// occurs inside a multi-byte UTF-8 sequence, so a code point split across two
/// TCP chunks is reassembled before decoding instead of turning into U+FFFD.
class LanLineFramer {
  LanLineFramer({required this.maxLineBytes});

  /// Maximum size of a single message (complete or still pending). Exceeding
  /// it means the peer is hostile or broken and the connection must be dropped.
  final int maxLineBytes;

  final BytesBuilder _pending = BytesBuilder(copy: false);

  /// Appends [data] and returns every complete, non-blank line it finished.
  ///
  /// Returns null when a message exceeds [maxLineBytes]; the pending buffer is
  /// cleared and the caller must close the connection.
  List<String>? feed(List<int> data) {
    final bytes = data is Uint8List ? data : Uint8List.fromList(data);
    final lines = <String>[];
    var start = 0;
    for (var i = 0; i < bytes.length; i++) {
      if (bytes[i] != 0x0A) continue;
      if (_pending.length + (i - start) > maxLineBytes) {
        _pending.clear();
        return null;
      }
      final List<int> lineBytes;
      if (_pending.isEmpty) {
        lineBytes = Uint8List.sublistView(bytes, start, i);
      } else {
        _pending.add(Uint8List.sublistView(bytes, start, i));
        lineBytes = _pending.takeBytes();
      }
      final line = utf8.decode(lineBytes, allowMalformed: true);
      if (line.trim().isNotEmpty) lines.add(line);
      start = i + 1;
    }
    if (start < bytes.length) {
      if (_pending.length + (bytes.length - start) > maxLineBytes) {
        _pending.clear();
        return null;
      }
      // Copy: the socket may reuse its chunk buffer after this callback.
      _pending.add(Uint8List.fromList(Uint8List.sublistView(bytes, start)));
    }
    return lines;
  }

  /// Drops any partially received message.
  void clear() => _pending.clear();
}
