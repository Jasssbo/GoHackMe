/// Pure client-side display name validation for GoHackMe's AuthScreen.
///
/// Enforces length and control-character safety while still permitting
/// international scripts (e.g. Japanese/Chinese handles) with a non-blocking
/// monospace rendering warning.
class DisplayNameValidator {
  DisplayNameValidator._();

  static const int maxLength = 20;

  /// Matches any code-point beyond Latin Extended-B (U+024F) such as emojis
  /// or CJK glyphs that may fall back outside ShareTechMono.
  static final RegExp _nonLatinPattern = RegExp(r'[^\u0000-\u024F]');

  /// Matches ASCII control characters that could disrupt terminal formatting.
  static final RegExp _controlPattern = RegExp(r'[\x00-\x1F\x7F]');

  /// Returns a non-blocking warning while typing, or `null` if clean.
  static String? liveWarning(String raw) {
    if (raw.trim().length > maxLength) {
      return 'WARN: max $maxLength chars';
    }
    if (_nonLatinPattern.hasMatch(raw)) {
      return 'WARN: emoji / non-Latin chars detected — may not render correctly';
    }
    return null;
  }

  /// Validates [raw] on submit. Returns an error message if invalid, or `null`.
  static String? validate(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) {
      return 'ERR: handle cannot be empty';
    }
    if (trimmed.length > maxLength) {
      return 'ERR: handle too long (max $maxLength chars)';
    }
    if (_controlPattern.hasMatch(trimmed)) {
      return 'ERR: control characters are not permitted';
    }
    return null;
  }
}
