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
import '../../board/widgets/game_layout.dart';
import '../../../services/saved_game_service.dart';
import '../widgets/resume_game_dialog.dart';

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
    final displayName = rawName.isNotEmpty ? rawName.toUpperCase() : 'ANONYMOUS';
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
            : (gameState.phase == GamePhase.finished ||
                    gameState.phase == GamePhase.scoring)
                ? _ResumeGameOverPanel(
                    state: gameState,
                    onBack: () => context.go(Routes.lobby),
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

/// Client-side join screen for a restore room with ≥ 3 players.
///
/// The joining player selects which slot they occupied in the saved game.
/// For 2-player saves the slot is auto-assigned by the server; this widget
/// is only shown when [save.playerCount] > 2.
class JoinResumeScreen extends ConsumerStatefulWidget {
  final SavedGame save;
  final ResumeGameMode mode;

  /// For wired: the room code shared by the host.
  final String roomCode;

  /// The host's slot index (already claimed; greyed out in the picker).
  final int hostSlotIndex;

  const JoinResumeScreen({
    super.key,
    required this.save,
    required this.mode,
    required this.roomCode,
    required this.hostSlotIndex,
  });

  @override
  ConsumerState<JoinResumeScreen> createState() => _JoinResumeScreenState();
}

class _JoinResumeScreenState extends ConsumerState<JoinResumeScreen> {
  Position? _lastPlaced;
  final _attackGlitch = ValueNotifier<int>(0);
  bool _claimSent = false;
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
    // For 2-player saves, auto-claim is done by server; for ≥3 show picker.
    WidgetsBinding.instance.addPostFrameCallback((_) => _connect());
  }

  void _leaveToLobby(BuildContext context) {
    _leaveSession?.call();
    _leaveSession = null;
    context.go(Routes.lobby);
  }

  Future<void> _connect() async {
    if (!mounted) return;
    final auth = ref.read(authProvider).valueOrNull;
    final playerId = auth?.playerId ?? const Uuid().v4();
    final rawName = auth?.displayName ?? '';
    final displayName = rawName.isNotEmpty ? rawName.toUpperCase() : 'ANONYMOUS';

    if (widget.mode == ResumeGameMode.wired) {
      final notifier = ref.read(wiredGameProvider.notifier);
      final future = notifier.joinWithCode(
        roomCode: widget.roomCode,
        playerId: playerId,
        displayName: displayName,
      );
      final sid = notifier.sessionId;
      _leaveSession = () => notifier.leave(onlyIfSessionId: sid);
      await future;
    }
    // LAN join: handled differently (via discovery + LanJoinScreen flow).
  }

  void _claimSlot(int slotIndex) {
    if (_claimSent) return;
    _claimSent = true;
    if (widget.mode == ResumeGameMode.wired) {
      ref.read(wiredGameProvider.notifier).claimSlot(slotIndex);
    } else {
      ref.read(lanGameProvider.notifier).claimSlot(slotIndex);
    }
  }

  Future<void> _saveGame(GameState gs, String localPlayerId) async {
    final playerIdx = gs.players.indexWhere((p) => p.id == localPlayerId);
    final saverIdx = playerIdx >= 0 ? playerIdx : 0;
    await SavedGameService.save(
      state: gs,
      saverPlayerIndex: saverIdx,
      label: widget.save.label,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
      content: Text('GAME_SAVED  ·  resume from lobby',
          style: TextStyle(fontFamily: 'monospace')),
      duration: Duration(seconds: 2),
      backgroundColor: Color(0xFF0D2B1A),
    ));
  }

  @override
  Widget build(BuildContext context) {
    if (widget.mode == ResumeGameMode.wired) {
      final ws = ref.watch(wiredGameCoreProvider);
      return _buildScaffold(_buildWiredBody(context, ws));
    } else {
      final ls = ref.watch(lanGameCoreProvider);
      return _buildScaffold(_buildLanBody(context, ls));
    }
  }

  Widget _buildScaffold(Widget body) => Scaffold(
        backgroundColor: CyberpunkColors.background,
        body: GlitchOverlay(burstSignal: _attackGlitch, child: body),
      );

  Widget _buildWiredBody(BuildContext context, WiredGameState ws) {
    if (ws.status == WiredStatus.waiting && !_claimSent && widget.save.playerCount > 2) {
      // Show player picker after connecting.
      WidgetsBinding.instance.addPostFrameCallback((_) => _showPicker());
    }
    return _buildCommonBody(
      context,
      gameState: ws.gameState,
      localPlayerId: ws.localPlayerId,
      logLinesProvider: wiredGameLogProvider,
      serverTurnStartedAt: ws.serverTurnStartedAt,
      isPlaying: ws.status == WiredStatus.playing,
      isOver: ws.status == WiredStatus.over,
      isError: ws.status == WiredStatus.error,
      errorMsg: ws.errorMessage,
      onPass: () => ref.read(wiredGameProvider.notifier).pass(),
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
  }

  Widget _buildLanBody(BuildContext context, LanGameState ls) {
    if (ls.status == LanGameStatus.waiting && !_claimSent && widget.save.playerCount > 2) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _showPicker());
    }
    return _buildCommonBody(
      context,
      gameState: ls.gameState,
      localPlayerId: ls.localPlayerId,
      logLinesProvider: lanGameLogProvider,
      isPlaying: ls.status == LanGameStatus.playing,
      isOver: ls.status == LanGameStatus.over,
      isError: ls.status == LanGameStatus.error,
      errorMsg: ls.errorMessage,
      onPass: () => ref.read(lanGameProvider.notifier).pass(),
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

  Widget _buildCommonBody(
    BuildContext context, {
    required GameState? gameState,
    required String localPlayerId,
    required ProviderListenable<List<String>> logLinesProvider,
    required bool isPlaying,
    required bool isOver,
    required bool isError,
    String? errorMsg,
    DateTime? serverTurnStartedAt,
    required VoidCallback onPass,
    required void Function(Position) onPlace,
    required void Function(AttackAction) onAttack,
    void Function(String)? onChatSend,
  }) {
    if (isError) {
      return _ResumeErrorPanel(
        message: errorMsg ?? 'UNKNOWN_ERROR',
        onBack: () => _leaveToLobby(context),
      );
    }
    if (isOver && gameState != null) {
      return _ResumeGameOverPanel(
        state: gameState,
        onBack: () => _leaveToLobby(context),
      );
    }
    if (isPlaying && gameState != null) {
      return GameLayout(
        state: gameState,
        localPlayerId: localPlayerId,
        statusLabel: 'RESUME:${widget.roomCode}',
        attackBurst: _attackGlitch,
        logLinesProvider: logLinesProvider,
        lastPlaced: _lastPlaced,
        serverTurnStartedAt: serverTurnStartedAt,
        onExit: () => _leaveToLobby(context),
        onPass: onPass,
        onSave: () => _saveGame(gameState, localPlayerId),
        onPlace: onPlace,
        onAttack: onAttack,
        onChatSend: onChatSend,
      );
    }
    return _ResumeBootScreen(onCancel: () => _leaveToLobby(context));
  }

  bool _pickerShown = false;

  void _showPicker() {
    if (_pickerShown || !mounted) return;
    _pickerShown = true;
    showGeneralDialog(
      context: context,
      barrierDismissible: false,
      barrierLabel: 'pick',
      barrierColor: Colors.black.withValues(alpha: 0.85),
      transitionDuration: const Duration(milliseconds: 160),
      transitionBuilder: (ctx, anim, _, child) => FadeTransition(
        opacity: anim,
        child: child,
      ),
      pageBuilder: (ctx, _, __) => PlayerSlotPickerDialog(
        players: widget.save.state.players,
        claimedSlots: {widget.hostSlotIndex},
        onClaim: _claimSlot,
      ),
    );
  }
}

