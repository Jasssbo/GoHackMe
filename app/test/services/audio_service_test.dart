import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gohackme/services/audio_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const globalChannel = MethodChannel('xyz.luan/audioplayers.global');
  const globalEventsChannel = EventChannel('xyz.luan/audioplayers.global/events');
  const playerChannel = MethodChannel('xyz.luan/audioplayers');
  const pathProviderChannel = MethodChannel('plugins.flutter.io/path_provider');

  final methodCalls = <MethodCall>[];
  final eventSinks = <String, MockStreamHandlerEventSink>{};
  final registeredEventChannels = <EventChannel>[];
  late Directory tempDir;

  setUpAll(() {
    tempDir = Directory.systemTemp.createTempSync('audio_service_test_');
  });

  tearDownAll(() {
    if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
  });

  void installChannelHandlers({
    bool throwOnSetSource = false,
    bool mockPathProvider = false,
  }) {
    methodCalls.clear();
    eventSinks.clear();
    registeredEventChannels.clear();
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

    messenger.setMockStreamHandler(
      globalEventsChannel,
      MockStreamHandler.inline(onListen: (_, __) {}),
    );

    if (mockPathProvider) {
      messenger.setMockMethodCallHandler(pathProviderChannel, (call) async {
        return tempDir.path;
      });
    } else {
      messenger.setMockMethodCallHandler(pathProviderChannel, null);
    }

    messenger.setMockMethodCallHandler(globalChannel, (call) async {
      methodCalls.add(call);
      return 1;
    });
    messenger.setMockMethodCallHandler(playerChannel, (call) async {
      methodCalls.add(call);
      if (throwOnSetSource && call.method == 'setSourceUrl') {
        throw PlatformException(
          code: 'LinuxAudioError',
          message: 'Simulated GStreamer stream error',
        );
      }
      if (call.method == 'create') {
        final playerId = (call.arguments as Map)['playerId'] as String;
        final evChannel =
            EventChannel('xyz.luan/audioplayers/events/$playerId');
        registeredEventChannels.add(evChannel);
        messenger.setMockStreamHandler(
          evChannel,
          MockStreamHandler.inline(
            onListen: (_, sink) {
              eventSinks[playerId] = sink;
            },
            onCancel: (_) {
              eventSinks.remove(playerId);
            },
          ),
        );
      }
      if (call.method == 'setSourceUrl') {
        final playerId = (call.arguments as Map)['playerId'] as String;
        eventSinks[playerId]?.success({
          'event': 'audio.onPrepared',
          'value': true,
        });
      }
      return 1;
    });
  }

  tearDown(() {
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(pathProviderChannel, null);
    messenger.setMockMethodCallHandler(globalChannel, null);
    messenger.setMockMethodCallHandler(playerChannel, null);
    messenger.setMockStreamHandler(globalEventsChannel, null);
    for (final ch in registeredEventChannels) {
      messenger.setMockStreamHandler(ch, null);
    }
    registeredEventChannels.clear();
    eventSinks.clear();
  });

  group('AudioService', () {
    test('configures ReleaseMode.release lazily and handles rapid bursts',
        () async {
      installChannelHandlers();
      final service = AudioService();

      expect(service.muted, isFalse);
      service.toggleMute();
      expect(service.muted, isTrue);

      // Muted calls return cleanly without invoking platform channels.
      await service.playPlaceNode();
      await service.playRandomTypingSound();
      await service.playDeleteTypingSound();
      expect(
        methodCalls.where((c) => c.method == 'setReleaseMode'),
        isEmpty,
      );

      // Unmute and fire concurrent bursts (typing + SFX).
      service.toggleMute();
      expect(service.muted, isFalse);

      await Future.wait([
        for (int i = 0; i < 8; i++) service.playRandomTypingSound(),
        for (int i = 0; i < 4; i++) service.playDeleteTypingSound(),
        service.playPlaceNode(),
        service.playCapture(),
      ]);

      final releaseCalls = methodCalls
          .where((c) => c.method == 'setReleaseMode')
          .toList(growable: false);
      expect(releaseCalls, isNotEmpty);
      for (final call in releaseCalls) {
        final args = call.arguments as Map;
        expect(args['releaseMode'], 'ReleaseMode.release');
      }

      service.dispose();
    });

    test('swallows platform/plugin errors gracefully without throwing',
        () async {
      installChannelHandlers(throwOnSetSource: true);
      final service = AudioService();

      await expectLater(service.playPlaceNode(), completes);
      await expectLater(service.playRandomTypingSound(), completes);
      await expectLater(service.playDeleteTypingSound(), completes);
      await expectLater(service.playConnectBeep(0), completes);

      service.dispose();
    });

    test(
        'stopBootSequenceAudio halts boot/startup sounds and allows only playGreetings afterward',
        () async {
      installChannelHandlers(mockPathProvider: true);
      final service = AudioService();
      service.beginBootSequence();

      AudioService.playStartupSound();
      // Wait for async startup player to load & call resume.
      for (var i = 0; i < 20; i++) {
        if (methodCalls.any((c) => c.method == 'resume')) break;
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(methodCalls.where((c) => c.method == 'setSourceUrl'), isNotEmpty);

      await service.stopBootSequenceAudio();

      expect(
        methodCalls.any(
          (c) => c.method == 'stop' || c.method == 'dispose' || c.method == 'release',
        ),
        isTrue,
      );

      final postStopIndex = methodCalls.length;
      await service.playBootingSound();
      await service.playKernelLogSound();
      await service.playLoggingVoiceAndAwait();
      await service.playUserLogSound();
      await service.playWhoAreYouVoice();
      await service.playConnectBeep(0);

      final bootCallsAfterStop = methodCalls.sublist(postStopIndex);
      expect(
        bootCallsAfterStop.where((c) => c.method == 'setSourceUrl'),
        isEmpty,
      );

      final preGreetingsIndex = methodCalls.length;
      await service.playGreetings();
      final greetingsCalls = methodCalls
          .sublist(preGreetingsIndex)
          .where((c) => c.method == 'setSourceUrl')
          .toList();
      expect(greetingsCalls, isNotEmpty);
      expect(
        greetingsCalls.any(
          (c) => c.arguments.toString().contains('4-greetings.mp3'),
        ),
        isTrue,
      );

      service.dispose();
    });
  });
}
