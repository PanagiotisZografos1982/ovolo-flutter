import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:ovolo/features/voice_entry/services/speech_recognition_service.dart';
import 'package:ovolo/features/voice_entry/services/voice_recorder.dart';

import '../voice_fakes.dart';

void main() {
  late FakeRecorder mic;
  late FakeTranscriber asr;
  late SpeechRecognitionService service;
  late List<String> log;

  setUp(() {
    mic = FakeRecorder();
    asr = FakeTranscriber();
    log = [];
    service = SpeechRecognitionService(recorder: mic, transcriber: asr);
  });

  Future<SpeechOutcome> begin() => service.recognize(
    onListening: () => log.add('listening'),
    onProgress: (elapsed) => log.add('${elapsed.inMilliseconds}'),
    onFinishing: () => log.add('finishing'),
  );

  /// One attempt that is stopped once it listens.
  Future<SpeechOutcome> record() async {
    final outcome = begin();
    await pumpEventQueue();
    service.stop();
    return outcome;
  }

  Matcher failed(SpeechFailure failure) =>
      isA<SpeechFailed>().having((o) => o.failure, 'failure', failure);
  Matcher recognized(String text) =>
      isA<SpeechRecognized>().having((o) => o.transcript, 'transcript', text);

  bool erased(VoiceRecording audio) => audio.pcm.every((s) => s == 0);

  test('touches nothing before the user acts', () {
    expect(mic.calls, isEmpty);
    expect(asr.calls, isEmpty);
  });

  test('records, recognizes and erases the audio', () async {
    final outcome = await record();
    expect(outcome, recognized('Πλήρωσα πέντε ευρώ για καφέ'));
    expect((outcome as SpeechRecognized).reachedLimit, false);
    expect(mic.calls, ['permission', 'start', 'stop']);
    expect(asr.calls, ['load', 'transcribe 16000']);
    expect(log, ['listening', 'finishing']);
    expect(erased(mic.audio!), true);
  });

  group('permission', () {
    for (final (answer, failure) in [
      (MicrophonePermission.denied, SpeechFailure.permissionDenied),
      (MicrophonePermission.blocked, SpeechFailure.permissionBlocked),
    ]) {
      test('${answer.name} does not record and can be retried', () async {
        mic.permissions.add(answer);
        expect(await begin(), failed(failure));
        expect(mic.calls, ['permission']);
        expect(asr.calls, isEmpty);
        expect(log, isEmpty);
        expect(await record(), isA<SpeechRecognized>());
      });
    }

    test('lost between the check and the start', () async {
      mic.startError = 'permission';
      expect(await begin(), failed(SpeechFailure.permissionDenied));
    });

    test('granted after a cancellation does not record', () async {
      mic.permissionGate = Completer();
      final outcome = begin();
      await service.cancel();
      expect(await outcome, isA<SpeechCancelled>());
      mic.permissionGate!.complete(MicrophonePermission.granted);
      await pumpEventQueue();
      expect(mic.calls, isNot(contains('start')));
      expect(log, isEmpty);
    });
  });

  group('one attempt at a time', () {
    test(
      'a second attempt is refused and does not disturb the first',
      () async {
        final first = begin();
        expect(await begin(), failed(SpeechFailure.busy));
        await pumpEventQueue();
        expect(mic.calls, ['permission', 'start']);
        service
          ..stop()
          ..stop();
        expect(await first, isA<SpeechRecognized>());
        expect(mic.count('stop'), 1);
      },
    );

    test('a new attempt can begin in the same turn as a cancel', () async {
      begin().ignore();
      await pumpEventQueue();
      service.cancel().ignore();
      final next = begin();
      await pumpEventQueue();
      service.stop();
      expect(await next, isA<SpeechRecognized>());
    });

    test('the next recording waits until the microphone is free', () async {
      final first = begin();
      await pumpEventQueue();
      mic.cancelGate = Completer();
      unawaited(service.cancel());
      expect(await first, isA<SpeechCancelled>());
      final next = begin();
      await pumpEventQueue();
      expect(mic.count('start'), 1);
      mic.cancelGate!.complete();
      await pumpEventQueue();
      expect(mic.count('start'), 2);
      expect(
        mic.calls.lastIndexOf('start'),
        greaterThan(mic.calls.indexOf('released')),
      );
      service.stop();
      expect(await next, isA<SpeechRecognized>());
    });
  });

  group('cancel', () {
    test('discards a recording', () async {
      final outcome = begin();
      await pumpEventQueue();
      await service.cancel();
      expect(await outcome, isA<SpeechCancelled>());
      expect(mic.calls, ['permission', 'start', 'cancel', 'released']);
      expect(asr.calls, ['load']);
    });

    test('while the microphone opens never reports listening', () async {
      mic.startGate = Completer();
      final outcome = begin();
      await pumpEventQueue();
      unawaited(service.cancel());
      mic.startGate!.complete();
      expect(await outcome, isA<SpeechCancelled>());
      await pumpEventQueue();
      expect(log, isEmpty);
      expect(mic.calls, contains('released'));
    });

    test('drops a late transcript, also for a newer attempt', () async {
      asr
        ..gate = Completer()
        ..text = 'παλιό 99 ευρώ';
      final old = record();
      await pumpEventQueue();
      await service.cancel();
      expect(await old, isA<SpeechCancelled>());
      final oldAudio = mic.audio!;
      final oldGate = asr.gate!;
      asr
        ..gate = null
        ..text = 'νέο';
      final next = record();
      await pumpEventQueue();
      oldGate.complete();
      expect(await next, recognized('νέο'));
      expect(erased(oldAudio), true);
    });

    test('without an attempt does nothing', () async {
      await service.cancel();
      expect(mic.calls, isEmpty);
    });

    test('that fails does not block the next attempt', () async {
      mic.cancelError = StateError('platform');
      begin().ignore();
      await pumpEventQueue();
      await service.cancel();
      expect(await record(), isA<SpeechRecognized>());
    });
  });

  group('without usable audio', () {
    test('a very short recording is not recognized', () async {
      mic.record = () => speech(samples: 3200);
      expect(await record(), failed(SpeechFailure.tooShort));
      expect(asr.calls, ['load']);
      expect(erased(mic.audio!), true);
    });

    test('digital silence is a microphone problem', () async {
      mic.record = () => VoiceRecording(Int16List(32000), peak: 0);
      expect(await record(), failed(SpeechFailure.noSignal));
      expect(asr.calls, ['load']);
    });

    for (final text in ['', '  \n']) {
      test('${text.isEmpty ? 'empty' : 'blank'} text is no speech', () async {
        asr.text = text;
        expect(await record(), failed(SpeechFailure.noSpeech));
      });
    }
  });

  test('the limit ends the recording and recognizes it', () async {
    mic.record = () => speech(samples: 480000, reachedLimit: true);
    final outcome = begin();
    await pumpEventQueue();
    mic.controller.add(const RecorderLimitReached());
    expect((await outcome as SpeechRecognized).reachedLimit, true);
    expect(service.limit, const Duration(seconds: 30));
  });

  test('reports progress only while listening', () async {
    const progress = RecorderProgress(Duration(milliseconds: 700));
    mic.startGate = Completer();
    final outcome = begin();
    await pumpEventQueue();
    mic.controller.add(progress);
    mic.startGate!.complete();
    await pumpEventQueue();
    mic.controller.add(progress);
    service.stop();
    mic.controller.add(progress);
    await outcome;
    mic.controller.add(progress);
    expect(log, ['listening', '700', 'finishing']);
  });

  group('interruption', () {
    test('ends the recording without recognizing it', () async {
      final outcome = begin();
      await pumpEventQueue();
      mic.controller.add(const RecorderInterrupted());
      service.stop();
      expect(await outcome, failed(SpeechFailure.interrupted));
      expect(mic.calls, isNot(contains('stop')));
      expect(await record(), isA<SpeechRecognized>());
    });

    test('of an earlier recording does not end a new attempt', () async {
      mic.permissionGate = Completer();
      final outcome = begin();
      await pumpEventQueue();
      mic.controller.add(const RecorderInterrupted());
      mic.permissionGate!.complete(MicrophonePermission.granted);
      await pumpEventQueue();
      service.stop();
      expect(await outcome, isA<SpeechRecognized>());
    });

    test('just before stop leaves no audio', () async {
      mic.record = () => null;
      expect(await record(), failed(SpeechFailure.interrupted));
      expect(asr.calls, ['load']);
    });
  });

  group('hiding the app', () {
    test('ends a recording and frees the model', () async {
      final outcome = begin();
      await pumpEventQueue();
      await service.suspend();
      expect(await outcome, failed(SpeechFailure.interrupted));
      expect(mic.calls.last, 'released');
      expect(asr.calls, ['load', 'unload']);
    });

    test('before the microphone opens never starts it', () async {
      mic.permissionGate = Completer();
      final outcome = begin();
      await service.suspend();
      mic.permissionGate!.complete(MicrophonePermission.granted);
      expect(await outcome, failed(SpeechFailure.interrupted));
      await pumpEventQueue();
      expect(mic.calls, isNot(contains('start')));
    });

    test(
      'lets a running recognition finish and then frees the model',
      () async {
        asr.gate = Completer();
        final outcome = record();
        await pumpEventQueue();
        final hidden = service.suspend();
        await pumpEventQueue();
        expect(asr.calls.last, 'transcribe 16000');
        asr.gate!.complete();
        expect(await outcome, isA<SpeechRecognized>());
        await hidden;
        expect(asr.calls.last, 'unload');
      },
    );
  });

  group('errors', () {
    test('an unavailable microphone can be retried', () async {
      mic.startError = 'unavailable';
      expect(await begin(), failed(SpeechFailure.microphoneUnavailable));
      mic.startError = null;
      expect(await record(), isA<SpeechRecognized>());
    });

    test('a failed recognition erases the audio', () async {
      asr
        ..loadError = StateError('model')
        ..error = StateError('model');
      expect(await record(), failed(SpeechFailure.recognitionFailed));
      expect(erased(mic.audio!), true);
    });
  });

  test('fifty attempts leave nothing behind', () async {
    for (var i = 0; i < 50; i++) {
      final outcome = begin();
      await pumpEventQueue();
      i.isEven ? service.stop() : await service.cancel();
      expect(
        await outcome,
        i.isEven ? isA<SpeechRecognized>() : isA<SpeechCancelled>(),
      );
    }
    expect(mic.count('start'), 50);
    expect(mic.count('stop'), 25);
    expect(mic.count('released'), 25);
  });

  test('disposal during a recognition ends it and frees everything', () async {
    asr.gate = Completer();
    final outcome = record();
    await pumpEventQueue();
    await service.dispose();
    await service.dispose();
    expect(await outcome, isA<SpeechCancelled>());
    asr.gate!.complete();
    await pumpEventQueue();
    expect(erased(mic.audio!), true);
    expect(asr.calls.where((call) => call == 'unload'), hasLength(1));
    expect(mic.controller.hasListener, false);
    expect(await begin(), failed(SpeechFailure.busy));
  });
}
