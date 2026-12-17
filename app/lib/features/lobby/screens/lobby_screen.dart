import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_engine/go_engine.dart';
import 'package:go_router/go_router.dart';

import '../../../core/location/user_location_service.dart';
import '../../../core/router/app_router.dart';
import '../../../core/theme/cyberpunk_colors.dart';
import '../../../services/audio_service.dart';
import '../../../services/saved_game_service.dart';
import '../../../services/wired_server_service.dart';
import '../../demo/demo_progress_store.dart';
import '../widgets/globe_widget.dart';
import '../widgets/resume_game_dialog.dart';
import 'resume_game_screen.dart';

part 'lobby_screen/terminal_entry.dart';
part 'lobby_screen/dialog_shell.dart';
part 'lobby_screen/setup_dialogs.dart';
part 'lobby_screen/wired_setup_dialog.dart';

/// Main lobby — four ASCII terminal entries; each one opens a focused
/// setup dialog before navigating.
class LobbyScreen extends ConsumerStatefulWidget {
  const LobbyScreen({super.key});

  @override
  ConsumerState<LobbyScreen> createState() => _LobbyScreenState();
}

class _LobbyScreenState extends ConsumerState<LobbyScreen> {
  Timer? _greetingsTimer;

  @override
  void initState() {
    super.initState();
    // ── 4: Greetings — 0.3 s delay so it clears the last connect beep cleanly ─
    _greetingsTimer = Timer(const Duration(milliseconds: 300), () {
      if (mounted) ref.read(audioServiceProvider).playGreetings();
    });
    unawaited(_openDemoOnFirstVisit());
  }

  /// The first time a player ever reaches the lobby, NAVI opens the
  /// DEMO_PROTOCOL tutorial on top of it. Afterwards it lives behind the
  /// `demo` command in the NAVI terminal.
  Future<void> _openDemoOnFirstVisit() async {
    final store = ref.read(demoProgressStoreProvider);
    if (await store.hasSeen()) return;
    // Mark first so a crash or force-quit mid-tutorial never re-traps the
    // player; the demo stays one `demo` command away.
    await store.markSeen();
    if (!mounted) return;
    unawaited(context.push(Routes.demo));
  }

  @override
  void dispose() {
    _greetingsTimer?.cancel();
    _greetingsTimer = null;
    super.dispose();
  }

  // ── Mode pickers ──────────────────────────────────────────────────────────

  void _openNavi() {
    ref.read(audioServiceProvider).playMenuSelect();
    context.push(Routes.navi);
  }

  void _pickSolo() {
    ref.read(audioServiceProvider).playMenuSelect();
    _showSetupDialog(_SoloSetupDialog(
      onConfirm: (size, difficulty, botCount) {
        Navigator.of(context, rootNavigator: true).pop();
        context.push(Routes.solo, extra: {
          'boardSize': size,
          'difficulty': difficulty.name,
          'botCount': botCount,
        });
      },
    ));
  }

  void _pickLan() {
    ref.read(audioServiceProvider).playMenuSelect();
    _showSetupDialog(_LanSetupDialog(
      onHost: (size, players) {
        Navigator.of(context, rootNavigator: true).pop();
        context.push(Routes.lanHost,
            extra: {'boardSize': size, 'maxPlayers': players});
      },
      onJoin: () {
        Navigator.of(context, rootNavigator: true).pop();
        context.push(Routes.lanJoin);
      },
    ));
  }

  void _pickWired() {
    ref.read(audioServiceProvider).playMenuSelect();
    final userLoc = ref.read(userLocationProvider).valueOrNull;
    if (userLoc == null) {
      _showSetupDialog(_CountrySelectionDialog(onComplete: _openWiredSetup));
    } else {
      _openWiredSetup();
    }
  }

  void _openWiredSetup() {
    _showSetupDialog(_WiredSetupDialog(
      onHost: (size, players) {
        Navigator.of(context, rootNavigator: true).pop();
        context.push(Routes.wiredHost,
            extra: {'boardSize': size, 'maxPlayers': players});
      },
      onJoin: (roomCode) {
        Navigator.of(context, rootNavigator: true).pop();
        if (roomCode.isNotEmpty) {
          context.push(Routes.wiredJoin, extra: {'roomCode': roomCode});
        } else {
          context.push(Routes.wiredJoin);
        }
      },
      onChangeLocation: () {
        Navigator.of(context, rootNavigator: true).pop();
        _showSetupDialog(_CountrySelectionDialog(onComplete: _openWiredSetup));
      },
    ));
  }

