import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../core/router/app_router.dart';
import '../../../core/theme/cyberpunk_colors.dart';
import '../../../services/audio_service.dart';
import '../../../services/name_history_service.dart';
import '../providers/auth_provider.dart';
import '../utils/display_name_validator.dart';
import '../widgets/privacy_link_button.dart';

// ── Boot phase state machine ─────────────────────────────────────────────────

/// Tracks which visual / audio phase the terminal is currently in.
enum _BootPhase {
  /// 1-3 plays in bg; kernel log lines print one by one.
  kernelLog,

  /// 1-5 plays in bg; user-profile lines print one by one.
  userLog,

  /// Typewriter "who are you?" + name guess + input field.
  question,

  /// Sequential connect beeps (3-*); connection log lines print in lockstep.
  connecting,
}

// ── Widget ───────────────────────────────────────────────────────────────────

/// Network authentication terminal — first contact screen.
///
/// Simulates a multi-phase system boot:
///   1. Kernel log lines (audio: 1-3 fast beeps)
///   2. "logging" voice wipes the screen (1-4)
///   3. User-profile log lines (audio: 1-5 fast beeps)
///   4. "who are you?" typewriter (audio: 2)
///   5. User enters name → sequential connect beeps synced to log lines (3-*)
///   6. Navigate to lobby → greetings play (4, in LobbyScreen)
class AuthScreen extends ConsumerStatefulWidget {
  /// Optional deterministic RNG (used in tests for name selection).
  final Random? random;

  const AuthScreen({super.key, this.random});

