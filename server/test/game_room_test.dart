import 'dart:async';
import 'dart:io';

import 'package:go_engine/go_engine.dart';
import 'package:test/test.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

void main() {
  const port = '18083';
  const wsUrl = 'ws://127.0.0.1:$port/ws';
  late Process p;

  setUp(() async {
    p = await Process.start(
      'dart',
      ['run', 'bin/server.dart'],
      environment: {...Platform.environment, 'PORT': port},
    );
    await p.stdout.first;
    await Future<void>.delayed(const Duration(milliseconds: 200));
  });

  tearDown(() async {
    p.kill();
    await p.exitCode;
  });

  Future<GameMessage> nextMatching(
    List<GameMessage> buffer,
    bool Function(GameMessage) predicate, {
    Duration timeout = const Duration(seconds: 3),
  }) async {
    final deadline = DateTime.now().add(timeout);
    while (DateTime.now().isBefore(deadline)) {
      final idx = buffer.indexWhere(predicate);
      if (idx >= 0) return buffer.removeAt(idx);
      await Future<void>.delayed(const Duration(milliseconds: 25));
    }
    throw TimeoutException('Timed out waiting for message. Buffer: $buffer');
  }

  group('GameRoom WebSocket gameplay & lifecycle', () {
    test('2-player full game flow: auto-start, stone placement, spoof rejection, pass to scoring',
        () async {
      const p1Id = '550e8400-e29b-41d4-a716-446655440101';
      const p2Id = '550e8400-e29b-41d4-a716-446655440102';
      const roomId = 'MATCH-0001';

      final ws1 = WebSocketChannel.connect(Uri.parse(wsUrl));
      final ws2 = WebSocketChannel.connect(Uri.parse(wsUrl));
      addTearDown(() async {
        await ws1.sink.close();
        await ws2.sink.close();
      });
      await Future.wait([ws1.ready, ws2.ready]);

      final p1Msgs = <GameMessage>[];
      final p2Msgs = <GameMessage>[];
      final sub1 = ws1.stream
          .map((raw) => GameMessage.fromJsonString(raw as String))
          .listen(p1Msgs.add);
      final sub2 = ws2.stream
          .map((raw) => GameMessage.fromJsonString(raw as String))
          .listen(p2Msgs.add);
      addTearDown(() async {
        await sub1.cancel();
        await sub2.cancel();
      });

      // Both players join -> 2/2 auto-starts game.
      ws1.sink.add(GameMessage.joinRoom(
        playerId: p1Id,
        roomId: roomId,
        displayName: 'Alice',
        boardSize: 9,
        maxPlayers: 2,
      ).toJsonString());
      await nextMatching(p1Msgs, (m) => m.type == MessageType.playerJoined);

      ws2.sink.add(GameMessage.joinRoom(
        playerId: p2Id,
        roomId: roomId,
        displayName: 'Bob',
        boardSize: 9,
        maxPlayers: 2,
      ).toJsonString());

      final startStateMsg =
          await nextMatching(p1Msgs, (m) => m.type == MessageType.gameStateUpdate);
      await nextMatching(p2Msgs, (m) => m.type == MessageType.gameStateUpdate);

      expect(startStateMsg.payload['turnStartedAt'], isA<int>());
      final startState = GameState.fromJson(
        startStateMsg.payload['state'] as Map<String, dynamic>,
      );
      expect(startState.currentPlayerId, p1Id);

      // P2 tries to spoof P1's playerId on placeStone -> server ignores
      // message.playerId and evaluates as P2 -> NOT_YOUR_TURN error.
      ws2.sink.add(GameMessage.placeStone(
        playerId: p1Id, // spoofed!
        roomId: roomId,
        pos: const Position(4, 4),
      ).toJsonString());
      final spoofErr =
          await nextMatching(p2Msgs, (m) => m.type == MessageType.error);
      expect(spoofErr.payload['reason'], 'NOT_YOUR_TURN');

      // P1 places stone legitimately at (4,4).
      ws1.sink.add(GameMessage.placeStone(
        playerId: p1Id,
        roomId: roomId,
        pos: const Position(4, 4),
      ).toJsonString());

      final afterMoveMsg =
          await nextMatching(p2Msgs, (m) => m.type == MessageType.gameStateUpdate);
      await nextMatching(p1Msgs, (m) => m.type == MessageType.gameStateUpdate);
      final afterMove = GameState.fromJson(
        afterMoveMsg.payload['state'] as Map<String, dynamic>,
      );
      expect(afterMove.board.at(const Position(4, 4)), StoneColor.p1);
      expect(afterMove.currentPlayerId, p2Id);
      expect(afterMove.sequenceId, greaterThan(startState.sequenceId));

      // P2 passes, then P1 passes -> game enters scoring phase.
      ws2.sink.add(GameMessage.pass(playerId: p2Id, roomId: roomId).toJsonString());
      await nextMatching(p1Msgs, (m) => m.type == MessageType.gameStateUpdate);
      await nextMatching(p2Msgs, (m) => m.type == MessageType.gameStateUpdate);

      ws1.sink.add(GameMessage.pass(playerId: p1Id, roomId: roomId).toJsonString());
      final scoringMsg =
          await nextMatching(p1Msgs, (m) => m.type == MessageType.gameStateUpdate);
      final scoringState = GameState.fromJson(
        scoringMsg.payload['state'] as Map<String, dynamic>,
      );
      expect(scoringState.phase, GamePhase.scoring);
    });

    test('only room host can force-start early (guest receives NOT_HOST)', () async {
      const hostId = '550e8400-e29b-41d4-a716-446655440201';
      const guestId = '550e8400-e29b-41d4-a716-446655440202';
      const roomId = 'MATCH-HOST-ONLY';

      final hostWs = WebSocketChannel.connect(Uri.parse(wsUrl));
      final guestWs = WebSocketChannel.connect(Uri.parse(wsUrl));
      addTearDown(() async {
        await hostWs.sink.close();
        await guestWs.sink.close();
      });
      await Future.wait([hostWs.ready, guestWs.ready]);

      final hostMsgs = <GameMessage>[];
      final guestMsgs = <GameMessage>[];
      final sub1 = hostWs.stream
          .map((raw) => GameMessage.fromJsonString(raw as String))
          .listen(hostMsgs.add);
      final sub2 = guestWs.stream
          .map((raw) => GameMessage.fromJsonString(raw as String))
          .listen(guestMsgs.add);
      addTearDown(() async {
        await sub1.cancel();
        await sub2.cancel();
      });

      hostWs.sink.add(GameMessage.joinRoom(
        playerId: hostId,
        roomId: roomId,
        displayName: 'Host',
        maxPlayers: 3,
      ).toJsonString());
      await nextMatching(hostMsgs, (m) => m.type == MessageType.playerJoined);

      guestWs.sink.add(GameMessage.joinRoom(
        playerId: guestId,
        roomId: roomId,
        displayName: 'Guest',
        maxPlayers: 3,
      ).toJsonString());
      await nextMatching(guestMsgs, (m) => m.type == MessageType.playerJoined);

      // Guest attempts to force-start -> NOT_HOST.
      guestWs.sink.add(const GameMessage(
        type: MessageType.startGame,
        playerId: guestId,
        roomId: roomId,
      ).toJsonString());
      final err =
          await nextMatching(guestMsgs, (m) => m.type == MessageType.error);
      expect(err.payload['reason'], 'NOT_HOST');

      // Host force-starts -> both receive gameStateUpdate.
      hostWs.sink.add(const GameMessage(
        type: MessageType.startGame,
        playerId: hostId,
        roomId: roomId,
      ).toJsonString());
      final started = await nextMatching(
          guestMsgs, (m) => m.type == MessageType.gameStateUpdate);
      expect(started.type, MessageType.gameStateUpdate);
    });

    test('mid-game disconnect and reconnect restores full GameState with turnStartedAt',
        () async {
      const p1Id = '550e8400-e29b-41d4-a716-446655440301';
      const p2Id = '550e8400-e29b-41d4-a716-446655440302';
      const roomId = 'MATCH-RECONNECT';

      final ws1 = WebSocketChannel.connect(Uri.parse(wsUrl));
      final ws2 = WebSocketChannel.connect(Uri.parse(wsUrl));
      addTearDown(() async {
        await ws1.sink.close();
        await ws2.sink.close();
      });
      await Future.wait([ws1.ready, ws2.ready]);

      final p1Msgs = <GameMessage>[];
      final p2Msgs = <GameMessage>[];
      final sub1 = ws1.stream
          .map((raw) => GameMessage.fromJsonString(raw as String))
          .listen(p1Msgs.add);
      final sub2 = ws2.stream
          .map((raw) => GameMessage.fromJsonString(raw as String))
          .listen(p2Msgs.add);
      addTearDown(() async {
        await sub1.cancel();
        await sub2.cancel();
      });

      ws1.sink.add(GameMessage.joinRoom(
        playerId: p1Id,
        roomId: roomId,
        displayName: 'Alice',
        boardSize: 9,
      ).toJsonString());
      await nextMatching(p1Msgs, (m) => m.type == MessageType.playerJoined);

      ws2.sink.add(GameMessage.joinRoom(
        playerId: p2Id,
        roomId: roomId,
        displayName: 'Bob',
        boardSize: 9,
      ).toJsonString());
      await nextMatching(p2Msgs, (m) => m.type == MessageType.gameStateUpdate);

      // P2 disconnects mid-game.
      await ws2.sink.close();
      await nextMatching(p1Msgs, (m) => m.type == MessageType.playerLeft);

      // P2 reconnects with a fresh socket using the same playerId.
      final ws2Rejoin = WebSocketChannel.connect(Uri.parse(wsUrl));
      addTearDown(ws2Rejoin.sink.close);
      await ws2Rejoin.ready;

      final rejoinMsgs = <GameMessage>[];
      final sub3 = ws2Rejoin.stream
          .map((raw) => GameMessage.fromJsonString(raw as String))
          .listen(rejoinMsgs.add);
      addTearDown(sub3.cancel);

      ws2Rejoin.sink.add(GameMessage.joinRoom(
        playerId: p2Id,
        roomId: roomId,
        displayName: 'Bob',
        boardSize: 9,
      ).toJsonString());

      final syncMsg = await nextMatching(
          rejoinMsgs, (m) => m.type == MessageType.gameStateUpdate);
      expect(syncMsg.payload['log'], 'RECONNECTED');
      expect(syncMsg.payload['turnStartedAt'], isA<int>());
    });
  });
}
