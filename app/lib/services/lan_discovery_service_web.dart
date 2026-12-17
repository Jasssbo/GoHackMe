import 'dart:async';

/// Web stub for [InternetAddress] so [LanRoom] and LAN screens compile on Web
/// without importing `dart:io`.
class InternetAddress {
  final String address;
  const InternetAddress(this.address);

  static final InternetAddress anyIPv4 = InternetAddress('0.0.0.0');
  static final InternetAddress loopbackIPv4 = InternetAddress('127.0.0.1');
}

/// UDP port used for room beacon broadcasts.
const int kLanDiscoveryPort = 7778;

/// A LAN room discovered via UDP beacon (unavailable on Flutter Web).
class LanRoom {
  final String roomCode;
  final InternetAddress hostAddress;
  final int tcpPort;
  final String hostName;
  final int boardSize;
  final int maxPlayers;
  final int currentPlayers;
  final DateTime lastSeen;
  final bool gameInProgress;

  const LanRoom({
    required this.roomCode,
    required this.hostAddress,
    required this.tcpPort,
    required this.hostName,
    required this.boardSize,
    required this.maxPlayers,
    required this.currentPlayers,
    required this.lastSeen,
    this.gameInProgress = false,
  });

  LanRoom copyWith({
    int? currentPlayers,
    DateTime? lastSeen,
    bool? gameInProgress,
  }) =>
      LanRoom(
        roomCode: roomCode,
        hostAddress: hostAddress,
        tcpPort: tcpPort,
        hostName: hostName,
        boardSize: boardSize,
        maxPlayers: maxPlayers,
        currentPlayers: currentPlayers ?? this.currentPlayers,
        lastSeen: lastSeen ?? this.lastSeen,
        gameInProgress: gameInProgress ?? this.gameInProgress,
      );

  static LanRoom? tryParse(String payload, InternetAddress sender) => null;
}

/// No-op UDP beacon broadcaster on Flutter Web.
class LanBeaconBroadcaster {
  bool get isActive => false;
  Future<void> start(LanRoom room) async {}
  void updateRoom(LanRoom room) {}
  void stop() {}
}

/// LAN UDP discovery is unavailable on Flutter Web and returns an empty list.
Future<List<LanRoom>> scanForLanRooms({
  Duration timeout = const Duration(seconds: 3),
}) async =>
    const [];
