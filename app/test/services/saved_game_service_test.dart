import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:go_engine/go_engine.dart';
import 'package:gohackme/services/saved_game_service.dart';

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('gohackme_saves_test_');
    SavedGameService.directoryOverride = () async => tempDir;
  });

  tearDown(() async {
    SavedGameService.directoryOverride = null;
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  GameState sampleState() {
    final base = GameState.newGame(
      players: const [
        Player(id: 'p1', displayName: 'Lain'),
        Player(id: 'p2', displayName: 'Bot'),
      ],
      boardSize: 9,
      initialSubnets: 5,
    );
    return (GameEngine.placeStone(base, 'p1', const Position(4, 4))
            as ActionSuccess)
        .newState;
  }

  group('SavedGameService', () {
    test('atomically saves, lists newest-first, leaves no .tmp files, and deletes',
        () async {
      final s1 = await SavedGameService.save(
        state: sampleState(),
        saverPlayerIndex: 0,
        label: 'Solo 9x9 #1',
      );
      await Future<void>.delayed(const Duration(milliseconds: 5));
      final s2 = await SavedGameService.save(
        state: sampleState(),
        saverPlayerIndex: 0,
        label: 'Solo 9x9 #2',
      );

      // No leftover .tmp files after atomic rename.
      final leftovers = tempDir
          .listSync()
          .whereType<File>()
          .where((f) => f.path.endsWith('.tmp'))
          .toList();
      expect(leftovers, isEmpty);

      final saves = await SavedGameService.listSaves();
      expect(saves.length, 2);
      expect(saves.first.saveId, s2.saveId);
      expect(saves.last.saveId, s1.saveId);
      expect(saves.first.state.board.at(const Position(4, 4)), StoneColor.p1);
      expect(saves.first.version, 1);

      await SavedGameService.delete(s2.saveId);
      final afterDelete = await SavedGameService.listSaves();
      expect(afterDelete.length, 1);
      expect(afterDelete.single.saveId, s1.saveId);
    });

    test('silently skips corrupted JSON save files while preserving valid saves',
        () async {
      await SavedGameService.save(
        state: sampleState(),
        saverPlayerIndex: 0,
        label: 'Valid Save',
      );
      final corrupt = File('${tempDir.path}/corrupt.json');
      await corrupt.writeAsString('{not valid json');

      final saves = await SavedGameService.listSaves();
      expect(saves.length, 1);
      expect(saves.single.label, 'Valid Save');
    });
  });
}