  void _pickResume() {
    ref.read(audioServiceProvider).playMenuSelect();
    _showSetupDialog(ResumeGameDialog(
      onResume: (save) {
        _showSetupDialog(_ResumeModeDialog(
          save: save,
          onChoose: (mode) {
            Navigator.of(context, rootNavigator: true).pop();
            _resumeWithSave(save, mode);
          },
        ));
      },
    ));
  }

  void _resumeWithSave(SavedGame save, ResumeGameMode mode) {
    Navigator.of(context, rootNavigator: true).popUntil(
      (route) => route.settings.name == null || route.isFirst,
    );
    context.push(
      Routes.resumeGame,
      extra: {'save': save, 'mode': mode},
    );
  }

  void _showSetupDialog(Widget dialog) {
    showGeneralDialog(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'close',
      barrierColor: Colors.black.withValues(alpha: 0.85),
      transitionDuration: const Duration(milliseconds: 160),
      transitionBuilder: (ctx, anim, _, child) => FadeTransition(
        opacity: anim,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.97, end: 1.0).animate(anim),
          child: child,
        ),
      ),
      pageBuilder: (ctx, _, __) => dialog,
    );
  }

  @override
  Widget build(BuildContext context) => _buildMain();

  // ── Main menu ─────────────────────────────────────────────────────────────

  Widget _buildMain() {
    return Scaffold(
      backgroundColor: CyberpunkColors.background,
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 36, 24, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // ── Title ────────────────────────────────────────────
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Text(
                      'GoHackMe',
                      style: TextStyle(
                        color: CyberpunkColors.green.withValues(alpha: 0.95),
                        fontSize: 26,
                        letterSpacing: 8,
                        fontWeight: FontWeight.w700,
                        fontFamily: 'monospace',
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                'PROTOCOL_7  ·  WIRED GO NETWORK',
                style: TextStyle(
                  color: CyberpunkColors.cyanDim.withValues(alpha: 0.80),
                  fontSize: 9,
                  letterSpacing: 3,
                  fontFamily: 'monospace',
                ),
              ),
              const SizedBox(height: 6),
              Container(
                  height: 1,
                  color: CyberpunkColors.cyanDim.withValues(alpha: 0.12)),
              const SizedBox(height: 32),

              // ── 5 terminal entries ───────────────────────────────
              _TerminalEntry(
                index: '01',
                command: 'talk_to_your_navi',
                description: 'ask questions  ·  learn the Wired',
                accent: CyberpunkColors.amber,
                onTap: _openNavi,
              ),
              const SizedBox(height: 10),
              _TerminalEntry(
                index: '02',
                command: 'CLOSED_CIRCUIT',
                description:
                    'solo session  ·  1v1, 1v2 or 1v3 against the machine',
                accent: CyberpunkColors.magenta,
                onTap: _pickSolo,
              ),
              const SizedBox(height: 10),
              _TerminalEntry(
                index: '03',
                command: 'LOCAL_WIRED',
                description: 'LAN multiplayer  ·  same network required',
                accent: CyberpunkColors.green,
                onTap: _pickLan,
              ),
              const SizedBox(height: 10),
              _TerminalEntry(
                index: '04',
                command: 'THE_WIRED',
                description: 'global network  ·  connect to the Wired',
                accent: const Color(0xFF8B5CF6),
                onTap: _pickWired,
              ),
              const SizedBox(height: 10),
              _TerminalEntry(
                index: '05',
                command: 'RESTORE_SESSION',
                description:
                    'resume saved game  ·  continue where you left off',
                accent: CyberpunkColors.cyan,
                onTap: _pickResume,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ── _TerminalEntry ────────────────────────────────────────────────────────

// ── _SetupDialog base helpers ─────────────────────────────────────────────

// ── Resume mode picker ────────────────────────────────────────────────────

// ── Solo setup dialog ─────────────────────────────────────────────────────

// ── LAN setup dialog ──────────────────────────────────────────────────────

// ── Country selection dialog ─────────────────────────────────────────────

// ── Wired setup dialog ────────────────────────────────────────────────────

// ── Selected lobby info card ───────────────────────────────────────────────
