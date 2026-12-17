import 'position.dart';
import 'stone_color.dart';
import 'zobrist_table.dart';

/// An immutable Go board.
///
/// The board is a [size]×[size] grid where intersections may hold a stone
/// ([StoneColor]) or be empty (null).  All mutations return a new [Board].
class Board {
  final int size;

  /// Internal stone map.  Positions not present are empty.
  final Map<Position, StoneColor> _stones;

  /// Empty unplayable interior courtyard intersections (ponds / steam grates).
  /// They act identically to natural board edges for liberties, captures, and territory.
  final Set<Position> holes;

  /// Order-independent hash of [holes] so [hashCode] satisfies `==` in O(1) per move.
  final int _holesHash;

  /// Zobrist hash of the current board position.
  ///
  /// This is the XOR of [ZobristTable.valueFor] for every stone on the board.
  /// It is updated incrementally in [place] and [remove] — O(changed stones)
  /// rather than O(all stones) — so superko detection stays O(n) total for
  /// an n-move game rather than O(n²).
  final int zobristHash;

  Board({
    required this.size,
    Map<Position, StoneColor>? stones,
    Set<Position>? holes,
    int? zobristHash,
  })  : _stones = stones != null ? Map.unmodifiable(stones) : const {},
        holes = holes != null && holes.isNotEmpty
            ? Set.unmodifiable(holes)
            : const {},
        _holesHash = _computeHolesHash(holes ?? const {}),
        zobristHash = zobristHash ?? _computeZobrist(stones ?? const {});

  Board._internal({
    required this.size,
    required Map<Position, StoneColor> stones,
    required this.holes,
    required int holesHash,
    required this.zobristHash,
  })  : _stones = stones,
        _holesHash = holesHash;

  static int _computeHolesHash(Set<Position> holes) {
    if (holes.isEmpty) return 0;
    var h = holes.length * 1000003;
    for (final pos in holes) {
      h ^= pos.x * 73856093 ^ pos.y * 19349663;
    }
    return h;
  }

  /// Computes a Zobrist hash from a stones map (used only at construction
  /// time when no pre-computed value is available, e.g. after JSON decode).
  static int _computeZobrist(Map<Position, StoneColor> stones) {
    var h = 0;
    for (final entry in stones.entries) {
      h ^= ZobristTable.valueFor(entry.key.x, entry.key.y, entry.value);
    }
    return h;
  }

  // ── Territory courtyards (interior holes) ────────────────────────────────

  /// Standard 2×2 interior courtyard cutouts for supported Go board sizes.
  ///
  /// Places two diagonally symmetric 2×2 cutouts that interrupt the grid cleanly
  /// while leaving the perimeter alleys and central avenue/tengen completely open.
  static Set<Position> standardTerritoryHoles(int size) {
    final coords = switch (size) {
      9 => const [1, 6],
      13 => const [2, 9],
      19 => const [4, 13],
      _ => const <int>[],
    };
    if (coords.isEmpty) return const {};
    final result = <Position>{};
    for (final base in coords) {
      for (int dx = 0; dx < 2; dx++) {
        for (int dy = 0; dy < 2; dy++) {
          result.add(Position(base + dx, base + dy));
        }
      }
    }
    return Set.unmodifiable(result);
  }

  /// Computes the geometric `(x, y)` centroid of each orthogonally connected
  /// hole courtyard in [board], ordered deterministically.
  static List<({double x, double y})> courtyardCentersFor(Board board) {
    if (board.holes.isEmpty) return const [];
    final visited = <Position>{};
    final centers = <({double x, double y})>[];

    for (final seed in board.holes) {
      if (!visited.add(seed)) continue;
      final stack = <Position>[seed];
      var sumX = 0;
      var sumY = 0;
      var count = 0;

      while (stack.isNotEmpty) {
        final cur = stack.removeLast();
        sumX += cur.x;
        sumY += cur.y;
        count++;
        for (final nb in cur.rawNeighbors) {
          if (board.holes.contains(nb) && visited.add(nb)) {
            stack.add(nb);
          }
        }
      }
      centers.add((x: sumX / count, y: sumY / count));
    }

    centers.sort((a, b) {
      final cx = a.x.compareTo(b.x);
      return cx != 0 ? cx : a.y.compareTo(b.y);
    });
    return centers;
  }

  // ── Queries ───────────────────────────────────────────────────────────────

  /// Returns the stone at [pos], or null if the intersection is empty.
  StoneColor? at(Position pos) => _stones[pos];

  /// Returns true if [pos] is an unplayable interior courtyard cutout.
  bool isHole(Position pos) => holes.contains(pos);

  /// Returns true if [pos] lies inside the `[0..size-1]` grid coordinates
  /// (regardless of whether it is a hole).
  bool isWithinGrid(Position pos) =>
      pos.x >= 0 && pos.x < size && pos.y >= 0 && pos.y < size;

  /// Returns true if [pos] is a playable intersection (inside grid bounds and
  /// not an interior [holes] cutout).
  bool isInBounds(Position pos) => isWithinGrid(pos) && !holes.contains(pos);

  /// Returns playable in-bounds orthogonal neighbors of [pos].
  List<Position> neighborsOf(Position pos) =>
      pos.rawNeighbors.where(isInBounds).toList();

  /// Unmodifiable view of all stones currently on the board.
  Map<Position, StoneColor> get stones => _stones;

  // ── Mutations (return new Board) ──────────────────────────────────────────

  /// Returns a new board with [color] placed at [pos].
  /// Does NOT validate Go rules – use [GoRules.validatePlacement] first.
  Board place(Position pos, StoneColor color) {
    final next = Map<Position, StoneColor>.from(_stones)..[pos] = color;
    return Board._internal(
      size: size,
      stones: Map.unmodifiable(next),
      holes: holes,
      holesHash: _holesHash,
      zobristHash: zobristHash ^ ZobristTable.valueFor(pos.x, pos.y, color),
    );
  }

  /// Returns a new board with all [positions] removed.
  Board remove(Set<Position> positions) {
    var h = zobristHash;
    final next = Map<Position, StoneColor>.from(_stones);
    for (final pos in positions) {
      final color = _stones[pos];
      if (color != null) h ^= ZobristTable.valueFor(pos.x, pos.y, color);
      next.remove(pos);
    }
    return Board._internal(
      size: size,
      stones: Map.unmodifiable(next),
      holes: holes,
      holesHash: _holesHash,
      zobristHash: h,
    );
  }

  // ── Equality (needed for Ko detection) ───────────────────────────────────

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! Board || size != other.size) return false;
    if (holes.length != other.holes.length || !holes.containsAll(other.holes)) {
      return false;
    }
    if (_stones.length != other._stones.length) return false;
    for (final entry in _stones.entries) {
      if (other._stones[entry.key] != entry.value) return false;
    }
    return true;
  }

  /// Uses the pre-computed [zobristHash] and [_holesHash] so this is O(1)
  /// rather than O(stones).
  ///
  /// The Zobrist hash is maintained incrementally in [place] and [remove], so
  /// two boards with identical stone and hole layouts always produce the same
  /// value — satisfying the hashCode/== contract at a fraction of the cost.
  @override
  int get hashCode => Object.hash(size, zobristHash, _holesHash);

  @override
  String toString() =>
      'Board(${size}x$size, ${_stones.length} stones, ${holes.length} holes)';
}
