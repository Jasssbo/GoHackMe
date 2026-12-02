import 'dart:async';
import 'dart:collection';

import 'game_room.dart';

/// Manages all active game rooms.
///
/// Rooms are created on demand when a player issues [joinRoom] with an
/// unknown [roomId].  Rooms are reaped after [_kRoomTimeout] of inactivity.
class RoomManager {
  RoomManager({this.maxRooms = _kDefaultMaxRooms});

  static const _kRoomTimeout = Duration(hours: 2);

  /// Default hard cap on concurrent rooms to prevent memory-exhaustion DoS.
  static const _kDefaultMaxRooms = 50;

  /// Hard cap on concurrent rooms for this manager instance.
  final int maxRooms;

  final _rooms = HashMap<String, GameRoom>();
  final _reapTimers = HashMap<String, Timer>();
  final _roomOwners = HashMap<String, String>(); // roomId → ephemeral ownerKey
  final _roomsPerOwner = HashMap<String, int>(); // ephemeral ownerKey → count

  // ── Public API ────────────────────────────────────────────────────────────

  /// Returns how many active rooms were created by [ownerKey].
  int roomCountForOwner(String ownerKey) => _roomsPerOwner[ownerKey] ?? 0;

  /// Returns the room for [roomId], creating it if it doesn't exist.
  ///
  /// Returns null if the server has hit [maxRooms] and the room is new.
  GameRoom? getOrCreate(
    String roomId, {
    required int boardSize,
    String? ownerKey,
  }) {
    if (_rooms.containsKey(roomId)) return _rooms[roomId];
    if (_rooms.length >= maxRooms) return null; // server at capacity
    final room = GameRoom(
      id: roomId,
      boardSize: boardSize,
      onEmpty: () => _reap(roomId),
    );
    _rooms[roomId] = room;
    if (ownerKey != null && ownerKey.isNotEmpty) {
      _roomOwners[roomId] = ownerKey;
      _roomsPerOwner[ownerKey] = (_roomsPerOwner[ownerKey] ?? 0) + 1;
    }
    _scheduleReap(roomId);
    return room;
  }

  GameRoom? getRoom(String roomId) => _rooms[roomId];

  int get activeRoomCount => _rooms.length;

  /// All rooms visible in the Wired lobby browser:
  /// - Not-yet-started rooms open for new players.
  /// - Started rooms where a player disconnected and has an active reconnect
  ///   grace window (so they can find and rejoin the game).
  List<Map<String, dynamic>> get openRooms => _rooms.values
      .where((r) => (!r.isStarted && !r.isEmpty) || r.hasReconnectSlots)
      .map((r) => {
            'code': r.id,
            'boardSize': r.boardSize,
            'playerCount': r.playerCount,
            'maxPlayers': r.maxPlayers,
            'reconnecting': r.hasReconnectSlots,
            // Country centroid — fixed point for the globe pin.
            if (r.hostLat != null) 'lat': r.hostLat,
            if (r.hostLon != null) 'lon': r.hostLon,
            if (r.hostCountry != null && r.hostCountry!.isNotEmpty)
              'country': r.hostCountry,
          })
      .toList();

  /// Stores the country-centroid pin for the host of [roomId].
  void setRoomGeo(String roomId,
      {required double lat, required double lon, required String country}) {
    final room = _rooms[roomId];
    if (room == null) return;
    room.hostLat = lat;
    room.hostLon = lon;
    room.hostCountry = country;
  }

  // ── Lifecycle ─────────────────────────────────────────────────────────────

  void _reap(String roomId) {
    _reapTimers.remove(roomId)?.cancel();
    final ownerKey = _roomOwners.remove(roomId);
    if (ownerKey != null) {
      final remaining = (_roomsPerOwner[ownerKey] ?? 1) - 1;
      if (remaining <= 0) {
        _roomsPerOwner.remove(ownerKey);
      } else {
        _roomsPerOwner[ownerKey] = remaining;
      }
    }
    final room = _rooms.remove(roomId);
    room?.dispose(); // cancel pending reconnect + turn timers
    print('[RoomManager] reaped room $roomId (${_rooms.length} remaining)');
  }

  void _scheduleReap(String roomId) {
    _reapTimers[roomId]?.cancel();
    _reapTimers[roomId] = Timer(_kRoomTimeout, () {
      _reapTimers.remove(roomId);
      final room = _rooms[roomId];
      if (room != null && room.isEmpty) _reap(roomId);
    });
  }
}
