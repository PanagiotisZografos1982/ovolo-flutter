import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ovolo/features/voice_entry/services/tinyasr.dart';
import 'package:ovolo/features/voice_entry/services/voice_model_store.dart';
import 'package:ovolo/features/voice_entry/services/voice_recorder.dart';
import 'package:ovolo/features/voice_entry/services/voice_transcriber.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = AndroidVoiceRecorder.channel;
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  void answer(Object? Function(MethodCall call) reply) =>
      messenger.setMockMethodCallHandler(channel, (call) async => reply(call));

  Future<void> send(Map<String, Object> event) =>
      messenger.handlePlatformMessage(
        channel.name,
        channel.codec.encodeMethodCall(MethodCall('event', event)),
        (_) {},
      );

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  group('AndroidVoiceRecorder', () {
    test('reads little-endian samples that can be erased', () async {
      answer(
        (_) => {
          'pcm': Uint8List.fromList([1, 0, 255, 255, 0, 128]),
          'peak': 32768,
          'hit_limit': true,
        },
      );
      final audio = (await AndroidVoiceRecorder().stop())!;
      expect(audio.pcm, [1, -1, -32768]);
      expect((audio.peak, audio.reachedLimit), (32768, true));
      audio.erase();
      expect(audio.pcm, [0, 0, 0]);
    });

    test('has no audio after an interruption', () async {
      answer((_) => null);
      expect(await AndroidVoiceRecorder().stop(), isNull);
    });

    test('passes the limit and reports errors', () async {
      final limits = <Object?>[];
      answer((call) {
        limits.add((call.arguments as Map)['max_ms']);
        throw PlatformException(code: 'permission');
      });
      await expectLater(
        AndroidVoiceRecorder().start(const Duration(seconds: 30)),
        throwsA(
          isA<RecorderException>().having((e) => e.code, 'code', 'permission'),
        ),
      );
      expect(limits, [30000]);
    });

    test('understands every permission answer and event', () async {
      final recorder = AndroidVoiceRecorder();
      for (final value in MicrophonePermission.values) {
        answer((_) => value.name);
        expect(await recorder.requestPermission(), value);
      }
      final events = <RecorderEvent>[];
      recorder.events.listen(events.add);
      await send({'event': 'level', 'ms': 1500, 'peak': 7});
      await send({'event': 'limit'});
      await send({'event': 'interrupted', 'reason': 'focus'});
      expect(
        (events[0] as RecorderProgress).elapsed,
        const Duration(milliseconds: 1500),
      );
      expect(events[1], isA<RecorderLimitReached>());
      expect(events[2], isA<RecorderInterrupted>());
    });
  });

  group('VoiceModelStore', () {
    test('checks both pinned files once', () async {
      final asked = <Object?, Object?>{};
      answer((call) {
        final arguments = call.arguments as Map;
        asked[arguments['name']] = arguments['sha256'];
        return '/models/${arguments['name']}';
      });
      final store = VoiceModelStore();
      final paths = await store.prepare();
      expect(paths, (model: '/models/el.tzf', vad: '/models/silero_vad.onnx'));
      expect(asked, {
        VoiceModelStore.model.name: VoiceModelStore.model.sha256,
        VoiceModelStore.vad.name: VoiceModelStore.vad.sha256,
      });
      asked.clear();
      expect(await store.prepare(), paths);
      expect(asked, isEmpty);
    });

    test('tries again after a failure', () async {
      final store = VoiceModelStore();
      answer((_) => throw PlatformException(code: 'model'));
      await expectLater(store.prepare(), throwsA(isA<PlatformException>()));
      answer((_) => '/file');
      expect((await store.prepare()).model, '/file');
    });
  });

  test('a failed model preparation is reported without an isolate', () async {
    final transcriber = TinyAsrTranscriber(
      prepareModels: () async => throw StateError('no space'),
    );
    await expectLater(transcriber.load(), throwsStateError);
    await expectLater(transcriber.transcribe(Int16List(1)), throwsStateError);
    await transcriber.unload();
  });

  test('recognition is supported only on 64-bit ARM Android', () {
    expect(TinyAsrTranscriber.isSupported, false);
  });

  test('joins recognized pieces and attached words', () {
    expect(
      joinTinyAsrWords([
        '[{"text":"Πλήρωσα"},{"text":"12","join":false}]',
        '[{"text":"ευρώ"},{"text":".","join":true}]',
      ]),
      'Πλήρωσα 12 ευρώ.',
    );
    expect(joinTinyAsrWords(['[]']), '');
  });
}
