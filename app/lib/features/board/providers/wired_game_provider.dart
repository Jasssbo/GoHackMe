import 'dart:async';

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_engine/go_engine.dart';
import 'package:uuid/uuid.dart';

import '../../../core/location/user_location_service.dart';
import '../../../services/i_game_transport.dart';
import '../../../services/connected_player.dart';
import '../../../services/wired_server_service.dart';

// ── WiredRole ─────────────────────────────────────────────────────────────

enum WiredRole { host, client }

// ── WiredStatus ───────────────────────────────────────────────────────────

enum WiredStatus {
  /// Nothing initialised.
  idle,
  /// Connecting to the server.
  connecting,
  /// Server is in sleep mode (Render.com cold start); retrying automatically.
  waking,
  /// Connected — waiting for enough players / host to start.
  waiting,
  /// Game in progress.
  playing,
  /// Game finished.
  over,
  /// Error occurred.
  error,
}

// ── WiredGameState ────────────────────────────────────────────────────────

class WiredGameState {
  final WiredStatus status;
  final WiredRole? role;
  final GameState? gameState;
  final List<String> logLines;
  final String localPlayerId;
  final String roomCode;
  final List<ConnectedPlayer> connectedPlayers;
  final int maxPlayers;
  final String? errorMessage;
  /// Server wall-clock time when the current turn started.
  /// Used by [GameLayout] to keep the turn countdown in sync after reconnects.
  final DateTime? serverTurnStartedAt;

  /// When true, all incoming `CHAT>` lines are hidden locally in the HUD.
  final bool isChatMuted;

  /// Normalized (uppercase) display names whose chat messages are hidden locally.
  final Set<String> blockedSenders;

  const WiredGameState({
    this.status = WiredStatus.idle,
    this.role,
    this.gameState,
    this.logLines = const [],
    this.localPlayerId = '',
    this.roomCode = '',
    this.connectedPlayers = const [],
    this.maxPlayers = 2,
    this.errorMessage,
    this.serverTurnStartedAt,
    this.isChatMuted = false,
    this.blockedSenders = const {},
  });

  WiredGameState copyWith({
    WiredStatus? status,
    WiredRole? role,
    GameState? gameState,
    List<String>? logLines,
    String? localPlayerId,
    String? roomCode,
    List<ConnectedPlayer>? connectedPlayers,
    int? maxPlayers,
    String? errorMessage,
    DateTime? serverTurnStartedAt,
    bool clearTurnStartedAt = false,
    bool? isChatMuted,
    Set<String>? blockedSenders,
  }) =>
      WiredGameState(
        status: status ?? this.status,
        role: role ?? this.role,
        gameState: gameState ?? this.gameState,
        logLines: logLines ?? this.logLines,
        localPlayerId: localPlayerId ?? this.localPlayerId,
        roomCode: roomCode ?? this.roomCode,
        connectedPlayers: connectedPlayers ?? this.connectedPlayers,
        maxPlayers: maxPlayers ?? this.maxPlayers,
        errorMessage: errorMessage ?? this.errorMessage,
        serverTurnStartedAt: clearTurnStartedAt
            ? null
            : (serverTurnStartedAt ?? this.serverTurnStartedAt),
        isChatMuted: isChatMuted ?? this.isChatMuted,
        blockedSenders: blockedSenders ?? this.blockedSenders,
      );
}

// ── WiredGameNotifier ─────────────────────────────────────────────────────

class WiredGameNotifier extends Notifier<WiredGameState> {
  // Raised from 60 to 200 to accommodate in-game chat messages.
  static const _maxLogLines = 200;

  IGameTransport? _transport;
  final List<StreamSubscription> _subs = [];

  @override
  WiredGameState build() {
    ref.onDispose(() {
      for (final s in _subs) {
        s.cancel();
      }
      _transport?.dispose();
    });
    return const WiredGameState();
  }

  // ── Host ──────────────────────────────────────────────────────────────────

