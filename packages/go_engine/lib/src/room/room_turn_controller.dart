import 'dart:async';

import '../engine/game_engine.dart';
import '../engine/scorer.dart';
import '../models/attack.dart';
import '../models/game_state.dart';
import '../models/stone_color.dart';

/// Called after every committed, still-running [GameState].
typedef RoomStateListener = void Function(GameState state, String? logMessage);

/// Called exactly once when the game reaches [GamePhase.scoring], whether by
/// consecutive passes or by forfeit. [finalState] is already in scoring.
typedef RoomGameOverListener = void Function(
  GameState finalState,
  Map<StoneColor, int> scores,
  String logMessage,
);

/// Transport-agnostic authority for a running match, shared by the Wired
/// server's `GameRoom` and the app's LAN host so both apply identical
/// turn-clock, timeout, inactivity and forfeit rules.
///
/// The owner (transport) handles sockets, joins and reconnect tokens, and
/// feeds this controller:
/// - player actions via [commit] (results from [GameEngine]),
/// - out-of-band state edits via [replaceState],
/// - connectivity changes via [markDisconnected] / [markReconnected] /
///   [markEliminated].
///
/// Rules applied here:
/// - Turn clock: [turnTimeout], or [psycheTurnTimeout] while the current
///   player suffers [AttackType.psyche]; zero for eliminated players.
/// - Timeout: [resolveTurnTimeout] (pass in the attack phase, engine
///   auto-placement in the hijack phase).
/// - Disconnected players inside their [reconnectGrace] still count as alive;
///   their deadline is published in [GameState.offlineUntil].
/// - Grace expiry ([markEliminated]): if at most one non-eliminated player
///   remains the game is forfeited to scoring via
///   [GameEngine.forfeitToScoring] and the board is left as it was; otherwise
///   (3–4 player games) [GameEngine.eliminatePlayer] purges the player's
///   stones and subnets so the points become free for everyone else.
class RoomTurnController {
  RoomTurnController(
    GameState initial, {
    required this.onState,
    required this.onGameOver,
    this.turnTimeout = defaultTurnTimeout,
    this.psycheTurnTimeout = defaultPsycheTurnTimeout,
    this.reconnectGrace = defaultReconnectGrace,
    this.onLog,
    DateTime Function()? clock,
  })  : _state = initial,
        _clock = clock ?? DateTime.now {
    _eliminated.addAll(initial.eliminatedPlayerIds);
  }

  static const defaultTurnTimeout = Duration(seconds: 15);
  static const defaultPsycheTurnTimeout = Duration(seconds: 5);

  /// How long a dropped player keeps their stones and slot. Hosts arm their
  /// own reconnect timers with [reconnectGrace] so both deadlines agree.
  static const defaultReconnectGrace = Duration(seconds: 45);

  final RoomStateListener onState;
  final RoomGameOverListener onGameOver;
  final Duration turnTimeout;
  final Duration psycheTurnTimeout;
  final Duration reconnectGrace;
  final void Function(String message)? onLog;
  final DateTime Function() _clock;

  GameState _state;
  DateTime? _turnStartedAt;
  Timer? _turnTimer;
  Timer? _psycheTimer;
  bool _finished = false;
  bool _disposed = false;

  final Set<String> _disconnected = {};
  final Set<String> _eliminated = {};

  /// The authoritative current state.
  GameState get state => _state;

  /// UTC time the current turn clock started (null once the game is over).
  DateTime? get turnStartedAt => _turnStartedAt;

  bool get isOver => _finished || GameEngine.isGameOver(_state);

  Set<String> get disconnectedPlayerIds => Set.unmodifiable(_disconnected);
  Set<String> get eliminatedPlayerIds => Set.unmodifiable(_eliminated);

  /// True when [playerId] is disconnected (in grace) or eliminated.
  bool isInactive(String playerId) =>
      _disconnected.contains(playerId) || _eliminated.contains(playerId);

  /// What the server does on behalf of a player whose turn clock expired.
  static ActionResult resolveTurnTimeout(GameState state) =>
      state.phase == GamePhase.hijackedVictimPlacement
          ? GameEngine.autoResolveHijackedPlacement(state)
          : GameEngine.pass(state, state.currentPlayerId);

  // ── Lifecycle ─────────────────────────────────────────────────────────────

  /// Arms the clocks for the initial state and publishes it.
  void start(String logMessage) {
    if (_disposed) return;
    if (GameEngine.isGameOver(_state)) {
      _finish(logMessage);
      return;
    }
    _armClocks();
    onState(_state, logMessage);
  }

  /// Applies a player action result. [ActionFailure]s are returned untouched
  /// for the caller to report; successes become the new state.
  ActionResult commit(ActionResult result) {
    if (_disposed || _finished) return result;
    if (result is ActionSuccess) _advance(result.newState, result.logMessage);
    return result;
  }

  /// Installs [next] without an engine action (e.g. a LAN mid-game join or
  /// subnet redistribution) and re-arms the clocks.
  void replaceState(GameState next, {String? logMessage}) {
    if (_disposed || _finished) return;
    _advance(next, logMessage);
  }

  /// Ends the game immediately (e.g. the host shuts the room down).
  void forfeit(String logMessage) {
    if (_disposed || _finished) return;
    _finish(logMessage);
  }

  void dispose() {
    _disposed = true;
    _cancelClocks();
  }

  // ── Connectivity ──────────────────────────────────────────────────────────

