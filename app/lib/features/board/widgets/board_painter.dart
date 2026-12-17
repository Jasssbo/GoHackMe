import 'dart:math' as math;
import 'dart:ui' show FragmentProgram, PointMode;
import 'dart:ui' as ui show Image;

import 'package:flutter/foundation.dart' show ValueListenable, setEquals;
import 'package:flutter/material.dart';
import 'package:go_engine/go_engine.dart';

import '../../../core/graphics/austerity_stipple_patterns.dart';
import '../../../core/graphics/graphics_settings_provider.dart';
import '../../../core/graphics/menger_sponge_backdrop.dart';
import '../../../core/graphics/world_map_config.dart';
import '../../../core/theme/xp_luna_theme.dart';
import 'board_environment_events.dart';
import 'board_scene_dynamics.dart';
import 'noir_city_environment.dart';
import 'noir_steam_bums.dart';
import 'stone_pixel_streams.dart';

part 'board_painter/board_geometry.dart';
part 'board_painter/board_nodes.dart';
part 'board_painter/board_pixel_streams.dart';

// ── Shared 3-D projection helpers ──────────────────────────────────────────

double compute3dScale(Size size, int boardSize, double elevation, double zoom) {
  final n = (boardSize - 1).toDouble();
  if (n <= 0) return zoom;
  final diag = n * math.sqrt2;
  final sinEl = math.sin(elevation).clamp(0.1, 1.0);
  final sx = size.width * 0.82 / diag;
  final sy = size.height * 0.82 / (diag * sinEl);
  return zoom * math.min(sx, sy);
}

Position? board3dHitTest(
  Offset tap,
  Size size,
  int boardSize,
  double azimuth,
  double elevation,
  double zoom, {
  bool isOrtho = false,
}) {
  return BoardCamera3D(
    size: size,
    boardSize: boardSize,
    azimuth: azimuth,
    elevation: elevation,
    zoom: zoom,
    isOrtho: isOrtho,
  ).hitTest(tap);
}

class _TeamShape {
  final int sides;
  final double outerScale;
  final List<double> cos;
  final List<double> sin;
  final List<double> faceNx;
  final List<double> faceNy;

  const _TeamShape._({
    required this.sides,
    required this.outerScale,
    required this.cos,
    required this.sin,
    required this.faceNx,
    required this.faceNy,
  });

  factory _TeamShape.build(int sides, double angleOffset, double outerScale) {
    final step = 2.0 * math.pi / sides;
    final cos = List<double>.generate(
      sides,
      (i) => math.cos(i * step + angleOffset),
      growable: false,
    );
    final sin = List<double>.generate(
      sides,
      (i) => math.sin(i * step + angleOffset),
      growable: false,
    );
    final faceNx = List<double>.generate(
      sides,
      (i) => math.cos((i + 0.5) * step + angleOffset),
      growable: false,
    );
    final faceNy = List<double>.generate(
      sides,
      (i) => math.sin((i + 0.5) * step + angleOffset),
      growable: false,
    );
    return _TeamShape._(
      sides: sides,
      outerScale: outerScale,
      cos: cos,
      sin: sin,
      faceNx: faceNx,
      faceNy: faceNy,
    );
  }
}

// ── BoardPainter ─────────────────────────────────────────────────────────────

/// 3D pixel-noir backstreet plaza Go board painter inspired by
/// *Tommy Gun Marionettes*, with extruded beveled octagonal 3D terminal pucks,
/// permanent same-color node links, and configurable retro graphics settings.
class BoardPainter extends CustomPainter {
  final Board board;
  final int boardSize;
  final Position? lastPlaced;
  final Position? hoveredPosition;
  final double starPulse;
  final double flickerAlpha;
  final GraphicsSettings graphics;

  /// When true (e.g. `PerformanceMode.powerSave`), rain and animated flicker
  /// are suppressed so the board settles cleanly at 0 FPS.
  final bool staticAtmosphere;

  final ValueListenable<double>? starPulseListenable;
  final ValueListenable<double>? activePulseListenable;
  final ValueListenable<double>? flickerAlphaListenable;
  final BoardSceneDynamics? dynamics;
  final NoirSteamBumsController? steamBums;
  final BoardEnvironmentEvent? environmentEvent;
  final ValueListenable<double>? environmentEventProgressListenable;
  final double environmentEventProgress;
  final bool shaderPostProcessActive;
  final FragmentProgram? mengerShaderProgram;

