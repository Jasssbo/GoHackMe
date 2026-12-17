import 'attack.dart';
import 'board.dart';
import 'player.dart';
import 'position.dart';
import 'stone_color.dart';

// ── Phase enum ────────────────────────────────────────────────────────────

enum GamePhase {
  /// Active player may optionally spend subnets on attacks, then places a
  /// stone or passes. After resolving, the turn advances.
  attack,

  /// Terminal phase: all players passed consecutively, a forfeit was
  /// resolved, or the game otherwise ended. Final scores are computed from
  /// this state.
  scoring,

  /// BACKDOOR hijack: the hijacker places a stone on behalf of the victim
  /// (using the victim's colour).  [currentPlayerIndex] points to the hijacker.
  /// The hijacker already placed their own stone during their normal turn.
  hijackedVictimPlacement,
}

// ── GameState ─────────────────────────────────────────────────────────────

/// The complete, serialisable state of one GoHackMe game.
///
/// All fields are immutable; mutations produce a new [GameState] via
/// [copyWith].
class GameState {
  // Board
  final Board board;

  /// Board hash history (oldest first) used for superko detection.
  ///
  /// Stores [Board.zobristHash] (a 62-bit Zobrist hash) after every completed
  /// placement.  Collision probability is ≈ 1/2^62 per comparison — negligible
  /// for any real game.  Hashes are never transmitted over the network; they
  /// stay on the authority device only.
  final List<int> boardHashes;

  // Players
  final List<Player> players;

  /// Index into [players] for the current active player.
  final int currentPlayerIndex;

  // Resources – keyed by [Player.id]
  final Map<String, int> subnets;
  final Map<String, int> captureCount;

  /// Number of PATCH shields stacked by each player.
  /// Each PATCH use increments by 1; each blocked attack decrements by 1.
  final Map<String, int> patchShields;

  /// Backdoor state: maps a victim player ID to the attacker who backdoored
  /// them.  Null means no active backdoor on that player.  At most one
  /// backdoor per victim at a time (no stacking).
  final Map<String, String?> backdoorBy;

  // Turn tracking
  final int turnNumber;
  final int consecutivePasses;
  final GamePhase phase;

  /// Active effects applied by the attack system.
  final List<ActiveEffect> activeEffects;

  /// Monotonically increasing sequence integer for packet ordering validation.
  final int sequenceId;

  /// Players who stayed offline past their reconnect grace and left the
  /// match for good. Their turns resolve instantly, they cannot be attacked,
  /// and (in 3–4 player games) their stones and subnets were purged.
  final Set<String> eliminatedPlayerIds;

  /// UTC deadline of the reconnect grace for each player who is currently
  /// offline. Clients use it to flicker that player's stones and show a
  /// countdown; the host eliminates the player when the deadline passes.
  final Map<String, DateTime> offlineUntil;

  GameState({
    required this.board,
    required List<int> boardHashes,
    required List<Player> players,
    required this.currentPlayerIndex,
    required Map<String, int> subnets,
    required Map<String, int> captureCount,
    required Map<String, int> patchShields,
    required Map<String, String?> backdoorBy,
    required this.turnNumber,
    required this.consecutivePasses,
    required this.phase,
    required List<ActiveEffect> activeEffects,
    this.sequenceId = 0,
    Set<String> eliminatedPlayerIds = const {},
    Map<String, DateTime> offlineUntil = const {},
  })  : eliminatedPlayerIds = Set<String>.unmodifiable(eliminatedPlayerIds),
        offlineUntil = Map<String, DateTime>.unmodifiable(offlineUntil),
        boardHashes = List<int>.unmodifiable(boardHashes),
        players = List<Player>.unmodifiable(players),
        subnets = Map<String, int>.unmodifiable(subnets),
        captureCount = Map<String, int>.unmodifiable(captureCount),
        patchShields = Map<String, int>.unmodifiable(patchShields),
        backdoorBy = Map<String, String?>.unmodifiable(backdoorBy),
        activeEffects = List<ActiveEffect>.unmodifiable(activeEffects);

  // ── Convenience getters ───────────────────────────────────────────────────

  Player get currentPlayer => players[currentPlayerIndex];

  String get currentPlayerId => currentPlayer.id;

  StoneColor currentPlayerColor(String playerId) {
    final idx = players.indexWhere((p) => p.id == playerId);
    if (idx < 0) return StoneColor.p1; // fallback: player not in this game
    return StoneColor.fromIndex(idx);
  }

  int subnetsOf(String playerId) => subnets[playerId] ?? 0;

  /// Whether [playerId] has been eliminated (see [eliminatedPlayerIds]).
  bool isEliminated(String playerId) => eliminatedPlayerIds.contains(playerId);

  /// UTC reconnect deadline of [playerId], or null while they are online.
  DateTime? offlineUntilOf(String playerId) => offlineUntil[playerId];
  int capturesOf(String playerId) => captureCount[playerId] ?? 0;