// ── Small helper screens ──────────────────────────────────────────────────

class _ResumeBootScreen extends StatelessWidget {
  final String label;
  final VoidCallback? onCancel;

  const _ResumeBootScreen({
    this.label = 'ESTABLISHING_UPLINK...',
    this.onCancel,
  });

  @override
  Widget build(BuildContext context) => Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(
                color: CyberpunkColors.cyan, strokeWidth: 1.5),
            const SizedBox(height: 16),
            Text(
              label,
              style: const TextStyle(
                color: CyberpunkColors.cyanDim,
                fontSize: 10,
                letterSpacing: 2,
                fontFamily: 'monospace',
              ),
            ),
            if (onCancel != null) ...[
              const SizedBox(height: 24),
              TextButton(
                onPressed: onCancel,
                child: const Text(
                  '< CANCEL',
                  style: TextStyle(
                    color: CyberpunkColors.cyanDim,
                    fontSize: 9,
                    fontFamily: 'monospace',
                    letterSpacing: 1.5,
                  ),
                ),
              ),
            ],
          ],
        ),
      );
}

class _ResumeWaitingPanel extends StatelessWidget {
  final SavedGame save;
  final String roomCode;
  final int connectedCount;
  final VoidCallback onBack;

  const _ResumeWaitingPanel({
    required this.save,
    required this.roomCode,
    required this.connectedCount,
    required this.onBack,
  });

