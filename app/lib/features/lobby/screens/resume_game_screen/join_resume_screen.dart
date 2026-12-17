part of '../resume_game_screen.dart';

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
    final displayName =
        rawName.isNotEmpty ? rawName.toUpperCase() : 'ANONYMOUS';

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
    if (ws.status == WiredStatus.waiting &&
        !_claimSent &&
        widget.save.playerCount > 2) {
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
    if (ls.status == LanGameStatus.waiting &&
        !_claimSent &&
        widget.save.playerCount > 2) {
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
