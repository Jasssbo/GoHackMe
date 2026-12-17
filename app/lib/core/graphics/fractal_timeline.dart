import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show VoidCallback, compute;
import 'package:flutter/scheduler.dart';
import 'package:go_engine/go_engine.dart';

/// Rolling window of board snapshots that feeds the time-dilated Menger
/// fractal backdrop ([MengerSpongeBackdrop]).
///
/// Purely cosmetic and strictly local: it only *reads* boards the client
/// already has (live snapshots or a local bot self-play replay) and never
/// feeds back into game logic, so every device may show a different replay
/// without any multiplayer synchronisation.
///
/// Encoding (see [toRgba]): one RGBA texel per intersection, one row per
/// snapshot (oldest first). `R = colorIndex(1..4) * 63`, `0` = empty.
class FractalTimeline {
  FractalTimeline({required this.boardSize, this.capacity = defaultCapacity})
      : assert(boardSize > 0),
        assert(capacity > 0);

  /// Kept short on purpose: per-pixel shader cost is independent of the
  /// window length; only upload size and memory scale with it.
  static const int defaultCapacity = 64;

  final int boardSize;
  final int capacity;
  final List<Uint8List> _frames = <Uint8List>[];

  int get frameCount => _frames.length;
  int get cells => boardSize * boardSize;

  /// Encodes [board] into one frame (0 = empty, 1..4 = player colour).
  Uint8List encode(Board board) {
    final out = Uint8List(cells);
    board.stones.forEach((pos, color) {
      if (pos.x >= 0 && pos.y >= 0 && pos.x < boardSize && pos.y < boardSize) {
        out[pos.y * boardSize + pos.x] = color.index + 1;
      }
    });
    return out;
  }

  /// Appends [board]; returns `true` if the window changed (consecutive
  /// identical snapshots are ignored, oldest frames are evicted).
  bool push(Board board) {
    if (board.size != boardSize) return false;
    return pushFrame(encode(board));
  }

  /// Appends an already-encoded frame (see [encode]).
  bool pushFrame(Uint8List frame) {
    if (frame.length != cells) return false;
    if (_frames.isNotEmpty && _equal(_frames.last, frame)) return false;
    _frames.add(frame);
    while (_frames.length > capacity) {
      _frames.removeAt(0);
    }
    return true;
  }

  /// Prepends replay frames (e.g. bot self-play) *before* any live frames,
  /// keeping the newest [capacity] frames overall.
  void seed(List<Uint8List> replay) {
    final valid = replay.where((f) => f.length == cells).toList();
    if (valid.isEmpty) return;
    final merged = <Uint8List>[...valid, ..._frames];
    _frames
      ..clear()
      ..addAll(merged.length > capacity
          ? merged.sublist(merged.length - capacity)
          : merged);
  }

  /// RGBA8888 pixels, width = [cells], height = [frameCount].
  Uint8List toRgba() {
    final out = Uint8List(cells * _frames.length * 4);
    var o = 0;
    for (final frame in _frames) {
      for (final v in frame) {
        out[o] = v * 63;
        out[o + 1] = 0;
        out[o + 2] = 0;
        out[o + 3] = 255;
        o += 4;
      }
    }
    return out;
  }

