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
  });
}