  /// Opens a new room on the server and waits for other players.
  Future<void> openAsHost({
    required String playerId,
    required String displayName,
    required int boardSize,
    required int maxPlayers,
  }) async {
    await _reset();
    final roomCode = const Uuid().v4().substring(0, 8).toUpperCase();
    final svc = WiredServerService();
    _transport = svc;

    state = WiredGameState(
      status: WiredStatus.waking,
      role: WiredRole.host,
      localPlayerId: playerId,
      roomCode: roomCode,
      maxPlayers: maxPlayers,
    );

    _subscribeToTransport();

    final userLoc = ref.read(userLocationProvider).valueOrNull;

    try {
      await svc.connect(
        playerId: playerId,
        displayName: displayName,
        roomCode: roomCode,
        boardSize: boardSize,
        maxPlayers: maxPlayers,
        lat: userLoc?.lat,
        lon: userLoc?.lon,
        country: userLoc?.countryName,
      );
    } catch (e) {
      if (state.status == WiredStatus.waking) {
        state = state.copyWith(
            status: WiredStatus.error, errorMessage: 'CONNECTION_FAILED');
      }
      return;
    }
    // Transition waking → waiting is driven by _onLog('UPLINK_ESTABLISHED')
    // once the WebSocket handshake actually succeeds.
  }

  /// Sends a startGame request to the server (host only; ≥ 2 players required).
  void startGame() {
    _transport?.sendAction(GameMessage(
      type: MessageType.startGame,
      playerId: state.localPlayerId,
      roomId: state.roomCode,
    ));
  }

  // ── Client ────────────────────────────────────────────────────────────────

  /// Joins an existing room by code.
  Future<void> joinWithCode({
    required String roomCode,
    required String playerId,
    required String displayName,
  }) async {
    await _reset();
    final svc = WiredServerService();
    _transport = svc;

    state = WiredGameState(
      status: WiredStatus.waking,
      role: WiredRole.client,
      localPlayerId: playerId,
      roomCode: roomCode.toUpperCase(),
    );

    _subscribeToTransport();

    final userLoc = ref.read(userLocationProvider).valueOrNull;

    try {
      await svc.connect(
        playerId: playerId,
        displayName: displayName,
        roomCode: roomCode.toUpperCase(),
        lat: userLoc?.lat,
        lon: userLoc?.lon,
        country: userLoc?.countryName,
      );
    } catch (e) {
      if (state.status == WiredStatus.waking) {
        state = state.copyWith(
            status: WiredStatus.error, errorMessage: 'CONNECTION_FAILED');
      }
      return;
    }
    // Transition waking → waiting is driven by _onLog('UPLINK_ESTABLISHED')
    // once the WebSocket handshake actually succeeds.
  }

  // ── Game actions ──────────────────────────────────────────────────────────

  void placeStone(Position pos) {
    _transport?.sendAction(GameMessage.placeStone(
      playerId: state.localPlayerId,
      roomId: state.roomCode,
      pos: pos,
    ));
  }

  void pass() {
    _transport?.sendAction(
        GameMessage.pass(playerId: state.localPlayerId, roomId: state.roomCode));
  }

  void launchAttack(AttackAction action) {
    _transport?.sendAction(
        GameMessage.performAttack(roomId: state.roomCode, action: action));
  }

  /// Host → Server: seed this room with a previously saved [GameState].
  ///
  /// Must be called right after [openAsHost] while still in the waiting phase.
  void restoreGame(GameState savedState, int hostSlotIndex) {
    _transport?.sendAction(GameMessage.restoreGame(
      playerId: state.localPlayerId,
      roomId: state.roomCode,
      savedState: savedState,
      hostSlotIndex: hostSlotIndex,
    ));
  }

  /// Client → Server: claim a player slot in a restore room.
  void claimSlot(int slotIndex) {
    _transport?.sendAction(GameMessage.claimSlot(
      playerId: state.localPlayerId,
      roomId: state.roomCode,
      slotIndex: slotIndex,
    ));
  }

  // ── Subscriptions ─────────────────────────────────────────────────────────