  static bool _equal(Uint8List a, Uint8List b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

/// Arguments for [generateSelfPlayFrames] (must be sendable to an isolate).
typedef SelfPlayArgs = ({int boardSize, int maxFrames, int seed});

/// Plays a quick local beginner-bot self-play game and returns encoded
/// frames (see [FractalTimeline.encode]). Top-level so it can run via
/// `compute()` (isolate on native, inline on web). Uses only `go_engine`.
List<Uint8List> generateSelfPlayFrames(SelfPlayArgs args) {
  final rng = math.Random(args.seed);
  final timeline = FractalTimeline(
    boardSize: args.boardSize,
    capacity: args.maxFrames,
  );
  var state = GameState.newGame(
    players: const [
      Player(id: 'fx_a', displayName: 'A'),
      Player(id: 'fx_b', displayName: 'B'),
    ],
    boardSize: args.boardSize,
  );
  timeline.push(state.board);

  // Bounded loop: passes don't add frames, so cap total turns as well.
  for (var turn = 0;
      turn < args.maxFrames * 3 && timeline.frameCount < args.maxFrames;
      turn++) {
    if (GameEngine.isGameOver(state)) break;
    final pid = state.currentPlayerId;
    final move = BotPlayer.pickMove(state, pid, BotDifficulty.beginner, rng: rng);
    ActionResult result = move == null
        ? GameEngine.pass(state, pid)
        : GameEngine.placeStone(state, pid, move);
    if (result is! ActionSuccess) result = GameEngine.pass(state, pid);
    if (result is! ActionSuccess) break;
    state = result.newState;
    timeline.push(state.board);
  }
  return List<Uint8List>.generate(
    timeline.frameCount,
    (i) => timeline._frames[i],
  );
}

/// Manages background self-play seeding and GPU [ui.Image] uploads for a
/// [FractalTimeline].
///
/// GPU uploads and isolate dispatch stay dormant until [activateGpu] is called
/// (e.g. once [MengerShaderLoader.load] resolves), so headless widget tests and
/// non-shader environments incur zero background isolates or texture uploads.
class FractalTimelineController {
  FractalTimelineController({
    required this.boardSize,
    required Board initialBoard,
    required this.onImageChanged,
    int capacity = FractalTimeline.defaultCapacity,
    int? seed,
  })  : _timeline = FractalTimeline(boardSize: boardSize, capacity: capacity),
        _seed = seed ?? math.Random().nextInt(1 << 30) {
    _timeline.push(initialBoard);
  }

  final int boardSize;
  final VoidCallback onImageChanged;
  final FractalTimeline _timeline;
  final int _seed;

  ui.Image? _image;
  bool _gpuActive = false;
  bool _selfPlayStarted = false;
  bool _disposed = false;
  int _uploadGen = 0;

  /// Latest decoded RGBA snapshot window (`width = boardSize * boardSize`,
  /// `height = frameCount`), or `null` before [activateGpu] completes.
  ui.Image? get image => _image;

  /// Enables GPU texture decoding and kicks off one background bot self-play
  /// replay via [compute] to populate the timeline window before live moves
  /// fill it.
  void activateGpu() {
    if (_disposed || _gpuActive) return;
    _gpuActive = true;
    _uploadCurrent();
    if (!_selfPlayStarted) {
      _selfPlayStarted = true;
      unawaited(_runSelfPlay());
    }
  }

  /// Appends [board] if it differs from the latest recorded frame, re-uploading
  /// the timeline image when GPU mode is active.
  void recordBoard(Board board) {
    if (_disposed) return;
    final changed = _timeline.push(board);
    if (changed && _gpuActive) {
      _uploadCurrent();
    }
  }

  Future<void> _runSelfPlay() async {
    try {
      final frames = await compute<SelfPlayArgs, List<Uint8List>>(
        generateSelfPlayFrames,
        (
          boardSize: boardSize,
          maxFrames: _timeline.capacity,
          seed: _seed,
        ),
      );
      if (_disposed || frames.isEmpty) return;
      _timeline.seed(frames);
      if (_gpuActive) {
        _uploadCurrent();
      }
    } catch (_) {
      // Purely decorative: silently keep live frames if isolate seeding fails.
    }
  }

  void _uploadCurrent() {
    if (_disposed || _timeline.frameCount == 0) return;
    final gen = ++_uploadGen;
    final rgba = _timeline.toRgba();
    final width = _timeline.cells;
    final height = _timeline.frameCount;
    try {
      ui.decodeImageFromPixels(
        rgba,
        width,
        height,
        ui.PixelFormat.rgba8888,
        (decoded) {
          if (_disposed || gen != _uploadGen) {
            decoded.dispose();
            return;
          }
          final previous = _image;
          _image = decoded;
          onImageChanged();
          if (previous != null) {
            SchedulerBinding.instance.addPostFrameCallback((_) {
              previous.dispose();
            });
          }
        },
      );
    } catch (_) {
      // Headless fallback safety.
    }
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _uploadGen++;
    final current = _image;
    _image = null;
    if (current != null) {
      current.dispose();
    }
  }
}
