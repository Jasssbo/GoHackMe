import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/performance/performance_provider.dart';

/// Border around the board widget that pulses with a neon glow when
/// [isMyTurn] is true.
///
/// Respects [performanceModeProvider]: in [PerformanceMode.powerSave], the
/// continuous animation ticker is stopped and a crisp static neon border/glow
/// is rendered so the GPU idles at 0 FPS when the board is stationary.
class GlowingBoardBorder extends ConsumerStatefulWidget {
  final bool isMyTurn;
  final Color turnColor;
  final Widget child;

  const GlowingBoardBorder({
    super.key,
    required this.isMyTurn,
    required this.turnColor,
    required this.child,
  });

  @override
  ConsumerState<GlowingBoardBorder> createState() => _GlowingBoardBorderState();
}

class _GlowingBoardBorderState extends ConsumerState<GlowingBoardBorder>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulseCtrl;

  @override
  void initState() {
    super.initState();
    _pulseCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1200),
    );
    _syncTicker(ref.read(performanceModeProvider));
  }

  void _syncTicker(PerformanceMode mode) {
    if (widget.isMyTurn && mode == PerformanceMode.high) {
      if (!_pulseCtrl.isAnimating) {
        _pulseCtrl.repeat(reverse: true);
      }
    } else {
      if (_pulseCtrl.isAnimating) {
        _pulseCtrl.stop();
      }
      _pulseCtrl.value = widget.isMyTurn ? 0.65 : 0.0;
    }
  }

  @override
  void didUpdateWidget(covariant GlowingBoardBorder oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.isMyTurn != oldWidget.isMyTurn) {
      _syncTicker(ref.read(performanceModeProvider));
    }
  }

  @override
  void dispose() {
    _pulseCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final perfMode = ref.watch(performanceModeProvider);
    ref.listen<PerformanceMode>(performanceModeProvider, (_, next) {
      _syncTicker(next);
    });

    if (perfMode == PerformanceMode.powerSave) {
      return _buildDecorated(pulse: widget.isMyTurn ? 0.65 : 0.0);
    }

    return AnimatedBuilder(
      animation: _pulseCtrl,
      builder: (context, _) => _buildDecorated(pulse: _pulseCtrl.value),
    );
  }

  Widget _buildDecorated({required double pulse}) {
    final color = widget.turnColor;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 300),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(4),
        border: Border.all(
          color: widget.isMyTurn
              ? color.withValues(alpha: 0.4 + 0.5 * pulse)
              : const Color(0xFF0D1A18),
          width: widget.isMyTurn ? 2.0 : 1.0,
        ),
        boxShadow: widget.isMyTurn
            ? [
                BoxShadow(
                  color: color.withValues(alpha: 0.35 + 0.35 * pulse),
                  blurRadius: 16 + 8 * pulse,
                  spreadRadius: 2 + 2 * pulse,
                ),
                BoxShadow(
                  color: color.withValues(alpha: 0.2 * pulse),
                  blurRadius: 32,
                  spreadRadius: 4,
                ),
              ]
            : [],
      ),
      child: Stack(
        children: [
          widget.child,
          if (widget.isMyTurn)
            Positioned(
              top: 6,
              left: 8,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: const Color(0xFF030506).withValues(alpha: 0.85),
                  border: Border.all(
                    color: color.withValues(alpha: 0.6 + 0.4 * pulse),
                    width: 1,
                  ),
                  borderRadius: BorderRadius.circular(2),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 5,
                      height: 5,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: color.withValues(alpha: 0.5 + 0.5 * pulse),
                        boxShadow: [
                          BoxShadow(
                            color: color,
                            blurRadius: 4,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 5),
                    Text(
                      'YOUR TURN',
                      style: TextStyle(
                        color: color.withValues(alpha: 0.85 + 0.15 * pulse),
                        fontSize: 8.5,
                        letterSpacing: 1.5,
                        fontWeight: FontWeight.bold,
                        fontFamily: 'monospace',
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