  @override
  ConsumerState<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends ConsumerState<AuthScreen>
    with TickerProviderStateMixin {
  final _ctrl = TextEditingController();
  final _skipFocusNode = FocusNode();
  late final AnimationController _cursorCtrl;
  bool _cursorOn = true;

  // ── Boot phase ─────────────────────────────────────────────────────────────
  _BootPhase _phase = _BootPhase.kernelLog;

  // ── Phase 1: Kernel log ────────────────────────────────────────────────────
  // Timings are tuned to roughly span the duration of 1-3-bootlogging.mp3.
  // Adjust _kKernelLineMs if your audio is longer/shorter.
  // How long to pause after the screen appears before the first kernel line.
  // Increase if 1-2-booting.mp3 has a long intro; decrease for a snappier feel.
  static const int _kKernelPreDelayMs = 1200;
  // Tuned so 16 lines × 206 ms = 3296 ms ≈ 3.3 s (1-3-bootlogging.mp3).
  static const int _kKernelLineMs     = 206;

  static const _kernelLines = [
    'NAVI:OS 7.1  ·  KERNEL INIT',
    'BIOS HANDOFF  ·  COMPLETE',
    'MEMORY PROBE  ·  SECTORS 0-FF  ·  CLEAN',
    'MEMORY_MAPPED  ·  SECTORS 0-FF  ·  VERIFIED',
    'CPU SCHEDULER  ·  ONLINE',
    'INTERRUPT HANDLER  ·  MAPPED',
    'WIRED_LINK  ·  TOPOLOGY PROBE  .  .  .',
    'SUBNET DISCOVERY  .  .  .  PARTIAL',
    'FILESYSTEM MOUNT  ·  VOLUME_0  ·  OK',
    'NETWORK STACK  ·  INITIALIZED',
    'PROTOCOL STACK  ·  LOADED',
    'PROCESS TABLE  ·  ALLOCATING',
    'KNOWLEDGE_NAVIGATOR  ·  LOAD OK',
    'DAEMON_SERVICES  ·  STARTING',
    'Tachibana General Laboratories  ·  NAVIGATOR CONNECTED',
    'AUTH_SERVICE  ·  STANDING BY',
  ];
  int _kernelStep = 0;

  // ── Phase 2: User profile log ──────────────────────────────────────────────
  // Tuned so 12 lines × 175 ms = 2 100 ms ≈ 2.1 s (1-5-userlogging.mp3 + 1 s buffer).
  static const int _kUserLineMs = 175;

  static const _userLines = [
    'SYSTEM_BOOT v7.1  ·  USER PROFILE MOUNT',
    'USER_AUTH  ·  INITIATING IDENTITY PROTOCOL',
    'SCANNING LOCAL WIRED  .  .  .  ACTIVE',
    'CROSS_REF  ·  SCANNING DIGITAL FOOTPRINT  .  .  .',
    'BEHAVIORAL_MATRIX  ·  LOADING',
    'NETWORK_PRESENCE  ·  SIGNATURE DETECTED',
    'ENTITY  ·  IDENTIFIED',
    'DEVICE_FP  ·  FINGERPRINT ACQUIRED',
    'LOCATION_TRACE  ·  COORDINATES MAPPED',
    'SOCIAL_GRAPH  ·  THREADING',
    'IDENTITY_THREAD  ·  ACTIVE',
    'SURVEILLANCE_NODE  ·  WATCHING',
  ];
  int _userStep = 0;

  // ── Phase 3: "who are you?" question ──────────────────────────────────────
  static const _question = 'who are you?';
  int _questionChars = 0;

  // ── Name guesses (from history) ───────────────────────────────────────────
  List<String> _guessNames = [];
  int _guessStep = 0;
  final List<int> _guessChars = [0]; // at most 1 guess line

  // ── Phase 4: Connecting ────────────────────────────────────────────────────
  // One line per 3-beep*.mp3 file (9 files → 9 lines).
  static const _connectionLines = [
    'INITIATING_CONNECTION  ·  HANDSHAKE',
    'ROUTING  ·  LOCATING NODE',
    'AUTH_TOKEN  ·  GENERATING',
    'FIREWALL  ·  BYPASSING',
    'CHANNEL  ·  ENCRYPTED',
    'WIRED_SYNC  ·  ESTABLISHING',
    'ENTITY_BIND  ·  CONFIRMED',
    'PROTOCOL_7  ·  ACTIVE',
    'LINK  ·  ESTABLISHED',
  ];
  int _connectionStep = 0;

  // ── Input & skip state ───────────────────────────────────────────────────
  bool _inputReady = false;
  String? _warningMsg;
  // Tracks the previous text value so we can detect backspace / delete.
  String _prevText = '';

  List<String> _usedNames = const [];
  bool _historyLoading = true;
  late final Future<void> _historyFuture;
  bool _skipped = false;
  bool _skipInProgress = false;
  final List<Timer> _bootTimers = [];
  final List<Completer<bool>> _bootDelayCompleters = [];

  static final _modifierKeys = <LogicalKeyboardKey>{
    LogicalKeyboardKey.shiftLeft,
    LogicalKeyboardKey.shiftRight,
    LogicalKeyboardKey.controlLeft,
    LogicalKeyboardKey.controlRight,
    LogicalKeyboardKey.altLeft,
    LogicalKeyboardKey.altRight,
    LogicalKeyboardKey.metaLeft,
    LogicalKeyboardKey.metaRight,
    LogicalKeyboardKey.capsLock,
  };

  bool get _canSkipIntro => _usedNames.isNotEmpty;
  bool get _isNameInputActive => _phase == _BootPhase.question && _inputReady;

  // ── Lifecycle ──────────────────────────────────────────────────────────────

  @override
  void initState() {
    super.initState();
    ref.read(audioServiceProvider).beginBootSequence();
    _cursorCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 560),
    )..addStatusListener((s) {
        if (!mounted) return;
        if (s == AnimationStatus.completed) {
          setState(() => _cursorOn = false);
          _cursorCtrl.reverse();
        } else if (s == AnimationStatus.dismissed) {
          setState(() => _cursorOn = true);
          _cursorCtrl.forward();
        }
      })
      ..forward();
    _historyFuture = _loadHistory();
    // Delay until the first frame is painted so that playBootingSound (1-2)
    // fires exactly when the screen becomes visible on the device.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !_skipped) _runBoot();
    });
  }

  @override
  void dispose() {
    _cancelBootTimers();
    _skipFocusNode.dispose();
    _ctrl.dispose();
    _cursorCtrl.dispose();
    super.dispose();
  }

  // ── Sequencing ─────────────────────────────────────────────────────────────

  Future<bool> _bootDelay(Duration d) {
    if (!mounted || _skipped) return Future.value(false);
    final completer = Completer<bool>();
    _bootDelayCompleters.add(completer);
    late final Timer timer;
    timer = Timer(d, () {
      _bootTimers.remove(timer);
      _bootDelayCompleters.remove(completer);
      if (!completer.isCompleted) {
        completer.complete(mounted && !_skipped);
      }
    });
    _bootTimers.add(timer);
    return completer.future;
  }

  void _cancelBootTimers() {
    for (final t in List<Timer>.from(_bootTimers)) {
      t.cancel();
    }
    _bootTimers.clear();
    for (final c in List<Completer<bool>>.from(_bootDelayCompleters)) {
      if (!c.isCompleted) c.complete(false);
    }
    _bootDelayCompleters.clear();
  }

  Future<void> _loadHistory() async {
    try {
      final names = await NameHistoryService.getNames();
      if (!mounted) return;
      final shuffled = List<String>.from(names)
        ..shuffle(widget.random ?? Random());
      setState(() {
        _usedNames = names;
        _historyLoading = false;
        _guessNames = shuffled.take(1).toList();
      });
    } catch (_) {
      if (mounted) {
        setState(() => _historyLoading = false);
      }
    }
  }

  void _onPointerDownSkip() {
    if (_isNameInputActive || _skipped || _skipInProgress) return;
    if (_canSkipIntro || _historyLoading) {
      unawaited(_attemptSkip());
    }
  }

  KeyEventResult _handleSkipKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent || _isNameInputActive || _skipped) {
      return KeyEventResult.ignored;
    }
    if (_modifierKeys.contains(event.logicalKey)) {
      return KeyEventResult.ignored;
    }
    if (_canSkipIntro || _historyLoading) {
      unawaited(_attemptSkip());
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  Future<void> _attemptSkip() async {
    if (_skipped || _skipInProgress || _isNameInputActive) return;
    _skipInProgress = true;
    try {
      if (_historyLoading) {
        await _historyFuture;
      }
      if (!mounted || _skipped || _isNameInputActive) return;
      if (_usedNames.isEmpty) return;

      _skipped = true;
      _cancelBootTimers();

      await ref.read(audioServiceProvider).stopBootSequenceAudio();
      if (!mounted) return;

      if (_phase != _BootPhase.connecting) {
        final pickedName =
            NameHistoryService.pickRandomName(_usedNames, widget.random);
        await ref.read(authProvider.notifier).setDisplayName(pickedName);
      }
      if (mounted) {
        context.go(Routes.lobby);
      }
    } finally {
      _skipInProgress = false;
    }
  }

  /// The full boot sequence runs as a single async chain so every `await`
  /// keeps strict ordering while never blocking the UI thread.
  Future<void> _runBoot() async {
    if (!mounted || _skipped) return;
    final audio = ref.read(audioServiceProvider);

    // ── 1-2: Screen just became visible (called via addPostFrameCallback) ─
    unawaited(audio.playBootingSound());

    // Pre-delay: let the booting sound breathe before any text appears.
    if (!await _bootDelay(const Duration(milliseconds: _kKernelPreDelayMs))) {
      return;
    }

    // ── 1-3: Kernel log beeps start simultaneously with the first line ────
    unawaited(audio.playKernelLogSound());
    setState(() => _kernelStep = 1);

    for (int i = 1; i < _kernelLines.length; i++) {
      if (!await _bootDelay(const Duration(milliseconds: _kKernelLineMs))) {
        return;
      }
      setState(() => _kernelStep = i + 1);
    }

    // ── 1-4: "logging" voice — AWAITED (wipe on return) ───────────────────
    await audio.playLoggingVoiceAndAwait();
    if (!mounted || _skipped) return;

    // Clear kernel lines; switch to user-profile phase.
    setState(() {
      _phase = _BootPhase.userLog;
      _kernelStep = 0;
    });

    // ── 1-5: User profile beeps start simultaneously with the first line ──
    unawaited(audio.playUserLogSound());
    setState(() => _userStep = 1);

    for (int i = 1; i < _userLines.length; i++) {
      if (!await _bootDelay(const Duration(milliseconds: _kUserLineMs))) {
        return;
      }
      setState(() => _userStep = i + 1);
    }

    // Brief pause before "who are you?" appears.
    if (!await _bootDelay(const Duration(milliseconds: 650))) return;

    setState(() => _phase = _BootPhase.question);
    unawaited(_typeGuesses());
  }

  // ── Question phase helpers ─────────────────────────────────────────────────

  Future<void> _typeGuesses() async {
    if (!mounted || _skipped) return;
    if (_guessNames.isEmpty) {
      await _typeQuestion();
      return;
    }
    // 2: voice fires at the very first "are you X?" moment — before guess typing starts.
    unawaited(ref.read(audioServiceProvider).playWhoAreYouVoice());
    await _typeNextGuess(0);
  }

  Future<void> _typeNextGuess(int idx) async {
    if (!mounted || _skipped) return;
    if (idx >= _guessNames.length) {
      if (!await _bootDelay(const Duration(milliseconds: 280))) return;
      await _typeQuestion();
      return;
    }
    final text = 'are you ${_guessNames[idx]}?';
    setState(() => _guessStep = idx + 1);
    for (int i = 1; i <= text.length; i++) {
      if (!await _bootDelay(const Duration(milliseconds: 55))) return;
      setState(() => _guessChars[idx] = i);
    }
    if (!await _bootDelay(const Duration(milliseconds: 380))) return;
    await _typeNextGuess(idx + 1);
  }

  Future<void> _typeQuestion() async {
    if (!mounted || _skipped) return;
    // 2: voice fires here only when there were no guess lines.
    // If guesses existed it already fired at the start of _typeGuesses().
    if (_guessNames.isEmpty) {
      unawaited(ref.read(audioServiceProvider).playWhoAreYouVoice());
    }
    for (int i = 1; i <= _question.length; i++) {
      if (!await _bootDelay(const Duration(milliseconds: 60))) return;
      setState(() => _questionChars = i);
    }
    if (!await _bootDelay(const Duration(milliseconds: 420))) return;
    setState(() => _inputReady = true);
  }

  // ── Input handling ─────────────────────────────────────────────────────────

  void _checkWarning(String value) {
    final audio = ref.read(audioServiceProvider);
    // Play the dedicated delete sound on backspace/delete; random sound otherwise.
    if (value.length < _prevText.length) {
      audio.playDeleteTypingSound();
    } else {
      audio.playRandomTypingSound();
    }
    _prevText = value;

    setState(() {
      _warningMsg = DisplayNameValidator.liveWarning(value);
    });
  }

  Future<void> _enter() async {
    final name = _ctrl.text.trim();
    if (name.isEmpty || _phase == _BootPhase.connecting) return;

    final validationError = DisplayNameValidator.validate(name);
    if (validationError != null) {
      setState(() => _warningMsg = validationError);
      return;
    }

    setState(() {
      _warningMsg = null;
      _phase = _BootPhase.connecting;
      _connectionStep = 0;
    });
    _skipFocusNode.requestFocus();

    await ref.read(authProvider.notifier).setDisplayName(name);
    if (!mounted || _skipped) return;

    final audio = ref.read(audioServiceProvider);
    final beepCount = audio.connectBeepCount;

    for (int i = 0; i < beepCount; i++) {
      if (!mounted || _skipped) return;
      setState(() => _connectionStep = i + 1);
      // Await each beep so the next line only appears when the previous ends.
      await audio.playConnectBeep(i);
    }

    if (mounted && !_skipped) context.go(Routes.lobby);
  }

  // ── Build ──────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Focus(
      focusNode: _skipFocusNode,
      autofocus: true,
      onKeyEvent: _handleSkipKeyEvent,
      // The privacy link sits in a Stack layer ABOVE the skip Listener, so
      // tapping it opens the policy without also skipping the boot intro.
      child: Stack(
        children: [
          Positioned.fill(child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (_) => _onPointerDownSkip(),
        child: Scaffold(
      backgroundColor: CyberpunkColors.background,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(36, 48, 36, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // ── Header ──────────────────────────────────────────────────
              _SystemLabel('GOHACKME:NET  ·  NODE_AUTH_TERMINAL'),
              const SizedBox(height: 6),
              Container(
                height: 1,
                color: CyberpunkColors.cyanDim.withValues(alpha: 0.22),
              ),
              const SizedBox(height: 28),

              // ── Phase 1: Kernel log ─────────────────────────────────────
              if (_phase == _BootPhase.kernelLog) ...[
                ..._kernelLines.take(_kernelStep).map(
                      (l) => Padding(
                        padding: const EdgeInsets.only(bottom: 3),
                        child: Text(
                          l,
                          style: TextStyle(
                            color:
                                CyberpunkColors.green.withValues(alpha: 0.75),
                            fontSize: 9.5,
                            fontFamily: 'monospace',
                            letterSpacing: 1.3,
                            height: 1.7,
                          ),
                        ),
                      ),
                    ),
                if (_kernelStep < _kernelLines.length)
                  _BlinkingCursor(
                    visible: _cursorOn,
                    color: CyberpunkColors.green,
                  ),
              ],

              // ── Phase 2-3: User profile lines ───────────────────────────
              // Hidden during 'connecting' so the terminal clears like a
              // real cls before connection log lines print in.
              if (_phase == _BootPhase.userLog ||
                  _phase == _BootPhase.question) ...[
                ..._userLines.take(_userStep).map(
                      (l) => Padding(
                        padding: const EdgeInsets.only(bottom: 3),
                        child: Text(
                          l,
                          style: TextStyle(
                            color:
                                CyberpunkColors.cyan.withValues(alpha: 0.60),
                            fontSize: 9.5,
                            fontFamily: 'monospace',
                            letterSpacing: 1.3,
                            height: 1.7,
                          ),
                        ),
                      ),
                    ),
                // Blinking cursor only while actively printing user lines.
                if (_phase == _BootPhase.userLog &&
                    _userStep < _userLines.length)
                  _BlinkingCursor(
                    visible: _cursorOn,
                    color: CyberpunkColors.cyan,
                  ),
              ],

              // ── Phase 3: Question + input ────────────────────────────────
              if (_phase == _BootPhase.question) ...[
                const SizedBox(height: 20),

                // "are you X?" guess lines
                for (int gi = 0; gi < _guessStep; gi++) ...[
                  Builder(builder: (context) {
                    final guessText = 'are you ${_guessNames[gi]}?';
                    final visible = _guessChars[gi];
                    final isTyping = visible < guessText.length;
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.baseline,
                        textBaseline: TextBaseline.alphabetic,
                        children: [
                          Text(
                            '> ',
                            style: TextStyle(
                              color: CyberpunkColors.cyanDim
                                  .withValues(alpha: 0.55),
                              fontSize: 14,
                              fontFamily: 'monospace',
                              letterSpacing: 1,
                            ),
                          ),
                          Text(
                            guessText.substring(0, visible),
                            style: TextStyle(
                              color: CyberpunkColors.textPrimary
                                  .withValues(alpha: 0.70),
                              fontSize: 14,
                              fontFamily: 'monospace',
                              letterSpacing: 1.0,
                            ),
                          ),
                          if (isTyping)
                            _BlinkingCursor(
                              visible: _cursorOn,
                              color: CyberpunkColors.cyan,
                              fontSize: 14,
                            ),
                        ],
                      ),
                    );
                  }),
                ],

                // "who are you?" typed out
                if (_questionChars > 0)
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Text(
                        '> ',
                        style: TextStyle(
                          color:
                              CyberpunkColors.cyanDim.withValues(alpha: 0.55),
                          fontSize: 14,
                          fontFamily: 'monospace',
                          letterSpacing: 1,
                        ),
                      ),
                      Text(
                        _question.substring(0, _questionChars),
                        style: const TextStyle(
                          color: CyberpunkColors.textPrimary,
                          fontSize: 14,
                          fontFamily: 'monospace',
                          letterSpacing: 1.0,
                        ),
                      ),
                      if (_questionChars < _question.length)
                        _BlinkingCursor(
                          visible: _cursorOn,
                          color: CyberpunkColors.cyan,
                          fontSize: 14,
                        ),
                    ],
                  ),

                const SizedBox(height: 4),

                // Input line — appears after question finishes typing
                if (_inputReady) ...[
                  const SizedBox(height: 8),
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Text(
                        '> ',
                        style: TextStyle(
                          color:
                              CyberpunkColors.cyanDim.withValues(alpha: 0.55),
                          fontSize: 14,
                          fontFamily: 'monospace',
                          letterSpacing: 1,
                        ),
                      ),
                      Expanded(
                        child: TextField(
                          controller: _ctrl,
                          autofocus: true,
                          cursorColor: CyberpunkColors.cyan,
                          cursorWidth: 2,
                          maxLength: 20,
                          buildCounter: (
                            _, {
                            required currentLength,
                            required isFocused,
                            maxLength,
                          }) =>
                              null,
                          onChanged: _checkWarning,
                          style: const TextStyle(
                            color: CyberpunkColors.textPrimary,
                            fontSize: 14,
                            letterSpacing: 2.0,
                            fontFamily: 'monospace',
                          ),
                          decoration: InputDecoration(
                            border: InputBorder.none,
                            isDense: true,
                            contentPadding: EdgeInsets.zero,
                            hintText: '...',
                            hintStyle: TextStyle(
                              color: CyberpunkColors.textDim
                                  .withValues(alpha: 0.40),
                              fontSize: 14,
                              letterSpacing: 2,
                              fontFamily: 'monospace',
                            ),
                          ),
                          onSubmitted: (_) => _enter(),
                        ),
                      ),
                    ],
                  ),
                  Container(
                    height: 1,
                    color: CyberpunkColors.cyanDim.withValues(alpha: 0.25),
                  ),
                  if (_warningMsg != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      _warningMsg!,
                      style: TextStyle(
                        color: CyberpunkColors.amber.withValues(alpha: 0.80),
                        fontSize: 9,
                        letterSpacing: 1.2,
                        fontFamily: 'monospace',
                      ),
                    ),
                  ],
                  const SizedBox(height: 32),
                  _ConnectButton(label: 'CONNECT', onTap: _enter),
                ],
              ],

              // ── Phase 4: Connecting — connection log ─────────────────────
              if (_phase == _BootPhase.connecting) ...[
                const SizedBox(height: 16),
                ..._connectionLines.take(_connectionStep).map(
                      (l) => Padding(
                        padding: const EdgeInsets.only(bottom: 3),
                        child: Text(
                          l,
                          style: TextStyle(
                            color:
                                CyberpunkColors.green.withValues(alpha: 0.90),
                            fontSize: 9.5,
                            fontFamily: 'monospace',
                            letterSpacing: 1.3,
                            height: 1.7,
                          ),
                        ),
                      ),
                    ),
                if (_connectionStep < _connectionLines.length)
                  _BlinkingCursor(
                    visible: _cursorOn,
                    color: CyberpunkColors.green,
                  ),
              ],

              const Spacer(),

              if (_canSkipIntro && !_isNameInputActive && !_skipped) ...[
                _SystemLabel('[TAP OR PRESS KEY TO SKIP]'),
                const SizedBox(height: 8),
              ],

              // ── Footer ──────────────────────────────────────────────────
              Row(
                children: [
                  _SystemLabel('PROTOCOL_7  ·  THE WIRED'),
                  const Spacer(),
                  _SystemLabel('v0.6.0-β'),
                ],
              ),
            ],
          ),
        ),
      ),
        ),
      )),
          Positioned(
            top: 0,
            right: 0,
            child: SafeArea(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 320),
                child: const PrivacyLinkButton(),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ── _BlinkingCursor ──────────────────────────────────────────────────────────

class _BlinkingCursor extends StatelessWidget {
  final bool visible;
  final Color color;
  final double fontSize;

  const _BlinkingCursor({
    required this.visible,
    required this.color,
    this.fontSize = 9.5,
  });

  @override
  Widget build(BuildContext context) => AnimatedOpacity(
        opacity: visible ? 0.80 : 0.0,
        duration: const Duration(milliseconds: 60),
        child: Text(
          '▌',
          style: TextStyle(
            color: color,
            fontSize: fontSize,
            fontFamily: 'monospace',
          ),
        ),
      );
}

// ── _SystemLabel ─────────────────────────────────────────────────────────────

class _SystemLabel extends StatelessWidget {
  final String text;
  const _SystemLabel(this.text);

  @override
  Widget build(BuildContext context) => Text(
        text,
        style: TextStyle(
          color: CyberpunkColors.cyanDim.withValues(alpha: 0.50),
          fontSize: 8.5,
          letterSpacing: 2,
          fontFamily: 'monospace',
        ),
      );
}

// ── _ConnectButton ───────────────────────────────────────────────────────────

class _ConnectButton extends StatefulWidget {
  final String label;
  final VoidCallback? onTap;
  const _ConnectButton({required this.label, this.onTap});

  @override
  State<_ConnectButton> createState() => _ConnectButtonState();
}

class _ConnectButtonState extends State<_ConnectButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null;
    final c = _hover && enabled ? CyberpunkColors.cyan : CyberpunkColors.cyanDim;
    return MouseRegion(
      onEnter: enabled ? (_) => setState(() => _hover = true) : null,
      onExit: enabled ? (_) => setState(() => _hover = false) : null,
      child: GestureDetector(
        onTap: widget.onTap,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 100),
          padding: const EdgeInsets.symmetric(vertical: 12),
          decoration: BoxDecoration(
            border: Border.all(
              color: c.withValues(alpha: _hover && enabled ? 0.9 : 0.4),
            ),
            color: c.withValues(alpha: _hover && enabled ? 0.10 : 0.02),
          ),
          child: Center(
            child: Text(
              widget.label,
              style: TextStyle(
                color: enabled ? c : c.withValues(alpha: 0.3),
                fontSize: 10,
                letterSpacing: 5,
                fontFamily: 'monospace',
              ),
            ),
          ),
        ),
      ),
    );
  }
}