  void _subscribeToTransport() {
    final t = _transport!;
    _subs.add(t.stateStream.listen(_onGameState));
    _subs.add(t.logStream.listen(_onLog));
    _subs.add(t.errorStream.listen(_onError));
    _subs.add(t.playerListStream.listen(_onPlayerList));
    _subs.add(t.turnStartedAtStream.listen(_onTurnStartedAt));
  }

  void _onLog(String line) {
    if (line == 'UPLINK_ESTABLISHED' && state.status == WiredStatus.waking) {
      state = state.copyWith(status: WiredStatus.waiting);
    }
    _addLog(line);
  }

  void _onGameState(GameState gs) {
    final current = state.gameState;
    if (current != null && gs.sequenceId <= current.sequenceId) {
      return; // Ignore out-of-order / stale packet under high network jitter
    }
    final isOver =
        gs.phase == GamePhase.finished || gs.phase == GamePhase.scoring;
    state = state.copyWith(
      status: isOver ? WiredStatus.over : WiredStatus.playing,
      gameState: gs,
    );
  }

  void _onTurnStartedAt(DateTime? ts) {
    state = state.copyWith(serverTurnStartedAt: ts);
  }

  void _onPlayerList(List<ConnectedPlayer> players) {
    state = state.copyWith(connectedPlayers: players);
  }

  void _onError(String msg) {
    // A small set of codes are fatal and must surface even during gameplay.
    const fatalDuringPlay = {
      'SERVER_DISCONNECTED',
      'ROOM_NOT_FOUND',
      'VERSION_MISMATCH',
      'ROOM_FULL',
      'ROOM_CLOSED',
    };
    // Ignore non-fatal server errors during gameplay.
    if (state.status == WiredStatus.playing &&
        !fatalDuringPlay.contains(msg)) {
      _addLog('SERVER_ERROR: $msg');
      return;
    }
    // Server is in sleep mode (cold start) — service is auto-retrying.
    if (msg == 'WAKING_UP') {
      state = state.copyWith(status: WiredStatus.waking);
      return;
    }
    state = state.copyWith(status: WiredStatus.error, errorMessage: msg);
    _addLog('ERROR: $msg');
  }

  void _addLog(String line) {
    final ts = DateTime.now();
    final stamp =
        '[${ts.hour.toString().padLeft(2, '0')}:${ts.minute.toString().padLeft(2, '0')}:${ts.second.toString().padLeft(2, '0')}]';
    final newLines = [...state.logLines, '$stamp $line'];
    state = state.copyWith(
      logLines: newLines.length > _maxLogLines
          ? newLines.sublist(newLines.length - _maxLogLines)
          : newLines,
    );
  }

  // ── Reset / leave ─────────────────────────────────────────────────────────

  Future<void> _reset() async {
    for (final s in _subs) {
      s.cancel();
    }
    _subs.clear();
    await _transport?.dispose();
    _transport = null;
    state = const WiredGameState();
  }

  /// Attaches a mock/fake [IGameTransport] directly for unit tests without
  /// opening real network sockets.
  @visibleForTesting
  void attachTransportForTest(
    IGameTransport transport, {
    required String localPlayerId,
    required String roomCode,
    WiredRole role = WiredRole.host,
    WiredStatus initialStatus = WiredStatus.waiting,
  }) {
    for (final s in _subs) {
      s.cancel();
    }
    _subs.clear();
    _transport = transport;
    state = WiredGameState(
      status: initialStatus,
      role: role,
      localPlayerId: localPlayerId,
      roomCode: roomCode,
    );
    _subscribeToTransport();
  }

  /// Sends a chat message to the server (Wired only; no-op on other transports).
  /// Also handles local UGC moderation slash commands (`/mute`, `/unmute`,
  /// `/block <name>`, `/unblock <name>`, `/report <name>`).
  void sendChatMessage(String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return;

    final lower = trimmed.toLowerCase();
    if (lower == '/mute') {
      if (!state.isChatMuted) toggleChatMute();
      return;
    }
    if (lower == '/unmute') {
      if (state.isChatMuted) toggleChatMute();
      return;
    }
    if (lower.startsWith('/block ')) {
      final target = trimmed.substring(7).trim();
      if (target.isNotEmpty) blockSender(target);
      return;
    }
    if (lower.startsWith('/unblock ')) {
      final target = trimmed.substring(9).trim();
      if (target.isNotEmpty) unblockSender(target);
      return;
    }
    if (lower.startsWith('/report ')) {
      final target = trimmed.substring(8).trim();
      if (target.isNotEmpty) reportSender(target);
      return;
    }

    final t = _transport;
    if (t is WiredServerService) t.sendChatMessage(trimmed);
  }

