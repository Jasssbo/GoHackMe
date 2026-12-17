import 'dart:async';

import '../../../core/localization/app_localizations.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_engine/go_engine.dart';

import '../../../core/graphics/graphics_settings_provider.dart';
import '../../../core/graphics/world_map_config.dart';
import '../../../core/lifecycle/app_lifecycle_provider.dart';
import '../../../core/theme/xp_luna_theme.dart';
import '../../../services/audio_service.dart';
import 'board_widget.dart';
import 'codex/attack_codex_dialog.dart';
import 'codex/preset_switch_button.dart';
import 'layout/attack_deck_widget.dart';
import 'layout/game_status_strip.dart';
import 'layout/glowing_board_border.dart';
import 'layout/terminal_hud_widget.dart';

export 'layout/game_status_strip.dart' show GameStatusStrip, AsciiChip;

part 'game_layout/game_layout_sections.dart';
part 'game_layout/xp_world_menu_strip.dart';

// ── GameLayout ────────────────────────────────────────────────────────────

/// Full Windows XP Luna game window framing the 3D Noir City Go board,
/// attack deck, codex, and terminal/chat HUD.
///
/// Used by [WiredGameScreen], [LanGameScreen], and [LocalGameScreen].
class GameLayout extends ConsumerStatefulWidget {
  final GameState state;
  final String localPlayerId;

  /// Short label shown in the window frame, e.g. "ROOM:XXXX" or "LOCAL".
  final String statusLabel;

  final List<String> logLines;

  /// Optional scoped provider for terminal/chat log lines. When supplied, only
  /// [TerminalHudWidget] watches log updates instead of rebuilding [GameLayout].
  final ProviderListenable<List<String>>? logLinesProvider;

  final Position? lastPlaced;
  final void Function(Position) onPlace;
  final void Function(AttackAction) onAttack;

  /// Called when the player taps the PASS button.
  final VoidCallback? onPass;

  /// Called when the player taps the SAVE button to snapshot the game.
  final VoidCallback? onSave;

  /// Called when the player taps the EXIT button.
  final VoidCallback? onExit;

  /// Increment this to fire a glitch burst on the parent [GlitchOverlay].
  final ValueNotifier<int>? attackBurst;

  /// Optional: called when the player sends a chat message.
  /// When null the chat input is hidden (e.g. local / LAN games).
  final void Function(String)? onChatSend;

  /// Optional scoped provider for chat mute status (Wired mode).
  final ProviderListenable<bool>? chatMutedProvider;

  /// Optional UGC moderation callbacks for Wired chat.
  final VoidCallback? onToggleChatMute;
  final void Function(String senderName)? onBlockSender;
  final void Function(String senderName)? onReportSender;

  /// Optional: called to undo the last move (solo mode only).
  /// When null the UNDO button is hidden.
  final VoidCallback? onUndo;

  /// When non-null, the client seeds the turn countdown from the server's
  /// authoritative start time rather than always resetting to 15 s.
  final DateTime? serverTurnStartedAt;

  const GameLayout({
    super.key,
    required this.state,
    required this.localPlayerId,
    required this.statusLabel,
    this.logLines = const [],
    this.logLinesProvider,
    required this.lastPlaced,
    required this.onPlace,
    required this.onAttack,
    this.onPass,
    this.onSave,
    this.onExit,
    this.attackBurst,
    this.onChatSend,
    this.chatMutedProvider,
    this.onToggleChatMute,
    this.onBlockSender,
    this.onReportSender,
    this.onUndo,
    this.serverTurnStartedAt,
  });

  @override
  ConsumerState<GameLayout> createState() => _GameLayoutState();
}

class _GameLayoutState extends ConsumerState<GameLayout> {
  AttackAction? _pendingPositionAttack;
  late bool _audioMuted;

  // ── Timebomb countdown ────────────────────────────────────────────────────
  Timer? _timebombTimer;
  int _timebombSecondsLeft = 5;

  bool get _isUnderTimebomb =>
      widget.state.currentPlayerId == widget.localPlayerId &&
      widget.state.hasEffect(widget.localPlayerId, AttackType.psyche);

