import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:go_engine/go_engine.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf_web_socket/shelf_web_socket.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'chat_filter.dart';
import 'game_room.dart';
import 'geo_service.dart';
import 'room_manager.dart';

/// Shelf handler that upgrades HTTP connections to WebSockets and routes
/// incoming [GameMessage]s to the appropriate [GameRoom].
/// Max bytes accepted per message to prevent memory exhaustion.
/// Increased to 64 KB to accommodate restoreGame payloads that carry a full
/// serialised GameState (a 19×19 board with all effects can reach ~15 KB).
const _kMaxMessageBytes = 65536;

/// Max messages per second per connection before the connection is dropped.
const _kRateLimitPerSecond = 20;

/// How often the server sends a ping frame to the client.
const _kPingInterval = Duration(seconds: 30);

/// How many consecutive missed pongs trigger a forced disconnect.
const _kMaxMissedPongs = 2;

/// UUID v4 pattern – the only format the Flutter client generates.
final _kUuidPattern = RegExp(
  r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$',
  caseSensitive: false,
);

/// Room ID: 4–64 alphanumeric / dash characters (client generates 8-char hex).
final _kRoomIdPattern = RegExp(r'^[A-Za-z0-9\-]{4,64}$');

/// Returns an error reason string if playerId/roomId fail format validation,
/// null if both are valid.
String? _validatePlayerAndRoom(String playerId, String roomId) {
  if (!_kUuidPattern.hasMatch(playerId)) return 'INVALID_PLAYER_ID_FORMAT';
  if (!_kRoomIdPattern.hasMatch(roomId)) return 'INVALID_ROOM_ID_FORMAT';
  return null;
}

/// Hard cap on concurrent WebSocket connections.
/// Prevents file-descriptor exhaustion and memory DoS on Render.com free tier.
const _kMaxConnections = 200;

/// Per-IP cap on concurrent WebSocket connections.
/// Generous enough for shared household/office NAT while stopping a single
/// source from exhausting [_kMaxConnections].
const _kMaxConnectionsPerIp = 12;

/// Per-IP cap on concurrent active rooms created.
/// Prevents a single source from exhausting [RoomManager.maxRooms].
const _kMaxRoomsPerIp = 5;

void _log(String tag, String msg) {
  final ts = DateTime.now().toUtc().toIso8601String();
  print('[$ts][$tag] $msg');
}

/// Computes a non-reversible, per-process ephemeral client identifier from a
/// raw IP address so raw IPs are never persisted in logs or long-lived maps.
String _ephemeralIpKey(List<int> secretKey, String rawIp) {
  final source = rawIp.isNotEmpty ? rawIp : 'unknown';
  final mac = Hmac(sha256, secretKey).convert(utf8.encode(source));
  return mac.bytes
      .take(8)
      .map((b) => b.toRadixString(16).padLeft(2, '0'))
      .join();
}

