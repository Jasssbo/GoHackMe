import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_engine/go_engine.dart';
import 'package:go_router/go_router.dart';
import 'package:uuid/uuid.dart';

import '../../../core/router/app_router.dart';
import '../../../core/theme/cyberpunk_colors.dart';
import '../../../core/theme/ui_scale.dart';
import '../../../core/widgets/glitch_overlay.dart';
import '../../auth/providers/auth_provider.dart';
import '../../board/providers/wired_game_provider.dart';
import '../../board/providers/lan_game_provider.dart';
import '../../board/providers/local_game_provider.dart';
import '../../board/widgets/game_end_stinger.dart';
import '../../board/widgets/game_layout.dart';
import '../../board/widgets/layout/terminal_log_severity.dart';
import '../../../services/saved_game_service.dart';
import '../widgets/resume_game_dialog.dart';

part 'resume_game_screen/join_resume_screen.dart';
part 'resume_game_screen/resume_panels.dart';

// ── ResumeGameMode ────────────────────────────────────────────────────────

enum ResumeGameMode { solo, lan, wired }

// ── ResumeGameScreen ──────────────────────────────────────────────────────

/// Host-side screen that opens a new room seeded with a [SavedGame].
///
/// After the room is ready the host is already assigned to [SavedGame.saverPlayerIndex].
/// Other players join normally and — for 3/4-player games — are shown the
/// [PlayerSlotPickerDialog] to claim their slot.
class ResumeGameScreen extends ConsumerStatefulWidget {
  final SavedGame save;
  final ResumeGameMode mode;

  const ResumeGameScreen({
    super.key,
    required this.save,
    required this.mode,
  });

  @override
  ConsumerState<ResumeGameScreen> createState() => _ResumeGameScreenState();
}

class _ResumeGameScreenState extends ConsumerState<ResumeGameScreen> {
  Position? _lastPlaced;
  final _attackGlitch = ValueNotifier<int>(0);
  bool _restoreSent = false;
  VoidCallback? _leaveSession;