  @override
  Widget build(BuildContext context) {
    final totalPlayers = save.state.players.length;
    final needed = totalPlayers - connectedCount;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '// RESTORE_SESSION',
              style: TextStyle(
                color: CyberpunkColors.cyan,
                fontSize: 16,
                letterSpacing: 3,
                fontFamily: 'monospace',
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              save.label,
              style: const TextStyle(
                color: CyberpunkColors.textSecondary,
                fontSize: 9,
                letterSpacing: 1.5,
                fontFamily: 'monospace',
              ),
            ),
            const SizedBox(height: 24),
            Container(
              height: 1,
              color: CyberpunkColors.cyanDim.withValues(alpha: 0.18),
            ),
            const SizedBox(height: 20),
            const Text(
              'ROOM_CODE:',
              style: TextStyle(
                color: CyberpunkColors.textSecondary,
                fontSize: 9,
                letterSpacing: 2,
                fontFamily: 'monospace',
              ),
            ),
            const SizedBox(height: 4),
            Text(
              roomCode,
              style: const TextStyle(
                color: CyberpunkColors.magenta,
                fontSize: 28,
                letterSpacing: 8,
                fontFamily: 'monospace',
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 20),
            Text(
              needed > 0
                  ? 'Waiting for $needed more ${needed == 1 ? 'player' : 'players'} to reconnect...'
                  : 'All players connected — restoring game...',
              style: const TextStyle(
                color: CyberpunkColors.textSecondary,
                fontSize: 10,
                letterSpacing: 1,
                fontFamily: 'monospace',
              ),
            ),
            const SizedBox(height: 8),
            Text(
              'Original players:  ${save.state.players.map((p) => p.displayName).join('  ·  ')}',
              style: TextStyle(
                color: CyberpunkColors.cyanDim.withValues(alpha: 0.70),
                fontSize: 8.5,
                fontFamily: 'monospace',
                letterSpacing: 0.5,
              ),
            ),
            const Spacer(),
            GestureDetector(
              onTap: onBack,
              child: const Text(
                '< BACK_TO_LOBBY',
                style: TextStyle(
                  color: CyberpunkColors.textDim,
                  fontSize: 9,
                  fontFamily: 'monospace',
                  letterSpacing: 1.5,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ResumeGameOverPanel extends StatelessWidget {
  final GameState state;
  final List<String> logLines;
  final VoidCallback onBack;

  const _ResumeGameOverPanel({
    required this.state,
    this.logLines = const [],
    required this.onBack,
  });

  @override
  Widget build(BuildContext context) {
    final scores = Scorer.areaScore(state.board);

    final playerScores = [
      for (int i = 0; i < state.players.length; i++)
        (
          player: state.players[i],
          score: (scores[StoneColor.fromIndex(i)] ?? 0) +
              (state.captureCount[state.players[i].id] ?? 0),
        ),
    ];
    playerScores.sort((a, b) => b.score.compareTo(a.score));
    final winner = playerScores.isNotEmpty ? playerScores.first : null;

    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: context.s(420)),
        child: Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: const Color(0xFF050D15),
            border: Border.all(color: CyberpunkColors.cyanDim, width: 1.5),
            boxShadow: [
              BoxShadow(
                color: CyberpunkColors.cyan.withValues(alpha: 0.15),
                blurRadius: 16,
                spreadRadius: 2,
              ),
            ],
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                '╔══ GAME_OVER.log ══╗',
                style: TextStyle(
                  color: CyberpunkColors.cyan,
                  fontSize: 15,
                  letterSpacing: 2,
                  fontFamily: 'monospace',
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 16),
              if (winner != null) ...[
                Text(
                  '>> WINNER: ${winner.player.displayName}',
                  style: const TextStyle(
                    color: CyberpunkColors.green,
                    fontSize: 13,
                    letterSpacing: 1.5,
                    fontFamily: 'monospace',
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 12),
                ...playerScores.map(
                  (ps) => Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Row(
                      children: [
                        Text(
                          '   ${ps.player.displayName.padRight(14)}',
                          style: TextStyle(
                            color: ps == winner
                                ? Colors.white
                                : CyberpunkColors.textSecondary,
                            fontSize: 11,
                            fontFamily: 'monospace',
                          ),
                        ),
                        const Spacer(),
                        Text(
                          '${ps.score.toString().padLeft(4)} PTS',
                          style: TextStyle(
                            color: ps == winner
                                ? CyberpunkColors.amber
                                : CyberpunkColors.textDim,
                            fontSize: 11,
                            fontFamily: 'monospace',
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              if (logLines.isNotEmpty) ...[
                const SizedBox(height: 20),
                const Text(
                  '// TERMINAL_LOGS',
                  style: TextStyle(
                    color: CyberpunkColors.cyanDim,
                    fontSize: 9,
                    letterSpacing: 2,
                    fontFamily: 'monospace',
                  ),
                ),
                const SizedBox(height: 6),
                Container(
                  padding: const EdgeInsets.all(8),
                  color: const Color(0xFF030810),
                  height: 80,
                  child: ListView(
                    reverse: true,
                    children: logLines.reversed
                        .take(6)
                        .map(
                          (l) => Text(
                            l,
                            style: TextStyle(
                              color: CyberpunkColors.green.withValues(alpha: 0.75),
                              fontSize: 8.5,
                              fontFamily: 'monospace',
                              height: 1.4,
                            ),
                          ),
                        )
                        .toList(),
                  ),
                ),
              ],
              const SizedBox(height: 24),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF0D2535),
                    side: const BorderSide(color: CyberpunkColors.cyan),
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                  onPressed: onBack,
                  child: const Text(
                    '< BACK_TO_LOBBY',
                    style: TextStyle(
                      color: CyberpunkColors.cyan,
                      fontSize: 11,
                      letterSpacing: 2,
                      fontFamily: 'monospace',
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ResumeErrorPanel extends StatelessWidget {
  final String message;
  final VoidCallback onBack;

  const _ResumeErrorPanel({required this.message, required this.onBack});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'RESTORE_FAILED',
              style: TextStyle(
                color: CyberpunkColors.error,
                fontSize: 16,
                letterSpacing: 3,
                fontFamily: 'monospace',
              ),
            ),
            const SizedBox(height: 12),
            Text(
              message,
              style: const TextStyle(
                color: CyberpunkColors.textSecondary,
                fontSize: 10,
                fontFamily: 'monospace',
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            ElevatedButton(
              onPressed: onBack,
              child: const Text('< BACK_TO_LOBBY'),
            ),
          ],
        ),
      ),
    );
  }
}