  bool hasEffect(String playerId, AttackType type, {DateTime? now}) {
    final effectiveNow = (now ?? DateTime.now()).toUtc();
    return activeEffects.any(
      (e) =>
          e.targetPlayerId == playerId &&
          e.type == type &&
          !e.isExpiredAt(effectiveNow),
    );
  }

  /// Returns true if any [AttackType.psyche] effect (optionally scoped to
  /// [playerId]) is currently active at [now].
  bool hasActivePsyche({String? playerId, DateTime? now}) {
    final effectiveNow = (now ?? DateTime.now()).toUtc();
    return activeEffects.any(
      (e) =>
          e.type == AttackType.psyche &&
          (playerId == null || e.targetPlayerId == playerId) &&
          !e.isExpiredAt(effectiveNow),
    );
  }

  /// Returns the latest UTC expiration timestamp among matching
  /// [AttackType.psyche] effects, or null if none carry [ActiveEffect.expiresAt].
  DateTime? psycheExpiresAt({String? playerId}) {
    DateTime? latest;
    for (final e in activeEffects) {
      if (e.type != AttackType.psyche) continue;
      if (playerId != null && e.targetPlayerId != playerId) continue;
      final exp = e.expiresAt;
      if (exp == null) continue;
      if (latest == null || exp.isAfter(latest)) {
        latest = exp;
      }
    }
    return latest;
  }

  // ── Factory: new game ─────────────────────────────────────────────────────

  factory GameState.newGame({
    required List<Player> players,
    required int boardSize,
    int initialSubnets = 0,
    bool withTerritoryHoles = true,
    Set<Position>? holes,
  }) {
    if (players.length < 2 || players.length > 4) {
      throw ArgumentError(
          'GoHackMe requires 2–4 players, got ${players.length}');
    }
    return GameState(
      board: Board(
        size: boardSize,
        holes: holes ??
            (withTerritoryHoles
                ? Board.standardTerritoryHoles(boardSize)
                : const {}),
      ),
      boardHashes: const [],
      players: players,
      currentPlayerIndex: 0,
      subnets: {for (final p in players) p.id: initialSubnets},
      captureCount: {for (final p in players) p.id: 0},
      patchShields: {for (final p in players) p.id: 0},
      backdoorBy: {for (final p in players) p.id: null},
      turnNumber: 1,
      consecutivePasses: 0,
      phase: GamePhase.attack,
      activeEffects: const [],
      sequenceId: 0,
    );
  }

  // ── copyWith ──────────────────────────────────────────────────────────────

  GameState copyWith({
    Board? board,
    List<int>? boardHashes,
    List<Player>? players,
    int? currentPlayerIndex,
    Map<String, int>? subnets,
    Map<String, int>? captureCount,
    Map<String, int>? patchShields,
    Map<String, String?>? backdoorBy,
    int? turnNumber,
    int? consecutivePasses,
    GamePhase? phase,
    List<ActiveEffect>? activeEffects,
    int? sequenceId,
    Set<String>? eliminatedPlayerIds,
    Map<String, DateTime>? offlineUntil,
  }) =>
      GameState(
        board: board ?? this.board,
        boardHashes: boardHashes ?? this.boardHashes,
        players: players ?? this.players,
        currentPlayerIndex: currentPlayerIndex ?? this.currentPlayerIndex,
        subnets: subnets ?? this.subnets,
        captureCount: captureCount ?? this.captureCount,
        patchShields: patchShields ?? this.patchShields,
        backdoorBy: backdoorBy ?? this.backdoorBy,
        turnNumber: turnNumber ?? this.turnNumber,
        consecutivePasses: consecutivePasses ?? this.consecutivePasses,
        phase: phase ?? this.phase,
        activeEffects: activeEffects ?? this.activeEffects,
        sequenceId: sequenceId ?? this.sequenceId,
        eliminatedPlayerIds: eliminatedPlayerIds ?? this.eliminatedPlayerIds,
        offlineUntil: offlineUntil ?? this.offlineUntil,
      );

  // ── JSON ──────────────────────────────────────────────────────────────────

  Map<String, dynamic> toJson() => {
        'board': {
          'size': board.size,
          'stones': board.stones.map(
            (pos, color) => MapEntry('${pos.x},${pos.y}', color.name),
          ),
          if (board.holes.isNotEmpty)
            'holes': [for (final h in board.holes) '${h.x},${h.y}'],
        },
        'players': players.map((p) => p.toJson()).toList(),
        'currentPlayerIndex': currentPlayerIndex,
        'subnets': subnets,
        'captureCount': captureCount,
        'patchShields': patchShields,
        'backdoorBy': backdoorBy,
        'phase': phase.name,
        'turnNumber': turnNumber,
        'consecutivePasses': consecutivePasses,
        'activeEffects': activeEffects.map((e) => e.toJson()).toList(),
        'sequenceId': sequenceId,
        // Optional (v0.6.0+): omitted when empty so older peers see no change.
        if (eliminatedPlayerIds.isNotEmpty)
          'eliminated': eliminatedPlayerIds.toList(),
        if (offlineUntil.isNotEmpty)
          'offlineUntil': offlineUntil.map(
            (id, at) => MapEntry(id, at.toUtc().millisecondsSinceEpoch),
          ),
      };

