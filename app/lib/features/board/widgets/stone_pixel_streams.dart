import 'dart:math' as math;

import 'package:go_engine/go_engine.dart';

/// One "pixel" of a dissolving stone, in board units relative to the stone
/// centre. It rests in place until [delay], then streams away along the
/// shared wind direction with a gentle sway.
class StonePixel {
  /// Rest offset on the board plane and height above the tile.
  final double ox;
  final double oy;
  final double oz;

  /// Seconds after the stream starts before this pixel peels off.
  final double delay;

  /// Shade band of the stone this pixel came from: 0 skirt, 1 mid, 2 cap,
  /// 3 specular. The painter maps it to the stone style's colours.
  final int tone;

  /// Per-pixel speed multiplier and sway phase, so the stream is a ribbon
  /// rather than a rigid block.
  final double speed;
  final double phase;

  const StonePixel({
    required this.ox,
    required this.oy,
    required this.oz,
    required this.delay,
    required this.tone,
    required this.speed,
    required this.phase,
  });
}

/// A purged stone turning into pixels that stream off the board.
class StonePixelStream {
  final Position pos;
  final StoneColor color;
  final List<StonePixel> pixels;

  /// Edge length of one pixel in board units (the stone's grid cell).
  final double cell;

  /// Seconds since the stream was spawned; negative while waiting for its
  /// slot in the board-wide sweep.
  double age;

  StonePixelStream(this.pos, this.color, this.pixels, this.age, this.cell);

  /// Seconds a pixel spends flying before it has fully faded.
  static const flightSeconds = 1.25;

  bool get isFinished {
    var lastDelay = 0.0;
    for (final p in pixels) {
      if (p.delay > lastDelay) lastDelay = p.delay;
    }
    return age > lastDelay + flightSeconds;
  }
}

/// Where a pixel is at a given moment, plus its fade and size factors.
typedef PixelSample = ({
  double x,
  double y,
  double z,
  double alpha,
  double size,
});

/// Spawns, advances and samples [StonePixelStream]s for purged stones.
///
/// The whole purge reads as one event: stones start dissolving in a sweep
/// across the board, and within a stone the pixels peel off top-first along a
/// diagonal "unzip". Every pixel follows the same wind, so the pixels of a
/// stone stretch into a stream instead of exploding outwards.
class StonePixelStreamController {
  StonePixelStreamController({math.Random? random})
      : _rng = random ?? math.Random();

  final math.Random _rng;
  final List<StonePixelStream> streams = [];

  /// Upper bound on live pixels, so purging a huge group stays cheap on
  /// low-end devices: stones get a coarser pixel grid when there are many.
  static const maxPixels = 1600;

  /// Longest wait before the last stone of a purge starts dissolving.
  static const maxSweepSeconds = 0.6;

  /// Board-plane wind (unit vector) every pixel drifts along while rising.
  static const windX = 0.55;
  static const windY = -0.83;

  bool get isActive => streams.isNotEmpty;

  /// Splits the stones that disappeared between [before] and [after]:
  /// stones of a colour that is newly in [eliminatedColors] (and was not in
  /// [previouslyEliminated]) were purged; every other vanished stone was
  /// captured.
  static ({
    Map<Position, StoneColor> purged,
    Map<Position, StoneColor> captured,
  }) classifyRemovals(
    Board before,
    Board after, {
    required Set<StoneColor> eliminatedColors,
    required Set<StoneColor> previouslyEliminated,
  }) {
    final purged = <Position, StoneColor>{};
    final captured = <Position, StoneColor>{};
    for (final e in before.stones.entries) {
      if (after.stones.containsKey(e.key)) continue;
      final isPurge = eliminatedColors.contains(e.value) &&
          !previouslyEliminated.contains(e.value);
      (isPurge ? purged : captured)[e.key] = e.value;
    }
    return (purged: purged, captured: captured);
  }