  /// [playerId] dropped but may reconnect within [reconnectGrace]: keeps
  /// their normal turn clock, and publishes the deadline in
  /// [GameState.offlineUntil] so clients can show it.
  void markDisconnected(String playerId) {
    if (_eliminated.contains(playerId)) return;
    _disconnected.add(playerId);
    if (_disposed || _finished) return;
    _publish(GameEngine.markPlayerOffline(
      _state,
      playerId,
      graceEndsAt: _clock().toUtc().add(reconnectGrace),
    ));
  }

  /// [playerId] came back inside their grace window.
  void markReconnected(String playerId) {
    _disconnected.remove(playerId);
    if (_disposed || _finished || _state.offlineUntilOf(playerId) == null) {
      return;
    }
    _publish(GameEngine.markPlayerOnline(_state, playerId));
  }

  /// [playerId]'s grace expired (or they left for good). Their future turns
  /// resolve instantly. With one player left the game is forfeited and the
  /// board kept; otherwise their stones and subnets are purged.
  void markEliminated(String playerId) {
    _disconnected.remove(playerId);
    if (!_eliminated.add(playerId) || _disposed || _finished) return;
    if (_checkLastEntityStanding()) return;
    final previousTurn = _state.currentPlayerId;
    _publish(GameEngine.eliminatePlayer(_state, playerId));
    // A cancelled hijack can hand the turn back to its victim; an eliminated
    // current player must resolve at once.
    if (_state.currentPlayerId != previousTurn ||
        _state.currentPlayerId == playerId) {
      _resetTurnClock();
    }
  }

  // ── Internals ─────────────────────────────────────────────────────────────

  /// Publishes an out-of-turn engine result (presence changes) without
  /// restarting the current player's turn clock.
  void _publish(ActionResult result) {
    if (result is! ActionSuccess) {
      if (result is ActionFailure) {
        onLog?.call('PRESENCE_UPDATE_REJECTED: ${result.reason}');
      }
      return;
    }
    _state = result.newState;
    onState(_state, result.logMessage);
  }

  void _advance(GameState next, String? logMessage) {
    _state = next;
    if (GameEngine.isGameOver(_state)) {
      _finish(logMessage ?? 'GAME_OVER');
      return;
    }
    if (_checkLastEntityStanding()) return;
    _armClocks();
    onState(_state, logMessage);
  }

  bool _checkLastEntityStanding() {
    if (_finished || _state.players.length <= 1) return false;
    final alive =
        _state.players.where((p) => !_eliminated.contains(p.id)).toList();
    if (alive.length > 1) return false;
    final msg = alive.isEmpty
        ? '>> ALL_ENTITIES_LOST'
        : '>> LAST_ENTITY_STANDING :: ${alive.first.displayName} WINS BY FORFEIT';
    onLog?.call(msg);
    _finish(msg);
    return true;
  }

  void _finish(String logMessage) {
    if (_finished) return;
    _finished = true;
    _cancelClocks();
    _turnStartedAt = null;
    if (!GameEngine.isGameOver(_state)) {
      _state =
          GameEngine.forfeitToScoring(_state, logMessage: logMessage).newState;
    }
    onGameOver(_state, Scorer.areaScore(_state.board), logMessage);
  }

  void _armClocks() {
    _resetTurnClock();
    _syncPsycheExpiry();
  }

  void _cancelClocks() {
    _turnTimer?.cancel();
    _turnTimer = null;
    _psycheTimer?.cancel();
    _psycheTimer = null;
  }

  void _resetTurnClock() {
    _turnTimer?.cancel();
    _turnStartedAt = _clock().toUtc();
    final playerId = _state.currentPlayerId;
    final timeout = _eliminated.contains(playerId)
        ? Duration.zero
        : _state.hasEffect(playerId, AttackType.psyche)
            ? psycheTurnTimeout
            : turnTimeout;
    _turnTimer = Timer(timeout, () => _onTurnTimeout(playerId, timeout));
  }

  void _onTurnTimeout(String playerId, Duration timeout) {
    if (_disposed || _finished || _state.currentPlayerId != playerId) return;
    final offline = _eliminated.contains(playerId);
    onLog?.call(
        'TURN_TIMEOUT (${timeout.inSeconds}s): auto-acting for $playerId phase=${_state.phase.name}');
    final result = resolveTurnTimeout(_state);
    if (result is ActionSuccess) {
      final name = _state.players
          .firstWhere((p) => p.id == playerId)
          .displayName;
      _advance(
        result.newState,
        offline ? '>> AUTO_SKIP :: $name OFFLINE' : 'TURN_TIMEOUT',
      );
    } else {
      // Never leave the clock dead if auto-resolution unexpectedly failed.
      onLog?.call('TURN_TIMEOUT: auto-resolve failed for $playerId');
      _armClocks();
    }
  }

  /// Prunes wall-clock [AttackType.psyche] effects the moment they expire.
  void _syncPsycheExpiry() {
    _psycheTimer?.cancel();
    _psycheTimer = null;
    final expiresAt = _state.psycheExpiresAt();
    if (expiresAt == null) return;
    final delay = expiresAt.difference(_clock().toUtc());
    _psycheTimer = Timer(delay.isNegative ? Duration.zero : delay, () {
      if (_disposed || _finished) return;
      final pruned = GameEngine.pruneExpiredEffects(_state, now: _clock());
      if (pruned == null) return;
      _state = pruned.newState;
      onState(_state, '>> PSYCHE_EXPIRED');
      _syncPsycheExpiry();
    });
  }
}