  factory GameState.fromJson(Map<String, dynamic> json) {
    final boardJson = json['board'] as Map<String, dynamic>;
    final boardSize = boardJson['size'] as int;
    if (boardSize < 1 || boardSize > 19) {
      throw FormatException('Invalid board size: $boardSize');
    }
    final holesRaw = boardJson['holes'] as List<dynamic>?;
    final holes = <Position>{};
    if (holesRaw != null) {
      if (holesRaw.length > 32) {
        throw FormatException('Too many holes: ${holesRaw.length}');
      }
      for (final raw in holesRaw) {
        if (raw is! String) {
          throw FormatException('Invalid hole coordinate: $raw');
        }
        final parts = raw.split(',');
        if (parts.length != 2) {
          throw FormatException('Invalid hole coordinate: $raw');
        }
        final hx = int.parse(parts[0]);
        final hy = int.parse(parts[1]);
        if (hx < 0 || hx >= boardSize || hy < 0 || hy >= boardSize) {
          throw FormatException('Hole out of bounds: ($hx,$hy) for size $boardSize');
        }
        holes.add(Position(hx, hy));
      }
    }

    final stonesRaw = boardJson['stones'] as Map<String, dynamic>;
    final stones = <Position, StoneColor>{};
    for (final entry in stonesRaw.entries) {
      final parts = entry.key.split(',');
      if (parts.length != 2) {
        throw FormatException('Invalid stone coordinate: ${entry.key}');
      }
      final x = int.parse(parts[0]);
      final y = int.parse(parts[1]);
      if (x < 0 || x >= boardSize || y < 0 || y >= boardSize) {
        throw FormatException('Stone out of bounds: ($x,$y) for size $boardSize');
      }
      final pos = Position(x, y);
      if (holes.contains(pos)) {
        throw FormatException('Stone overlaps territory hole at ($x,$y)');
      }
      stones[pos] = StoneColor.values.byName(entry.value as String);
    }

    final players = (json['players'] as List)
        .map((p) => Player.fromJson(p as Map<String, dynamic>))
        .toList();
    if (players.isEmpty) {
      throw const FormatException('GameState must have at least one player');
    }
    final currentPlayerIndex = json['currentPlayerIndex'] as int;
    if (currentPlayerIndex < 0 || currentPlayerIndex >= players.length) {
      throw FormatException(
        'Invalid currentPlayerIndex: $currentPlayerIndex for ${players.length} players',
      );
    }

    // Never trust client-supplied boardHashes on deserialization (Zobrist
    // history is authoritative in RAM only).
    return GameState(
      board: Board(size: boardSize, stones: stones, holes: holes),
      boardHashes: const <int>[],
      players: players,
      currentPlayerIndex: currentPlayerIndex,
      subnets: Map<String, int>.from(json['subnets'] as Map),
      captureCount: Map<String, int>.from(json['captureCount'] as Map),
      patchShields: Map<String, int>.from((json['patchShields'] as Map?) ?? {}),
      backdoorBy: (json['backdoorBy'] as Map?)?.map(
            (k, v) => MapEntry(k as String, v as String?),
          ) ??
          {},
      turnNumber: json['turnNumber'] as int? ?? 1,
      consecutivePasses: json['consecutivePasses'] as int? ?? 0,
      phase: GamePhase.values.byName(json['phase'] as String),
      activeEffects: (json['activeEffects'] as List)
          .map((e) => ActiveEffect.fromJson(e as Map<String, dynamic>))
          .toList(),
      sequenceId: json['sequenceId'] as int? ?? 0,
      eliminatedPlayerIds: _parseEliminated(json['eliminated'], players),
      offlineUntil: _parseOfflineUntil(json['offlineUntil'], players),
    );
  }

  /// Keeps only well-typed ids of players in this game; ignores anything else
  /// so a malformed optional field can never break deserialization.
  static Set<String> _parseEliminated(Object? raw, List<Player> players) {
    if (raw is! List) return const {};
    final ids = {for (final p in players) p.id};
    return {
      for (final id in raw)
        if (id is String && ids.contains(id)) id,
    };
  }

  static Map<String, DateTime> _parseOfflineUntil(
    Object? raw,
    List<Player> players,
  ) {
    if (raw is! Map) return const {};
    final ids = {for (final p in players) p.id};
    return {
      for (final e in raw.entries)
        if (e.key is String && ids.contains(e.key) && e.value is int)
          e.key as String: DateTime.fromMillisecondsSinceEpoch(
            e.value as int,
            isUtc: true,
          ),
    };
  }
}
