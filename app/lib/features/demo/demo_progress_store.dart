import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Remembers, on-device only, whether the first-run demo has been offered.
///
/// A single boolean in local `SharedPreferences`; it is never transmitted and
/// is removed together with the rest of the app's local data.
class DemoProgressStore {
  const DemoProgressStore();

  /// Preference key of the "demo already offered" flag.
  static const seenKey = 'demo_seen_v1';

  /// Whether the demo was already shown automatically on this device.
  ///
  /// Returns true when storage is unreadable so a broken preference store
  /// never traps the player in a tutorial loop.
  Future<bool> hasSeen() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      return prefs.getBool(seenKey) ?? false;
    } catch (e, st) {
      debugPrint('DemoProgressStore.hasSeen failed: $e\n$st');
      return true;
    }
  }

  /// Records that the demo has been offered so it is not auto-opened again.
  Future<void> markSeen() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(seenKey, true);
    } catch (e, st) {
      debugPrint('DemoProgressStore.markSeen failed: $e\n$st');
    }
  }
}

/// Injectable access to [DemoProgressStore] (override in tests).
final demoProgressStoreProvider =
    Provider<DemoProgressStore>((_) => const DemoProgressStore());
