import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_engine/go_engine.dart';

import '../../../core/graphics/austerity_stipple_patterns.dart';
import '../../../core/graphics/fractal_timeline.dart';
import '../../../core/graphics/graphics_settings_provider.dart';
import '../../../core/graphics/menger_sponge_backdrop.dart';
import '../../../core/graphics/retro_shader_loader.dart';
import '../../../core/graphics/world_map_config.dart';
import '../../../core/lifecycle/app_lifecycle_provider.dart';
import '../../../core/performance/performance_provider.dart';
import 'board_environment_events.dart';
import 'board_painter.dart';
import 'board_scene_dynamics.dart';
import 'stone_pixel_streams.dart';
import 'noir_city_environment.dart';

/// Interactive, rotatable 3-D Go board widget.
///
/// **Interaction model**
/// - Single-finger **tap**    → place stone (fires [onTap]).
/// - Single-finger **drag**   → orbit: changes azimuth and elevation.
/// - Two-finger **pinch**     → zoom in / out.
/// - Two-finger **rotation**  → spin the board (azimuth).
/// - Two-finger **pan**       → also adjusts elevation.
///
/// Touching anywhere in the widget — including outside the board itself —
/// triggers the orbit gesture, making it easy to reposition the view.
class BoardWidget extends ConsumerStatefulWidget {
  final Board board;
  final int boardSize;
  final Position? lastPlaced;
  final void Function(Position pos)? onTap;

  /// The stone color of the player whose turn it currently is.
  /// When non-null, that player's stones will blink gently.
  final StoneColor? activePlayerColor;

  /// When non-null (scoring/finished phase) each entry is an empty
  /// intersection claimed as territory by the given [StoneColor].
  final Map<Position, StoneColor>? scoringTerritory;

  /// Colours of players inside their reconnect grace (stones flicker).
  final Set<StoneColor> offlineColors;

  /// Colours of eliminated players. When a colour joins this set, its
  /// vanished stones dissolve into a pixel stream instead of a capture ring.
  final Set<StoneColor> eliminatedColors;

  const BoardWidget({
    super.key,
    required this.board,
    required this.boardSize,
    this.lastPlaced,
    this.onTap,
    this.activePlayerColor,
    this.scoringTerritory,
    this.offlineColors = const {},
    this.eliminatedColors = const {},
  });

  @override
  ConsumerState<BoardWidget> createState() => _BoardWidgetState();
}

