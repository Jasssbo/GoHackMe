import 'package:go_engine/go_engine.dart';

/// A game snapshot stored locally on the player's device.
class SavedGame {
  /// Unique identifier for this save file.
  final String saveId;

  /// Human-readable label shown in the resume list (e.g. "LAN – 3 players").
  final String label;

  /// ISO-8601 timestamp of when the game was saved.
  final DateTime savedAt;

  /// Board size (e.g. 9, 13, 19).
  final int boardSize;

  /// Number of players in the saved game.
  final int playerCount;

  /// 0-based index of the player slot that belongs to the saver.
  final int saverPlayerIndex;

  /// Full game state snapshot.
  final GameState state;

  /// Copy of every [Player] from the saved state (for display in the UI).
  List<Player> get players => state.players;

  /// Schema version tag for backwards-compatible state loading.
  final int version;

  const SavedGame({
    required this.saveId,
    required this.label,
    required this.savedAt,
    required this.boardSize,
    required this.playerCount,
    required this.saverPlayerIndex,
    required this.state,
    this.version = 1,
  });

  Map<String, dynamic> toJson() => {
        'version': version,
        'saveId': saveId,
        'label': label,
        'savedAt': savedAt.toUtc().toIso8601String(),
        'boardSize': boardSize,
        'playerCount': playerCount,
        'saverPlayerIndex': saverPlayerIndex,
        'state': state.toJson(),
      };

  factory SavedGame.fromJson(Map<String, dynamic> json) => SavedGame(
        version: json['version'] as int? ?? 1,
        saveId: json['saveId'] as String,
        label: json['label'] as String,
        savedAt: DateTime.parse(json['savedAt'] as String),
        boardSize: json['boardSize'] as int,
        playerCount: json['playerCount'] as int,
        saverPlayerIndex: json['saverPlayerIndex'] as int,
        state: GameState.fromJson(json['state'] as Map<String, dynamic>),
      );
}
