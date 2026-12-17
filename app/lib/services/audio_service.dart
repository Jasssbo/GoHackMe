import 'dart:async';
import 'dart:math';
import 'package:flutter/services.dart';
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_engine/go_engine.dart';
import 'package:shared_preferences/shared_preferences.dart';

// ── AudioService ─────────────────────────────────────────────────────────────

/// Plays all in-game and UI sound effects.
///
/// All WAV files live under `assets/audio/` — swap any file there to change
/// a sound without touching Dart code.
///
/// Obtain via [audioServiceProvider].  Call [toggleMute] to silence all
/// playback globally; the choice is persisted on-device and honoured by
/// [playStartupSound] on the next launch.
class AudioService {
  AudioService() {
    for (int i = 0; i < _kMaxPolyphony; i++) {
      _polyphonicPool.add(AudioPlayer());
    }
    _muted = _persistedMuted ?? false;
    if (_persistedMuted == null) {
      unawaited(_readPersistedMute().then((m) {
        if (!_muteTouched) _muted = m;
      }));
    }
  }

  static const String _kMutedPrefKey = 'audio_muted';

  /// Process-wide cache of the persisted mute flag (null until first read).
  static bool? _persistedMuted;

  static Future<bool> _readPersistedMute() async {
    final cached = _persistedMuted;
    if (cached != null) return cached;
    try {
      final prefs = await SharedPreferences.getInstance();
      return _persistedMuted = prefs.getBool(_kMutedPrefKey) ?? false;
    } catch (_) {
      // Test harnesses / platforms without the plugin: default to unmuted.
      return false;
    }
  }