  @override
  void dispose() {
    _attackGlitch.dispose();
    _leaveSession?.call();
    _leaveSession = null;
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _init());
  }

  void _leaveToLobby(BuildContext context) {
    _leaveSession?.call();
    _leaveSession = null;
    context.go(Routes.lobby);
  }

  Future<void> _init() async {
    if (!mounted) return;
    final save = widget.save;

    // ── Solo mode: restore directly into LocalGameNotifier ────────────────
    if (widget.mode == ResumeGameMode.solo) {
      ref.read(localGameProvider.notifier).restoreGame(
            savedState: save.state,
            humanSlotIndex: save.saverPlayerIndex,
          );
      return;
    }

    final auth = ref.read(authProvider).valueOrNull;
    final playerId = auth?.playerId ?? const Uuid().v4();
    final rawName = auth?.displayName ?? '';
    final displayName =
        rawName.isNotEmpty ? rawName.toUpperCase() : 'ANONYMOUS';
    final totalPlayers = save.state.players.length;

    if (widget.mode == ResumeGameMode.wired) {
      final notifier = ref.read(wiredGameProvider.notifier);
      final future = notifier.openAsHost(
        playerId: playerId,
        displayName: displayName,
        boardSize: save.boardSize,
        maxPlayers: totalPlayers,
      );
      final sid = notifier.sessionId;
      _leaveSession = () => notifier.leave(onlyIfSessionId: sid);
      await future;
    } else {
      final notifier = ref.read(lanGameProvider.notifier);
      final future = notifier.startAsHost(
        playerId: playerId,
        displayName: displayName,
        boardSize: save.boardSize,
        maxPlayers: totalPlayers,
      );
      final sid = notifier.sessionId;
      _leaveSession = () => notifier.leave(onlyIfSessionId: sid);
      await future;
    }
  }

  /// Sends the restoreGame message once the transport is ready.
  void _sendRestore() {
    if (!mounted || _restoreSent || widget.mode == ResumeGameMode.solo) return;
    _restoreSent = true;
    if (widget.mode == ResumeGameMode.wired) {
      ref.read(wiredGameProvider.notifier).restoreGame(
            widget.save.state,
            widget.save.saverPlayerIndex,
          );
    } else {
      ref.read(lanGameProvider.notifier).restoreGame(
            widget.save.state,
            widget.save.saverPlayerIndex,
          );
    }
  }

  Future<void> _saveGame(GameState gs, String localPlayerId) async {
    final playerIdx = gs.players.indexWhere((p) => p.id == localPlayerId);
    final saverIdx = playerIdx >= 0 ? playerIdx : widget.save.saverPlayerIndex;
    await SavedGameService.save(
      state: gs,
      saverPlayerIndex: saverIdx,
      label: widget.save.label,
    );
    if (!mounted) return;
    // ignore: use_build_context_synchronously
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
      content: Text('GAME_SAVED  ·  resume from lobby',
          style: TextStyle(fontFamily: 'monospace')),
      duration: Duration(seconds: 2),
      backgroundColor: Color(0xFF0D2B1A),
    ));
  }

  @override
  Widget build(BuildContext context) {
    if (widget.mode == ResumeGameMode.solo) {
      return _buildSolo(context);
    } else if (widget.mode == ResumeGameMode.wired) {
      return _buildWired(context);
    } else {
      return _buildLan(context);
    }
  }

  // ── Solo build ────────────────────────────────────────────────────────────

  Widget _buildSolo(BuildContext context) {
    final gameState = ref.watch(localGameProvider);
    final notifier = ref.read(localGameProvider.notifier);

    return Scaffold(
      backgroundColor: CyberpunkColors.background,
      body: GlitchOverlay(
        burstSignal: _attackGlitch,
        child: gameState == null
            ? _ResumeBootScreen(onCancel: () => context.go(Routes.lobby))
            : gameState.phase == GamePhase.scoring
                ? GameEndStinger(
                    state: gameState,
                    localPlayerId: notifier.humanId,
                    child: _ResumeGameOverPanel(
                      state: gameState,
                      onBack: () => context.go(Routes.lobby),
                    ),
                  )
                : GameLayout(
                    state: gameState,
                    localPlayerId: notifier.humanId,
                    statusLabel: 'CLOSED::CIRCUIT',
                    attackBurst: _attackGlitch,
                    logLinesProvider: localGameLogProvider,
                    lastPlaced: _lastPlaced,
                    onExit: () {
                      ref.read(localGameLogProvider.notifier).clear();
                      context.go(Routes.lobby);
                    },
                    onPass: () => notifier.pass(),
                    onSave: () => _saveGame(gameState, notifier.humanId),
                    onPlace: (pos) {
                      if (gameState.currentPlayerId != notifier.humanId) return;
                      setState(() => _lastPlaced = pos);
                      notifier.placeStone(pos);
                    },
                    onAttack: (action) {
                      _attackGlitch.value++;
                      notifier.launchAttack(action);
                    },
                    onUndo: notifier.canUndo ? () => notifier.undo() : null,
                  ),
      ),
    );
  }

  // ── Wired build ───────────────────────────────────────────────────────────

  Widget _buildWired(BuildContext context) {
    final ws = ref.watch(wiredGameCoreProvider);

    // Send restoreGame as soon as we are in waiting phase.
    if (ws.status == WiredStatus.waiting && !_restoreSent) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _sendRestore());
    }

    return Scaffold(
      backgroundColor: const Color(0xFF06040F),
      body: GlitchOverlay(
        burstSignal: _attackGlitch,
        child: _buildWiredBody(context, ws),
      ),
    );
  }

  Widget _buildWiredBody(BuildContext context, WiredGameState ws) {
    switch (ws.status) {
      case WiredStatus.idle:
      case WiredStatus.connecting:
        return _ResumeBootScreen(onCancel: () => _leaveToLobby(context));
      case WiredStatus.waking:
        return _ResumeBootScreen(
          label: 'WAKING_UP_SERVER...',
          onCancel: () => _leaveToLobby(context),
        );

      case WiredStatus.waiting:
        return _ResumeWaitingPanel(
          save: widget.save,
          roomCode: ws.roomCode,
          connectedCount: ws.connectedPlayers.length,
          onBack: () => _leaveToLobby(context),
        );

      case WiredStatus.playing:
        final gs = ws.gameState!;
        return GameLayout(
          state: gs,
          localPlayerId: ws.localPlayerId,
          statusLabel: 'THE_WIRED:${ws.roomCode}',
          attackBurst: _attackGlitch,
          logLinesProvider: wiredGameLogProvider,
          lastPlaced: _lastPlaced,
          serverTurnStartedAt: ws.serverTurnStartedAt,
          onExit: () => _leaveToLobby(context),
          onPass: () => ref.read(wiredGameProvider.notifier).pass(),
          onSave: () => _saveGame(gs, ws.localPlayerId),
          onPlace: (pos) {
            setState(() => _lastPlaced = pos);
            ref.read(wiredGameProvider.notifier).placeStone(pos);
          },
          onAttack: (action) {
            _attackGlitch.value++;
            ref.read(wiredGameProvider.notifier).launchAttack(action);
          },
          onChatSend: (text) =>
              ref.read(wiredGameProvider.notifier).sendChatMessage(text),
        );

      case WiredStatus.over:
        return _ResumeGameOverPanel(
          state: ws.gameState!,
          onBack: () => _leaveToLobby(context),
        );

      case WiredStatus.error:
        return _ResumeErrorPanel(
          message: ws.errorMessage ?? 'UNKNOWN_ERROR',
          onBack: () => _leaveToLobby(context),
        );
    }
  }

  // ── LAN build ─────────────────────────────────────────────────────────────

  Widget _buildLan(BuildContext context) {
    final ls = ref.watch(lanGameCoreProvider);

    // Send restoreGame as soon as we are in waiting phase.
    if (ls.status == LanGameStatus.waiting && !_restoreSent) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _sendRestore());
    }

    return Scaffold(
      backgroundColor: CyberpunkColors.background,
      body: GlitchOverlay(
        burstSignal: _attackGlitch,
        child: _buildLanBody(context, ls),
      ),
    );
  }

  Widget _buildLanBody(BuildContext context, LanGameState ls) {
    switch (ls.status) {
      case LanGameStatus.idle:
        return _ResumeBootScreen(onCancel: () => _leaveToLobby(context));

      case LanGameStatus.error:
        return _ResumeErrorPanel(
          message: ls.errorMessage ?? 'UNKNOWN_ERROR',
          onBack: () => _leaveToLobby(context),
        );

      case LanGameStatus.waiting:
        return _ResumeWaitingPanel(
          save: widget.save,
          roomCode: ls.roomCode,
          connectedCount: ls.connectedPlayers.length,
          onBack: () => _leaveToLobby(context),
        );

      case LanGameStatus.over:
        return Consumer(
          builder: (_, ref, __) => _ResumeGameOverPanel(
            state: ls.gameState!,
            logLines: ref.watch(lanGameLogProvider),
            onBack: () => _leaveToLobby(context),
          ),
        );

      case LanGameStatus.playing:
        final gs = ls.gameState!;
        return GameLayout(
          state: gs,
          localPlayerId: ls.localPlayerId,
          statusLabel: 'LAN:${ls.roomCode}',
          attackBurst: _attackGlitch,
          logLinesProvider: lanGameLogProvider,
          lastPlaced: _lastPlaced,
          onExit: () => _leaveToLobby(context),
          onPass: () => ref.read(lanGameProvider.notifier).pass(),
          onSave: () => _saveGame(gs, ls.localPlayerId),
          onPlace: (pos) {
            setState(() => _lastPlaced = pos);
            ref.read(lanGameProvider.notifier).placeStone(pos);
          },
          onAttack: (action) {
            _attackGlitch.value++;
            ref.read(lanGameProvider.notifier).launchAttack(action);
          },
        );
    }
  }
}

// ── JoinResumeScreen ──────────────────────────────────────────────────────

// ── Small helper screens ──────────────────────────────────────────────────