  void _startTimebombIfNeeded() {
    if (!_isUnderTimebomb) return;
    if (_timebombTimer != null && _timebombTimer!.isActive) return;
    _timebombSecondsLeft = 5;
    _timebombTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      final lifecycle = ref.read(appLifecycleProvider);
      if (lifecycle == AppLifecycleState.paused ||
          lifecycle == AppLifecycleState.inactive) {
        return;
      }
      ref.read(audioServiceProvider).playTimebombTick();
      setState(() => _timebombSecondsLeft--);
      if (_timebombSecondsLeft <= 0) {
        t.cancel();
        _timebombTimer = null;
        _pendingPositionAttack = null;
        widget.onPass?.call();
      }
    });
  }

  void _cancelTimebomb() {
    _timebombTimer?.cancel();
    _timebombTimer = null;
  }

  // ── PSYCHE global duration countdown (25 s) ───────────────────────────────
  Timer? _psycheDurationTimer;
  DateTime? _psycheExpiresAtLocal;
  int? _psycheSecondsLeft;

  int _computePsycheSecondsLeft() {
    final exp = _psycheExpiresAtLocal;
    if (exp == null) return 0;
    final remainingMs = exp.difference(DateTime.now().toUtc()).inMilliseconds;
    if (remainingMs <= 0) return 0;
    return ((remainingMs + 999) ~/ 1000)
        .clamp(0, AttackCard.psycheDuration.inSeconds);
  }

  void _syncPsycheDurationTimer() {
    if (!widget.state.hasActivePsyche()) {
      _cancelPsycheDurationTimer();
      return;
    }
    final stateExpiry = widget.state.psycheExpiresAt();
    if (stateExpiry != null) {
      _psycheExpiresAtLocal = stateExpiry;
    } else {
      _psycheExpiresAtLocal ??=
          DateTime.now().toUtc().add(AttackCard.psycheDuration);
    }
    final next = _computePsycheSecondsLeft();
    _psycheSecondsLeft = next > 0 ? next : null;
    if (_psycheSecondsLeft == null) {
      _cancelPsycheDurationTimer();
      return;
    }
    if (_psycheDurationTimer == null || !_psycheDurationTimer!.isActive) {
      _psycheDurationTimer =
          Timer.periodic(const Duration(milliseconds: 500), (t) {
        if (!mounted) {
          t.cancel();
          return;
        }
        final lifecycle = ref.read(appLifecycleProvider);
        if (lifecycle == AppLifecycleState.paused ||
            lifecycle == AppLifecycleState.inactive) {
          return;
        }
        final remaining = _computePsycheSecondsLeft();
        if (remaining <= 0) {
          t.cancel();
          _psycheDurationTimer = null;
          _psycheExpiresAtLocal = null;
          _cancelTimebomb();
          setState(() => _psycheSecondsLeft = null);
        } else if (remaining != _psycheSecondsLeft) {
          setState(() => _psycheSecondsLeft = remaining);
        }
      });
    }
  }

  void _cancelPsycheDurationTimer() {
    _psycheDurationTimer?.cancel();
    _psycheDurationTimer = null;
    _psycheExpiresAtLocal = null;
    _psycheSecondsLeft = null;
  }

  // ── Turn countdown (15 s) ─────────────────────────────────────────────────
  static const _kTurnSeconds = 15;
  Timer? _turnCountdownTimer;
  int _turnSecondsLeft = _kTurnSeconds;
  DateTime? _turnStartedAtLocal;

  int _computeTurnSecondsLeft() {
    final refTime = _turnStartedAtLocal;
    if (refTime == null) return _kTurnSeconds;
    final elapsedMs = DateTime.now().toUtc().difference(refTime).inMilliseconds;
    final remainingMs = _kTurnSeconds * 1000 - elapsedMs;
    if (remainingMs <= 0) return 0;
    return ((remainingMs + 999) ~/ 1000).clamp(0, _kTurnSeconds);
  }

  void _resetTurnCountdown() {
    _turnCountdownTimer?.cancel();
    _turnStartedAtLocal = widget.serverTurnStartedAt ?? DateTime.now().toUtc();
    _turnSecondsLeft = _computeTurnSecondsLeft();
    _turnCountdownTimer =
        Timer.periodic(const Duration(milliseconds: 500), (t) {
      if (!mounted) {
        t.cancel();
        return;
      }
      final remaining = _computeTurnSecondsLeft();
      if (remaining != _turnSecondsLeft) {
        setState(() => _turnSecondsLeft = remaining);
      }
      if (remaining <= 0) t.cancel();
    });
  }

  void _cancelTurnCountdown() {
    _turnCountdownTimer?.cancel();
    _turnCountdownTimer = null;
    _turnStartedAtLocal = null;
    _turnSecondsLeft = _kTurnSeconds;
  }

  @override
  void dispose() {
    _cancelTimebomb();
    _cancelPsycheDurationTimer();
    _cancelTurnCountdown();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _audioMuted = ref.read(audioServiceProvider).muted;
    _startTimebombIfNeeded();
    _syncPsycheDurationTimer();
    _resetTurnCountdown();
  }

  void _toggleAudioMute() {
    final audio = ref.read(audioServiceProvider);
    audio.toggleMute();
    setState(() => _audioMuted = audio.muted);
  }

  void _openStartMenu() {
    final graphics = ref.read(graphicsSettingsProvider);
    final worldMap = WorldMapRegistry.forStyle(graphics.worldStyle);
    final localPlayer = widget.state.players.firstWhere(
      (p) => p.id == widget.localPlayerId,
      orElse: () => Player(id: widget.localPlayerId, displayName: 'OPERATIVE'),
    );
    final isMyTurn = widget.state.currentPlayerId == widget.localPlayerId;
    final canPass = isMyTurn && widget.state.phase == GamePhase.attack;
    final isActive = widget.state.phase != GamePhase.scoring;

    XpStartMenuDialog.show(
      context,
      playerName: localPlayer.displayName,
      playerColor: _colorForStone(
        widget.state.currentPlayerColor(widget.localPlayerId),
        worldMap,
      ),
      worldTitle: graphics.worldStyle.title,
      presetLabel: graphics.activePresetLabel,
      boardSize: widget.state.board.size,
      playerCount: widget.state.players.length,
      statusLabel: widget.statusLabel,
      isMuted: _audioMuted,
      onOpenCodex: () => AttackCodex.showModal(context),
      onOpenPresets: () => PresetSwitchButton.showModal(context),
      onToggleMute: _toggleAudioMute,
      onPass: canPass && widget.onPass != null
          ? () {
              ref.read(audioServiceProvider).playPass();
              widget.onPass!();
            }
          : null,
      onUndo: widget.onUndo,
      onSave: isActive ? widget.onSave : null,
      onExit: widget.onExit,
    );
  }

  @override
  void didUpdateWidget(GameLayout oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_pendingPositionAttack != null) {
      final isMyTurn = widget.state.currentPlayerId == widget.localPlayerId;
      if (!isMyTurn || widget.state.phase != GamePhase.attack) {
        setState(() => _pendingPositionAttack = null);
      }
    }
    if (_isUnderTimebomb) {
      if (oldWidget.state.currentPlayerId != widget.state.currentPlayerId) {
        _cancelTimebomb();
        _startTimebombIfNeeded();
      } else {
        _startTimebombIfNeeded();
      }
    } else {
      _cancelTimebomb();
    }
    _syncPsycheDurationTimer();
    if (oldWidget.state.currentPlayerId != widget.state.currentPlayerId ||
        oldWidget.state.phase != widget.state.phase ||
        oldWidget.serverTurnStartedAt != widget.serverTurnStartedAt) {
      _resetTurnCountdown();
    }
    if (oldWidget.state.currentPlayerId != widget.state.currentPlayerId &&
        widget.state.currentPlayerId == widget.localPlayerId) {
      ref.read(audioServiceProvider).playTurnStart();
    }
    final prevCaptures =
        oldWidget.state.captureCount.values.fold(0, (s, v) => s + v);
    final nextCaptures =
        widget.state.captureCount.values.fold(0, (s, v) => s + v);
    if (nextCaptures > prevCaptures) {
      HapticFeedback.heavyImpact();
      ref.read(audioServiceProvider).playCapture();
    }
    // Win / game-over stingers are played by `GameEndStinger` around each
    // screen's game-over panel: this layout is unmounted on that transition.
  }

  void _onPickPosition(AttackAction partial) {
    setState(() => _pendingPositionAttack = partial);
  }

  void _handleAttack(AttackAction action) {
    ref.read(audioServiceProvider).playAttack(action.type);
    widget.onAttack(action);
  }

  void _cancelPendingPositionAttack() =>
      setState(() => _pendingPositionAttack = null);

  void _onBoardTap(Position pos) {
    final pending = _pendingPositionAttack;
    if (pending != null) {
      if (pending.type == AttackType.worm) {
        final stoneColor = widget.state.board.at(pos);
        if (stoneColor == null) return;
        final attackerColor =
            widget.state.currentPlayerColor(pending.attackerPlayerId);
        if (stoneColor == attackerColor) return;
        final owner = widget.state.players.firstWhere(
          (p) => widget.state.currentPlayerColor(p.id) == stoneColor,
          orElse: () => Player(id: '', displayName: ''),
        );
        if (owner.id.isEmpty) return;
        setState(() => _pendingPositionAttack = null);
        HapticFeedback.lightImpact();
        _handleAttack(AttackAction(
          type: pending.type,
          attackerPlayerId: pending.attackerPlayerId,
          targetPlayerId: owner.id,
          targetPosition: pos,
        ));
        return;
      }
      setState(() => _pendingPositionAttack = null);
      HapticFeedback.lightImpact();
      _handleAttack(AttackAction(
        type: pending.type,
        attackerPlayerId: pending.attackerPlayerId,
        targetPlayerId: pending.targetPlayerId,
        targetPosition: pos,
      ));
    } else {
      ref.read(audioServiceProvider).playPlaceNode();
      HapticFeedback.mediumImpact();
      widget.onPlace(pos);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isMyTurn = widget.state.currentPlayerId == widget.localPlayerId;
    final inAttack = isMyTurn && widget.state.phase == GamePhase.attack;
    final isPicking = _pendingPositionAttack != null;
    final size = MediaQuery.sizeOf(context);
    final isLandscape = size.width > size.height * 1.2;
    final graphics = ref.watch(graphicsSettingsProvider);
    final windowTitle =
        '${graphics.worldStyle.title} · ${graphics.activePresetLabel} · ${widget.state.board.size}x${widget.state.board.size} · ${widget.state.players.length}P';

    return SafeArea(
      child: Container(
        color: XpLunaColors.desktopBlue,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Container(
                margin: const EdgeInsets.fromLTRB(3, 3, 3, 2),
                decoration: BoxDecoration(
                  color: XpLunaColors.surfaceBeige,
                  borderRadius: BorderRadius.zero,
                  border: Border.all(
                    color: XpLunaColors.windowBorder,
                    width: 2,
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    RepaintBoundary(
                      child: GameStatusStrip(
                        state: widget.state,
                        localPlayerId: widget.localPlayerId,
                        onPass: widget.onPass == null
                            ? null
                            : () {
                                ref.read(audioServiceProvider).playPass();
                                widget.onPass!();
                              },
                        onSave: widget.onSave,
                        onExit: widget.onExit,
                        onUndo: widget.onUndo,
                        turnSecondsLeft: _turnSecondsLeft,
                        psycheSecondsLeft: _psycheSecondsLeft,
                      ),
                    ),
                    _XpWorldMenuStrip(
                      showMapPath: size.width >= 600,
                      onFileTap: _openStartMenu,
                      onHelpTap: () => AttackCodex.showModal(context),
                    ),
                    Expanded(
                      child: isLandscape
                          ? _buildLandscapeBody(isMyTurn, inAttack, isPicking)
                          : _buildPortraitBody(isMyTurn, inAttack, isPicking),
                    ),
                  ],
                ),
              ),
            ),
            XpTaskbar(
              activeWindowTitle: windowTitle,
              statusLabel: widget.statusLabel,
              isMuted: _audioMuted,
              onToggleMute: _toggleAudioMute,
              onStartTap: _openStartMenu,
              onWindowTabTap: () => PresetSwitchButton.showModal(context),
              turnNumber: widget.state.turnNumber,
            ),
          ],
        ),
      ),
    );
  }

  Board? _cachedTerritoryBoard;
  Map<Position, StoneColor>? _cachedTerritoryMap;

  Map<Position, StoneColor>? _resolveScoringTerritory() {
    if (widget.state.phase != GamePhase.scoring) {
      _cachedTerritoryBoard = null;
      _cachedTerritoryMap = null;
      return null;
    }
    if (!identical(_cachedTerritoryBoard, widget.state.board)) {
      _cachedTerritoryBoard = widget.state.board;
      _cachedTerritoryMap = Scorer.territoryRegions(widget.state.board);
    }
    return _cachedTerritoryMap;
  }

  Color _colorForStone(StoneColor stone, WorldMapConfig worldMap) {
    return worldMap.stoneStyle(stone).baseColor;
  }

  List<Color> _worldPlayerColors(WorldMapConfig worldMap) => [
        for (final sc in StoneColor.values) worldMap.stoneStyle(sc).baseColor,
      ];

  Widget _buildBoardWidget(bool isMyTurn) {
    final graphics = ref.watch(graphicsSettingsProvider);
    final worldMap = WorldMapRegistry.forStyle(graphics.worldStyle);
    final myColorEnum = widget.state.currentPlayerColor(widget.localPlayerId);
    final turnColor = _colorForStone(myColorEnum, worldMap);

    return Padding(
      padding: const EdgeInsets.all(5),
      child: RepaintBoundary(
        child: GlowingBoardBorder(
          isMyTurn: isMyTurn,
          turnColor: turnColor,
          gameState: widget.state,
          child: BoardWidget(
            board: widget.state.board,
            boardSize: widget.state.board.size,
            lastPlaced: widget.lastPlaced,
            activePlayerColor:
                widget.state.currentPlayerColor(widget.state.currentPlayerId),
            scoringTerritory: _resolveScoringTerritory(),
            offlineColors: {
              for (final id in widget.state.offlineUntil.keys)
                widget.state.currentPlayerColor(id),
            },
            eliminatedColors: {
              for (final id in widget.state.eliminatedPlayerIds)
                widget.state.currentPlayerColor(id),
            },
            onTap: isMyTurn &&
                    (widget.state.phase == GamePhase.attack ||
                        widget.state.phase == GamePhase.hijackedVictimPlacement)
                ? _onBoardTap
                : null,
          ),
        ),
      ),
    );
  }
}
