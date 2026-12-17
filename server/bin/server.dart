import 'dart:async';
import 'dart:io';

import 'package:shelf/shelf_io.dart' as shelf_io;

import 'package:gohackme_server/src/room_manager.dart';
import 'package:gohackme_server/src/server_app.dart';

void main() {
  runZonedGuarded(_main, (err, st) {
    stderr.writeln('[UNCAUGHT] $err\n$st');
  });
}

Future<void> _main() async {
  final port = int.parse(Platform.environment['PORT'] ?? '8080');
  final statsToken = Platform.environment['STATS_TOKEN'];
  final roomManager = RoomManager();

  final handler = buildServerHandler(
    roomManager,
    statsToken: statsToken,
    // Enable verbose request logging with LOG_REQUESTS=1.
    verboseLogging: Platform.environment['LOG_REQUESTS'] == '1',
  );

  final server = await shelf_io.serve(handler, '0.0.0.0', port);
  print(
    '[GoHackMe Server] listening on :${server.port}  (ws /ws  |  lobby /rooms)',
  );

  // Graceful shutdown: finish in-flight requests before exiting.
  // Render.com (and Docker) send SIGTERM before killing the process.
  ProcessSignal.sigterm.watch().listen((_) async {
    print('[GoHackMe Server] SIGTERM received — shutting down gracefully');
    roomManager.dispose();
    await server.close(force: false);
    exit(0);
  });
}
