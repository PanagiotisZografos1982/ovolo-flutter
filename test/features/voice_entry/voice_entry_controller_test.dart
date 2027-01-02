import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:ovolo/core/models/expense_entry_method.dart';
import 'package:ovolo/features/voice_entry/parsing/parsed_field.dart';
import 'package:ovolo/features/voice_entry/services/speech_recognition_service.dart';
import 'package:ovolo/features/voice_entry/services/voice_recorder.dart';
import 'package:ovolo/features/voice_entry/voice_entry_controller.dart';

import 'voice_fakes.dart';

void main() {
  late FakeRecorder mic;
  late FakeTranscriber asr;
  late VoiceEntryController controller;

  setUp(() {
    mic = FakeRecorder();
    asr = FakeTranscriber();
    controller = VoiceEntryController(
      service: SpeechRecognitionService(recorder: mic, transcriber: asr),
      now: () => DateTime(2027, 1, 20, 15),
    );
  });

  Future<void> say(String text) async {
    asr.text = text;
    final done = controller.start();
    await pumpEventQueue();
    controller.stop();
    await done;
  }

  test('follows one attempt through its states', () async {
    final states = <VoiceEntryState>[];
    controller.addListener(() => states.add(controller.state));
    expect(controller.canUseMicrophone, true);
    expect(controller.canCancel, false);
    await say('Πλήρωσα 5 ευρώ');
    expect(states, [
      VoiceEntryState.starting,
      VoiceEntryState.listening,
      VoiceEntryState.finishing,
      VoiceEntryState.ready,
    ]);
    expect(controller.transcript, 'Πλήρωσα 5 ευρώ');
    expect(controller.canUseTranscriptActions, true);
  });

  test('the microphone is usable only to start or to stop', () async {
    mic.startGate = Completer();
    asr.gate = Completer();
    final done = controller.start();
    await controller.start();
    controller.stop();
    expect(controller.canUseMicrophone, false);
    expect(controller.canCancel, true);
    mic.startGate!.complete();
    await pumpEventQueue();
    expect(controller.state, VoiceEntryState.listening);
    expect(controller.canUseMicrophone, true);
    controller.stop();
    await pumpEventQueue();
    expect(controller.canUseMicrophone, false);
    expect(controller.canCancel, true);
    expect(controller.canUseTranscriptActions, false);
    asr.gate!.complete();
    await done;
    expect(mic.count('start'), 1);
  });

  group('A4 parser', () {
    test('fills suggestions but the amount needs a confirmation', () async {
      await say('Χθες πλήρωσα 14 ευρώ και 65 λεπτά για καφέ στα Mikel');
      final result = controller.confirm(1465)!;
      expect(result.draft.entryMethod, ExpenseEntryMethod.voice);
      expect(result.draft.amountCents, 1465);
      expect(result.draft.categoryId, 'coffee');
      expect(result.draft.date, DateTime(2027, 1, 19));
      expect(result.transcript, controller.transcript);
      expect(result.parsed, same(controller.parsed));
    });

    test('a corrected amount replaces the recognized one', () async {
      // Misheard speech can be a perfectly clear but wrong amount.
      await say('Πλήρωσα 24 ευρώ και 15 λεπτά');
      expect(controller.parsed!.amountCents, isA<FoundField<int>>());
      expect(controller.confirm(3415)!.draft.amountCents, 3415);
    });

    test('keeps the safety rules for unclear amounts', () async {
      for (final text in [
        'Μια γόμα, δύο ευρώ και 340 λεπτά',
        'Καφές 3 ευρώ και νερό 1 ευρώ',
        'Πήρα καφέ',
      ]) {
        await say(text);
        expect(
          controller.parsed!.amountCents,
          isNot(isA<FoundField<int>>()),
          reason: text,
        );
      }
    });

    test('an amount that is not positive cannot be confirmed', () async {
      await say('Πλήρωσα 5 ευρώ');
      expect(() => controller.confirm(0), throwsArgumentError);
      expect(() => controller.confirm(-500), throwsArgumentError);
    });

    test('there is nothing to confirm without a text', () async {
      expect(controller.confirm(500), isNull);
      await say('Πλήρωσα 5 ευρώ');
      final done = controller.start();
      expect(controller.confirm(500), isNull);
      await controller.cancel();
      await done;
    });
  });

  group('editing', () {
    test('reads all fields of the new text again', () async {
      await say('Πλήρωσα 5 ευρώ');
      final before = controller.parsed;
      controller.editTranscript('Πλήρωσα 5 ευρώ');
      expect(controller.parsed, same(before));
      controller.editTranscript('Πλήρωσα 7 ευρώ για καφέ');
      final amount = controller.parsed!.amountCents as FoundField<int>;
      expect(amount.candidate.value, 700);
      expect(controller.confirm(700)!.draft.categoryId, 'coffee');
    });

    test('to a blank text leaves nothing to confirm', () async {
      await say('Πλήρωσα 5 ευρώ');
      controller.editTranscript('  ');
      expect(controller.state, VoiceEntryState.idle);
      expect(controller.confirm(500), isNull);
    });

    test('is ignored during an attempt', () async {
      final done = controller.start();
      controller.editTranscript('Πλήρωσα 7 ευρώ');
      expect(controller.transcript, isEmpty);
      await controller.cancel();
      await done;
    });
  });

  group('earlier text', () {
    test('disappears when a new recording starts and fails', () async {
      await say('Πλήρωσα 5 ευρώ');
      mic.record = () => null;
      await say('');
      expect(controller.state, VoiceEntryState.error);
      expect(controller.transcript, isEmpty);
      expect(controller.confirm(500), isNull);
    });

    test('returns after an explicit cancellation', () async {
      await say('Πλήρωσα 5 ευρώ');
      final done = controller.start();
      await pumpEventQueue();
      expect(controller.transcript, isEmpty);
      await controller.cancel();
      await done;
      expect(controller.state, VoiceEntryState.ready);
      expect(controller.transcript, 'Πλήρωσα 5 ευρώ');
    });
  });

  test('waits until a cancelled recording has freed the microphone', () async {
    final done = controller.start();
    await pumpEventQueue();
    mic.cancelGate = Completer();
    final cancelled = controller.cancel();
    await done;
    expect(controller.statusText, 'Ακύρωση…');
    expect(controller.canUseMicrophone, false);
    expect(controller.canCancel, false);
    await controller.start();
    expect(mic.count('start'), 1);
    mic.cancelGate!.complete();
    await cancelled;
    expect(controller.canUseMicrophone, true);
    expect(controller.state, VoiceEntryState.idle);
  });

  group('errors', () {
    test('have different Greek messages and allow a retry', () async {
      final messages = <String>{};
      Future<void> fails(void Function() arrange, void Function() undo) async {
        arrange();
        await say('Πλήρωσα 5 ευρώ');
        expect(controller.state, VoiceEntryState.error);
        expect(controller.statusText, controller.errorMessage);
        expect(controller.errorMessage, matches(RegExp('[α-ω]')));
        expect(messages.add(controller.errorMessage!), true);
        undo();
      }

      for (final answer in [
        MicrophonePermission.denied,
        MicrophonePermission.blocked,
      ]) {
        await fails(() => mic.permissions.add(answer), () {});
        expect(
          controller.needsSettings,
          answer == MicrophonePermission.blocked,
        );
      }
      await fails(
        () => mic.startError = 'unavailable',
        () => mic.startError = null,
      );
      await fails(() => mic.record = () => speech(samples: 100), () {});
      await fails(() => mic.record = () => speech(peak: 0), () {});
      await fails(() => mic.record = () => null, () => mic.record = speech);
      await fails(
        () => asr.error = StateError('secret path'),
        () => asr.error = null,
      );
      expect(messages.join(), isNot(contains('secret')));
      await say('Πλήρωσα 5 ευρώ');
      expect(controller.errorMessage, isNull);
      expect(controller.needsSettings, false);
    });

    test('an empty recognition is reported as no speech', () async {
      await say('');
      expect(controller.errorMessage, contains('Δεν αναγνωρίστηκε ομιλία'));
    });
  });

  test('announces the limit and shows whole seconds', () async {
    var changes = 0;
    final done = controller.start();
    await pumpEventQueue();
    controller.addListener(() => changes++);
    for (var ms = 100; ms <= 2100; ms += 100) {
      mic.controller.add(RecorderProgress(Duration(milliseconds: ms)));
    }
    expect(controller.elapsed, const Duration(seconds: 2));
    expect(changes, 2);
    mic.record = () => speech(reachedLimit: true);
    mic.controller.add(const RecorderLimitReached());
    await done;
    expect(controller.statusText, contains('30 δευτερόλεπτα'));
  });

  test('hiding the app ends the recording and frees the model', () async {
    final done = controller.start();
    await pumpEventQueue();
    await controller.onHidden();
    await done;
    expect(controller.errorMessage, contains('διακόπηκε'));
    expect(asr.calls.last, 'unload');
  });

  test('closing forgets the text, frees the model and allows reuse', () async {
    await say('Πλήρωσα 5 ευρώ');
    await controller.close();
    expect(controller.state, VoiceEntryState.idle);
    expect(controller.transcript, isEmpty);
    expect(asr.calls.last, 'unload');
    await say('Πλήρωσα 6 ευρώ');
    expect(controller.transcript, 'Πλήρωσα 6 ευρώ');
  });

  test('closing during a recording does not restore earlier text', () async {
    await say('Πλήρωσα 5 ευρώ');
    final done = controller.start();
    await pumpEventQueue();
    await controller.close();
    await done;
    expect(mic.calls.last, 'released');
    expect(controller.transcript, isEmpty);
  });

  test('disposal during an attempt silences everything', () async {
    asr.gate = Completer();
    var changes = 0;
    final done = controller.start();
    await pumpEventQueue();
    controller.stop();
    await pumpEventQueue();
    controller
      ..addListener(() => changes++)
      ..dispose();
    asr.gate!.complete();
    await done;
    await pumpEventQueue();
    expect(changes, 0);
    expect(mic.calls.last, 'released');
    expect(asr.calls.last, 'unload');
  });
}