  static Future<void> _writePersistedMute(bool muted) async {
    _persistedMuted = muted;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_kMutedPrefKey, muted);
    } catch (_) {}
  }

  static Future<void> _ignoreError(Future<void> future) async {
    try {
      await future;
    } catch (_) {}
  }

  /// Mix-friendly audio context so game SFX never interrupt other apps'
  /// audio (music, podcasts, a YouTube PiP window, …).
  ///
  /// * Android: `game` usage with [AndroidAudioFocus.none] — no audio focus
  ///   request, so other players are neither paused nor ducked.
  /// * iOS: `ambient` session category, which mixes with other audio and
  ///   respects the silent switch (standard behaviour for game sound effects).
  static final AudioContext _mixingAudioContext = AudioContext(
    android: const AudioContextAndroid(
      usageType: AndroidUsageType.game,
      contentType: AndroidContentType.sonification,
      audioFocus: AndroidAudioFocus.none,
    ),
    iOS: AudioContextIOS(category: AVAudioSessionCategory.ambient),
  );

  /// Applies [_mixingAudioContext] to [player]. On Android each native player
  /// snapshots its context at creation, so it is applied per player rather
  /// than only globally; on iOS this sets the shared session category.
  /// Unsupported platforms (desktop/web) are ignored.
  static Future<void> _applyMixingContext(AudioPlayer player) =>
      _ignoreError(player.setAudioContext(_mixingAudioContext));

  static AudioPlayer? _startupPlayer;
  static Completer<void>? _startupCancelCompleter;
  static bool _startupCancelled = false;

  /// Plays `1-1-startup.mp3` using a standalone [AudioPlayer] outside the
  /// Riverpod tree so it fires before the first UI frame and can be stopped on skip.
  /// Skipped entirely when the player muted audio in a previous session.
  static void playStartupSound() {
    unawaited(() async {
      _startupCancelled = false;
      if (await _readPersistedMute() || _startupCancelled) return;
      final player = AudioPlayer();
      final cancelCompleter = Completer<void>();
      _startupPlayer = player;
      _startupCancelCompleter = cancelCompleter;
      try {
        await _applyMixingContext(player);
        await player.setReleaseMode(ReleaseMode.release);
        if (_startupCancelled) return;
        final completed = _ignoreError(
          player.onPlayerComplete.first.timeout(const Duration(seconds: 5)),
        );
        await _ignoreError(
          player.play(AssetSource('audio/boot-sequence/1-1-startup.mp3')),
        );
        if (_startupCancelled) return;
        await Future.any<void>([completed, cancelCompleter.future]);
      } catch (_) {
        // Audio errors must never crash the app.
      } finally {
        if (identical(_startupPlayer, player)) {
          _startupPlayer = null;
        }
        if (identical(_startupCancelCompleter, cancelCompleter)) {
          _startupCancelCompleter = null;
        }
        try {
          await player.dispose();
        } catch (_) {}
      }
    }());
  }

  /// Immediately stops `1-1-startup.mp3` if it is currently playing or starting.
  static Future<void> stopStartupSound() async {
    _startupCancelled = true;
    final completer = _startupCancelCompleter;
    if (completer != null && !completer.isCompleted) {
      completer.complete();
    }
    final player = _startupPlayer;
    if (player != null) {
      try {
        await player.stop();
      } catch (_) {}
    }
  }

  static const int _kMaxPolyphony = 4;
  static const int _kTypingPoolSize = 6;
  static const Duration _kMinTypingInterval = Duration(milliseconds: 35);

  final List<AudioPlayer> _polyphonicPool = [];
  final List<bool> _polyphonicBusy = List<bool>.filled(_kMaxPolyphony, false);
  int _nextPoolIndex = 0;

  final Set<AudioPlayer> _configuredPlayers = {};
  DateTime? _lastTypingPlayAt;

  bool _muted = false;

  bool _bootCancelled = false;
  int _bootEpoch = 0;
  Completer<void>? _bootCancelCompleter;

  bool _isBootStale(int? epoch) =>
      epoch != null && (_bootCancelled || _bootEpoch != epoch);

  /// Resets boot-audio cancellation state for a fresh [AuthScreen] sequence.
  void beginBootSequence() {
    _bootCancelled = false;
    _bootEpoch++;
    final prev = _bootCancelCompleter;
    if (prev != null && !prev.isCompleted) {
      prev.complete();
    }
    _bootCancelCompleter = Completer<void>();
  }

  /// Immediately stops all startup and boot-sequence audio (except greetings)
  /// and cancels any in-flight awaited boot sounds.
  Future<void> stopBootSequenceAudio() async {
    _bootCancelled = true;
    _bootEpoch++;
    final completer = _bootCancelCompleter;
    if (completer != null && !completer.isCompleted) {
      completer.complete();
    }
    await Future.wait<void>([
      stopStartupSound(),
      for (final p in _polyphonicPool) _ignoreError(p.stop()),
      for (final p in _typingPool) _ignoreError(p.stop()),
    ]).timeout(const Duration(milliseconds: 150), onTimeout: () => const []);
  }

  bool get muted => _muted;

  /// Set once the user toggles mute, so a late persisted-value read never
  /// overrides an explicit in-session choice.
  bool _muteTouched = false;

  void toggleMute() {
    _muteTouched = true;
    _muted = !_muted;
    unawaited(_writePersistedMute(_muted));
  }

  Future<void> _ensureReleaseMode(AudioPlayer player) async {
    if (_configuredPlayers.contains(player)) return;
    await _applyMixingContext(player);
    await player.setReleaseMode(ReleaseMode.release);
    _configuredPlayers.add(player);
  }

  Future<void> _stopIfActive(AudioPlayer player) async {
    if (player.state == PlayerState.playing ||
        player.state == PlayerState.paused) {
      await player.stop();
    }
  }

  int? _acquirePolyphonicSlot() {
    for (int i = 0; i < _kMaxPolyphony; i++) {
      if (!_polyphonicBusy[i] &&
          _polyphonicPool[i].state != PlayerState.playing) {
        return i;
      }
    }
    for (int offset = 0; offset < _kMaxPolyphony; offset++) {
      final idx = (_nextPoolIndex + offset) % _kMaxPolyphony;
      if (!_polyphonicBusy[idx]) {
        _nextPoolIndex = (idx + 1) % _kMaxPolyphony;
        return idx;
      }
    }
    return null;
  }

  Future<void> _playOnPolyphonicPool(
    String relativeAssetPath, {
    bool awaitCompletion = false,
    int? bootEpoch,
  }) async {
    if (_muted || _isBootStale(bootEpoch)) return;
    final slot = _acquirePolyphonicSlot();
    if (slot == null) return;
    final player = _polyphonicPool[slot];
    _polyphonicBusy[slot] = true;
    try {
      await _ensureReleaseMode(player);
      if (_isBootStale(bootEpoch)) return;
      await _stopIfActive(player);
      if (_isBootStale(bootEpoch)) return;
      await _ignoreError(player.play(AssetSource(relativeAssetPath)));
      if (awaitCompletion && !_isBootStale(bootEpoch)) {
        final completion = _ignoreError(
          player.onPlayerComplete.first.timeout(const Duration(seconds: 5)),
        );
        final cancelFuture =
            bootEpoch != null ? _bootCancelCompleter?.future : null;
        if (cancelFuture != null) {
          await Future.any<void>([completion, cancelFuture]);
        } else {
          await completion;
        }
      }
    } catch (_) {
      // Audio errors must never crash the game.
    } finally {
      _polyphonicBusy[slot] = false;
    }
  }

  Future<void> _play(String key) => _playOnPolyphonicPool('audio/$key.wav');

  // ── Core gameplay ──────────────────────────────────────────────────────────

  /// Stone placed on the board: network node deployed.
  Future<void> playPlaceNode() => _play('place_node');

  /// One or more stones captured: group deleted from the network.
  Future<void> playCapture() => _play('capture');

  /// The local player's turn has begun.
  Future<void> playTurnStart() => _play('turn_start');

  /// The local player passed their turn.
  Future<void> playPass() => _play('pass_turn');

  /// Local player won the game.
  Future<void> playGameWin() => _play('game_win');

  /// Local player lost (or the game ended without a win for them).
  Future<void> playGameOver() => _play('game_over');

  /// Each tick of the psyche-attack countdown.
  Future<void> playTimebombTick() => _play('timebomb_tick');

  // ── UI ─────────────────────────────────────────────────────────────────────

  /// Main-menu entry selected.
  Future<void> playMenuSelect() => _play('menu_select');

  /// Multiplayer connection established / game started.
  Future<void> playConnect() => _play('connect');

  // ── Attacks ────────────────────────────────────────────────────────────────

  /// Play the sound associated with [type].
  Future<void> playAttack(AttackType type) {
    switch (type) {
      case AttackType.ddos:
        return _play('atk_ddos');
      case AttackType.trojan:
        return _play('atk_trojan');
      case AttackType.mitm:
        return _play('atk_mitm');
      case AttackType.backdoor:
        return _play('atk_backdoor');
      case AttackType.patch:
        return _play('atk_patch');
      case AttackType.worm:
        return _play('atk_worm');
      case AttackType.knightseye:
        return _play('atk_knightseye');
      case AttackType.psyche:
        return _play('atk_psyche');
    }
  }

  // ── Boot Sequence Audio ───────────────────────────────────────────────────
  //
  // Files are named with a numeric prefix that maps to a boot phase:
  //   1-1-*  →  startup (fired in main() before any UI)
  //   1-2-*  →  booting (screen lights up, AuthScreen initState)
  //   1-3-*  →  kernel log beeps (background, during kernel line printing)
  //   1-4-*  →  "logging" voice (AWAITED — caller wipes screen on return)
  //   1-5-*  →  user profile log beeps (background, during user line printing)
  //   2-*    →  "who are you?" voice (fires at typewriter start)
  //   3-*    →  individual connect beeps (one per connection log line)
  //   4-*    →  greetings (fired in LobbyScreen.initState)

  final List<String> _typingSounds = [];
  String?
      _deleteTypingSound; // typing-name/typing-delete.mp3 — played on backspace

  String? _bootingSound; // 1-2
  String? _kernelLogSound; // 1-3
  String? _loggingVoiceSound; // 1-4
  String? _userLogSound; // 1-5
  String? _whoAreYouSound; // 2
  final List<String> _connectBeeps = []; // 3-* sorted by filename
  String? _greetingsSound; // 4

  bool _assetsInitialized = false;

  final List<AudioPlayer> _typingPool =
      List.generate(_kTypingPoolSize, (_) => AudioPlayer());
  final List<bool> _typingBusy = List<bool>.filled(_kTypingPoolSize, false);
  int _typingPoolIndex = 0;

  /// Number of available connect-beep files (one per connection log line).
  int get connectBeepCount => _connectBeeps.length;

  /// Dynamically scans the asset manifest and maps every MP3 in the
  /// boot-sequence folder to its phase by filename prefix.
  Future<void> _initializeBootSequenceAssets() async {
    if (_assetsInitialized) return;
    try {
      final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
      final allAssets = manifest.listAssets();

      _typingSounds.clear();
      _connectBeeps.clear();
      _bootingSound = null;
      _kernelLogSound = null;
      _loggingVoiceSound = null;
      _userLogSound = null;
      _whoAreYouSound = null;
      _greetingsSound = null;

      for (final asset in allAssets) {
        if (!asset.startsWith('assets/audio/boot-sequence/')) continue;

        // typing-name subfolder
        if (asset.startsWith('assets/audio/boot-sequence/typing-name/')) {
          if (asset.endsWith('.mp3')) {
            // Keep the delete sound separate — it is never picked at random.
            if (asset.split('/').last.toLowerCase().contains('delete')) {
              _deleteTypingSound = asset;
            } else {
              _typingSounds.add(asset);
            }
          }
          continue;
        }

        if (!asset.endsWith('.mp3')) continue;
        final filename = asset.split('/').last.toLowerCase();

        if (filename.startsWith('1-2')) {
          _bootingSound = asset;
        } else if (filename.startsWith('1-3')) {
          _kernelLogSound = asset;
        } else if (filename.startsWith('1-4')) {
          _loggingVoiceSound = asset;
        } else if (filename.startsWith('1-5')) {
          _userLogSound = asset;
        } else if (filename.startsWith('2')) {
          _whoAreYouSound = asset;
        } else if (filename.startsWith('3')) {
          _connectBeeps.add(asset);
        } else if (filename.startsWith('4')) {
          _greetingsSound = asset;
        }
        // 1-1 is handled directly in main() — not needed here.
      }

      // Sort connect beeps by filename: 3-beep.mp3 < 3-beep2.mp3 < … < 3-beep9.mp3
      _connectBeeps.sort(
        (a, b) => a.split('/').last.compareTo(b.split('/').last),
      );

      _assetsInitialized = true;
    } catch (_) {
      // Audio errors must never crash the game.
    }
  }

  // ── Internal helpers ──────────────────────────────────────────────────────

  /// Fire-and-forget: starts [assetPath] using a pooled player.
  Future<void> _fireAndForget(String? assetPath, {int? bootEpoch}) async {
    if (assetPath == null || _isBootStale(bootEpoch)) return;
    await _playOnPolyphonicPool(
      assetPath.replaceFirst('assets/', ''),
      bootEpoch: bootEpoch,
    );
  }

  /// Awaited: plays [assetPath] using a pooled player and awaits completion.
  Future<void> _playAndAwait(String? assetPath, {int? bootEpoch}) async {
    if (assetPath == null || _isBootStale(bootEpoch)) return;
    await _playOnPolyphonicPool(
      assetPath.replaceFirst('assets/', ''),
      awaitCompletion: true,
      bootEpoch: bootEpoch,
    );
  }

  // ── Phase 1-2: Screen lights up ───────────────────────────────────────────

  /// Called from [AuthScreen.initState] the moment the screen becomes visible.
  Future<void> playBootingSound() async {
    final epoch = _bootEpoch;
    if (_isBootStale(epoch)) return;
    await _initializeBootSequenceAssets();
    if (_isBootStale(epoch)) return;
    await _fireAndForget(_bootingSound, bootEpoch: epoch);
  }

  // ── Phase 1-3: Kernel log beeps ───────────────────────────────────────────

  /// Plays in the background while kernel lines are printing.  Fire-and-forget.
  Future<void> playKernelLogSound() async {
    final epoch = _bootEpoch;
    if (_isBootStale(epoch)) return;
    await _initializeBootSequenceAssets();
    if (_isBootStale(epoch)) return;
    await _fireAndForget(_kernelLogSound, bootEpoch: epoch);
  }

  // ── Phase 1-4: "logging" voice ────────────────────────────────────────────

  /// **Awaited.** The caller should wipe the kernel lines from the screen
  /// as soon as this future completes.
  Future<void> playLoggingVoiceAndAwait() async {
    final epoch = _bootEpoch;
    if (_isBootStale(epoch)) return;
    await _initializeBootSequenceAssets();
    if (_isBootStale(epoch)) return;
    await _playAndAwait(_loggingVoiceSound, bootEpoch: epoch);
  }

  // ── Phase 1-5: User profile log beeps ────────────────────────────────────

  /// Plays in the background while user-profile lines are printing.
  Future<void> playUserLogSound() async {
    final epoch = _bootEpoch;
    if (_isBootStale(epoch)) return;
    await _initializeBootSequenceAssets();
    if (_isBootStale(epoch)) return;
    await _fireAndForget(_userLogSound, bootEpoch: epoch);
  }

  // ── Phase 2: "who are you?" voice ────────────────────────────────────────

  /// Fires at the moment the first character of the typewriter appears.
  Future<void> playWhoAreYouVoice() async {
    final epoch = _bootEpoch;
    if (_isBootStale(epoch)) return;
    await _initializeBootSequenceAssets();
    if (_isBootStale(epoch)) return;
    await _fireAndForget(_whoAreYouSound, bootEpoch: epoch);
  }

  // ── Phase 3: Individual connect beeps ────────────────────────────────────

  /// Plays the [index]-th connect-beep file and **awaits** its completion so
  /// the caller can print the next connection log line in lockstep.
  Future<void> playConnectBeep(int index) async {
    final epoch = _bootEpoch;
    if (_isBootStale(epoch)) return;
    await _initializeBootSequenceAssets();
    if (_isBootStale(epoch)) return;
    if (index < 0 || index >= _connectBeeps.length) return;
    await _playAndAwait(_connectBeeps[index], bootEpoch: epoch);
  }

  // ── Phase 4: Greetings ────────────────────────────────────────────────────

  /// Fired in [LobbyScreen.initState] the moment the lobby is pushed.
  Future<void> playGreetings() async {
    await _initializeBootSequenceAssets();
    await _fireAndForget(
      _greetingsSound ?? 'assets/audio/boot-sequence/4-greetings.mp3',
    );
  }

  // ── Typing sounds ────────────────────────────────────────────────────────

  int? _acquireTypingSlot() {
    for (int offset = 0; offset < _typingPool.length; offset++) {
      final idx = (_typingPoolIndex + offset) % _typingPool.length;
      if (!_typingBusy[idx] && _typingPool[idx].state != PlayerState.playing) {
        _typingPoolIndex = (idx + 1) % _typingPool.length;
        return idx;
      }
    }
    for (int offset = 0; offset < _typingPool.length; offset++) {
      final idx = (_typingPoolIndex + offset) % _typingPool.length;
      if (!_typingBusy[idx]) {
        _typingPoolIndex = (idx + 1) % _typingPool.length;
        return idx;
      }
    }
    return null;
  }

  Future<void> _playOnTypingPool(String? assetPath) async {
    if (_muted || assetPath == null) return;
    final now = DateTime.now();
    if (_lastTypingPlayAt != null &&
        now.difference(_lastTypingPlayAt!) < _kMinTypingInterval) {
      return;
    }
    final slot = _acquireTypingSlot();
    if (slot == null) return;
    _lastTypingPlayAt = now;
    final player = _typingPool[slot];
    _typingBusy[slot] = true;
    try {
      await _ensureReleaseMode(player);
      await _stopIfActive(player);
      await _ignoreError(
        player.play(AssetSource(assetPath.replaceFirst('assets/', ''))),
      );
    } catch (_) {
      // Audio errors must never crash the game.
    } finally {
      _typingBusy[slot] = false;
    }
  }

  /// Plays a random typing sound from the typing-name folder.
  /// Does NOT include the delete sound — use [playDeleteTypingSound] for that.
  Future<void> playRandomTypingSound() async {
    await _initializeBootSequenceAssets();
    if (_muted || _typingSounds.isEmpty) return;
    final idx = Random().nextInt(_typingSounds.length);
    await _playOnTypingPool(_typingSounds[idx]);
  }

  /// Plays `typing-delete.mp3` — used specifically when the user presses
  /// backspace or the delete key in the name input.
  Future<void> playDeleteTypingSound() async {
    await _initializeBootSequenceAssets();
    await _playOnTypingPool(_deleteTypingSound);
  }

  void dispose() {
    final completer = _bootCancelCompleter;
    if (completer != null && !completer.isCompleted) {
      completer.complete();
    }
    _configuredPlayers.clear();
    for (final p in _polyphonicPool) {
      unawaited(_ignoreError(p.dispose()));
    }
    for (final p in _typingPool) {
      unawaited(_ignoreError(p.dispose()));
    }
  }
}

// ── Provider ──────────────────────────────────────────────────────────────────

final audioServiceProvider = Provider<AudioService>((ref) {
  final svc = AudioService();
  ref.onDispose(svc.dispose);
  return svc;
});