  /// Snapshot window (see `FractalTimeline.toRgba`) replayed with distance
  /// time-dilation on the Menger backdrop. Cosmetic, device-local only.
  final ui.Image? fractalTimelineImage;

  final StoneColor? activePlayerColor;
  final double activePulse;

  /// Colours of players who are offline inside their reconnect grace: their
  /// stones flicker and carry scanlines.
  final Set<StoneColor> offlineColors;

  final double azimuth;
  final double elevation;
  final double zoom;
  final Map<Position, StoneColor>? scoringTerritory;

  BoardPainter({
    super.repaint,
    required this.board,
    required this.boardSize,
    this.lastPlaced,
    this.hoveredPosition,
    this.starPulse = 0.5,
    this.flickerAlpha = 0.0,
    this.graphics = const GraphicsSettings(),
    this.staticAtmosphere = false,
    this.starPulseListenable,
    this.activePulseListenable,
    this.flickerAlphaListenable,
    this.dynamics,
    this.steamBums,
    this.environmentEvent,
    this.environmentEventProgressListenable,
    this.environmentEventProgress = 0.0,
    this.shaderPostProcessActive = false,
    this.mengerShaderProgram,
    this.fractalTimelineImage,
    this.activePlayerColor,
    this.activePulse = 0.5,
    this.offlineColors = const {},
    this.azimuth = 0.64,
    this.elevation = 0.56,
    this.zoom = 0.88,
    this.scoringTerritory,
  });

  double get _effectiveSimTime =>
      staticAtmosphere ? 0.0 : (dynamics?.simTime ?? 0.0);
  double get _effectiveStarTriangle {
    if (!staticAtmosphere && dynamics != null) {
      return dynamics!.starPulseTriangle;
    }
    final phase = starPulseListenable?.value ?? starPulse;
    return 1.0 - (phase * 2.0 - 1.0).abs();
  }

  double get _effectiveActivePulse {
    if (!staticAtmosphere && dynamics != null) {
      return dynamics!.activeTurnPulse;
    }
    return activePulseListenable?.value ?? activePulse;
  }

  double get _effectiveFlickerAlpha =>
      flickerAlphaListenable?.value ?? flickerAlpha;
  double get _effectiveEnvEventProgress =>
      environmentEventProgressListenable?.value ?? environmentEventProgress;

  late BoardCamera3D _cam;
  late WorldMapConfig _worldMap;
  var _isIso = false;
  var _cosAz = 0.0;
  var _sinAz = 0.0;
  var _sinEl = 0.0;
  var _s = 0.0;
  var _boardCx = 0.0;

  // ── Precomputed per-team polygon geometry (zero cross-frame allocations) ──
  static final Map<StoneColor, _TeamShape> _teamShapes = {
    StoneColor.p1: _TeamShape.build(4, 0.0, 0.42),
    StoneColor.p2: _TeamShape.build(6, math.pi / 6, 0.39),
    StoneColor.p3: _TeamShape.build(10, math.pi / 10, 0.37),
    StoneColor.p4: _TeamShape.build(4, math.pi / 4, 0.43),
  };
  static final List<Offset> _botPts = List<Offset>.filled(10, Offset.zero);
  static final List<Offset> _rimPts = List<Offset>.filled(10, Offset.zero);
  static final List<Offset> _capPts = List<Offset>.filled(10, Offset.zero);

  static final Path _quadPathBuffer = Path();
  static final Path _capPathBuffer = Path();
  static final Path _diamondPathBuffer = Path();

  static final Paint _fillPaint = Paint()..style = PaintingStyle.fill;
  static final Paint _strokePaint = Paint()..style = PaintingStyle.stroke;
  static final Paint _buttStrokePaint = Paint()
    ..style = PaintingStyle.stroke
    ..strokeCap = StrokeCap.butt;

