import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:go_engine/go_engine.dart';
import 'package:path_provider/path_provider.dart';

import 'saved_game_model.dart';

export 'saved_game_model.dart';

// ── SavedGameService ──────────────────────────────────────────────────────

/// Persists game snapshots as individual JSON files inside the app's support
/// directory (`saved_games/` sub-folder).  Each save is its own file named
/// `<saveId>.json` so they can be deleted independently.
class SavedGameService {
  static const _dirName = 'saved_games';
  static int _lastSaveMs = 0;

  /// Optional directory provider override for isolated unit tests.
  @visibleForTesting
  static Future<Directory> Function()? directoryOverride;

  static Future<Directory> _dir() async {
    if (directoryOverride != null) {
      final dir = await directoryOverride!();
      if (!await dir.exists()) await dir.create(recursive: true);
      return dir;
    }
    final base = await getApplicationSupportDirectory();
    final dir = Directory('${base.path}/$_dirName');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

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
    final dir = await _dir();
    final file = File('${dir.path}/$id.json');
    final tempFile = File('${dir.path}/$id.tmp');
    final jsonStr = jsonEncode(saved.toJson());

    // Atomic save file write: write to .tmp, flush to disk, then rename to .json
    await tempFile.writeAsString(jsonStr, flush: true);
    try {
      await tempFile.rename(file.path);
    } catch (_) {
      // Fallback for file systems that restrict cross-link atomic renames
      await tempFile.copy(file.path);
      if (await tempFile.exists()) await tempFile.delete();
    }
    return saved;
  }

  /// Returns all saved games sorted newest-first.
  static Future<List<SavedGame>> listSaves() async {
    try {
      final dir = await _dir();
      final files = dir.listSync().whereType<File>().toList();
      final saves = <SavedGame>[];
      for (final f in files) {
        if (!f.path.endsWith('.json')) continue;
        try {
          final raw = await f.readAsString();
          saves
              .add(SavedGame.fromJson(jsonDecode(raw) as Map<String, dynamic>));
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
      final dir = await _dir();
      final file = File('${dir.path}/$saveId.json');
      if (await file.exists()) await file.delete();
    } catch (_) {}
  }
}
