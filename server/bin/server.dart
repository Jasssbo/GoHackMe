import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:shelf/shelf.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;
import 'package:shelf_router/shelf_router.dart';

import 'package:gohackme_server/src/discovery_service.dart';
import 'package:gohackme_server/src/http_middleware.dart';
import 'package:gohackme_server/src/room_manager.dart';
import 'package:gohackme_server/src/ws_handler.dart';

void main() {
  runZonedGuarded(_main, (err, st) {
    stderr.writeln('[UNCAUGHT] $err\n$st');
  });
}

Future<void> _main() async {
  final port = int.parse(Platform.environment['PORT'] ?? '8080');
  final statsToken = Platform.environment['STATS_TOKEN'];
  final roomManager = RoomManager();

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

  final handler = Pipeline()
      // Verbose request logging is off by default (lobby browsers poll /rooms
      // every 4 s which would flood logs).  Enable with LOG_REQUESTS=1.
      .addMiddleware(
        Platform.environment['LOG_REQUESTS'] == '1'
            ? logRequests()
            : const Pipeline().middleware,
      )
      .addMiddleware(corsMiddleware())
      .addMiddleware(securityHeadersMiddleware())
      .addMiddleware(httpRateLimitMiddleware())
      .addHandler(router.call);

  final server = await shelf_io.serve(handler, '0.0.0.0', port);
  print(
    '[GoHackMe Server] listening on :${server.port}  (ws /ws  |  lobby /rooms)',
  );

  // Graceful shutdown: finish in-flight requests before exiting.
  // Render.com (and Docker) send SIGTERM before killing the process.
  ProcessSignal.sigterm.watch().listen((_) async {
    print('[GoHackMe Server] SIGTERM received — shutting down gracefully');
    await server.close(force: false);
    exit(0);
  });

  // Start UDP LAN auto-discovery so LAN clients can find this server
  // without typing an IP address.  Fails silently on Render.com (expected —
  // UDP broadcasts do not work over the internet).
  await startDiscoveryService(server.port);
}