Handler buildWsHandler(
  RoomManager roomManager, {
  int maxConnections = _kMaxConnections,
  int maxConnectionsPerIp = _kMaxConnectionsPerIp,
  int maxRoomsPerIp = _kMaxRoomsPerIp,
  int? trustedProxyHops,
  bool? trustCloudflareHeaders,
}) {
  var activeConnections = 0;
  final connectionsPerIp = <String, int>{};
  final rng = Random.secure();
  final ipHashKey = List<int>.generate(32, (_) => rng.nextInt(256));

  return (Request request) {
    // Extract client IP transiently before upgrading, then immediately hash it
    // with a process-ephemeral key so raw IP addresses never enter logs or maps.
    final rawIp = extractIp(
      request.headers,
      request.context['shelf.io.connection_info'] as HttpConnectionInfo?,
      trustedProxyHops: trustedProxyHops,
      trustCloudflareHeaders: trustCloudflareHeaders,
    );
    final ipKey = _ephemeralIpKey(ipHashKey, rawIp);
    final shortTag = ipKey.substring(0, 8);

    return webSocketHandler((WebSocketChannel channel, String? protocol) {
      // Reject the upgrade immediately if we are at global capacity.
      if (activeConnections >= maxConnections) {
        _log('ws', 'rejected connection — SERVER_FULL ($activeConnections/$maxConnections)');
        channel.sink.add(
          GameMessage.error(reason: 'SERVER_FULL').toJsonString(),
        );
        channel.sink.close();
        return;
      }

      // Reject if this IP already holds too many concurrent sockets.
      final ipConnCount = connectionsPerIp[ipKey] ?? 0;
      if (ipConnCount >= maxConnectionsPerIp) {
        _log('ws', 'rejected connection — TOO_MANY_CONNECTIONS client=$shortTag ($ipConnCount/$maxConnectionsPerIp)');
        channel.sink.add(
          GameMessage.error(reason: 'TOO_MANY_CONNECTIONS').toJsonString(),
        );
        channel.sink.close();
        return;
      }

      activeConnections++;
      connectionsPerIp[ipKey] = ipConnCount + 1;
      _log('ws', 'client connected (active: $activeConnections)');

    String? connectedPlayerId;
    String? connectedRoomId;

    // Rate limiting state
    var msgCount = 0;
    var windowStart = DateTime.now();

    // Per-connection chat rate limit: max 100 messages in any 5-minute window.
    final chatTimestamps = <DateTime>[];
    const kMaxChatMsgs = 100;
    const kChatWindow = Duration(minutes: 5);

    // ── Proactive keep-alive ping ──────────────────────────────────────────
    // Detects dead connections (crashed clients that never emit onDone).
    // Sends a ping every [_kPingInterval]; if [_kMaxMissedPongs] consecutive
    // pings are unanswered the connection is forcibly closed.
    var missedPongs = 0;
    Timer? pingTimer;
    var cleaned = false;

    void cleanup() {
      if (cleaned) return;
      cleaned = true;
      pingTimer?.cancel();
      pingTimer = null;
      activeConnections--;
      final remainingForIp = (connectionsPerIp[ipKey] ?? 1) - 1;
      if (remainingForIp <= 0) {
        connectionsPerIp.remove(ipKey);
      } else {
        connectionsPerIp[ipKey] = remainingForIp;
      }
      if (connectedRoomId != null && connectedPlayerId != null) {
        _log('ws', 'disconnected: player=$connectedPlayerId room=$connectedRoomId (active: $activeConnections)');
        roomManager.getRoom(connectedRoomId!)?.removePlayer(connectedPlayerId!);
        connectedRoomId = null;
        connectedPlayerId = null;
      } else {
        _log('ws', 'anonymous client disconnected (active: $activeConnections)');
      }
    }

    pingTimer = Timer.periodic(_kPingInterval, (_) {
      missedPongs++;
      if (missedPongs > _kMaxMissedPongs) {
        _log('ws', 'no pong from ${connectedPlayerId ?? "unknown"} — closing stale connection');
        cleanup();
        channel.sink.close();
        return;
      }
      channel.sink.add(GameMessage.ping().toJsonString());
    });

    channel.stream.listen(
      (raw) {
       try {
        if (raw is! String) return;

        // ── Size guard ─────────────────────────────────────────────────────
        if (raw.length > _kMaxMessageBytes) {
          _log('ws', 'MESSAGE_TOO_LARGE from ${connectedPlayerId ?? "unknown"} (${raw.length} bytes) — closing');
          channel.sink.add(
            GameMessage.error(reason: 'MESSAGE_TOO_LARGE').toJsonString(),
          );
          channel.sink.close();
          return;
        }

        // ── Rate limit ─────────────────────────────────────────────────────
        final now = DateTime.now();
        if (now.difference(windowStart).inSeconds >= 1) {
          msgCount = 0;
          windowStart = now;
        }
        msgCount++;
        if (msgCount > _kRateLimitPerSecond) {
          _log('ws', 'RATE_LIMITED ${connectedPlayerId ?? "unknown"} ($msgCount msg/s) — closing');
          channel.sink.add(
            GameMessage.error(reason: 'RATE_LIMITED').toJsonString(),
          );
          channel.sink.close();
          return;
        }

        GameMessage message;
        try {
          message = GameMessage.fromJsonString(raw);
        } catch (_) {
          channel.sink.add(
            GameMessage.error(reason: 'INVALID_JSON').toJsonString(),
          );
          return;
        }

        // ── Ping / pong ────────────────────────────────────────────────────
        if (message.type == MessageType.ping) {
          channel.sink.add(GameMessage.pong().toJsonString());
          return;
        }
        if (message.type == MessageType.pong) {
          missedPongs = 0; // client is alive
          return;
        }

        // ── Join room ──────────────────────────────────────────────────────
        if (message.type == MessageType.joinRoom) {
          // Prevent a single WebSocket from joining more than one room, which
          // would leak the player's presence in the first room on disconnect.
          if (connectedPlayerId != null) {
            channel.sink.add(
              GameMessage.error(reason: 'ALREADY_CONNECTED').toJsonString(),
            );
            return;
          }

          final playerId = message.playerId;
          final roomId = message.roomId;
          final displayName =
              readField<String>(message.payload, 'displayName') ?? 'Unknown';
          // Clamp numeric fields to safe ranges to prevent oversized allocations.
          final boardSize =
              ((readField<int>(message.payload, 'boardSize')) ?? 19).clamp(9, 19);
          final maxPlayers =
              ((readField<int>(message.payload, 'maxPlayers')) ?? 2).clamp(2, 4);

          if (playerId == null || roomId == null) {
            channel.sink.add(
              GameMessage.error(reason: 'MISSING_PLAYER_ID_OR_ROOM_ID')
                  .toJsonString(),
            );
            return;
          }

          // Validate playerId (UUID v4) and roomId to prevent log injection / identity spoofing.
          final joinError = _validatePlayerAndRoom(playerId, roomId);
          if (joinError != null) {
            channel.sink.add(GameMessage.error(reason: joinError).toJsonString());
            return;
          }

          // Strip control characters (prevents log injection via \n, \x1b ANSI
          // codes, etc.), apply UGC filter, then enforce the 32-char limit.
          final cleanName = filterChatText(
            displayName.replaceAll(RegExp(r'[\x00-\x1F\x7F]'), ''),
          );
          final sanitisedName =
              cleanName.length > 32 ? cleanName.substring(0, 32) : cleanName;

          // Enforce per-IP cap on newly created rooms so one source cannot
          // exhaust RoomManager.maxRooms.
          if (roomManager.getRoom(roomId) == null &&
              roomManager.roomCountForOwner(ipKey) >= maxRoomsPerIp) {
            _log('ws', 'rejected room creation — TOO_MANY_ROOMS client=$shortTag');
            channel.sink.add(
              GameMessage.error(reason: 'TOO_MANY_ROOMS').toJsonString(),
            );
            return;
          }

          final room = roomManager.getOrCreate(
            roomId,
            boardSize: boardSize,
            ownerKey: ipKey,
          );
          // Server at max room capacity — reject rather than allocate unbounded rooms.
          if (room == null) {
            channel.sink.add(
              GameMessage.error(reason: 'SERVER_FULL').toJsonString(),
            );
            return;
          }
          // Only the room creator (host = first joiner) may configure maxPlayers.
          // Subsequent players cannot override the host's room settings.
          if (!room.isStarted && room.playerCount == 0) room.maxPlayers = maxPlayers;
          final reconnectToken =
              readField<String>(message.payload, 'reconnectToken');
          final error = room.addPlayer(
            Player(id: playerId, displayName: sanitisedName),
            channel,
            reconnectToken: reconnectToken,
          );

          if (error != null) {
            channel.sink.add(
              GameMessage.error(
                reason: error,
                roomId: roomId,
                playerId: playerId,
              ).toJsonString(),
            );
            return;
          }

          connectedPlayerId = playerId;
          connectedRoomId = roomId;
          _log('ws', 'joined: player=$playerId name="$sanitisedName" room=$roomId');

          // If this player is the first to join (becomes the host), extract their
          // client-reported location to show a globe pin (no third-party IP pings).
          if (room.playerCount == 1) {
            final lat = readField<num>(message.payload, 'lat')?.toDouble();
            final lon = readField<num>(message.payload, 'lon')?.toDouble();
            final country = readField<String>(message.payload, 'country');
            if (lat != null && lon != null && country != null && country.isNotEmpty) {
              // Clamp lat and lon to valid geographic boundaries to ensure stability
              final clampedLat = lat.clamp(-90.0, 90.0);
              final clampedLon = lon.clamp(-180.0, 180.0);
              // Sanitise country string to prevent log injection or XSS
              final cleanCountry = country.replaceAll(RegExp(r'[\x00-\x1F\x7F]'), '').trim();
              final sanitisedCountry = cleanCountry.length > 64 ? cleanCountry.substring(0, 64) : cleanCountry;

              if (sanitisedCountry.isNotEmpty) {
                roomManager.setRoomGeo(
                  roomId,
                  lat: clampedLat,
                  lon: clampedLon,
                  country: sanitisedCountry,
                );
              }
            }
          }
          return;
        }

        // ── All other messages require an established room connection ──────
        if (connectedRoomId == null || connectedPlayerId == null) {
          channel.sink.add(
            GameMessage.error(reason: 'JOIN_ROOM_FIRST').toJsonString(),
          );
          return;
        }

        final room = roomManager.getRoom(connectedRoomId!);
        if (room == null) {
          channel.sink.add(
            GameMessage.error(reason: 'ROOM_NOT_FOUND').toJsonString(),
          );
          return;
        }

        // ── Host early-start ───────────────────────────────────────────────
        if (message.type == MessageType.startGame) {
          // Only the room host (first player to join) may trigger an early start.
          _log('ws', 'forceStart requested by player=$connectedPlayerId room=$connectedRoomId');
          final err = room.forceStart(requesterId: connectedPlayerId!);
          if (err != null) {
            _log('ws', 'forceStart denied: $err');
            channel.sink.add(
              GameMessage.error(
                reason: err,
                roomId: connectedRoomId,
                playerId: connectedPlayerId,
              ).toJsonString(),
            );
          }
          return;
        }

        // Use the server-verified identity rather than trusting the client's playerId field.
        // ── Restore from save ──────────────────────────────────────────────
        if (message.type == MessageType.restoreGame) {
          // Only the room creator may seed a restore.
          final stateJson = message.payload['state'];
          final hostSlotIndex = readField<int>(message.payload, 'hostSlotIndex');
          if (stateJson is! Map<String, dynamic> || hostSlotIndex == null) {
            channel.sink.add(
              GameMessage.error(reason: 'INVALID_RESTORE_PAYLOAD').toJsonString(),
            );
            return;
          }
          GameState savedState;
          try {
            savedState = GameState.fromJson(stateJson);
          } catch (e) {
            channel.sink.add(
              GameMessage.error(reason: 'INVALID_RESTORE_STATE').toJsonString(),
            );
            return;
          }
          final err = room.restoreFromSave(
            savedState: savedState,
            hostSlotIndex: hostSlotIndex,
            hostPlayerId: connectedPlayerId!,
          );
          if (err != null) {
            channel.sink.add(
              GameMessage.error(reason: err, roomId: connectedRoomId, playerId: connectedPlayerId)
                  .toJsonString(),
            );
          }
          return;
        }

        // ── Claim slot (restore rooms only) ────────────────────────────────
        if (message.type == MessageType.claimSlot) {
          final slotIndex = readField<int>(message.payload, 'slotIndex');
          if (slotIndex == null) {
            channel.sink.add(
              GameMessage.error(reason: 'MISSING_SLOT_INDEX').toJsonString(),
            );
            return;
          }
          final err = room.claimSlot(
            playerId: connectedPlayerId!,
            slotIndex: slotIndex,
          );
          if (err != null) {
            channel.sink.add(
              GameMessage.error(reason: err, roomId: connectedRoomId, playerId: connectedPlayerId)
                  .toJsonString(),
            );
          }
          return;
        }

        // ── Chat ──────────────────────────────────────────────────────────────
        if (message.type == MessageType.chat) {
          // Only allowed while a game is in progress.
          if (!room.isStarted) {
            channel.sink.add(
              GameMessage.error(reason: 'GAME_NOT_STARTED').toJsonString(),
            );
            return;
          }
          // Per-connection chat rate limit (100 messages / 5 minutes).
          final chatNow = DateTime.now();
          chatTimestamps.removeWhere(
              (t) => chatNow.difference(t) > kChatWindow);
          if (chatTimestamps.length >= kMaxChatMsgs) {
            channel.sink.add(
              GameMessage.error(reason: 'CHAT_RATE_LIMITED').toJsonString(),
            );
            return;
          }
          chatTimestamps.add(chatNow);

          final rawText = readField<String>(message.payload, 'text') ?? '';
          // Strip control characters, apply UGC filter, and enforce 200-char cap.
          final cleanText = filterChatText(
            rawText.replaceAll(RegExp(r'[\x00-\x1F\x7F]'), '').trim(),
          );
          if (cleanText.isEmpty) return;
          final text = cleanText.length > 200
              ? cleanText.substring(0, 200)
              : cleanText;

          final senderName = room.playerDisplayName(connectedPlayerId!);
          room.broadcastChat(connectedPlayerId!, senderName, text);
          return;
        }

        room.handleAction(message, verifiedPlayerId: connectedPlayerId!);
       } catch (e, st) {
        // Never let a malformed payload escape into the zone's uncaught-error
        // handler (would kill the whole server process).
        _log('ws', 'handler error from ${connectedPlayerId ?? "unknown"}: $e\n$st');
        try {
          channel.sink.add(
            GameMessage.error(reason: 'INVALID_PAYLOAD').toJsonString(),
          );
        } catch (_) {}
       }
      },
      onDone: cleanup,
      onError: (_) => cleanup(),
      cancelOnError: true,
    );
    })(request); // invoke the webSocketHandler with the current request
  }; // close (Request request) lambda
}

/// Type-safe reader for untrusted JSON payload maps: returns null when the
/// key is missing or has an unexpected type instead of throwing.
T? readField<T>(Map<String, dynamic> m, String k) {
  final v = m[k];
  return v is T ? v : null;
}