  /// Toggles hiding all incoming `CHAT>` messages locally in this session.
  void toggleChatMute() {
    final next = !state.isChatMuted;
    state = state.copyWith(isChatMuted: next);
    _addLog(next ? 'CHAT_MUTED' : 'CHAT_UNMUTED');
  }

  /// Hides all past and future chat lines from [senderName] in this session.
  void blockSender(String senderName) {
    final key = senderName.trim().toUpperCase();
    if (key.isEmpty) return;
    if (!state.blockedSenders.contains(key)) {
      state = state.copyWith(blockedSenders: {...state.blockedSenders, key});
    }
    _addLog('ENTITY_BLOCKED: $senderName');
  }

  /// Restores chat visibility for a previously blocked [senderName].
  void unblockSender(String senderName) {
    final key = senderName.trim().toUpperCase();
    if (!state.blockedSenders.contains(key)) return;
    final updated = Set<String>.from(state.blockedSenders)..remove(key);
    state = state.copyWith(blockedSenders: updated);
    _addLog('ENTITY_UNBLOCKED: $senderName');
  }

  /// Records a local abuse report notice for [senderName] and blocks their
  /// chat messages immediately so the player is protected without leaving the game.
  void reportSender(String senderName, {bool alsoBlock = true}) {
    final clean = senderName.trim();
    if (clean.isEmpty) return;
    if (alsoBlock) {
      final key = clean.toUpperCase();
      if (!state.blockedSenders.contains(key)) {
        state = state.copyWith(blockedSenders: {...state.blockedSenders, key});
      }
    }
    _addLog('ABUSE_REPORTED: $clean (ROOM:${state.roomCode})');
  }

  Future<void> leave() => _reset();
}

// ── Provider ──────────────────────────────────────────────────────────────

final wiredGameProvider =
    NotifierProvider<WiredGameNotifier, WiredGameState>(WiredGameNotifier.new);

/// Isolated selector for terminal/chat log lines so HUD updates never rebuild
/// the parent screen or 3D board subtree. Filters out muted or blocked chat.
final wiredGameLogProvider = Provider<List<String>>((ref) {
  final (lines, muted, blocked) = ref.watch(
    wiredGameProvider.select((s) => (s.logLines, s.isChatMuted, s.blockedSenders)),
  );
  if (!muted && blocked.isEmpty) return lines;
  return lines.where((line) {
    final contentIdx = line.indexOf('] ');
    final content = contentIdx >= 0 ? line.substring(contentIdx + 2) : line;
    if (!content.startsWith('CHAT>')) return true;
    if (muted) return false;
    final afterPrefix = content.substring(5);
    final sepIdx = afterPrefix.indexOf('>');
    if (sepIdx < 0) return true;
    final senderKey = afterPrefix.substring(0, sepIdx).trim().toUpperCase();
    return !blocked.contains(senderKey);
  }).toList(growable: false);
});

/// Isolated selector for chat mute state so toggling mute only rebuilds the HUD.
final wiredChatMutedProvider = Provider<bool>(
  (ref) => ref.watch(wiredGameProvider.select((s) => s.isChatMuted)),
);

/// Watches [wiredGameProvider] while ignoring [WiredGameState.logLines] updates.
final wiredGameCoreProvider = Provider<WiredGameState>((ref) {
  ref.watch(wiredGameProvider.select((s) => (
        s.status,
        s.role,
        s.gameState,
        s.localPlayerId,
        s.roomCode,
        s.connectedPlayers,
        s.maxPlayers,
        s.errorMessage,
        s.serverTurnStartedAt,
      )));
  return ref.read(wiredGameProvider);
});


