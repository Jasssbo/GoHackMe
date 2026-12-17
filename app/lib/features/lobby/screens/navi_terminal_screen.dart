import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/graphics/graphics_settings_provider.dart';
import '../../../core/location/user_location_service.dart';
import '../../../core/localization/app_localizations.dart';
import '../../../core/performance/performance_provider.dart';
import '../../../core/privacy/privacy_dialog.dart';
import '../../../core/router/app_router.dart';
import '../../../core/theme/cyberpunk_colors.dart';
import '../../../services/audio_service.dart';
import '../widgets/navi_command_parser.dart';

// ── Screen ────────────────────────────────────────────────────────────────

class NaviTerminalScreen extends ConsumerStatefulWidget {
  const NaviTerminalScreen({super.key});

  @override
  ConsumerState<NaviTerminalScreen> createState() => _NaviTerminalScreenState();
}

class _NaviTerminalScreenState extends ConsumerState<NaviTerminalScreen> {
  final List<_TerminalLine> _lines = [];
  final ScrollController _scrollCtrl = ScrollController();
  final TextEditingController _inputCtrl = TextEditingController();
  final FocusNode _focusNode = FocusNode();

  bool _inputEnabled = false;
  bool _isTyping = false;
  String _prevInputText = '';

  @override
  void initState() {
    super.initState();
    _inputCtrl.addListener(_onInputChanged);
    _typeLines(naviGreeting, onDone: () {
      if (mounted) setState(() => _inputEnabled = true);
      _requestFocus();
    });
  }

