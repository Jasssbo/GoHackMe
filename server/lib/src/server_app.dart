import 'dart:convert';

import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';

import 'http_middleware.dart';
import 'room_manager.dart';
import 'ws_handler.dart';

/// Builds the complete GoHackMe HTTP + WebSocket handler (router plus the
/// CORS, security-header and rate-limit middleware stack).
///
/// Shared by `bin/server.dart` and the in-process test harness so tests
/// exercise exactly the production pipeline without spawning a process.
Handler buildServerHandler(
  RoomManager roomManager, {
  String? statsToken,
  bool verboseLogging = false,
}) {
  final router = Router()
    ..get('/ws', buildWsHandler(roomManager))
    ..get(
      '/health',
      (_) => Response.ok(
        '{"status":"ok"}',
        headers: {'content-type': 'application/json'},
      ),
    )
    ..get('/stats', buildStatsHandler(roomManager, statsToken: statsToken))
    // Wired lobby browser: returns all open (not-started) rooms.
    ..get(
      '/rooms',
      (_) => Response.ok(
        jsonEncode(roomManager.openRooms),
        headers: {'content-type': 'application/json'},
      ),
    );

  return const Pipeline()
      // Verbose request logging is off by default (lobby browsers poll /rooms
      // every 4 s which would flood logs).
      .addMiddleware(
        verboseLogging ? logRequests() : const Pipeline().middleware,
      )
      .addMiddleware(corsMiddleware())
      .addMiddleware(securityHeadersMiddleware())
      .addMiddleware(httpRateLimitMiddleware())
      .addHandler(router.call);
}
