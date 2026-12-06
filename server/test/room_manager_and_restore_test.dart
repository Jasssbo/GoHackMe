import 'dart:async';

import 'package:go_engine/go_engine.dart';
import 'package:gohackme_server/gohackme_server.dart';
import 'package:test/test.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

/// Minimal in-memory [WebSocketChannel] backed by a [StreamController] so
/// [GameRoom] and [RoomManager] can be tested deterministically without sockets.
class _FakeWsChannel implements WebSocketChannel {
  final _incoming = StreamController<dynamic>.broadcast();
  final _outgoing = StreamController<dynamic>.broadcast();
  late final StreamSubscription<dynamic> _outSub;
  final List<GameMessage> sentMessages = [];
  bool closed = false;

  _FakeWsChannel() {
    _outSub = _outgoing.stream.listen((raw) {
      if (raw is String) {
        sentMessages.add(GameMessage.fromJsonString(raw));
      }
    });
  }

  @override
  Stream<dynamic> get stream => _incoming.stream;

  @override
  WebSocketSink get sink => _FakeWsSink(_outgoing, () => closed = true);

  @override
  Future<void> get ready => Future<void>.value();

  @override
  int? get closeCode => closed ? 1000 : null;

  @override
  String? get closeReason => null;

  @override
  String? get protocol => null;

