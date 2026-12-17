import 'dart:async';

import 'package:flutter/material.dart';
import 'package:uuid/uuid.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_engine/go_engine.dart';
import 'package:go_router/go_router.dart';

import '../../../core/config/app_config.dart';
import '../../../core/lifecycle/app_lifecycle_provider.dart';
import '../../../core/router/app_router.dart';
import '../../../core/theme/cyberpunk_colors.dart';
import '../../../core/widgets/glitch_overlay.dart';
import '../../auth/providers/auth_provider.dart';
import '../providers/wired_game_provider.dart';
import '../../../services/connected_player.dart';
import '../../../services/saved_game_service.dart';
import '../../../services/wired_server_service.dart';
import '../widgets/game_end_stinger.dart';
import '../widgets/game_layout.dart';
import '../widgets/layout/terminal_log_severity.dart';

part 'wired_game_screen/lobby_browser.dart';
part 'wired_game_screen/waiting_panels.dart';
part 'wired_game_screen/result_panels.dart';

// ── Wired accent aliases ───────────────────────────────────────────────────
const _kIndigo = CyberpunkColors.violet;
const _kIndigoDim = CyberpunkColors.violetDim;
const _kIndigoBg = CyberpunkColors.wiredIndigoBg;

// ── WiredGameScreen ────────────────────────────────────────────────────────

/// Internet ("Wired") multiplayer screen.
///
/// [isHost] = true  → creates a new room on the server, shows lobby panel.
/// [isHost] = false → shows lobby browser + code-entry panel; joins a room.
class WiredGameScreen extends ConsumerStatefulWidget {
  final bool isHost;
  final int boardSize;
  final int maxPlayers;

  /// When non-null, the join screen will auto-join this room code immediately.
  final String? initialRoomCode;

  const WiredGameScreen({
    super.key,
    required this.isHost,
    this.boardSize = 19,
    this.maxPlayers = 2,
    this.initialRoomCode,
  });

  @override
  ConsumerState<WiredGameScreen> createState() => _WiredGameScreenState();
}

class _WiredGameScreenState extends ConsumerState<WiredGameScreen> {
  Position? _lastPlaced;
  final _attackGlitch = ValueNotifier<int>(0);

