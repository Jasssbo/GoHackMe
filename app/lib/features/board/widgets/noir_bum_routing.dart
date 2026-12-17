import 'dart:math' as math;

import 'package:go_engine/go_engine.dart';

import 'board_environment_events.dart';
import 'noir_city_environment.dart';

/// Stone-aware pathfinding helpers for ambient Noir City steam bums.
class NoirBumRouting {
  NoirBumRouting._();

  static ({double bx, double by, Position? cell})? pickHangoutSpot({
    required NoirSteamVentAnchor vent,
    required Board board,
    required int boardSize,
    required Set<Position> claimedCells,
    required List<({double bx, double by})> claimedSpots,
    required math.Random rng,
  }) {
    if (vent.isInBoard) {
      final candidates = <({double bx, double by, Position cell})>[];
      for (int gx = 0; gx < boardSize; gx++) {
        for (int gy = 0; gy < boardSize; gy++) {
          final dx = gx - vent.bx;
          final dy = gy - vent.by;
          final onEdgeX = (dx.abs() - 1.5).abs() < 0.05 &&
              (dy.abs() - 0.5).abs() < 0.05;
          final onEdgeY = (dy.abs() - 1.5).abs() < 0.05 &&
              (dx.abs() - 0.5).abs() < 0.05;
          if (!onEdgeX && !onEdgeY) continue;
          final cell = Position(gx, gy);
          if (board.isHole(cell) || board.stones.containsKey(cell)) continue;
          if (claimedCells.contains(cell)) continue;
          final sbx = onEdgeX ? vent.bx + dx.sign * 1.20 : gx.toDouble();
          final sby = onEdgeY ? vent.by + dy.sign * 1.20 : gy.toDouble();
          candidates.add((bx: sbx, by: sby, cell: cell));
        }
      }
      if (candidates.isEmpty) return null;
      final chosen = candidates[rng.nextInt(candidates.length)];
      return (bx: chosen.bx, by: chosen.by, cell: chosen.cell);
    }

    final n1 = boardSize - 1.0;
    final spots = vent.bx < 0
        ? const [(-2.32, -1.20), (-1.20, -2.32), (-2.28, -1.95)]
        : [
            (n1 + 2.32, n1 + 1.20),
            (n1 + 1.20, n1 + 2.32),
            (n1 + 2.28, n1 + 1.95),
          ];
    final open = spots.where((pt) {
      return !claimedSpots.any(
        (s) => (s.bx - pt.$1).abs() < 0.25 && (s.by - pt.$2).abs() < 0.25,
      );
    }).toList(growable: false);
    if (open.isEmpty) return null;
    final chosen = open[rng.nextInt(open.length)];
    return (bx: chosen.$1, by: chosen.$2, cell: null);
  }

  static List<BoardPathPoint> buildEntryRoute({
    required NoirSteamVentAnchor vent,
    required ({double bx, double by, Position? cell}) spot,
    required Board board,
    required int boardSize,
    required NoirAlleyPortal portal,
    required math.Random rng,
  }) {
    final prefix = [
      BoardPathPoint(portal.behindBx, portal.behindBy, -0.30),
      BoardPathPoint(portal.rearCornerBx, portal.rearCornerBy, -0.30),
      BoardPathPoint(portal.streetEntryBx, portal.streetEntryBy, -0.30),
    ];
    if (!vent.isInBoard) {
      return [
        ...prefix,
        ...streetBypassPoints(
          portal.streetEntryBx,
          portal.streetEntryBy,
          spot.bx,
          spot.by,
          boardSize,
        ),
        BoardPathPoint(spot.bx, spot.by, -0.30),
      ];
    }
    final target = spot.cell!;
    final perimeter = nearestOpenPerimeterCell(
      board,
      boardSize,
      portal.streetEntryBx,
      portal.streetEntryBy,
    );
    final grid = dijkstraGridPath(board, boardSize, perimeter, target, rng);
    return [
      ...prefix,
      curbPointFor(perimeter, boardSize),
      for (final c in grid)
        BoardPathPoint(
          c.x.toDouble(),
          c.y.toDouble(),
          0.0,
          isVault: board.stones.containsKey(c),
        ),
      BoardPathPoint(spot.bx, spot.by, 0.0),
    ];
  }

  static List<BoardPathPoint> buildExitRoute({
    required NoirSteamVentAnchor vent,
    required Position? adjacentCell,
    required double spotBx,
    required double spotBy,
    required Board board,
    required int boardSize,
    required NoirAlleyPortal portal,
    required math.Random rng,
  }) {
    final suffix = [
      BoardPathPoint(portal.streetEntryBx, portal.streetEntryBy, -0.30),
      BoardPathPoint(portal.rearCornerBx, portal.rearCornerBy, -0.30),
      BoardPathPoint(portal.behindBx, portal.behindBy, -0.30),
    ];
    if (!vent.isInBoard || adjacentCell == null) {
      return [
        BoardPathPoint(spotBx, spotBy, -0.30),
        ...streetBypassPoints(
          spotBx,
          spotBy,
          portal.streetEntryBx,
          portal.streetEntryBy,
          boardSize,
        ),
        ...suffix,
      ];
    }
    final exitCell = nearestOpenPerimeterCell(
      board,
      boardSize,
      portal.streetEntryBx,
      portal.streetEntryBy,
    );
    final grid = dijkstraGridPath(board, boardSize, adjacentCell, exitCell, rng);
    return [
      BoardPathPoint(spotBx, spotBy, 0.0),
      for (final c in grid)
        BoardPathPoint(
          c.x.toDouble(),
          c.y.toDouble(),
          0.0,
          isVault: board.stones.containsKey(c),
        ),
      curbPointFor(exitCell, boardSize),
      ...suffix,
    ];
  }