  Future<void> closeAll() async {
    await _outSub.cancel();
    await _incoming.close();
    await _outgoing.close();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeWsSink implements WebSocketSink {
  final StreamController<dynamic> _ctrl;
  final void Function() _onClose;

  _FakeWsSink(this._ctrl, this._onClose);

  @override
  void add(dynamic data) {
    if (!_ctrl.isClosed) _ctrl.add(data);
  }

  @override
  void addError(Object error, [StackTrace? stackTrace]) {
    if (!_ctrl.isClosed) _ctrl.addError(error, stackTrace);
  }

  @override
  Future<dynamic> addStream(Stream<dynamic> stream) => _ctrl.addStream(stream);

  @override
  Future<dynamic> close([int? closeCode, String? closeReason]) async {
    _onClose();
  }

  @override
  Future<dynamic> get done => _ctrl.done;
}

void main() {
  group('RoomManager capacity & visibility', () {
    test('enforces maxRooms cap and frees capacity once a room is reaped', () {
      final mgr = RoomManager(maxRooms: 2);

      final r1 = mgr.getOrCreate('ROOM-01', boardSize: 9);
      final r2 = mgr.getOrCreate('ROOM-02', boardSize: 9);
      expect(r1, isNotNull);
      expect(r2, isNotNull);
      expect(mgr.activeRoomCount, 2);

      // 3rd distinct room is rejected (caller translates null -> SERVER_FULL).
      expect(mgr.getOrCreate('ROOM-03', boardSize: 9), isNull);
      // Looking up an existing room still succeeds at capacity.
      expect(mgr.getOrCreate('ROOM-01', boardSize: 9), same(r1));

      // Reaping r1 frees a slot so ROOM-03 can now be created.
      r1!.onEmpty();
      expect(mgr.activeRoomCount, 1);
      final r3 = mgr.getOrCreate('ROOM-03', boardSize: 13);
      expect(r3, isNotNull);
      expect(mgr.activeRoomCount, 2);

      // Clean up timers.
      r2!.onEmpty();
      r3!.onEmpty();
      expect(mgr.activeRoomCount, 0);
    });

    test('openRooms exposes waiting rooms with host geo and hides empty rooms',
        () async {
      final mgr = RoomManager(maxRooms: 5);
      final ch = _FakeWsChannel();
      addTearDown(ch.closeAll);

      final room = mgr.getOrCreate('OPEN-01', boardSize: 13)!;
      // Empty room is hidden from lobby browser.
      expect(mgr.openRooms, isEmpty);

      room.addPlayer(const Player(id: 'host-1', displayName: 'Alice'), ch);
      mgr.setRoomGeo('OPEN-01', lat: 35.7, lon: 139.7, country: 'Japan');

      final listed = mgr.openRooms;
      expect(listed.length, 1);
      expect(listed.first['code'], 'OPEN-01');
      expect(listed.first['boardSize'], 13);
      expect(listed.first['country'], 'Japan');
      expect(listed.first['reconnecting'], isFalse);

      room.onEmpty();
    });
  });

  group('GameRoom restoreFromSave & claimSlot', () {
    GameState buildSavedThreePlayerState() {
      final base = GameState.newGame(
        players: const [
          Player(id: 'old-0', displayName: 'Alice'),
          Player(id: 'old-1', displayName: 'Bob'),
          Player(id: 'old-2', displayName: 'Cara'),
        ],
        boardSize: 9,
        initialSubnets: 5,
      );
      return base.copyWith(
        board: base.board.place(const Position(4, 4), StoneColor.p1),
        subnets: {'old-0': 12, 'old-1': 7, 'old-2': 3},
        patchShields: {'old-0': 2, 'old-1': 0, 'old-2': 1},
        backdoorBy: {'old-0': null, 'old-1': 'old-0', 'old-2': null},
        activeEffects: const [
          ActiveEffect(
            type: AttackType.psyche,
            targetPlayerId: 'old-2',
            turnsRemaining: 2,
          ),
        ],
      );
    }

    test('2-player restore auto-assigns remaining slot and remaps IDs + turnStartedAt',
        () async {
      final saved = GameState.newGame(
        players: const [
          Player(id: 'old-a', displayName: 'Alice'),
          Player(id: 'old-b', displayName: 'Bob'),
        ],
        boardSize: 9,
      ).copyWith(
        board: Board(size: 9).place(const Position(2, 2), StoneColor.p1),
        subnets: {'old-a': 9, 'old-b': 4},
      );

      final hostCh = _FakeWsChannel();
      final guestCh = _FakeWsChannel();
      addTearDown(() async {
        await hostCh.closeAll();
        await guestCh.closeAll();
      });

      final room = GameRoom(id: 'RESTORE-2P', boardSize: 9, onEmpty: () {});
      addTearDown(room.dispose);

      expect(
        room.addPlayer(const Player(id: 'new-a', displayName: 'Alice'), hostCh),
        isNull,
      );
      expect(
        room.restoreFromSave(
          savedState: saved,
          hostSlotIndex: 0,
          hostPlayerId: 'new-a',
        ),
        isNull,
      );

      // Joining second player fills 2-player restore room and auto-starts.
      expect(
        room.addPlayer(const Player(id: 'new-b', displayName: 'Bob'), guestCh),
        isNull,
      );
      await Future<void>.delayed(Duration.zero);

      expect(room.isStarted, isTrue);
      final restoreMsg = hostCh.sentMessages.lastWhere(
        (m) => m.type == MessageType.gameStateUpdate,
      );
      expect(restoreMsg.payload['log'], 'GAME_RESTORED');
      expect(restoreMsg.payload['turnStartedAt'], isA<int>());

      final restoredState = GameState.fromJson(
        restoreMsg.payload['state'] as Map<String, dynamic>,
      );
      expect(restoredState.players.map((p) => p.id), ['new-a', 'new-b']);
      expect(restoredState.subnetsOf('new-a'), 9);
      expect(restoredState.subnetsOf('new-b'), 4);
      expect(restoredState.board.at(const Position(2, 2)), StoneColor.p1);
    });

    test('3-player restore validates claimSlot collisions and remaps effects/backdoorBy',
        () async {
      final saved = buildSavedThreePlayerState();
      final ch0 = _FakeWsChannel();
      final ch1 = _FakeWsChannel();
      final ch2 = _FakeWsChannel();
      addTearDown(() async {
        await ch0.closeAll();
        await ch1.closeAll();
        await ch2.closeAll();
      });

      final room = GameRoom(id: 'RESTORE-3P', boardSize: 9, onEmpty: () {});
      addTearDown(room.dispose);

      room.addPlayer(const Player(id: 'new-0', displayName: 'Alice'), ch0);
      expect(
        room.restoreFromSave(
          savedState: saved,
          hostSlotIndex: 0,
          hostPlayerId: 'new-0',
        ),
        isNull,
      );
      room.addPlayer(const Player(id: 'new-1', displayName: 'Bob'), ch1);
      room.addPlayer(const Player(id: 'new-2', displayName: 'Cara'), ch2);

      // 3-player restore waits for explicit claimSlot messages.
      expect(room.isStarted, isFalse);

      // Invalid / already-claimed slot rejections.
      expect(room.claimSlot(playerId: 'new-1', slotIndex: 9), 'INVALID_SLOT');
      expect(
        room.claimSlot(playerId: 'new-1', slotIndex: 0),
        'SLOT_ALREADY_CLAIMED',
      );

      expect(room.claimSlot(playerId: 'new-1', slotIndex: 1), isNull);
      expect(
        room.claimSlot(playerId: 'new-1', slotIndex: 2),
        'ALREADY_CLAIMED_SLOT',
      );
      expect(room.isStarted, isFalse);

      // Final player claims slot 2 -> game starts with remapped state!
      expect(room.claimSlot(playerId: 'new-2', slotIndex: 2), isNull);
      await Future<void>.delayed(Duration.zero);
      expect(room.isStarted, isTrue);

      final restoreMsg = ch0.sentMessages.lastWhere(
        (m) => m.type == MessageType.gameStateUpdate,
      );
      final state = GameState.fromJson(
        restoreMsg.payload['state'] as Map<String, dynamic>,
      );
      expect(state.players.map((p) => p.id), ['new-0', 'new-1', 'new-2']);
      expect(state.subnetsOf('new-0'), 12);
      expect(state.patchShields['new-0'], 2);
      expect(state.backdoorBy['new-1'], 'new-0');
      expect(state.hasEffect('new-2', AttackType.psyche), isTrue);
    });

    test('pre-game disconnect frees claimed restore slot for replacement player',
        () async {
      final saved = buildSavedThreePlayerState();
      final ch0 = _FakeWsChannel();
      final ch1 = _FakeWsChannel();
      final ch1b = _FakeWsChannel();
      final ch2 = _FakeWsChannel();
      addTearDown(() async {
        await ch0.closeAll();
        await ch1.closeAll();
        await ch1b.closeAll();
        await ch2.closeAll();
      });

      final room = GameRoom(id: 'RESTORE-LEAVE', boardSize: 9, onEmpty: () {});
      addTearDown(room.dispose);

      room.addPlayer(const Player(id: 'new-0', displayName: 'Alice'), ch0);
      expect(
        room.restoreFromSave(
          savedState: saved,
          hostSlotIndex: 0,
          hostPlayerId: 'new-0',
        ),
        isNull,
      );
      room.addPlayer(const Player(id: 'new-1', displayName: 'Bob'), ch1);
      expect(room.claimSlot(playerId: 'new-1', slotIndex: 1), isNull);

      // new-1 disconnects before the game starts -> slot 1 must be freed.
      room.removePlayer('new-1');

      room.addPlayer(const Player(id: 'new-1b', displayName: 'Bob2'), ch1b);
      room.addPlayer(const Player(id: 'new-2', displayName: 'Cara'), ch2);

      // Replacement player can claim slot 1 without SLOT_ALREADY_CLAIMED.
      expect(room.claimSlot(playerId: 'new-1b', slotIndex: 1), isNull);
      expect(room.claimSlot(playerId: 'new-2', slotIndex: 2), isNull);
      await Future<void>.delayed(Duration.zero);

      expect(room.isStarted, isTrue);
      final restoreMsg = ch0.sentMessages.lastWhere(
        (m) => m.type == MessageType.gameStateUpdate,
      );
      final state = GameState.fromJson(
        restoreMsg.payload['state'] as Map<String, dynamic>,
      );
      expect(state.players.map((p) => p.id), ['new-0', 'new-1b', 'new-2']);
    });

    test('restoreFromSave rejects non-host, double-seed, and forged GameStates',
        () async {
      final hostCh = _FakeWsChannel();
      final guestCh = _FakeWsChannel();
      addTearDown(() async {
        await hostCh.closeAll();
        await guestCh.closeAll();
      });

      final valid = GameState.newGame(
        players: const [
          Player(id: 'old-0', displayName: 'Alice\n\x1b[31m'),
          Player(id: 'old-1', displayName: 'Bob'),
        ],
        boardSize: 9,
      );

      final room = GameRoom(id: 'RESTORE-SEC', boardSize: 9, maxPlayers: 3, onEmpty: () {});
      addTearDown(room.dispose);

      room.addPlayer(const Player(id: 'host-id', displayName: 'Host'), hostCh);
      room.addPlayer(const Player(id: 'guest-id', displayName: 'Guest'), guestCh);

      // Guest cannot seed a restore room.
      expect(
        room.restoreFromSave(
          savedState: valid,
          hostSlotIndex: 0,
          hostPlayerId: 'guest-id',
        ),
        'NOT_HOST',
      );

      // Forged subnet count (> 500) is rejected.
      final forgedSubnets = valid.copyWith(subnets: {'old-0': 99999, 'old-1': 0});
      expect(
        room.restoreFromSave(
          savedState: forgedSubnets,
          hostSlotIndex: 0,
          hostPlayerId: 'host-id',
        ),
        'INVALID_RESTORE_STATE',
      );

      // Small board (< 9) is rejected.
      final tinyBoard = GameState.newGame(
        players: const [
          Player(id: 'old-0', displayName: 'Alice'),
          Player(id: 'old-1', displayName: 'Bob'),
        ],
        boardSize: 5,
      );
      expect(
        room.restoreFromSave(
          savedState: tinyBoard,
          hostSlotIndex: 0,
          hostPlayerId: 'host-id',
        ),
        'INVALID_RESTORE_STATE',
      );

      // Finished/scoring phase cannot be restored.
      final scoringState = valid.copyWith(phase: GamePhase.scoring);
      expect(
        room.restoreFromSave(
          savedState: scoringState,
          hostSlotIndex: 0,
          hostPlayerId: 'host-id',
        ),
        'INVALID_RESTORE_STATE',
      );

      // Valid host restore succeeds once, then rejects a second seed.
      expect(
        room.restoreFromSave(
          savedState: valid,
          hostSlotIndex: 0,
          hostPlayerId: 'host-id',
        ),
        isNull,
      );
      expect(
        room.restoreFromSave(
          savedState: valid,
          hostSlotIndex: 0,
          hostPlayerId: 'host-id',
        ),
        'RESTORE_ALREADY_SEEDED',
      );
    });
  });

  group('RoomManager per-owner tracking & chat filter', () {
    test('tracks roomCountForOwner and decrements cleanly on reap', () {
      final mgr = RoomManager(maxRooms: 10);
      final r1 = mgr.getOrCreate('OWN-1', boardSize: 9, ownerKey: 'owner-a')!;
      final r2 = mgr.getOrCreate('OWN-2', boardSize: 9, ownerKey: 'owner-a')!;
      final r3 = mgr.getOrCreate('OWN-3', boardSize: 9, ownerKey: 'owner-b')!;

      expect(mgr.roomCountForOwner('owner-a'), 2);
      expect(mgr.roomCountForOwner('owner-b'), 1);

      r1.onEmpty();
      expect(mgr.roomCountForOwner('owner-a'), 1);
      r2.onEmpty();
      expect(mgr.roomCountForOwner('owner-a'), 0);
      r3.onEmpty();
      expect(mgr.roomCountForOwner('owner-b'), 0);
    });

    test('filterChatText masks blocked terms without false positives', () {
      expect(filterChatText('gg nice pass on the knight'), 'gg nice pass on the knight');
      expect(filterChatText('you are an asshole'), 'you are an ***');
      expect(filterChatText('go kys now'), 'go *** now');
    });
  });

  group('GameRoom turn timeout & PSYCHE', () {
    test('consecutive AFK timeouts auto-pass and resolve into scoring/gameOver',
        () async {
      final ch1 = _FakeWsChannel();
      final ch2 = _FakeWsChannel();
      addTearDown(() async {
        await ch1.closeAll();
        await ch2.closeAll();
      });

      final room = GameRoom(
        id: 'TIMEOUT-AFK',
        boardSize: 9,
        onEmpty: () {},
        turnTimeout: const Duration(milliseconds: 40),
        psycheTurnTimeout: const Duration(milliseconds: 20),
      );
      addTearDown(room.dispose);

      room.addPlayer(const Player(id: 'p1', displayName: 'Alice'), ch1);
      room.addPlayer(const Player(id: 'p2', displayName: 'Bob'), ch2);
      expect(room.isStarted, isTrue);

      // Wait for 2 consecutive 40ms timeouts -> both players auto-pass -> gameOver.
      await Future<void>.delayed(const Duration(milliseconds: 160));

      expect(
        ch1.sentMessages.any((m) => m.type == MessageType.gameOver),
        isTrue,
      );
      final finalStateMsg = ch1.sentMessages.lastWhere(
        (m) => m.type == MessageType.gameStateUpdate,
      );
      final finalState = GameState.fromJson(
        finalStateMsg.payload['state'] as Map<String, dynamic>,
      );
      expect(finalState.phase, GamePhase.scoring);
      expect(finalState.consecutivePasses, 2);
    });

    test('PSYCHE effect shortens server turn timeout to psycheTurnTimeout',
        () async {
      final ch1 = _FakeWsChannel();
      final ch2 = _FakeWsChannel();
      addTearDown(() async {
        await ch1.closeAll();
        await ch2.closeAll();
      });

      final saved = GameState.newGame(
        players: const [
          Player(id: 'old-1', displayName: 'Alice'),
          Player(id: 'old-2', displayName: 'Bob'),
        ],
        boardSize: 9,
      ).copyWith(
        activeEffects: const [
          ActiveEffect(
            type: AttackType.psyche,
            targetPlayerId: 'old-1',
            turnsRemaining: 2,
          ),
        ],
      );

      // Normal timeout is long (5s), PSYCHE timeout is short (35ms).
      final room = GameRoom(
        id: 'TIMEOUT-PSYCHE',
        boardSize: 9,
        onEmpty: () {},
        turnTimeout: const Duration(seconds: 5),
        psycheTurnTimeout: const Duration(milliseconds: 35),
      );
      addTearDown(room.dispose);

      room.addPlayer(const Player(id: 'p1', displayName: 'Alice'), ch1);
      room.restoreFromSave(
        savedState: saved,
        hostSlotIndex: 0,
        hostPlayerId: 'p1',
      );
      room.addPlayer(const Player(id: 'p2', displayName: 'Bob'), ch2);

      // After 90ms (< 5s normal timeout), p1's PSYCHE turn must have timed out.
      await Future<void>.delayed(const Duration(milliseconds: 90));

      final updates = ch1.sentMessages
          .where((m) => m.type == MessageType.gameStateUpdate)
          .toList();
      expect(updates.length, greaterThanOrEqualTo(2));
      expect(updates.last.payload['log'], 'TURN_TIMEOUT');
      final nextState = GameState.fromJson(
        updates.last.payload['state'] as Map<String, dynamic>,
      );
      expect(nextState.currentPlayerId, 'p2');
    });
  });

  group('GameRoom disconnect grace & hijack timeout', () {
    GamePhase lastPhase(_FakeWsChannel ch) => GameState.fromJson(
          ch.sentMessages
              .lastWhere((m) => m.type == MessageType.gameStateUpdate)
              .payload['state'] as Map<String, dynamic>,
        ).phase;

    test('transient disconnect does not forfeit; forfeit only after grace expiry',
        () async {
      final ch1 = _FakeWsChannel();
      final ch2 = _FakeWsChannel();
      addTearDown(() async {
        await ch1.closeAll();
        await ch2.closeAll();
      });
      final room = GameRoom(
        id: 'GRACE-1',
        boardSize: 9,
        onEmpty: () {},
        reconnectGrace: const Duration(milliseconds: 300),
      );
      addTearDown(room.dispose);
      room.addPlayer(const Player(id: 'p1', displayName: 'A'), ch1);
      room.addPlayer(const Player(id: 'p2', displayName: 'B'), ch2);
      expect(room.isStarted, isTrue);

      room.removePlayer('p2');
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(lastPhase(ch1), isNot(GamePhase.scoring));
      expect(ch1.sentMessages.any((m) => m.type == MessageType.gameOver),
          isFalse);

      await Future<void>.delayed(const Duration(milliseconds: 400));
      expect(lastPhase(ch1), GamePhase.scoring);
      expect(ch1.sentMessages.any((m) => m.type == MessageType.gameOver),
          isTrue);
    });

    test('reconnect within grace keeps the match alive and requires reconnectToken',
        () async {
      final ch1 = _FakeWsChannel();
      final ch2 = _FakeWsChannel();
      final chHijack = _FakeWsChannel();
      final ch2b = _FakeWsChannel();
      addTearDown(() async {
        await ch1.closeAll();
        await ch2.closeAll();
        await chHijack.closeAll();
        await ch2b.closeAll();
      });
      final room = GameRoom(
        id: 'GRACE-2',
        boardSize: 9,
        onEmpty: () {},
        reconnectGrace: const Duration(milliseconds: 300),
      );
      addTearDown(room.dispose);
      room.addPlayer(const Player(id: 'p1', displayName: 'A'), ch1);
      room.addPlayer(const Player(id: 'p2', displayName: 'B'), ch2);
      await Future<void>.delayed(Duration.zero);

      final p2Token = ch2.sentMessages
          .firstWhere((m) => m.type == MessageType.playerJoined)
          .payload['reconnectToken'] as String;
      expect(p2Token, isNotEmpty);
      // ch1's playerJoined broadcast for p2 must not leak p2's secret token.
      final p1SeenP2 = ch1.sentMessages.firstWhere(
        (m) =>
            m.type == MessageType.playerJoined &&
            (m.payload['player'] as Map<String, dynamic>)['id'] == 'p2',
      );
      expect(p1SeenP2.payload.containsKey('reconnectToken'), isFalse);

      room.removePlayer('p2');
      expect(
        room.addPlayer(
          const Player(id: 'p2', displayName: 'B'),
          chHijack,
          reconnectToken: 'wrong-token',
        ),
        'INVALID_RECONNECT_TOKEN',
      );
      expect(
        room.addPlayer(
          const Player(id: 'p2', displayName: 'B'),
          ch2b,
          reconnectToken: p2Token,
        ),
        isNull,
      );
      await Future<void>.delayed(const Duration(milliseconds: 500));
      expect(ch1.sentMessages.any((m) => m.type == MessageType.gameOver),
          isFalse);
      expect(lastPhase(ch2b), isNot(GamePhase.scoring));
    });

    test('AFK hijacker on hijackedVictimPlacement is auto-resolved by timer',
        () async {
      final saved = GameState.newGame(
        players: const [
          Player(id: 'old-a', displayName: 'A'),
          Player(id: 'old-b', displayName: 'B'),
        ],
        boardSize: 9,
      ).copyWith(
        phase: GamePhase.hijackedVictimPlacement,
        backdoorBy: {'old-a': null, 'old-b': 'old-a'},
      );
      final ch1 = _FakeWsChannel();
      final ch2 = _FakeWsChannel();
      addTearDown(() async {
        await ch1.closeAll();
        await ch2.closeAll();
      });
      final room = GameRoom(
        id: 'HIJACK-1',
        boardSize: 9,
        onEmpty: () {},
        turnTimeout: const Duration(milliseconds: 150),
      );
      addTearDown(room.dispose);
      room.addPlayer(const Player(id: 'n-a', displayName: 'A'), ch1);
      expect(
          room.restoreFromSave(
              savedState: saved, hostSlotIndex: 0, hostPlayerId: 'n-a'),
          isNull);
      room.addPlayer(const Player(id: 'n-b', displayName: 'B'), ch2);
      expect(room.isStarted, isTrue);
      // Let the fake channel's async stream deliver the restore broadcast.
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(lastPhase(ch1), GamePhase.hijackedVictimPlacement);

      await Future<void>.delayed(const Duration(milliseconds: 400));
      final updates = ch1.sentMessages
          .where((m) => m.type == MessageType.gameStateUpdate)
          .toList();
      final st = GameState.fromJson(
          updates.last.payload['state'] as Map<String, dynamic>);
      expect(st.phase, isNot(GamePhase.hijackedVictimPlacement));
    });
  });
}