class _BoardWidgetState extends ConsumerState<BoardWidget>
    with TickerProviderStateMixin {
  // ── Animation ─────────────────────────────────────────────────────────────
  late final Ticker _sceneTicker;
  late final AnimationController _envEventCtrl; // ambient board vignette
  final BoardSceneDynamics _dynamics = BoardSceneDynamics();
  late final Listenable _repaintListenable;
  Duration _lastTickElapsed = Duration.zero;

  Timer? _envEventTimer;
  BoardEnvironmentEvent? _activeEnvEvent;
  ui.FragmentProgram? _retroShaderProgram;
  ui.FragmentProgram? _mengerShaderProgram;
  late FractalTimelineController _fractalTimeline;
  final _rng = math.Random();
  bool _tickersEnabledInTree = true;

  // ── View state & damped targets ───────────────────────────────────────────
  double _azimuth = 0.64;
  double _elevation = 0.56;
  double _zoom = 0.88;
  double _targetAzimuth = 0.64;
  double _targetElevation = 0.56;
  double _targetZoom = 0.88;
  Position? _hoveredPosition;

  // Values captured at the start of each scale gesture for relative changes.
  double _gsAzimuth = 0;
  double _gsZoom = 1;

  // Tap-detection state.
  Offset? _tapLocalPos;
  DateTime? _tapStartTime;
  bool _gestureWasDrag = false;

  // Cached canvas size, updated inside LayoutBuilder each build.
  Size _canvasSize = Size.zero;

  static const double _azSens = 0.007; // rad per screen-pixel
  static const double _elSens = 0.005; // rad per screen-pixel
  static const double _minEl = 0.15; // ≈ 8.6° — prevents top-down edge case
  static const double _maxEl = math.pi / 2 - 0.05; // ≈ 87°
  static const int _kTapThresholdMs = 350;

  static final Map<int, Set<Position>> _starPointsCache = {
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

  static Set<Position> _starPointsFor(int boardSize) =>
      _starPointsCache[boardSize] ?? const <Position>{};

  // ── Lifecycle ─────────────────────────────────────────────────────────────

  @override
  void initState() {
    super.initState();
    unawaited(WorldMapRegistry.preload());
    final initialWorld = ref.read(graphicsSettingsProvider).worldStyle;
    final cam = WorldMapRegistry.forStyle(initialWorld).camera;
    _azimuth = cam.yaw;
    _targetAzimuth = cam.yaw;
    _elevation = cam.pitch;
    _targetElevation = cam.pitch;
    _zoom = cam.zoom;
    _targetZoom = cam.zoom;

    _sceneTicker = createTicker(_onTick);

    _envEventCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 7200),
      value: 0.0,
    )..addStatusListener((status) {
        if (status == AnimationStatus.completed && mounted) {
          setState(() => _activeEnvEvent = null);
          _envEventCtrl.value = 0.0;
          _scheduleEnvEvent(initial: false);
        }
      });

    _repaintListenable = Listenable.merge([
      _dynamics,
      _envEventCtrl,
    ]);

    _fractalTimeline = _createFractalTimeline();

    unawaited(
      AusterityStipplePatterns.preload().then((_) {
        if (mounted && AusterityStipplePatterns.isReady) {
          setState(() {});
        }
      }),
    );
    unawaited(
      RetroShaderLoader.load().then((p) {
        if (mounted && p != null) {
          setState(() => _retroShaderProgram = p);
        }
      }),
    );
    unawaited(
      MengerShaderLoader.load().then((p) {
        if (mounted && p != null) {
          _fractalTimeline.activateGpu();
          setState(() => _mengerShaderProgram = p);
        }
      }),
    );

    _manageTickers();
  }

  void _onTick(Duration elapsed) {
    if (!mounted || _shouldPauseAnimations()) return;
    final dt = _lastTickElapsed == Duration.zero
        ? 0.016
        : ((elapsed - _lastTickElapsed).inMicroseconds / 1000000.0)
            .clamp(0.0, 0.05);
    _lastTickElapsed = elapsed;

    final camMoved = (_targetAzimuth - _azimuth).abs() > 1e-4 ||
        (_targetElevation - _elevation).abs() > 1e-4 ||
        (_targetZoom - _zoom).abs() > 1e-4;
    if (camMoved) {
      final t = math.min(1.0, dt * 9.0);
      setState(() {
        _azimuth += (_targetAzimuth - _azimuth) * t;
        _elevation += (_targetElevation - _elevation) * t;
        _zoom += (_targetZoom - _zoom) * t;
        if ((_targetAzimuth - _azimuth).abs() <= 1e-4) {
          _azimuth = _targetAzimuth;
        }
        if ((_targetElevation - _elevation).abs() <= 1e-4) {
          _elevation = _targetElevation;
        }
        if ((_targetZoom - _zoom).abs() <= 1e-4) {
          _zoom = _targetZoom;
        }
      });
    }

    final gfx = ref.read(graphicsSettingsProvider);
    final starPoints = _starPointsFor(widget.boardSize)
        .where((p) => !widget.board.isHole(p))
        .toSet();
    _dynamics.step(
      dt,
      enableGlitches: gfx.showGlitch,
      starPoints: starPoints,
      board: widget.board,
      boardSize: widget.boardSize,
      enableCityBums: gfx.showCity && gfx.worldStyle == BoardWorldStyle.noir3d,
      cameraAzimuth: _azimuth,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final enabled = TickerMode.valuesOf(context).enabled;
    if (enabled != _tickersEnabledInTree) {
      _tickersEnabledInTree = enabled;
      _manageTickers();
    }
  }

  @override
  void didUpdateWidget(BoardWidget oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.boardSize != widget.boardSize) {
      _fractalTimeline.dispose();
      _fractalTimeline = _createFractalTimeline();
      if (_mengerShaderProgram != null) {
        _fractalTimeline.activateGpu();
      }
    } else if (oldWidget.board != widget.board) {
      _fractalTimeline.recordBoard(widget.board);
    }
    if (oldWidget.boardSize == widget.boardSize && !_shouldPauseAnimations()) {
      for (final entry in widget.board.stones.entries) {
        if (!oldWidget.board.stones.containsKey(entry.key)) {
          _dynamics.onStonePlaced(entry.key);
        }
      }
      final removed = StonePixelStreamController.classifyRemovals(
        oldWidget.board,
        widget.board,
        eliminatedColors: widget.eliminatedColors,
        previouslyEliminated: oldWidget.eliminatedColors,
      );
      removed.captured.forEach(_dynamics.onStoneCaptured);
      _dynamics.onStonesPurged(removed.purged);
    }
    if (oldWidget.scoringTerritory != widget.scoringTerritory ||
        oldWidget.activePlayerColor != widget.activePlayerColor) {
      _manageTickers();
    }
  }

  bool _shouldPauseAnimations({
    PerformanceMode? perfMode,
    AppLifecycleState? lifecycle,
  }) {
    final mode = perfMode ?? ref.read(performanceModeProvider);
    final appState = lifecycle ?? ref.read(appLifecycleProvider);
    final isBackgrounded = appState == AppLifecycleState.paused ||
        appState == AppLifecycleState.inactive ||
        appState == AppLifecycleState.detached;
    return widget.scoringTerritory != null ||
        mode == PerformanceMode.powerSave ||
        isBackgrounded ||
        !_tickersEnabledInTree;
  }

  void _manageTickers({
    PerformanceMode? perfMode,
    AppLifecycleState? lifecycle,
    GraphicsSettings? graphics,
  }) {
    final GraphicsSettings gfx = graphics ?? ref.read(graphicsSettingsProvider);
    final noirCityActive =
        gfx.showCity && gfx.worldStyle == BoardWorldStyle.noir3d;

    if (_shouldPauseAnimations(perfMode: perfMode, lifecycle: lifecycle)) {
      if (_sceneTicker.isActive) _sceneTicker.stop();
      _lastTickElapsed = Duration.zero;
      _azimuth = _targetAzimuth;
      _elevation = _targetElevation;
      _zoom = _targetZoom;
      _dynamics.clearTransients();

      if (_envEventCtrl.isAnimating) _envEventCtrl.stop();
      _envEventCtrl.value = 0.0;
      _activeEnvEvent = null;
      _envEventTimer?.cancel();
      _envEventTimer = null;
    } else {
      if (!_sceneTicker.isActive) {
        _lastTickElapsed = Duration.zero;
        _sceneTicker.start();
      }
      if (!noirCityActive) {
        _dynamics.steamBums.clear();
        _envEventTimer?.cancel();
        _envEventTimer = null;
        if (_envEventCtrl.isAnimating) _envEventCtrl.stop();
        _envEventCtrl.value = 0.0;
        _activeEnvEvent = null;
      } else if (_activeEnvEvent == null &&
          (_envEventTimer == null || !_envEventTimer!.isActive)) {
        _scheduleEnvEvent(initial: true);
      }
    }
  }

  void _applyWorldCameraPose(BoardWorldStyle worldStyle) {
    final cam = WorldMapRegistry.forStyle(worldStyle).camera;
    _targetAzimuth = cam.yaw;
    _targetElevation = cam.pitch;
    _targetZoom = cam.zoom;
    if (_shouldPauseAnimations()) {
      setState(() {
        _azimuth = _targetAzimuth;
        _elevation = _targetElevation;
        _zoom = _targetZoom;
      });
    }
  }

  void _scheduleEnvEvent({required bool initial}) {
    _envEventTimer?.cancel();
    final gfx = ref.read(graphicsSettingsProvider);
    if (!mounted ||
        _shouldPauseAnimations() ||
        !gfx.showCity ||
        gfx.worldStyle != BoardWorldStyle.noir3d) {
      return;
    }

    final delayMs =
        initial ? (4000 + _rng.nextInt(4000)) : (12000 + _rng.nextInt(10000));
    _envEventTimer = Timer(Duration(milliseconds: delayMs), () {
      final liveGfx = ref.read(graphicsSettingsProvider);
      if (!mounted ||
          _shouldPauseAnimations() ||
          !liveGfx.showCity ||
          liveGfx.worldStyle != BoardWorldStyle.noir3d) {
        return;
      }
      final event = NoirCityEventFactory.createEvent(
        board: widget.board,
        boardSize: widget.boardSize,
        rng: _rng,
      );
      _envEventCtrl.duration = event.duration;
      setState(() => _activeEnvEvent = event);
      _envEventCtrl.forward(from: 0.0);
    });
  }

  FractalTimelineController _createFractalTimeline() {
    return FractalTimelineController(
      boardSize: widget.boardSize,
      initialBoard: widget.board,
      seed: _rng.nextInt(1 << 30),
      onImageChanged: () {
        if (mounted) setState(() {});
      },
    );
  }

  @override
  void dispose() {
    _envEventTimer?.cancel();
    _fractalTimeline.dispose();
    _sceneTicker.dispose();
    _dynamics.dispose();
    _envEventCtrl.dispose();
    NoirCityEnvironment.clearSignCache();
    super.dispose();
  }

  // ── Gesture handlers ──────────────────────────────────────────────────────

  void _onScaleStart(ScaleStartDetails d) {
    _gsAzimuth = _targetAzimuth;
    _gsZoom = _targetZoom;
    _tapLocalPos = d.localFocalPoint;
    _tapStartTime = DateTime.now();
    _gestureWasDrag = false;
  }

  void _onScaleUpdate(ScaleUpdateDetails d) {
    if (!_gestureWasDrag) {
      final localPos = _tapLocalPos;
      if (localPos == null) return;
      final moved = (d.localFocalPoint - localPos).distance;
      if (moved > 6 || d.scale != 1.0) _gestureWasDrag = true;
    }

    if (_gestureWasDrag) {
      if (d.pointerCount >= 2) {
        _targetZoom = (_gsZoom * d.scale).clamp(0.35, 4.0);
        _targetAzimuth = _gsAzimuth + d.rotation;
        _targetElevation = (_targetElevation - d.focalPointDelta.dy * _elSens)
            .clamp(_minEl, _maxEl);
      } else {
        _targetAzimuth += d.focalPointDelta.dx * _azSens;
        _targetElevation = (_targetElevation - d.focalPointDelta.dy * _elSens)
            .clamp(_minEl, _maxEl);
      }
      if (_shouldPauseAnimations()) {
        setState(() {
          _azimuth = _targetAzimuth;
          _elevation = _targetElevation;
          _zoom = _targetZoom;
        });
      }
    }
  }

  void _onScaleEnd(ScaleEndDetails d) {
    if (!_gestureWasDrag && widget.onTap != null) {
      final startTime = _tapStartTime;
      final localPos = _tapLocalPos;
      if (startTime != null && localPos != null) {
        final ms = DateTime.now().difference(startTime).inMilliseconds;
        if (ms < _kTapThresholdMs) {
          final isIso = ref.read(graphicsSettingsProvider).worldStyle ==
              BoardWorldStyle.austerityIso;
          final pos = board3dHitTest(
            localPos,
            _canvasSize,
            widget.boardSize,
            _azimuth,
            _elevation,
            _zoom,
            isOrtho: isIso,
          );
          if (pos != null) {
            if (widget.board.isHole(pos)) {
              if (!_shouldPauseAnimations()) {
                _dynamics.spawnRipple(pos.x.toDouble(), pos.y.toDouble());
              }
            } else {
              widget.onTap!(pos);
            }
          }
        }
      }
    }
    _tapLocalPos = null;
    _tapStartTime = null;
    _gestureWasDrag = false;
  }

  // ── Build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    ref.watch(performanceModeProvider);
    final graphics = ref.watch(graphicsSettingsProvider);
    ref.listen<PerformanceMode>(performanceModeProvider, (_, next) {
      _manageTickers(perfMode: next);
    });
    ref.listen<AppLifecycleState>(appLifecycleProvider, (_, next) {
      _manageTickers(lifecycle: next);
    });
    ref.listen<GraphicsSettings>(graphicsSettingsProvider, (prev, next) {
      if (prev?.worldStyle != next.worldStyle) {
        _applyWorldCameraPose(next.worldStyle);
      }
      if (prev?.showCity != next.showCity ||
          prev?.worldStyle != next.worldStyle) {
        _manageTickers(graphics: next);
      }
    });

    final isIso = graphics.worldStyle == BoardWorldStyle.austerityIso;

    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        final h = constraints.maxHeight.isFinite ? constraints.maxHeight : w;
        _canvasSize = Size(w, h);

        return MouseRegion(
          onHover: (e) {
            final rawPos = board3dHitTest(
              e.localPosition,
              _canvasSize,
              widget.boardSize,
              _azimuth,
              _elevation,
              _zoom,
              isOrtho: isIso,
            );
            final pos = (rawPos != null && !widget.board.isHole(rawPos))
                ? rawPos
                : null;
            if (pos != _hoveredPosition) {
              setState(() => _hoveredPosition = pos);
            }
          },
          onExit: (_) {
            if (_hoveredPosition != null) {
              setState(() => _hoveredPosition = null);
            }
          },
          child: Listener(
            onPointerSignal: (e) {
              if (e is PointerScrollEvent) {
                _targetZoom =
                    (_targetZoom - e.scrollDelta.dy * 0.002).clamp(0.35, 4.0);
                if (_shouldPauseAnimations()) {
                  setState(() => _zoom = _targetZoom);
                }
              }
            },
            child: GestureDetector(
              onScaleStart: _onScaleStart,
              onScaleUpdate: _onScaleUpdate,
              onScaleEnd: _onScaleEnd,
              child: RepaintBoundary(
                child: Semantics(
                  container: true,
                  label:
                      'Go Board ${widget.boardSize}x${widget.boardSize}. Active turn: ${widget.activePlayerColor?.name ?? "neutral"}. Double tap to place stone.',
                  child: _buildShaderFramedBoard(graphics),
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildShaderFramedBoard(GraphicsSettings graphics) {
    final staticAtmo = _shouldPauseAnimations();
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final initialFilter = RetroShaderLoader.buildRetroImageFilter(
      _retroShaderProgram,
      graphics: graphics,
      staticAtmosphere: staticAtmo,
      simTime: _dynamics.simTime,
      devicePixelRatio: dpr,
    );
    final shaderActive = initialFilter != null;

    final customPaint = CustomPaint(
      size: _canvasSize,
      painter: BoardPainter(
        repaint: _repaintListenable,
        board: widget.board,
        boardSize: widget.boardSize,
        lastPlaced: widget.lastPlaced,
        hoveredPosition: _hoveredPosition,
        graphics: graphics,
        staticAtmosphere: staticAtmo,
        dynamics: _dynamics,
        shaderPostProcessActive: shaderActive,
        mengerShaderProgram: _mengerShaderProgram,
        fractalTimelineImage: _fractalTimeline.image,
        environmentEvent: _activeEnvEvent,
        environmentEventProgressListenable: _envEventCtrl,
        azimuth: _azimuth,
        elevation: _elevation,
        zoom: _zoom,
        activePlayerColor: widget.activePlayerColor,
        offlineColors: widget.offlineColors,
        scoringTerritory: widget.scoringTerritory,
      ),
    );

    if (!shaderActive) return customPaint;

    return ListenableBuilder(
      listenable: _dynamics,
      child: customPaint,
      builder: (context, child) {
        final filter = RetroShaderLoader.buildRetroImageFilter(
          _retroShaderProgram,
          graphics: graphics,
          staticAtmosphere: staticAtmo,
          simTime: _dynamics.simTime,
          devicePixelRatio: dpr,
        );
        if (filter == null) return child!;
        return ImageFiltered(
          imageFilter: filter,
          child: child,
        );
      },
    );
  }
}
