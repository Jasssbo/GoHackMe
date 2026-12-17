import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:go_engine/go_engine.dart';
import 'package:gohackme/services/lan_client_service.dart';
import 'package:gohackme/services/lan_host_service.dart';

void main() {
  const hostId = '550e8400-e29b-41d4-a716-446655440901';
  const guestId = '550e8400-e29b-41d4-a716-446655440902';

  group('LanHostService <-> LanClientService TCP loopback', () {
    test('syncs 19x19 gameplay moves and disposes cleanly without timer leaks',
        () async {
      final host = LanHostService();
      final client = LanClientService();
      addTearDown(() async {
        await client.dispose();
        await host.dispose();
      });

      final clientStates = <GameState>[];
      final hostStates = <GameState>[];
      final clientErrors = <String>[];
      final sub1 = client.stateStream.listen(clientStates.add);
      final sub2 = host.stateStream.listen(hostStates.add);
      final sub3 = client.errorStream.listen(clientErrors.add);
      addTearDown(() async {
        await sub1.cancel();
        await sub2.cancel();
        await sub3.cancel();
      });

      final port = await host.startServer(
        roomCode: 'LAN19X19',
        hostPlayerId: hostId,
        hostDisplayName: 'HostNode',
        boardSize: 19,
        maxPlayers: 2,
      );

      await client.connect(
        hostAddress: InternetAddress.loopbackIPv4,
        tcpPort: port,
        playerId: guestId,
        displayName: 'GuestNode',
        roomCode: 'LAN19X19',
      );

      // Wait for host to register the guest before starting immediately.
      final joinDeadline = DateTime.now().add(const Duration(seconds: 3));
      while (host.players.length < 2 && DateTime.now().isBefore(joinDeadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(host.players.length, 2);

      host.startGame();

      Future<void> waitFor(bool Function() cond) async {
        final deadline = DateTime.now().add(const Duration(seconds: 3));
        while (!cond() && DateTime.now().isBefore(deadline)) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
        expect(cond(), isTrue);
      }

      await waitFor(() => clientStates.isNotEmpty);
      expect(clientStates.last.board.size, 19);
      expect(clientStates.last.currentPlayerId, hostId);

      // Host places at (3, 3) -> client receives authoritative snapshot.
      host.sendAction(GameMessage.placeStone(
        playerId: hostId,
        roomId: 'LAN19X19',
        pos: const Position(3, 3),
      ));
      await waitFor(() => clientStates.last.board.at(const Position(3, 3)) == StoneColor.p1);
      expect(clientStates.last.currentPlayerId, guestId);

      // Guest places at (15, 15) -> host receives and updates authoritative state.
      client.sendAction(GameMessage.placeStone(
        playerId: guestId,
        roomId: 'LAN19X19',
        pos: const Position(15, 15),
      ));
      await waitFor(() => hostStates.last.board.at(const Position(15, 15)) == StoneColor.p2);
      expect(clientErrors, isEmpty);
    });

    test('client and host handle TCP payloads larger than legacy 8 KB cap cleanly',
        () async {
      // 1. Verify LanClientService accepts a >12 KB gameStateUpdate frame
      //    (previously dropped with HOST_MESSAGE_TOO_LARGE at 8,192 bytes).
      final mockHost = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(mockHost.close);

      final bigState = GameState.newGame(
        players: const [
          Player(id: hostId, displayName: 'HostBig'),
          Player(id: guestId, displayName: 'GuestBig'),
        ],
        boardSize: 19,
      ).copyWith(
        board: Board(size: 19).place(const Position(9, 9), StoneColor.p1),
      );
      final bigFrame = GameMessage.gameStateUpdate(
        roomId: 'LANBIG19',
        state: bigState,
        logMessage: 'P' * 12000, // forces total frame > 12 KB (> 8 KB, < 64 KB)
      ).toJsonString();
      expect(bigFrame.length, greaterThan(12000));

      final hostSub = mockHost.listen((socket) {
        socket.write('$bigFrame\n');
        socket.flush();
      });
      addTearDown(hostSub.cancel);

      final client = LanClientService();
      addTearDown(client.dispose);

      final receivedStates = <GameState>[];
      final errors = <String>[];
      final s1 = client.stateStream.listen(receivedStates.add);
      final s2 = client.errorStream.listen(errors.add);
      addTearDown(() async {
        await s1.cancel();
        await s2.cancel();
      });

      await client.connect(
        hostAddress: InternetAddress.loopbackIPv4,
        tcpPort: mockHost.port,
        playerId: guestId,
        displayName: 'GuestBig',
        roomCode: 'LANBIG19',
      );

      final deadline = DateTime.now().add(const Duration(seconds: 3));
      while (receivedStates.isEmpty && DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }

      expect(errors, isEmpty);
      expect(receivedStates, hasLength(1));
      expect(receivedStates.single.board.at(const Position(9, 9)), StoneColor.p1);
    });

    test('2-player LAN save-game restore preserves board and remaps IDs',
        () async {
      final saved = GameState.newGame(
        players: const [
          Player(id: 'old-a', displayName: 'Alice'),
          Player(id: 'old-b', displayName: 'Bob'),
        ],
        boardSize: 9,
      ).copyWith(
        board: Board(size: 9).place(const Position(4, 4), StoneColor.p1),
        subnets: {'old-a': 11, 'old-b': 6},
        turnNumber: 4,
      );

      final host = LanHostService();
      final guest = LanClientService();
      addTearDown(() async {
        await guest.dispose();
        await host.dispose();
      });

      final hostStates = <GameState>[];
      final guestStates = <GameState>[];
      final hostLogs = <String>[];
      final sub1 = host.stateStream.listen(hostStates.add);
      final sub2 = guest.stateStream.listen(guestStates.add);
      final sub3 = host.logStream.listen(hostLogs.add);
      addTearDown(() async {
        await sub1.cancel();
        await sub2.cancel();
        await sub3.cancel();
      });

      final port = await host.startServer(
        roomCode: 'LANRES2P',
        hostPlayerId: hostId,
        hostDisplayName: 'Alice',
        boardSize: 9,
        maxPlayers: 2,
      );

      host.sendAction(GameMessage.restoreGame(
        playerId: hostId,
        roomId: 'LANRES2P',
        savedState: saved,
        hostSlotIndex: 0,
      ));

      await guest.connect(
        hostAddress: InternetAddress.loopbackIPv4,
        tcpPort: port,
        playerId: guestId,
        displayName: 'Bob',
        roomCode: 'LANRES2P',
      );

      final deadline = DateTime.now().add(const Duration(seconds: 3));
      while (host.players.length < 2 && DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(host.players.length, 2);

      // Trigger start immediately (or countdown would also call startGame).
      host.startGame();

      while (guestStates.isEmpty && DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(hostStates, isNotEmpty);
      expect(guestStates, isNotEmpty);

      final restored = guestStates.last;
      expect(restored.players.map((p) => p.id), [hostId, guestId]);
      expect(restored.board.at(const Position(4, 4)), StoneColor.p1);
      expect(restored.subnetsOf(hostId), 11);
      expect(restored.subnetsOf(guestId), 6);
      expect(restored.turnNumber, 4);
      expect(hostLogs.any((l) => l.startsWith('GAME_RESTORED')), isTrue);
    });

    test(
        '3-player LAN restore releases claimed slot when a pre-game guest disconnects',
        () async {
      const guest1Id = '550e8400-e29b-41d4-a716-446655440902';
      const guest1ReplacementId = '550e8400-e29b-41d4-a716-446655440903';
      const guest2Id = '550e8400-e29b-41d4-a716-446655440904';

      final saved = GameState.newGame(
        players: const [
          Player(id: 'old-0', displayName: 'Alice'),
          Player(id: 'old-1', displayName: 'Bob'),
          Player(id: 'old-2', displayName: 'Cara'),
        ],
        boardSize: 9,
      ).copyWith(
        board: Board(size: 9).place(const Position(2, 5), StoneColor.p2),
        subnets: {'old-0': 5, 'old-1': 9, 'old-2': 3},
      );

      final host = LanHostService();
      final g1 = LanClientService();
      final g1b = LanClientService();
      final g2 = LanClientService();
      addTearDown(() async {
        await g1.dispose();
        await g1b.dispose();
        await g2.dispose();
        await host.dispose();
      });

      final g1bStates = <GameState>[];
      final g1bErrors = <String>[];
      final g2States = <GameState>[];
      final s1 = g1b.stateStream.listen(g1bStates.add);
      final s2 = g1b.errorStream.listen(g1bErrors.add);
      final s3 = g2.stateStream.listen(g2States.add);
      addTearDown(() async {
        await s1.cancel();
        await s2.cancel();
        await s3.cancel();
      });

      final port = await host.startServer(
        roomCode: 'LANRES3P',
        hostPlayerId: hostId,
        hostDisplayName: 'Alice',
        boardSize: 9,
        maxPlayers: 3,
      );

      host.sendAction(GameMessage.restoreGame(
        playerId: hostId,
        roomId: 'LANRES3P',
        savedState: saved,
        hostSlotIndex: 0,
      ));

      await g1.connect(
        hostAddress: InternetAddress.loopbackIPv4,
        tcpPort: port,
        playerId: guest1Id,
        displayName: 'Bob',
        roomCode: 'LANRES3P',
      );
      final joinDeadline = DateTime.now().add(const Duration(seconds: 3));
      while (host.players.length < 2 && DateTime.now().isBefore(joinDeadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }

      g1.sendAction(GameMessage.claimSlot(
        playerId: guest1Id,
        roomId: 'LANRES3P',
        slotIndex: 1,
      ));
      await Future<void>.delayed(const Duration(milliseconds: 50));

      // g1 drops before match starts -> slot 1 must be released.
      await g1.dispose();
      while (host.players.length > 1 && DateTime.now().isBefore(joinDeadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(host.players.length, 1);

      await g1b.connect(
        hostAddress: InternetAddress.loopbackIPv4,
        tcpPort: port,
        playerId: guest1ReplacementId,
        displayName: 'Bob2',
        roomCode: 'LANRES3P',
      );
      await g2.connect(
        hostAddress: InternetAddress.loopbackIPv4,
        tcpPort: port,
        playerId: guest2Id,
        displayName: 'Cara',
        roomCode: 'LANRES3P',
      );
      while (host.players.length < 3 && DateTime.now().isBefore(joinDeadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      expect(host.players.length, 3);

      g1b.sendAction(GameMessage.claimSlot(
        playerId: guest1ReplacementId,
        roomId: 'LANRES3P',
        slotIndex: 1,
      ));
      g2.sendAction(GameMessage.claimSlot(
        playerId: guest2Id,
        roomId: 'LANRES3P',
        slotIndex: 2,
      ));

      final stateDeadline = DateTime.now().add(const Duration(seconds: 3));
      while ((g1bStates.isEmpty || g2States.isEmpty) &&
          DateTime.now().isBefore(stateDeadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }

      expect(g1bErrors, isEmpty);
      expect(g1bStates, isNotEmpty);
      expect(g2States, isNotEmpty);
      expect(
        g1bStates.last.players.map((p) => p.id),
        [hostId, guest1ReplacementId, guest2Id],
      );
      expect(g1bStates.last.board.at(const Position(2, 5)), StoneColor.p2);
      expect(g1bStates.last.subnetsOf(guest1ReplacementId), 9);
    });

    test('client ignores malformed host payload types without crashing',
        () async {
      final mockHost = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(mockHost.close);

      final validState = GameState.newGame(
        players: const [
          Player(id: hostId, displayName: 'Host'),
          Player(id: guestId, displayName: 'Guest'),
        ],
        boardSize: 9,
      );
      final validFrame = GameMessage.gameStateUpdate(
        roomId: 'LANBAD01',
        state: validState,
      ).toJsonString();

      final hostSub = mockHost.listen((socket) {
        socket.write('{"type":"error","payload":{"reason":123}}\n');
        socket.write('{"type":"playerJoined","payload":{"player":"not-a-map"}}\n');
        socket.write('$validFrame\n');
        socket.flush();
      });
      addTearDown(hostSub.cancel);

      final client = LanClientService();
      addTearDown(client.dispose);

      final receivedStates = <GameState>[];
      final s1 = client.stateStream.listen(receivedStates.add);
      addTearDown(s1.cancel);

      await client.connect(
        hostAddress: InternetAddress.loopbackIPv4,
        tcpPort: mockHost.port,
        playerId: guestId,
        displayName: 'Guest',
        roomCode: 'LANBAD01',
      );

      final deadline = DateTime.now().add(const Duration(seconds: 3));
      while (receivedStates.isEmpty && DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }

      expect(receivedStates, hasLength(1));
      expect(receivedStates.single.board.size, 9);
    });

    test(
        'LAN host rejects mid-game reconnect hijack without valid reconnectToken',
        () async {
      final host = LanHostService();
      addTearDown(host.dispose);

      final port = await host.startServer(
        roomCode: 'LANHIJCK',
        hostPlayerId: hostId,
        hostDisplayName: 'Alice',
        boardSize: 9,
        maxPlayers: 2,
      );

      Future<List<GameMessage>> listenLines(
        Socket s,
        List<GameMessage> out,
      ) async {
        final buf = StringBuffer();
        s.listen((data) {
          buf.write(utf8.decode(data, allowMalformed: true));
          final raw = buf.toString();
          final lines = raw.split('\n');
          buf.clear();
          if (lines.isNotEmpty) buf.write(lines.last);
          for (final l in lines.take(lines.length - 1)) {
            if (l.trim().isNotEmpty) out.add(GameMessage.fromJsonString(l));
          }
        });
        return out;
      }

      Future<void> waitUntil(bool Function() pred) async {
        final phaseDeadline = DateTime.now().add(const Duration(seconds: 3));
        while (!pred() && DateTime.now().isBefore(phaseDeadline)) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
        expect(pred(), isTrue);
      }

      // 1. Legitimate guest joins over TCP and captures their secret token.
      final guest = await Socket.connect(InternetAddress.loopbackIPv4, port);
      addTearDown(() async {
        try {
          await guest.close();
        } catch (_) {}
      });
      final guestMsgs = <GameMessage>[];
      await listenLines(guest, guestMsgs);
      guest.write('${GameMessage.joinRoom(
        playerId: guestId,
        roomId: 'LANHIJCK',
        displayName: 'Bob',
      ).toJsonString()}\n');

      await waitUntil(() => guestMsgs.any((m) =>
          m.type == MessageType.playerJoined &&
          m.payload['reconnectToken'] != null));
      final token = guestMsgs
          .firstWhere((m) =>
              m.type == MessageType.playerJoined &&
              m.payload['reconnectToken'] != null)
          .payload['reconnectToken'] as String;
      expect(token, isNotEmpty);

      host.startGame();
      await waitUntil(
          () => guestMsgs.any((m) => m.type == MessageType.gameStateUpdate));

      // 2. Guest drops mid-game.
      await guest.close();
      await Future<void>.delayed(const Duration(milliseconds: 60));

      // 3. Attacker tries to hijack guestId without the secret reconnectToken.
      final hijacker = await Socket.connect(InternetAddress.loopbackIPv4, port);
      addTearDown(() async {
        try {
          await hijacker.close();
        } catch (_) {}
      });
      final hijackMsgs = <GameMessage>[];
      await listenLines(hijacker, hijackMsgs);
      hijacker.write('${GameMessage.joinRoom(
        playerId: guestId,
        roomId: 'LANHIJCK',
        displayName: 'Eve',
        reconnectToken: 'forged-token',
      ).toJsonString()}\n');

      await waitUntil(() => hijackMsgs.any((m) => m.type == MessageType.error));
      expect(
        hijackMsgs.firstWhere((m) => m.type == MessageType.error).payload['reason'],
        'INVALID_RECONNECT_TOKEN',
      );

      // 4. Legitimate guest reconnects with the real reconnectToken.
      final rejoin = await Socket.connect(InternetAddress.loopbackIPv4, port);
      addTearDown(() async {
        try {
          await rejoin.close();
        } catch (_) {}
      });
      final rejoinMsgs = <GameMessage>[];
      await listenLines(rejoin, rejoinMsgs);
      rejoin.write('${GameMessage.joinRoom(
        playerId: guestId,
        roomId: 'LANHIJCK',
        displayName: 'Bob',
        reconnectToken: token,
      ).toJsonString()}\n');

      await waitUntil(
          () => rejoinMsgs.any((m) => m.type == MessageType.gameStateUpdate));
      expect(
        rejoinMsgs
            .firstWhere((m) => m.type == MessageType.gameStateUpdate)
            .payload['log'],
        'RECONNECTED',
      );
    });

    test('LanClientService preserves and echoes reconnectToken across reconnect',
        () async {
      final mockHost = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(mockHost.close);

      final receivedJoinFrames = <GameMessage>[];
      var connCount = 0;
      final sub = mockHost.listen((socket) {
        connCount++;
        final idx = connCount;
        final buf = StringBuffer();
        socket.listen((data) {
          buf.write(utf8.decode(data, allowMalformed: true));
          final raw = buf.toString();
          final lines = raw.split('\n');
          buf.clear();
          if (lines.isNotEmpty) buf.write(lines.last);
          for (final l in lines.take(lines.length - 1)) {
            if (l.trim().isEmpty) continue;
            final msg = GameMessage.fromJsonString(l);
            if (msg.type == MessageType.joinRoom) {
              receivedJoinFrames.add(msg);
              if (idx == 1) {
                socket.write('${GameMessage(
                  type: MessageType.playerJoined,
                  payload: {
                    'player': {'id': guestId, 'displayName': 'Bob'},
                    'reconnectToken': 'secret-lan-tok',
                  },
                ).toJsonString()}\n');
                socket.flush().then((_) => socket.close());
              }
            }
          }
        });
      });
      addTearDown(sub.cancel);

      final client = LanClientService();
      addTearDown(client.dispose);

      await client.connect(
        hostAddress: InternetAddress.loopbackIPv4,
        tcpPort: mockHost.port,
        playerId: guestId,
        displayName: 'Bob',
        roomCode: 'LANTOK01',
      );

      final deadline = DateTime.now().add(const Duration(seconds: 6));
      while (receivedJoinFrames.length < 2 &&
          DateTime.now().isBefore(deadline)) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }

      expect(receivedJoinFrames, hasLength(2));
      expect(receivedJoinFrames[0].payload['reconnectToken'], isNull);
      expect(receivedJoinFrames[1].payload['reconnectToken'], 'secret-lan-tok');
    });
  });

  group('LanHostService join hardening', () {
    test('sanitizeLanDisplayName strips control chars, caps and falls back', () {
      expect(sanitizeLanDisplayName('Bob\n>> SYSTEM: x\x1b[31m', 'id'),
          'Bob>> SYSTEM: x[31m');
      expect(sanitizeLanDisplayName('\n\t\x00', 'fallback-id'), 'fallback-id');
      expect(sanitizeLanDisplayName('A' * 50, 'id').length, 32);
    });

    test('rejects joinRoom with wrong room code', () async {
      final host = LanHostService();
      addTearDown(host.dispose);
      final port = await host.startServer(
        roomCode: 'LANROOM1',
        hostPlayerId: hostId,
        hostDisplayName: 'Alice',
        boardSize: 9,
        maxPlayers: 2,
      );
      final s = await Socket.connect(InternetAddress.loopbackIPv4, port);
      final received = StringBuffer();
      s.listen((d) => received.write(utf8.decode(d, allowMalformed: true)),
          onError: (_) {});
      s.write('${GameMessage.joinRoom(
        playerId: guestId,
        roomId: 'WRONGONE',
        displayName: 'Bob',
      ).toJsonString()}\n');
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(received.toString(), contains('ROOM_NOT_FOUND'));
      expect(host.players.length, 1);
      s.destroy();
    });

    test('drops sockets beyond the pre-join cap', () async {
      final host = LanHostService();
      addTearDown(host.dispose);
      final port = await host.startServer(
        roomCode: 'LANCAP01',
        hostPlayerId: hostId,
        hostDisplayName: 'Alice',
        boardSize: 9,
        maxPlayers: 2, // cap = 2 + 4 = 6
      );
      final socks = <Socket>[];
      var closed = 0;
      for (var i = 0; i < 8; i++) {
        final s = await Socket.connect(InternetAddress.loopbackIPv4, port);
        s.listen((_) {}, onDone: () => closed++, onError: (_) => closed++);
        socks.add(s);
        await Future<void>.delayed(const Duration(milliseconds: 20));
      }
      await Future<void>.delayed(const Duration(milliseconds: 300));
      expect(closed, 2);
      for (final s in socks) {
        s.destroy();
      }
    });
  });
}
