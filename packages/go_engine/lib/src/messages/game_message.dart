import 'dart:convert';

import '../models/attack.dart';
import '../models/game_state.dart';
import '../models/position.dart';

// ── Message type catalogue ────────────────────────────────────────────────

enum MessageType {
  // ── Client → Server ───────────────────────────────────────────────────
  /// Join or create a game room.
  joinRoom,

  /// Place a stone at (x, y).
  placeStone,

  /// Pass this turn.
  pass,

  /// Execute a hack/attack during the attack phase.
  performAttack,

  /// Signal end of attack phase (advance turn).
  endAttackPhase,

  // ── Server → Client ───────────────────────────────────────────────────
  /// Full game state snapshot (sent after every state change).
  gameStateUpdate,

  /// A player connected/joined the room.
  playerJoined,

  /// A player disconnected or left.
  playerLeft,

  /// The server rejected an action.
  error,

  /// Game has ended; payload contains final scores.
  gameOver,
  /// Host requests the server to start the game before the room fills up
  /// (minimum 2 players required; server validates).
  startGame,

  /// Host → Server: seed a new room with a previously saved [GameState].
  /// Must be sent right after [joinRoom], before any other players join.
  /// Payload: `{ 'state': GameState JSON, 'hostSlotIndex': int }`
  restoreGame,

  /// Client → Server: claim a player slot in a restore room.
  /// Payload: `{ 'slotIndex': int }`
  claimSlot,

  // ── Bidirectional ─────────────────────────────────────────────────────
  ping,
  pong,
  /// In-game chat message (bidirectional: client sends text, server
  /// broadcasts with sender identity).
  chat,}

// ── GameMessage ────────────────────────────────────────────────────────────

/// The single wire-format message exchanged over the WebSocket connection.
///
/// Every client action and every server broadcast is a [GameMessage].
/// The [payload] is type-specific; see [MessageType] for what each type
/// expects in its payload.
class GameMessage {
  final MessageType type;

  /// The player who sent this message (null for server-originated messages).
  final String? playerId;

  /// The room this message belongs to.
  final String? roomId;

  /// Type-specific data.
  final Map<String, dynamic> payload;

  /// Protocol version. Increment when the wire format changes in a
  /// backward-incompatible way.  Receivers that see an unknown version
  /// should log a warning and skip the message rather than crash.
  final int version;

  const GameMessage({
    required this.type,
    this.playerId,
    this.roomId,
    this.payload = const {},
    this.version = 1,
  });

  // ── Serialisation ─────────────────────────────────────────────────────────

  Map<String, dynamic> toJson() => {
        'type': type.name,
        'v': version,
        if (playerId != null) 'playerId': playerId,
        if (roomId != null) 'roomId': roomId,
        'payload': payload,
      };

  String toJsonString() => jsonEncode(toJson());

  factory GameMessage.fromJson(Map<String, dynamic> json) => GameMessage(
        type: MessageType.values.byName(json['type'] as String),
        version: (json['v'] as int?) ?? 1,
        playerId: json['playerId'] as String?,
        roomId: json['roomId'] as String?,
        payload: (json['payload'] as Map<String, dynamic>?) ?? const {},
      );

  factory GameMessage.fromJsonString(String raw) =>
      GameMessage.fromJson(jsonDecode(raw) as Map<String, dynamic>);

  // ── Named constructors for common messages ─────────────────────────────────

  factory GameMessage.joinRoom({
    required String playerId,
    required String roomId,
    required String displayName,
    int boardSize = 19,
    int maxPlayers = 2,
    double? lat,
    double? lon,
    String? country,
    String? reconnectToken,
  }) =>
      GameMessage(
        type: MessageType.joinRoom,
        playerId: playerId,
        roomId: roomId,
        payload: {
          'displayName': displayName,
          'boardSize': boardSize,
          'maxPlayers': maxPlayers,
          if (lat != null) 'lat': lat,
          if (lon != null) 'lon': lon,
          if (country != null) 'country': country,
          if (reconnectToken != null) 'reconnectToken': reconnectToken,
        },
      );

  factory GameMessage.placeStone({
    required String playerId,
    required String roomId,
    required Position pos,
  }) =>
      GameMessage(
        type: MessageType.placeStone,
        playerId: playerId,
        roomId: roomId,
        payload: {'x': pos.x, 'y': pos.y},
      );

  factory GameMessage.pass({
    required String playerId,
    required String roomId,
  }) =>
      GameMessage(
        type: MessageType.pass,
        playerId: playerId,
        roomId: roomId,
      );

  factory GameMessage.performAttack({
    required String roomId,
    required AttackAction action,
  }) =>
      GameMessage(
        type: MessageType.performAttack,
        playerId: action.attackerPlayerId,
        roomId: roomId,
        payload: action.toJson(),
      );

  factory GameMessage.endAttackPhase({
    required String playerId,
    required String roomId,
  }) =>
      GameMessage(
        type: MessageType.endAttackPhase,
        playerId: playerId,
        roomId: roomId,
      );

  factory GameMessage.gameStateUpdate({
    required String roomId,
    required GameState state,
    String? logMessage,
    DateTime? turnStartedAt,
  }) =>
      GameMessage(
        type: MessageType.gameStateUpdate,
        roomId: roomId,
        payload: {
          'state': state.toJson(),
          if (logMessage != null) 'log': logMessage,
          if (turnStartedAt != null)
            'turnStartedAt': turnStartedAt.millisecondsSinceEpoch,
        },
      );

  factory GameMessage.error({
    required String reason,
    String? roomId,
    String? playerId,
  }) =>
      GameMessage(
        type: MessageType.error,
        roomId: roomId,
        playerId: playerId,
        payload: {'reason': reason},
      );

  factory GameMessage.ping() => const GameMessage(type: MessageType.ping);
  factory GameMessage.pong() => const GameMessage(type: MessageType.pong);

  /// Host → Server: restore a room from a locally saved [GameState].
  ///
  /// [hostSlotIndex] is the 0-based index of the host's player slot in the
  /// saved state.  The host is automatically assigned that slot; every other
  /// player must send [claimSlot] after joining.
  factory GameMessage.restoreGame({
    required String playerId,
    required String roomId,
    required GameState savedState,
    required int hostSlotIndex,
  }) =>
      GameMessage(
        type: MessageType.restoreGame,
        playerId: playerId,
        roomId: roomId,
        payload: {
          'state': savedState.toJson(),
          'hostSlotIndex': hostSlotIndex,
        },
      );

  /// Client → Server: claim a specific player slot in a restore room.
  factory GameMessage.claimSlot({
    required String playerId,
    required String roomId,
    required int slotIndex,
  }) =>
      GameMessage(
        type: MessageType.claimSlot,
        playerId: playerId,
        roomId: roomId,
        payload: {'slotIndex': slotIndex},
      );

  /// Client → Server: send a chat message to the room.
  factory GameMessage.chat({
    required String playerId,
    required String roomId,
    required String text,
  }) =>
      GameMessage(
        type: MessageType.chat,
        playerId: playerId,
        roomId: roomId,
        payload: {'text': text},
      );

  @override
  String toString() => 'GameMessage(${type.name}, room=$roomId, player=$playerId)';
}
