import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_engine/go_engine.dart';

import '../../../core/lifecycle/app_lifecycle_provider.dart';
import '../../../core/performance/performance_provider.dart';
import 'board_painter.dart';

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

  const BoardWidget({
    super.key,
    required this.board,
    required this.boardSize,
    this.lastPlaced,
    this.onTap,
    this.activePlayerColor,
    this.scoringTerritory,
  });

  @override
  ConsumerState<BoardWidget> createState() => _BoardWidgetState();
}

class _BoardWidgetState extends ConsumerState<BoardWidget>
    with TickerProviderStateMixin {
  // ── Animation ─────────────────────────────────────────────────────────────
  late final AnimationController _pulseCtrl; // star-point hub pulse
  late final AnimationController _turnCtrl;  // active-player turn blink
  final ValueNotifier<double> _flickerAlpha = ValueNotifier<double>(0.0);
  late final Listenable _repaintListenable;

  // Pending CRT flicker delay / reset timer — canceled in dispose() and powerSave.
  Timer? _flickerTimer;
  final _rng = math.Random();
  bool _tickersEnabledInTree = true;

  // ── View state ────────────────────────────────────────────────────────────
  double _azimuth   = math.pi / 4;     // 45° — classic isometric
  double _elevation = math.asin(0.52); // ≈31° — matches original cell ratio
  double _zoom      = 1.0;

  // Values captured at the start of each scale gesture for relative changes.
  double _gsAzimuth   = 0;
  double _gsZoom      = 1;

  // Tap-detection state.
  Offset?   _tapLocalPos;
  DateTime? _tapStartTime;
  bool      _gestureWasDrag = false;

  // Cached canvas size, updated inside LayoutBuilder each build.
  Size _canvasSize = Size.zero;

  static const double _azSens  = 0.007; // rad per screen-pixel
  static const double _elSens  = 0.005; // rad per screen-pixel
  static const double _minEl   = 0.15;  // ≈ 8.6° — prevents top-down edge case
  static const double _maxEl   = math.pi / 2 - 0.05; // ≈ 87°
  static const int    _kTapThresholdMs = 350; // max ms between down and up to count as tap

  // ── Lifecycle ─────────────────────────────────────────────────────────────

  @override
  void initState() {
    super.initState();
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1800),
      value: 0.5,
    );

    // Gentle turn-indicator blink (slow, not jarring)
    _turnCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
      value: 0.65,
    );

    _repaintListenable = Listenable.merge([
      _pulseCtrl,
      _turnCtrl,
      _flickerAlpha,
    ]);

    _manageTickers();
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
  }) {
    if (_shouldPauseAnimations(perfMode: perfMode, lifecycle: lifecycle)) {
      if (_turnCtrl.isAnimating) _turnCtrl.stop();
      if (_pulseCtrl.isAnimating) _pulseCtrl.stop();
      _turnCtrl.value = 0.65;
      _pulseCtrl.value = 0.5;
      _flickerTimer?.cancel();
      _flickerTimer = null;
      if (_flickerAlpha.value != 0.0) {
        _flickerAlpha.value = 0.0;
      }
    } else {
      if (!_turnCtrl.isAnimating) _turnCtrl.repeat(reverse: true);
      if (!_pulseCtrl.isAnimating) _pulseCtrl.repeat(reverse: true);
      if (_flickerTimer == null || !_flickerTimer!.isActive) {
        _scheduleFlicker();
      }
    }
  }

  void _scheduleFlicker() {
    _flickerTimer?.cancel();
    if (!mounted || _shouldPauseAnimations()) return;

    _flickerTimer = Timer(
      Duration(milliseconds: 3000 + _rng.nextInt(5000)),
      () {
        if (!mounted || _shouldPauseAnimations()) return;
        _flickerAlpha.value = 0.6 + _rng.nextDouble() * 0.4;
        _flickerTimer = Timer(const Duration(milliseconds: 80), () {
          if (!mounted) return;
          _flickerAlpha.value = 0.0;
          _scheduleFlicker();
        });
      },
    );
  }

  @override
  void dispose() {
    _flickerTimer?.cancel();
    _pulseCtrl.dispose();
    _turnCtrl.dispose();
    _flickerAlpha.dispose();
    super.dispose();
  }

  // ── Gesture handlers ──────────────────────────────────────────────────────

  void _onScaleStart(ScaleStartDetails d) {
    _gsAzimuth      = _azimuth;
    _gsZoom         = _zoom;
    _tapLocalPos    = d.localFocalPoint;
    _tapStartTime   = DateTime.now();
    _gestureWasDrag = false;
  }

  void _onScaleUpdate(ScaleUpdateDetails d) {
    // Cross the drag threshold?
    if (!_gestureWasDrag) {
      final localPos = _tapLocalPos;
      if (localPos == null) return;
      final moved = (d.localFocalPoint - localPos).distance;
      if (moved > 6 || d.scale != 1.0) _gestureWasDrag = true;
    }

    if (_gestureWasDrag) {
      setState(() {
        if (d.pointerCount >= 2) {
          // Two-finger: pinch = zoom, rotation = azimuth, vertical pan = tilt.
          _zoom      = (_gsZoom * d.scale).clamp(0.35, 4.0);
          _azimuth   = _gsAzimuth + d.rotation;
          _elevation = (_elevation - d.focalPointDelta.dy * _elSens)
              .clamp(_minEl, _maxEl);
        } else {
          // Single-finger drag: orbit.
          _azimuth  += d.focalPointDelta.dx * _azSens;
          _elevation = (_elevation - d.focalPointDelta.dy * _elSens)
              .clamp(_minEl, _maxEl);
        }
      });
    }
  }

  void _onScaleEnd(ScaleEndDetails d) {
    // If no drag and under _kTapThresholdMs ms, treat it as a tap.
    if (!_gestureWasDrag && widget.onTap != null) {
      final startTime = _tapStartTime;
      final localPos  = _tapLocalPos;
      if (startTime != null && localPos != null) {
        final ms = DateTime.now().difference(startTime).inMilliseconds;
        if (ms < _kTapThresholdMs) {
          final pos = board3dHitTest(
            localPos,
            _canvasSize,
            widget.boardSize,
            _azimuth,
            _elevation,
            _zoom,
          );
          if (pos != null) widget.onTap!(pos);
        }
      }
    }
    _tapLocalPos    = null;
    _tapStartTime   = null;
    _gestureWasDrag = false;
  }

  // ── Build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    ref.watch(performanceModeProvider);
    ref.listen<PerformanceMode>(performanceModeProvider, (_, next) {
      _manageTickers(perfMode: next);
    });
    ref.listen<AppLifecycleState>(appLifecycleProvider, (_, next) {
      _manageTickers(lifecycle: next);
    });

    return LayoutBuilder(
      builder: (context, constraints) {
        final w = constraints.maxWidth;
        final h = constraints.maxHeight.isFinite ? constraints.maxHeight : w;
        _canvasSize = Size(w, h);

        return Listener(
          // Desktop scroll wheel / trackpad zoom.
          onPointerSignal: (e) {
            if (e is PointerScrollEvent) {
              setState(() {
                _zoom = (_zoom - e.scrollDelta.dy * 0.002).clamp(0.35, 4.0);
              });
            }
          },
          child: GestureDetector(
            onScaleStart:  _onScaleStart,
            onScaleUpdate: _onScaleUpdate,
            onScaleEnd:    _onScaleEnd,
            child: RepaintBoundary(
              child: Semantics(
                container: true,
                label: 'Go Board ${widget.boardSize}x${widget.boardSize}. Active turn: ${widget.activePlayerColor?.name ?? "neutral"}. Double tap to place stone.',
                child: CustomPaint(
                  size: _canvasSize,
                  painter: BoardPainter(
                    repaint:                _repaintListenable,
                    board:                  widget.board,
                    boardSize:              widget.boardSize,
                    lastPlaced:             widget.lastPlaced,
                    starPulseListenable:    _pulseCtrl,
                    activePulseListenable:  _turnCtrl,
                    flickerAlphaListenable: _flickerAlpha,
                    azimuth:                _azimuth,
                    elevation:              _elevation,
                    zoom:                   _zoom,
                    activePlayerColor:      widget.activePlayerColor,
                    scoringTerritory:       widget.scoringTerritory,
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