  static int _cachedCoordBoardSize = -1;
  static int _cachedCoordFontBucket = -1;
  static ColorBitDepth? _cachedCoordBitDepth;
  static bool? _cachedCoordIsIso;
  static List<TextPainter> _cachedColLabels = const [];
  static List<TextPainter> _cachedRowLabels = const [];

  static Size _cachedDitherSize = Size.zero;
  static double _cachedDitherSnap = -1;
  static List<Offset> _cachedDitherPoints = const [];
  static final Paint _ditherPointPaint = Paint()..style = PaintingStyle.stroke;

  static final Map<int, Set<Position>> _starSetCache = {
    9: {
      const Position(2, 2),
      const Position(6, 2),
      const Position(4, 4),
      const Position(2, 6),
      const Position(6, 6),
    },
    13: {
      for (final x in const [3, 6, 9])
        for (final y in const [3, 6, 9]) Position(x, y),
    },
    19: {
      for (final x in const [3, 9, 15])
        for (final y in const [3, 9, 15]) Position(x, y),
    },
  };

  Color _q(Color c) => (shaderPostProcessActive &&
          graphics.showDither &&
          graphics.bitDepth.levels > 1)
      ? c
      : quantizeColor(c, graphics.bitDepth);

  Offset _proj(double bx, double by, double y) => _cam.project(
        bx,
        by,
        y,
        snap: 1.0,
      );

  double _depthOf(double bx, double by) => _cam.depthOf(bx, by);

  double _scaleAt(double bx, double by, double y) => _cam.scaleAt(bx, by, y);

  double _elev(double x, double y) => (staticAtmosphere || dynamics == null)
      ? 0.0
      : dynamics!.nodeElevation(x, y);

  Path _quad(Offset a, Offset b, Offset c, Offset d) {
    _quadPathBuffer.reset();
    _quadPathBuffer.moveTo(a.dx, a.dy);
    _quadPathBuffer.lineTo(b.dx, b.dy);
    _quadPathBuffer.lineTo(c.dx, c.dy);
    _quadPathBuffer.lineTo(d.dx, d.dy);
    _quadPathBuffer.close();
    return _quadPathBuffer;
  }

