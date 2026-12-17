import 'dart:convert';

import 'package:go_engine/go_engine.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'saved_game_model.dart';

export 'saved_game_model.dart';

/// Web-compatible persistence for game snapshots backed by `SharedPreferences`
/// (browser `localStorage`) so `dart:io` is never imported on Web.
class SavedGameService {
  static const _prefsPrefix = 'saved_game_';
  static int _lastSaveMs = 0;

  /// Persists a new game snapshot and returns the [SavedGame] record.
  static Future<SavedGame> save({
    required GameState state,
    required int saverPlayerIndex,
    required String label,
  }) async {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final uniqueMs = nowMs > _lastSaveMs ? nowMs : _lastSaveMs + 1;
    _lastSaveMs = uniqueMs;
    final id = uniqueMs.toString();
    final saved = SavedGame(
      saveId: id,
      label: label,
      savedAt: DateTime.now().toUtc(),
      boardSize: state.board.size,
      playerCount: state.players.length,
      saverPlayerIndex: saverPlayerIndex,
      state: state,
    );
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('$_prefsPrefix$id', jsonEncode(saved.toJson()));
    return saved;
  }

  /// Returns all saved games sorted newest-first.
  static Future<List<SavedGame>> listSaves() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final saves = <SavedGame>[];
      for (final key in prefs.getKeys()) {
        if (!key.startsWith(_prefsPrefix)) continue;
        final raw = prefs.getString(key);
        if (raw == null) continue;
        try {
          saves.add(
            SavedGame.fromJson(jsonDecode(raw) as Map<String, dynamic>),
          );
        } catch (_) {
          // Corrupted save — skip silently.
        }
      }
      saves.sort((a, b) => b.savedAt.compareTo(a.savedAt));
      return saves;
    } catch (_) {
      return [];
    }
  }

  /// Deletes the save with the given [saveId]. Silent no-op if not found.
  static Future<void> delete(String saveId) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('$_prefsPrefix$saveId');
    } catch (_) {}
  }
}