  /// Session-scoped teardown callback; safe to invoke in `dispose()` without [ref].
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
    if (widget.isHost) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _initHost());
    } else if (widget.initialRoomCode != null &&
        widget.initialRoomCode!.isNotEmpty) {
      WidgetsBinding.instance
          .addPostFrameCallback((_) => _onClientJoin(widget.initialRoomCode!));
    }
  }

  Future<void> _initHost() async {
    if (!mounted) return;
    final auth = ref.read(authProvider).valueOrNull;
    final playerId = auth?.playerId ?? const Uuid().v4();
    final rawName = auth?.displayName ?? '';
    final displayName =
        rawName.isNotEmpty ? rawName.toUpperCase() : 'ANONYMOUS';

    final notifier = ref.read(wiredGameProvider.notifier);
    final future = notifier.openAsHost(
      playerId: playerId,
      displayName: displayName,
      boardSize: widget.boardSize,
      maxPlayers: widget.maxPlayers,
    );
    final sid = notifier.sessionId;
    _leaveSession = () => notifier.leave(onlyIfSessionId: sid);
    await future;
  }

  @override
  Widget build(BuildContext context) {
    // Tear down only on actual engine/window exit (`detached`) — never on
    // `inactive`/`paused` (which fire on desktop window unfocus).
    ref.listen<AppLifecycleState>(appLifecycleProvider, (previous, next) {
      if (next == AppLifecycleState.detached) {
        _leaveSession?.call();
        _leaveSession = null;
      }
    });

    final ws = ref.watch(wiredGameCoreProvider);
    return Scaffold(
      backgroundColor: _kIndigoBg,
      body: GlitchOverlay(
        burstSignal: _attackGlitch,
        child: _buildBody(context, ws),
      ),
    );
  }

  Widget _buildBody(BuildContext context, WiredGameState ws) {
    switch (ws.status) {
      case WiredStatus.idle:
        // Host: brief flash before _initHost fires (always keep a cancel escape
        // hatch so desktop windows without a system back button can never lock up).
        // Client: goes straight to lobby browser.
        return widget.isHost
            ? _Spinner(
                label: 'INITIALISING...',
                onCancel: () => _leave(context),
              )
            : _LobbyBrowserScreen(
                onJoin: _onClientJoin,
                onBack: () => _leave(context),
              );

      case WiredStatus.connecting:
        return _Spinner(
          label: 'CONNECTING_TO_SERVER...',
          onCancel: () => _leave(context),
        );

      case WiredStatus.waking:
        return _WakingPanel(onBack: () => _leave(context));

      case WiredStatus.waiting:
        return Consumer(
          builder: (_, ref, __) {
            final logLines = ref.watch(wiredGameLogProvider);
            return ws.role == WiredRole.host
                ? _HostLobbyPanel(
                    roomCode: ws.roomCode,
                    players: ws.connectedPlayers,
                    maxPlayers: ws.maxPlayers,
                    logLines: logLines,
                    canStart: ws.connectedPlayers.length >= 2,
                    onStart: () =>
                        ref.read(wiredGameProvider.notifier).startGame(),
                    onBack: () => _leave(context),
                  )
                : _GuestWaitingPanel(
                    roomCode: ws.roomCode,
                    players: ws.connectedPlayers,
                    logLines: logLines,
                    onBack: () => _leave(context),
                  );
          },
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
          onExit: () => _leave(context),
          onPass: () => ref.read(wiredGameProvider.notifier).pass(),
          onSave: () => _saveGame(ws),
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
          chatMutedProvider: wiredChatMutedProvider,
          onToggleChatMute: () =>
              ref.read(wiredGameProvider.notifier).toggleChatMute(),
          onBlockSender: (name) =>
              ref.read(wiredGameProvider.notifier).blockSender(name),
          onReportSender: (name) =>
              ref.read(wiredGameProvider.notifier).reportSender(name),
        );

      case WiredStatus.over:
        return GameEndStinger(
          state: ws.gameState!,
          localPlayerId: ws.localPlayerId,
          child: Consumer(
            builder: (_, ref, __) => _GameOverPanel(
              state: ws.gameState!,
              logLines: ref.watch(wiredGameLogProvider),
              onBack: () => _leave(context),
            ),
          ),
        );

      case WiredStatus.error:
        return _ErrorPanel(
          message: _friendlyError(ws.errorMessage),
          onBack: () => _leave(context),
        );
    }
  }

  Future<void> _saveGame(WiredGameState ws) async {
    final gs = ws.gameState;
    if (gs == null) return;
    final playerIdx = gs.players.indexWhere((p) => p.id == ws.localPlayerId);
    final saverIdx = playerIdx >= 0 ? playerIdx : 0;
    await SavedGameService.save(
      state: gs,
      saverPlayerIndex: saverIdx,
      label: 'THE_WIRED · ${gs.players.length}P · T${gs.turnNumber}',
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
      content: Text('GAME_SAVED  ·  resume from lobby',
          style: TextStyle(fontFamily: 'monospace')),
      duration: Duration(seconds: 2),
      backgroundColor: Color(0xFF0D1A2B),
    ));
  }

  Future<void> _onClientJoin(String code) async {
    if (!mounted) return;
    final auth = ref.read(authProvider).valueOrNull;
    final playerId = auth?.playerId ?? const Uuid().v4();
    final rawName = auth?.displayName ?? '';
    final displayName =
        rawName.isNotEmpty ? rawName.toUpperCase() : 'ANONYMOUS';

    final notifier = ref.read(wiredGameProvider.notifier);
    final future = notifier.joinWithCode(
      roomCode: code.trim().toUpperCase(),
      playerId: playerId,
      displayName: displayName,
    );
    final sid = notifier.sessionId;
    _leaveSession = () => notifier.leave(onlyIfSessionId: sid);
    await future;
  }

  void _leave(BuildContext context) {
    _leaveSession?.call();
    _leaveSession = null;
    context.go(Routes.lobby);
  }
}

// ── _LobbyBrowserScreen ────────────────────────────────────────────────────

// ── _RoomRow ───────────────────────────────────────────────────────────────

// ── _HostLobbyPanel ────────────────────────────────────────────────────────

// ── _GuestWaitingPanel ─────────────────────────────────────────────────────

// ── _Spinner ───────────────────────────────────────────────────────────────

// ── _WakingPanel ───────────────────────────────────────────────────────────

// ── _Spinner ───────────────────────────────────────────────────────────────

// ── Error code → human-readable message ──────────────────────────────────

// ── _ErrorPanel ────────────────────────────────────────────────────────────

// ── _GameOverPanel ─────────────────────────────────────────────────────────