  @override
  void paint(Canvas canvas, Size size) {
    _isIso = graphics.worldStyle == BoardWorldStyle.austerityIso;
    _worldMap = WorldMapRegistry.forStyle(graphics.worldStyle);
    const aa = true;
    _fillPaint.isAntiAlias = aa;
    _strokePaint.isAntiAlias = aa;
    _buttStrokePaint.isAntiAlias = aa;
    NoirCityEnvironment.setAntiAlias(aa);

    _cosAz = math.cos(azimuth);
    _sinAz = math.sin(azimuth);
    _sinEl = math.sin(elevation).clamp(0.1, 1.0);
    _boardCx = (boardSize - 1) / 2.0;
    _cam = BoardCamera3D(
      size: size,
      boardSize: boardSize,
      azimuth: azimuth,
      elevation: elevation,
      zoom: zoom,
      isOrtho: _isIso,
    );
    _s = _cam.scaleAt(_boardCx, _boardCx, 0.0);

    final starTri = _effectiveStarTriangle;
    final simTime = _effectiveSimTime;
    final activeEvent = (!_isIso && graphics.showCity && !staticAtmosphere)
        ? environmentEvent
        : null;
    final envProgress = _effectiveEnvEventProgress;
    final doorAmounts = activeEvent != null
        ? activeEvent.doorOpenAmountsAt(envProgress)
        : const <String, double>{};

    final quantizePalette = !shaderPostProcessActive || !graphics.showDither;

    if (graphics.showFractal) {
      MengerSpongeBackdrop.paint(
        canvas,
        size,
        program: mengerShaderProgram,
        cam: _cam,
        boardSize: boardSize,
        graphics: graphics,
        worldMap: _worldMap,
        simTime: simTime,
        staticAtmosphere: staticAtmosphere,
        quantizePalette: quantizePalette,
        timelineImage: fractalTimelineImage,
        timelineClock: staticAtmosphere ? -1.0 : (dynamics?.simTime ?? -1.0),
      );
    }

    if (_isIso) {
      NoirCityEnvironment.paintAusterityBackdrop(
        canvas,
        size,
        bitDepth: graphics.bitDepth,
        paintFill: !graphics.showFractal,
      );
    } else {
      NoirCityEnvironment.paintBackdrop(
        canvas,
        size,
        boardSize: boardSize,
        proj: _proj,
        bitDepth: graphics.bitDepth,
        showStreetApron: graphics.showCity,
        paintSky: !graphics.showFractal,
      );
    }

    _drawOuterBasinFloor(canvas);

    final queue = <DrawQueueItem>[];
    final courtyardCenters = Board.courtyardCentersFor(board);

    if (_isIso) {
      NoirCourtyardQueue.queueAusterityCourtyards(
        queue,
        canvas,
        cam: _cam,
        boardSize: boardSize,
        simTime: simTime,
        staticMode: staticAtmosphere,
        bitDepth: graphics.bitDepth,
        quantizePalette: quantizePalette,
        showDither: graphics.showDither,
        centers: courtyardCenters,
      );
    } else if (graphics.showCity) {
      NoirWorldQueue.queueNoirWorld(
        queue,
        canvas,
        cam: _cam,
        boardSize: boardSize,
        pulse: starTri,
        simTime: simTime,
        staticMode: staticAtmosphere,
        showRain: graphics.showRain,
        bitDepth: graphics.bitDepth,
        quantizePalette: quantizePalette,
        includePerimeterGrates: courtyardCenters.isEmpty,
        doorOpenAmounts: doorAmounts,
      );
    }
    if (graphics.showRain &&
        !staticAtmosphere &&
        (_isIso || !graphics.showCity)) {
      NoirWorldQueue.queue3dRain(
        queue,
        canvas,
        cam: _cam,
        boardSize: boardSize,
        simTime: simTime,
        staticMode: staticAtmosphere,
        bitDepth: graphics.bitDepth,
        quantizePalette: quantizePalette,
        isIso: _isIso,
      );
    }

    _queueBoardGeometry(queue, canvas);
    if (!_isIso) {
      NoirCourtyardQueue.queueInBoardSteamGrates(
        queue,
        canvas,
        cam: _cam,
        centers: courtyardCenters,
        simTime: simTime,
        staticMode: staticAtmosphere,
        bitDepth: graphics.bitDepth,
        quantizePalette: quantizePalette,
      );
    }
    _queueNodeConnections(queue, canvas);
    _queueNetworkNodes(queue, canvas);
    _queueHubRingsAndDissolves(queue, canvas);
    _queueScoringOverlay(queue, canvas);
    _queueCoordLabels(queue, canvas);
    _queueStonesAndEvents(queue, canvas, activeEvent, envProgress);
    _queuePixelStreams(queue, canvas);

    queue.sort((a, b) => b.z.compareTo(a.z));
    for (final item in queue) {
      item.draw();
    }

    if (!shaderPostProcessActive) {
      _drawRetroPostProcess(canvas, size);
    }
  }

  static const _thickness = 0.30;
  static const _plazaMargin = 0.48;

  Color _traceColor() => _isIso
      ? _q(const Color(0xFF000000)).withValues(alpha: 0.36)
      // Dark grid traces on the light-grey city plaza.
      : _q(const Color(0xFF1A1E28)).withValues(alpha: 0.55);

  double get _traceStrokeW => _isIso ? 1.0 : 1.15;

