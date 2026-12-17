import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';

/// Web-compatible display-name history backed by `SharedPreferences`.
class NameHistoryService {
  static const _prefsHistoryKey = 'name_history';
  static const _prefsLastNameKey = 'display_name';
  static const _maxNames = 10;

  /// Returns all previously used display names (oldest first, deduplicated).
  static Future<List<String>> getNames() async {
    final seen = <String>{};
    final result = <String>[];

    void addUnique(String raw) {
      final trimmed = raw.trim();
      if (trimmed.isNotEmpty && seen.add(trimmed)) {
        result.add(trimmed);
      }
    }

    try {
      final prefs = await SharedPreferences.getInstance();
      final stored = prefs.getStringList(_prefsHistoryKey) ?? const [];
      for (final name in stored) {
        addUnique(name);
      }
      final last = prefs.getString(_prefsLastNameKey);
      if (last != null) addUnique(last);
    } catch (_) {
      // Non-critical – silently ignore preference read errors.
    }

    return result;
  }

  /// Adds [name] to the history (moving it to most-recent, capped at 10).
  static Future<void> addName(String name) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) return;

    final existing = await getNames();
    existing.remove(trimmed);
    existing.add(trimmed);
    final capped = existing.length > _maxNames
        ? existing.sublist(existing.length - _maxNames)
        : existing;

    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_prefsHistoryKey, capped);
    } catch (_) {
      // Non-critical – silently ignore preference write errors.
    }
  }

  /// Picks a random name from [names] (must be non-empty).
  static String pickRandomName(List<String> names, [Random? rng]) {
    if (names.isEmpty) {
      throw ArgumentError.value(names, 'names', 'must not be empty');
    }
    return names[(rng ?? Random()).nextInt(names.length)];
  }
}