  static List<BoardPathPoint> streetBypassPoints(
    double ax,
    double ay,
    double bx,
    double by,
    int boardSize,
  ) {
    final n1 = boardSize - 1.0;
    const minB = -0.75;
    final maxB = n1 + 0.75;
    var crossesPlaza = false;
    for (int i = 1; i <= 7; i++) {
      final f = i / 8.0;
      final px = ax + (bx - ax) * f;
      final py = ay + (by - ay) * f;
      if (px > minB && px < maxB && py > minB && py < maxB) {
        crossesPlaza = true;
        break;
      }
    }
    if (!crossesPlaza) return const [];
    final corners = [
      (-1.20, -1.20),
      (n1 + 1.20, -1.20),
      (n1 + 1.20, n1 + 1.20),
      (-1.20, n1 + 1.20),
    ];
    var best = corners.first;
    var bestCost = double.infinity;
    for (final c in corners) {
      final d = math.sqrt((c.$1 - ax) * (c.$1 - ax) + (c.$2 - ay) * (c.$2 - ay)) +
          math.sqrt((bx - c.$1) * (bx - c.$1) + (by - c.$2) * (by - c.$2));
      if (d < bestCost) {
        bestCost = d;
        best = c;
      }
    }
    return [BoardPathPoint(best.$1, best.$2, -0.30)];
  }

  static BoardPathPoint curbPointFor(Position cell, int boardSize) {
    final n1 = boardSize - 1;
    var ox = 0.0;
    var oy = 0.0;
    if (cell.x == 0) ox = -0.56;
    if (cell.x == n1) ox = 0.56;
    if (cell.y == 0) oy = -0.56;
    if (cell.y == n1) oy = 0.56;
    if (ox == 0.0 && oy == 0.0) oy = -0.56;
    return BoardPathPoint(cell.x + ox, cell.y + oy, -0.30);
  }

  static Position nearestOpenPerimeterCell(
    Board board,
    int n,
    double tx,
    double ty,
  ) {
    Position? best;
    var bestScore = double.infinity;
    for (int x = 0; x < n; x++) {
      for (int y = 0; y < n; y++) {
        if (x != 0 && x != n - 1 && y != 0 && y != n - 1) continue;
        final pos = Position(x, y);
        if (board.isHole(pos)) continue;
        final dx = x - tx;
        final dy = y - ty;
        final penalty = board.stones.containsKey(pos) ? 8.0 : 0.0;
        final score = dx * dx + dy * dy + penalty;
        if (score < bestScore) {
          bestScore = score;
          best = pos;
        }
      }
    }
    return best ?? const Position(0, 0);
  }

  static List<Position> dijkstraGridPath(
    Board board,
    int boardSize,
    Position start,
    Position goal,
    math.Random rng,
  ) {
    if (start == goal) return [start];
    final total = boardSize * boardSize;
    int idx(int x, int y) => y * boardSize + x;
    final dist = List<double>.filled(total, double.infinity);
    final prev = List<int>.filled(total, -1);
    final vis = List<bool>.filled(total, false);
    final jitter = List<double>.generate(
      total,
      (_) => rng.nextDouble() * 0.25,
      growable: false,
    );
    final sIdx = idx(start.x, start.y);
    final gIdx = idx(goal.x, goal.y);
    dist[sIdx] = 0.0;

    for (int iter = 0; iter < total; iter++) {
      int u = -1;
      var best = double.infinity;
      for (int i = 0; i < total; i++) {
        if (!vis[i] && dist[i] < best) {
          best = dist[i];
          u = i;
        }
      }
      if (u == -1 || u == gIdx) break;
      vis[u] = true;
      final ux = u % boardSize;
      final uy = u ~/ boardSize;
      for (int dx = -1; dx <= 1; dx++) {
        for (int dy = -1; dy <= 1; dy++) {
          if (dx == 0 && dy == 0) continue;
          final vx = ux + dx;
          final vy = uy + dy;
          if (vx < 0 || vx >= boardSize || vy < 0 || vy >= boardSize) continue;
          final cell = Position(vx, vy);
          if (board.isHole(cell)) continue;
          final isDiag = dx != 0 && dy != 0;
          if (isDiag) {
            final p1 = Position(ux + dx, uy);
            final p2 = Position(ux, uy + dy);
            if (board.isHole(p1) ||
                board.isHole(p2) ||
                board.stones.containsKey(p1) ||
                board.stones.containsKey(p2)) {
              continue;
            }
          }
          final v = idx(vx, vy);
          if (vis[v]) continue;
          final cost = (board.stones.containsKey(cell) ? 10.0 : 1.0) + jitter[v];
          final alt = dist[u] + (isDiag ? cost * math.sqrt2 : cost);
          if (alt < dist[v]) {
            dist[v] = alt;
            prev[v] = u;
          }
        }
      }
    }

    final path = <Position>[];
    var cur = gIdx;
    while (cur != -1) {
      path.add(Position(cur % boardSize, cur ~/ boardSize));
      if (cur == sIdx) break;
      cur = prev[cur];
    }
    if (path.isEmpty || path.last != start) return [start, goal];
    return path.reversed.toList(growable: false);
  }
}