  void _drawRetroPostProcess(Canvas canvas, Size size) {
    // Ordered Bayer-like stipple dither overlay when enabled (cached point grid).
    if (graphics.showDither) {
      const snap = 1.0;
      if (_cachedDitherSize != size || _cachedDitherSnap != snap) {
        _cachedDitherSize = size;
        _cachedDitherSnap = snap;
        final step = math.max(6.0, 4.0 * snap);
        final pts = <Offset>[];
        for (double y = 0; y < size.height; y += step) {
          for (double x = 0; x < size.width; x += step) {
            pts.add(Offset(x, y));
            pts.add(Offset(x + step * 0.5, y + step * 0.5));
          }
        }
        _cachedDitherPoints = pts;
      }
      final alpha = graphics.bitDepth == ColorBitDepth.bit2
          ? 0.20
          : graphics.bitDepth == ColorBitDepth.bit6
              ? 0.14
              : 0.08;
      _ditherPointPaint
        ..color = const Color(0xFF000000).withValues(alpha: alpha)
        ..strokeWidth = snap;
      canvas.drawPoints(
          PointMode.points, _cachedDitherPoints, _ditherPointPaint);
    }

    if (graphics.showScanlines && !staticAtmosphere) {
      _fillPaint.color = const Color(0xFF000000).withValues(alpha: 0.08);
      for (double y = 0; y < size.height; y += 3.0) {
        canvas.drawRect(Rect.fromLTWH(0, y, size.width, 1.0), _fillPaint);
      }
    }

    if (!graphics.showGlitch || staticAtmosphere) return;
    final dyn = dynamics;
    if (dyn != null && dyn.glitchPatches.isNotEmpty) {
      const glitchPalette = [
        XpLunaColors.noirNeonMint,
        XpLunaColors.noirNeonRed,
        Color(0xFFFFFFFF),
      ];
      for (final gp in dyn.glitchPatches) {
        final px = gp.xFrac * size.width;
        final py = gp.yFrac * size.height;
        final col = _q(glitchPalette[gp.colorIdx % glitchPalette.length]);
        if (gp.kind == 0) {
          _fillPaint.color = const Color(0xFF000000).withValues(alpha: 0.35);
          canvas.drawRect(Rect.fromLTWH(px, py, gp.wPx, gp.hPx), _fillPaint);
          _strokePaint
            ..color = col.withValues(alpha: 0.38)
            ..strokeWidth = 1.0;
          canvas.drawRect(
            Rect.fromLTWH(px + gp.dxPx, py, gp.wPx, gp.hPx),
            _strokePaint,
          );
        } else if (gp.kind == 1) {
          _fillPaint.color = col.withValues(alpha: 0.24);
          canvas.drawRect(
            Rect.fromLTWH(px + gp.dxPx, py, gp.wPx, gp.hPx),
            _fillPaint,
          );
        } else {
          _fillPaint.color = col.withValues(alpha: 0.30);
          canvas.drawRect(Rect.fromLTWH(px, py, gp.wPx, gp.hPx), _fillPaint);
        }
      }
    }

    final alpha = _effectiveFlickerAlpha;
    if (alpha < 0.01) return;
    _fillPaint.color =
        _q(XpLunaColors.noirNeonMint).withValues(alpha: alpha * 0.16);
    final seedY =
        (alpha * 1000).round() % math.max(1, size.height.floor() - 20);
    canvas.drawRect(
      Rect.fromLTWH(size.width * 0.18, seedY.toDouble(), 42, 2),
      _fillPaint,
    );
    _fillPaint.color =
        _q(XpLunaColors.noirNeonRed).withValues(alpha: alpha * 0.16);
    canvas.drawRect(
      Rect.fromLTWH(size.width * 0.62, (seedY + 28) % size.height, 34, 1.5),
      _fillPaint,
    );
  }

  @override
  bool shouldRepaint(BoardPainter old) =>
      old.board != board ||
      old.boardSize != boardSize ||
      old.lastPlaced != lastPlaced ||
      old.hoveredPosition != hoveredPosition ||
      old.starPulse != starPulse ||
      old.flickerAlpha != flickerAlpha ||
      old.graphics != graphics ||
      old.staticAtmosphere != staticAtmosphere ||
      old.starPulseListenable != starPulseListenable ||
      old.activePulseListenable != activePulseListenable ||
      old.flickerAlphaListenable != flickerAlphaListenable ||
      old.dynamics != dynamics ||
      old.steamBums != steamBums ||
      old.environmentEvent != environmentEvent ||
      old.environmentEventProgressListenable !=
          environmentEventProgressListenable ||
      old.environmentEventProgress != environmentEventProgress ||
      old.shaderPostProcessActive != shaderPostProcessActive ||
      old.mengerShaderProgram != mengerShaderProgram ||
      old.fractalTimelineImage != fractalTimelineImage ||
      old.azimuth != azimuth ||
      old.elevation != elevation ||
      old.zoom != zoom ||
      old.activePlayerColor != activePlayerColor ||
      old.activePulse != activePulse ||
      !setEquals(old.offlineColors, offlineColors) ||
      old.scoringTerritory != scoringTerritory;
}