  @override
  void dispose() {
    _inputCtrl.removeListener(_onInputChanged);
    _scrollCtrl.dispose();
    _inputCtrl.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _onInputChanged() {
    final current = _inputCtrl.text;
    if (current == _prevInputText) return;
    final audio = ref.read(audioServiceProvider);
    if (current.length < _prevInputText.length) {
      audio.playDeleteTypingSound();
    } else if (current.length > _prevInputText.length) {
      audio.playRandomTypingSound();
    }
    _prevInputText = current;
  }

  void _requestFocus() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_focusNode.hasFocus) {
        _focusNode.requestFocus();
      }
    });
  }

  // ── Output helpers ────────────────────────────────────────────────────────

  void _appendLine(String text, {_LineKind kind = _LineKind.navi}) {
    if (!mounted) return;
    setState(() => _lines.add(_TerminalLine(text: text, kind: kind)));
    _scrollToBottom();
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollCtrl.hasClients) {
        _scrollCtrl.animateTo(
          _scrollCtrl.position.maxScrollExtent,
          duration: const Duration(milliseconds: 120),
          curve: Curves.easeOut,
        );
      }
    });
  }

  Future<void> _typeLines(
    List<String> lines, {
    Duration lineDelay = const Duration(milliseconds: 55),
    VoidCallback? onDone,
  }) async {
    _isTyping = true;
    for (final line in lines) {
      if (!mounted) return;
      _appendLine(line);
      await Future<void>.delayed(lineDelay);
    }
    _isTyping = false;
    onDone?.call();
  }

  // ── Input handling ────────────────────────────────────────────────────────

  void _submit() {
    if (!_inputEnabled || _isTyping) return;

    final display = _inputCtrl.text.trim();
    if (display.isEmpty) return;

    ref.read(audioServiceProvider).playMenuSelect();

    _prevInputText = '';
    _inputCtrl.clear();

    _appendLine('> $display', kind: _LineKind.user);

    switch (parseNaviCommand(display)) {
      case NaviExitCommand():
        _appendLine('', kind: _LineKind.navi);
        _appendLine('  Jacking out. See you in the Wired.',
            kind: _LineKind.navi);
        _appendLine('', kind: _LineKind.navi);
        setState(() => _inputEnabled = false);
        Future<void>.delayed(const Duration(milliseconds: 900), () {
          if (mounted) Navigator.of(context).pop();
        });

      case NaviDemoCommand():
        _appendLine('  ...opening a sandbox layer. i\'ll be right there.',
            kind: _LineKind.navi);
        _appendLine('', kind: _LineKind.navi);
        setState(() => _inputEnabled = false);
        Future<void>.delayed(const Duration(milliseconds: 600), () {
          if (!mounted) return;
          context.push(Routes.demo).whenComplete(() {
            if (!mounted) return;
            setState(() => _inputEnabled = true);
            _appendLine('  ...welcome back.', kind: _LineKind.navi);
            _requestFocus();
          });
        });

      case NaviPrivacyCommand():
        PrivacyNoticeDialog.show(context);
        _appendLine('  Opening ZERO_DATA_PRIVACY_POLICY modal...',
            kind: _LineKind.navi);
        _requestFocus();

      case NaviLocationCommand(:final query):
        if (query != null) {
          ref.read(userLocationProvider.notifier).setCountry(query).then((loc) {
            if (!mounted) return;
            _appendLine(
                '  LOCATION_SET :: ${loc.countryName} (${loc.countryCode})',
                kind: _LineKind.navi);
            _appendLine('  CASUAL_IP    :: ${loc.casualIp}',
                kind: _LineKind.navi);
            _appendLine(
                '  GLOBE_PIN    :: LAT ${loc.lat.toStringAsFixed(2)}, LON ${loc.lon.toStringAsFixed(2)}',
                kind: _LineKind.navi);
            _appendLine(
                '  Origin node location updated for the Wired Matchmaking globe.',
                kind: _LineKind.navi);
            _requestFocus();
          });
        } else {
          final current = ref.read(userLocationProvider).valueOrNull;
          if (current != null) {
            _appendLine('  CURRENT LOCATION:', kind: _LineKind.navi);
            _appendLine(
                '  • Country  : ${current.countryName} (${current.countryCode})',
                kind: _LineKind.navi);
            _appendLine('  • Casual IP: ${current.casualIp}',
                kind: _LineKind.navi);
            _appendLine(
                '  • Globe Pin: LAT ${current.lat.toStringAsFixed(2)}, LON ${current.lon.toStringAsFixed(2)}',
                kind: _LineKind.navi);
          } else {
            _appendLine('  NO LOCATION CONFIGURED YET.', kind: _LineKind.navi);
          }
          _appendLine(
              '  Type [location <country>] to set origin location (e.g. location US, location Italy).',
              kind: _LineKind.navi);
          _requestFocus();
        }

      case NaviLangCommand(:final code):
        if (code != null) {
          final lang = AppLanguage.fromCode(code);
          ref.read(localeProvider.notifier).setLanguage(lang);
          _appendLine(
            '  ${AppStrings.tr(lang, 'lang_switched')}${lang.label} (${lang.code})',
            kind: _LineKind.navi,
          );
          _appendLine('  UI strings updated to ${lang.nativeName}.',
              kind: _LineKind.navi);
        } else {
          _appendLine('  SUPPORTED LANGUAGES:', kind: _LineKind.navi);
          for (final l in AppLanguage.values) {
            _appendLine(
                '  • ${l.code.padRight(4)} — ${l.label} (${l.nativeName})',
                kind: _LineKind.navi);
          }
          _appendLine('  Type [lang <code>] to switch language.',
              kind: _LineKind.navi);
        }
        _requestFocus();

      case NaviPerfCommand(:final modeCode):
        if (modeCode != null) {
          final mode = PerformanceMode.fromCode(modeCode);
          ref.read(performanceModeProvider.notifier).setMode(mode);
          _appendLine('  PERFORMANCE_MODE :: ${mode.label}',
              kind: _LineKind.navi);
          _appendLine('  ${mode.description}', kind: _LineKind.navi);
        } else {
          final current = ref.read(performanceModeProvider);
          _appendLine('  CURRENT PERFORMANCE MODE: ${current.label}',
              kind: _LineKind.navi);
          _appendLine('  • high  — Full 60 FPS ambient pulse animations',
              kind: _LineKind.navi);
          _appendLine(
              '  • save  — Power-save static glow mode (0 FPS GPU idle)',
              kind: _LineKind.navi);
          _appendLine('  Type [perf high] or [perf save] to toggle.',
              kind: _LineKind.navi);
        }
        _requestFocus();

      case NaviGfxCommand(:final subcommand, :final value):
        _handleGfxCommand(subcommand, value);
        _requestFocus();

      case NaviStaticResponseCommand(:final lines):
        setState(() => _inputEnabled = false);
        _typeLines(lines, onDone: () {
          if (mounted) {
            setState(() => _inputEnabled = true);
            _requestFocus();
          }
        });

      case NaviUnknownCommand():
        _appendLine(
          '  Unknown query. Type [help] for available commands.',
          kind: _LineKind.navi,
        );
        _appendLine('', kind: _LineKind.navi);
        _requestFocus();
    }
  }

  /// NAVI can only switch between the built-in presets; per-preset tweaks
  /// (bits, FX) live in the in-game DISPLAY_PRESETS dialog.
  void _handleGfxCommand(String? sub, String? val) {
    final notifier = ref.read(graphicsSettingsProvider.notifier);
    final current = ref.read(graphicsSettingsProvider);

    if (sub == null) {
      _appendLine('  GRAPHICS_CONFIG :: ${current.worldStyle.title}',
          kind: _LineKind.navi);
      _appendLine('  • PRESET    : ${current.activePresetLabel}',
          kind: _LineKind.navi);
      _appendLine('  COMMANDS:', kind: _LineKind.navi);
      _appendLine('  • gfx preset <retro|austerity>', kind: _LineKind.navi);
      _appendLine(
          '  Fine-tune a preset in-game from the board\'s preset button.',
          kind: _LineKind.navi);
      return;
    }

    // Accept both `gfx preset austerity` and the shorthand `gfx austerity`.
    final target = sub == 'preset' ? val : sub;
    if (target != null && notifier.applyPreset(target)) {
      final next = ref.read(graphicsSettingsProvider);
      _appendLine('  GFX_PRESET :: ${next.activePresetLabel}',
          kind: _LineKind.navi);
      return;
    }

    _appendLine('  ERR: Unknown preset. Use: gfx preset <retro|austerity>',
        kind: _LineKind.navi);
  }

  // ── Build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: CyberpunkColors.background,
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _requestFocus,
        child: SafeArea(
          child: Column(
            children: [
              // ── Terminal header bar ────────────────────────────────────
              _TerminalHeader(
                onClose: () => Navigator.of(context).pop(),
              ),
              // ── Output area ────────────────────────────────────────────
              Expanded(
                child: ListView.builder(
                  controller: _scrollCtrl,
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
                  itemCount: _lines.length,
                  itemBuilder: (context, i) => _LineWidget(line: _lines[i]),
                ),
              ),
              // ── Blinking cursor row when typing ───────────────────────
              if (_isTyping) const _CursorRow(),
              // ── Input row ─────────────────────────────────────────────
              _InputRow(
                controller: _inputCtrl,
                focusNode: _focusNode,
                enabled: _inputEnabled,
                onSubmit: _submit,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ── Sub-widgets ───────────────────────────────────────────────────────────

enum _LineKind { navi, user }

class _TerminalLine {
  final String text;
  final _LineKind kind;
  const _TerminalLine({required this.text, required this.kind});
}

class _TerminalHeader extends StatelessWidget {
  final VoidCallback onClose;
  const _TerminalHeader({required this.onClose});

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 38,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: CyberpunkColors.amber.withValues(alpha: 0.06),
        border: Border(
          bottom: BorderSide(
            color: CyberpunkColors.amber.withValues(alpha: 0.30),
            width: 1,
          ),
        ),
      ),
      child: Row(
        children: [
          Text(
            'NAVI://terminal',
            style: TextStyle(
              color: CyberpunkColors.amber.withValues(alpha: 0.90),
              fontSize: 9.5,
              letterSpacing: 2.5,
              fontFamily: 'monospace',
              fontWeight: FontWeight.w700,
            ),
          ),
          const Spacer(),
          GestureDetector(
            onTap: onClose,
            child: const Text(
              '[×]',
              style: TextStyle(
                color: Colors.white,
                fontSize: 11,
                letterSpacing: 1,
                fontFamily: 'monospace',
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _LineWidget extends StatelessWidget {
  final _TerminalLine line;
  const _LineWidget({required this.line});

  @override
  Widget build(BuildContext context) {
    final isUser = line.kind == _LineKind.user;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 0.5),
      child: Text(
        line.text,
        style: TextStyle(
          color: isUser
              ? CyberpunkColors.cyan.withValues(alpha: 0.90)
              : CyberpunkColors.amber.withValues(alpha: 0.85),
          fontSize: 11,
          fontFamily: 'monospace',
          height: 1.65,
          letterSpacing: 0.3,
        ),
      ),
    );
  }
}

class _CursorRow extends StatefulWidget {
  const _CursorRow();

  @override
  State<_CursorRow> createState() => _CursorRowState();
}

class _CursorRowState extends State<_CursorRow>
    with SingleTickerProviderStateMixin {
  late final AnimationController _blink;

  @override
  void initState() {
    super.initState();
    _blink = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 530),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _blink.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
      child: AnimatedBuilder(
        animation: _blink,
        builder: (_, __) => Opacity(
          opacity: _blink.value > 0.5 ? 1.0 : 0.0,
          child: Text(
            '▌',
            style: TextStyle(
              color: CyberpunkColors.amber.withValues(alpha: 0.80),
              fontSize: 12,
              fontFamily: 'monospace',
            ),
          ),
        ),
      ),
    );
  }
}

class _InputRow extends StatelessWidget {
  final TextEditingController controller;
  final FocusNode focusNode;
  final bool enabled;
  final VoidCallback onSubmit;

  const _InputRow({
    required this.controller,
    required this.focusNode,
    required this.enabled,
    required this.onSubmit,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      decoration: BoxDecoration(
        border: Border(
          top: BorderSide(
            color: CyberpunkColors.amber.withValues(alpha: 0.20),
            width: 1,
          ),
        ),
      ),
      child: Row(
        children: [
          Text(
            '> ',
            style: TextStyle(
              color: CyberpunkColors.amber
                  .withValues(alpha: enabled ? 0.90 : 0.30),
              fontSize: 12,
              fontFamily: 'monospace',
              fontWeight: FontWeight.w700,
            ),
          ),
          Expanded(
            child: TextField(
              controller: controller,
              focusNode: focusNode,
              enabled: true,
              autofocus: true,
              style: TextStyle(
                color: CyberpunkColors.cyan.withValues(alpha: 0.90),
                fontSize: 12,
                fontFamily: 'monospace',
                letterSpacing: 0.4,
              ),
              decoration: InputDecoration(
                border: InputBorder.none,
                isDense: true,
                contentPadding: EdgeInsets.zero,
                hintText: enabled ? 'type a command...' : '',
                hintStyle: TextStyle(
                  color: CyberpunkColors.amber.withValues(alpha: 0.20),
                  fontSize: 11,
                  fontFamily: 'monospace',
                ),
              ),
              onSubmitted: (_) => enabled ? onSubmit() : null,
              cursorColor: CyberpunkColors.amber,
              cursorWidth: 7,
              cursorHeight: 13,
            ),
          ),
          const SizedBox(width: 8),
          GestureDetector(
            onTap: enabled ? onSubmit : null,
            child: Text(
              '[SEND]',
              style: TextStyle(
                color: enabled
                    ? CyberpunkColors.amber.withValues(alpha: 0.65)
                    : CyberpunkColors.amber.withValues(alpha: 0.18),
                fontSize: 9,
                letterSpacing: 1.5,
                fontFamily: 'monospace',
              ),
            ),
          ),
        ],
      ),
    );
  }
}
