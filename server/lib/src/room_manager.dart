import 'dart:async';
import 'dart:collection';

import 'game_room.dart';
import 'server_support.dart';

/// Manages all active game rooms.
///
/// Rooms are created on demand when a player issues [joinRoom] with an
/// unknown [roomId]. Empty rooms are reaped immediately; a periodic sweep
/// closes and reaps any room (empty or not) whose players have been inactive
/// for [idleTimeout], so abandoned lobbies and stalled games never pin RAM.
class RoomManager {
  RoomManager({
    this.maxRooms = _kDefaultMaxRooms,
    this.idleTimeout = _kRoomTimeout,
    Duration sweepInterval = _kSweepInterval,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now {
    _sweepTimer = Timer.periodic(sweepInterval, (_) => sweepIdleRooms());
  }

  static const _kRoomTimeout = Duration(hours: 2);
  static const _kSweepInterval = Duration(minutes: 5);

  /// Inactivity window after which a room is closed and reaped.
  final Duration idleTimeout;

  final DateTime Function() _clock;
  late final Timer _sweepTimer;

  /// Default hard cap on concurrent rooms to prevent memory-exhaustion DoS.
  static const _kDefaultMaxRooms = 50;

  /// Hard cap on concurrent rooms for this manager instance.
  final int maxRooms;

  final _rooms = HashMap<String, GameRoom>();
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
      clock: _clock,
    );
    _rooms[roomId] = room;
    if (ownerKey != null && ownerKey.isNotEmpty) {
      _roomOwners[roomId] = ownerKey;
      _roomsPerOwner[ownerKey] = (_roomsPerOwner[ownerKey] ?? 0) + 1;
    }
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

  /// Closes and reaps every room idle for at least [idleTimeout].
  /// Returns how many rooms were reaped. Runs automatically every sweep
  /// interval; exposed for tests.
  int sweepIdleRooms() {
    final now = _clock();
    final idle = [
      for (final e in _rooms.entries)
        if (now.difference(e.value.lastActivityAt) >= idleTimeout) e.key,
    ];
    for (final roomId in idle) {
      serverLog('RoomManager', 'closing idle room $roomId');
      _rooms[roomId]?.close();
      _reap(roomId);
    }
    return idle.length;
  }

  /// Stops the idle sweep and closes every room (graceful shutdown / tests).
  void dispose() {
    _sweepTimer.cancel();
    for (final roomId in _rooms.keys.toList()) {
      _rooms[roomId]?.close();
      _reap(roomId);
    }
  }

  void _reap(String roomId) {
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
    if (room == null) return;
    room.dispose(); // cancel pending reconnect + turn timers
    serverLog('RoomManager', 'reaped room $roomId (${_rooms.length} remaining)');
  }
}