  /// Starts streams for [purged] stones (position → colour).
  void spawn(Map<Position, StoneColor> purged) {
    if (purged.isEmpty) return;
    final grid = _gridFor(purged.length);
    final ordered = purged.keys.toList()
      ..sort((a, b) => (a.x + a.y).compareTo(b.x + b.y));
    final span = ordered.length <= 1 ? 1 : ordered.length - 1;
    for (var i = 0; i < ordered.length; i++) {
      final pos = ordered[i];
      final startIn = maxSweepSeconds * i / span;
      streams.add(StonePixelStream(
        pos,
        purged[pos]!,
        _buildPixels(grid),
        ordered.length == 1 ? 0.0 : -startIn,
        _radius * 2 / grid,
      ));
    }
  }

  /// Advances every stream by [dt] seconds and drops finished ones.
  void step(double dt) {
    for (var i = streams.length - 1; i >= 0; i--) {
      streams[i].age += dt;
      if (streams[i].isFinished) streams.removeAt(i);
    }
  }

  void clear() => streams.clear();

  /// Position, fade and size of [p] in [stream] right now, in board units
  /// relative to the stone centre (z is height above the tile). Null while
  /// the stream has not started yet or the pixel has faded out.
  static PixelSample? sample(StonePixelStream stream, StonePixel p) {
    if (stream.age < 0) return null;
    final t = stream.age - p.delay;
    if (t <= 0) {
      // Resting: a faint shiver so the stone visibly "breaks" into pixels.
      final shiver = 0.012 * math.sin(stream.age * 40 + p.phase * 6);
      return (x: p.ox + shiver, y: p.oy, z: p.oz, alpha: 1.0, size: 1.0);
    }
    final u = t / StonePixelStream.flightSeconds;
    if (u >= 1) return null;
    // Ease-in: pixels crumble slowly, then whoosh away.
    final travel = p.speed * (0.35 * u + 2.4 * u * u * u);
    final rise = p.speed * (0.25 * u + 1.9 * u * u);
    final sway = 0.18 * u * math.sin(u * 9 + p.phase * math.pi * 2);
    return (
      x: p.ox + windX * travel - windY * sway,
      y: p.oy + windY * travel + windX * sway,
      z: p.oz + rise,
      alpha: u < 0.55 ? 1.0 : 1.0 - (u - 0.55) / 0.45,
      size: 1.0 - 0.6 * u,
    );
  }

  /// Grid resolution per stone so the total stays under [maxPixels]
  /// (two layers of roughly grid² · π/4 cells each).
  static int _gridFor(int stoneCount) {
    for (final g in const [6, 5, 4, 3]) {
      if (stoneCount * g * g * 1.6 <= maxPixels) return g;
    }
    return 2;
  }

  static const _radius = 0.36;

  List<StonePixel> _buildPixels(int grid) {
    const radius = _radius;
    final cell = radius * 2 / grid;
    final pixels = <StonePixel>[];
    // Two layers: the skirt (low, dark) and the cap (high, bright).
    for (final layer in const [0, 1]) {
      final z = layer == 0 ? 0.08 : 0.2;
      for (var gx = 0; gx < grid; gx++) {
        for (var gy = 0; gy < grid; gy++) {
          final ox = -radius + cell * (gx + 0.5);
          final oy = -radius + cell * (gy + 0.5);
          final r = math.sqrt(ox * ox + oy * oy);
          if (r > radius) continue;
          // Peel along the wind: the upwind side goes last, the cap first.
          final along = (ox * windX + oy * windY) / radius; // -1..1
          final delay = 0.05 +
              0.32 * (1 - along) / 2 +
              (layer == 0 ? 0.12 : 0.0) +
              _rng.nextDouble() * 0.06;
          final tone = layer == 0
              ? (r > radius * 0.7 ? 0 : 1)
              : (ox < -cell * 0.5 && oy < -cell * 0.5 ? 3 : 2);
          pixels.add(StonePixel(
            ox: ox,
            oy: oy,
            oz: z,
            delay: delay,
            tone: tone,
            speed: 0.8 + _rng.nextDouble() * 0.5,
            phase: _rng.nextDouble(),
          ));
        }
      }
    }
    return pixels;
  }
}
