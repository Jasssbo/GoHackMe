import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_engine/go_engine.dart';

import '../../core/localization/app_localizations.dart';
import '../../core/performance/performance_provider.dart';
import '../../core/theme/cyberpunk_colors.dart';
import 'demo_controller.dart';

const _mono = 'monospace';

// ── Header ────────────────────────────────────────────────────────────────

/// Top bar: `NAVI://demo`, lesson progress and the skip/close control.
class DemoHeader extends StatelessWidget {
  final DemoState state;
  final String skipLabel;
  final VoidCallback onClose;

  const DemoHeader({
    super.key,
    required this.state,
    required this.skipLabel,
    required this.onClose,
  });

  @override
  Widget build(BuildContext context) {
    final progress = '${state.lessonIndex + 1}/${state.lessons.length}';
    return Container(
      height: 38,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: CyberpunkColors.cyan.withValues(alpha: 0.06),
        border: Border(
          bottom: BorderSide(
            color: CyberpunkColors.cyan.withValues(alpha: 0.30),
          ),
        ),
      ),
      child: Row(
        children: [
          Text(
            'NAVI://demo',
            style: TextStyle(
              color: CyberpunkColors.cyan.withValues(alpha: 0.90),
              fontSize: 9.5,
              letterSpacing: 2.5,
              fontFamily: _mono,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              '[$progress] ${state.lesson.id}',
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: CyberpunkColors.textSecondary.withValues(alpha: 0.8),
                fontSize: 9.5,
                letterSpacing: 1.5,
                fontFamily: _mono,
              ),
            ),
          ),
          Semantics(
            button: true,
            label: skipLabel,
            child: InkWell(
              onTap: onClose,
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: Text(
                  '$skipLabel [×]',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 10,
                    letterSpacing: 1,
                    fontFamily: _mono,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ── Panel ─────────────────────────────────────────────────────────────────

/// NAVI narration, engine feedback, the current task and lesson controls.
class DemoPanel extends StatelessWidget {
  final DemoState state;
  final AppLanguage lang;
  final VoidCallback onExecute;
  final VoidCallback onPrev;
  final VoidCallback onRetry;
  final VoidCallback onNext;
  final VoidCallback onPlayBot;
  final VoidCallback onExit;

  const DemoPanel({
    super.key,
    required this.state,
    required this.lang,
    required this.onExecute,
    required this.onPrev,
    required this.onRetry,
    required this.onNext,
    required this.onPlayBot,
    required this.onExit,
  });

  String _t(String key) => AppStrings.tr(lang, key);

  @override
  Widget build(BuildContext context) {
    final script = state.pendingScript;
    final step = state.step;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: CyberpunkColors.surface,
        border: Border(
          left: BorderSide(color: CyberpunkColors.cyan.withValues(alpha: 0.2)),
          top: BorderSide(color: CyberpunkColors.cyan.withValues(alpha: 0.2)),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: _NarrationLog(
              key: ValueKey(state.lessonIndex),
              brief: state.lesson.brief,
              feedback: state.feedback,
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
            child: Semantics(
              liveRegion: true,
              child: Text(
                step != null
                    ? '${_t('demo_task')} :: ${step.task}'
                    : (state.isLastLesson
                        ? '${_t('demo_task')} :: ${_t('demo_complete')}'
                        : '>> ${_t('demo_cleared')}'),
                style: TextStyle(
                  color: step != null
                      ? CyberpunkColors.cyan
                      : CyberpunkColors.green,
                  fontSize: 11,
                  fontFamily: _mono,
                  fontWeight: FontWeight.w700,
                  height: 1.4,
                ),
              ),
            ),
          ),
          if (script != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
              child: _DemoButton(
                label: '${_t('demo_execute')} '
                    '${AttackCard.forType(script.type).terminalName}'
                    ' · ${AttackCard.forType(script.type).subnetCost} SN',
                accent: CyberpunkColors.magenta,
                onTap: onExecute,
                filled: true,
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: state.isLastLesson
                ? Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      _DemoButton(label: _t('demo_prev'), onTap: onPrev),
                      _DemoButton(
                        label: _t('demo_play_bot'),
                        accent: CyberpunkColors.green,
                        onTap: onPlayBot,
                        filled: true,
                      ),
                      _DemoButton(label: _t('demo_exit'), onTap: onExit),
                    ],
                  )
                : Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      _DemoButton(
                        label: _t('demo_prev'),
                        onTap: state.lessonIndex > 0 ? onPrev : null,
                      ),
                      _DemoButton(label: _t('demo_retry'), onTap: onRetry),
                      _DemoButton(
                        label: _t('demo_next'),
                        accent: CyberpunkColors.green,
                        filled: state.cleared,
                        onTap: onNext,
                      ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }
}

// ── Narration log ─────────────────────────────────────────────────────────

/// Types NAVI's brief line by line, then shows engine feedback instantly.
///
/// The reveal is skipped in power-save mode and when the platform asks for
/// reduced motion, so the full text is always available immediately there.
class _NarrationLog extends ConsumerStatefulWidget {
  final List<String> brief;
  final List<String> feedback;

  const _NarrationLog({
    super.key,
    required this.brief,
    required this.feedback,
  });

  @override
  ConsumerState<_NarrationLog> createState() => _NarrationLogState();
}

class _NarrationLogState extends ConsumerState<_NarrationLog> {
  final _scroll = ScrollController();
  Timer? _timer;
  int _shown = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_timer != null || _shown > 0) return;
    final instant = MediaQuery.disableAnimationsOf(context) ||
        ref.read(performanceModeProvider) == PerformanceMode.powerSave;
    if (instant) {
      _shown = widget.brief.length;
      return;
    }
    _timer = Timer.periodic(const Duration(milliseconds: 70), (t) {
      if (!mounted) return;
      _setShown(_shown + 1);
      if (_shown >= widget.brief.length) t.cancel();
    });
  }

  void _setShown(int value) {
    setState(() => _shown = value.clamp(0, widget.brief.length));
    _scrollToEnd();
  }

  @override
  void didUpdateWidget(covariant _NarrationLog old) {
    super.didUpdateWidget(old);
    if (old.feedback.length != widget.feedback.length) {
      // Feedback means the learner acted: reveal the rest of the brief now.
      _timer?.cancel();
      _shown = widget.brief.length;
      _scrollToEnd();
    }
  }

  void _scrollToEnd() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.jumpTo(_scroll.position.maxScrollExtent);
      }
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final lines = [
      ...widget.brief.take(_shown),
      if (_shown >= widget.brief.length && widget.feedback.isNotEmpty) '',
      if (_shown >= widget.brief.length) ...widget.feedback,
    ];
    return GestureDetector(
      // Tap the log to skip NAVI's typing.
      onTap: () {
        _timer?.cancel();
        _setShown(widget.brief.length);
      },
      child: ListView.builder(
        controller: _scroll,
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
        itemCount: lines.length,
        itemBuilder: (_, i) => _LogLine(lines[i]),
      ),
    );
  }
}

class _LogLine extends StatelessWidget {
  final String text;
  const _LogLine(this.text);

  @override
  Widget build(BuildContext context) {
    final Color color;
    if (text.startsWith('  ✗')) {
      color = CyberpunkColors.error;
    } else if (text.startsWith('>>')) {
      color = CyberpunkColors.green;
    } else if (text.startsWith('   SN')) {
      color = CyberpunkColors.cyanDim;
    } else if (text.startsWith('>')) {
      color = CyberpunkColors.cyan;
    } else {
      color = CyberpunkColors.amber.withValues(alpha: 0.9);
    }
    return Text(
      text,
      style: TextStyle(
        color: color,
        fontSize: 11,
        fontFamily: _mono,
        height: 1.6,
        letterSpacing: 0.3,
      ),
    );
  }
}

// ── Button ────────────────────────────────────────────────────────────────

class _DemoButton extends StatelessWidget {
  final String label;
  final VoidCallback? onTap;
  final Color accent;
  final bool filled;

  const _DemoButton({
    required this.label,
    required this.onTap,
    this.accent = CyberpunkColors.cyan,
    this.filled = false,
  });

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    final a = enabled ? accent : CyberpunkColors.textSecondary;
    return Semantics(
      button: true,
      enabled: enabled,
      label: label,
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 40),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: filled && enabled ? a.withValues(alpha: 0.16) : null,
            border: Border.all(
              color: a.withValues(alpha: enabled ? 0.7 : 0.25),
            ),
          ),
          child: Text(
            '[ $label ]',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: a.withValues(alpha: enabled ? 1 : 0.4),
              fontSize: 10.5,
              letterSpacing: 1.5,
              fontFamily: _mono,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
    );
  }
}
