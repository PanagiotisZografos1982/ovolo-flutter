import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:ovolo/features/voice_entry/services/voice_recorder.dart';
import 'package:ovolo/features/voice_entry/services/voice_transcriber.dart';

VoiceRecording speech({
  int samples = 16000,
  int peak = 900,
  bool reachedLimit = false,
}) => VoiceRecording(
  Int16List(samples)..fillRange(0, samples, peak),
  peak: peak,
  reachedLimit: reachedLimit,
);

/// A microphone that records what was asked of it.
class FakeRecorder implements VoiceRecorder {
  final controller = StreamController<RecorderEvent>.broadcast(sync: true);
  final calls = <String>[];

  /// Answers in order. Granted once they are used up.
  final permissions = <MicrophonePermission>[];
  Completer<MicrophonePermission>? permissionGate;
  Completer<void>? startGate;
  Completer<void>? cancelGate;
  String? startError;
  Object? cancelError;

  /// Makes the audio of each recording. Null means that there is none.
  VoiceRecording? Function() record = speech;

  /// The audio of the last recording.
  VoiceRecording? audio;

  int count(String call) => calls.where((c) => c == call).length;

  @override
  Stream<RecorderEvent> get events => controller.stream;

  @override
  Future<MicrophonePermission> requestPermission() async {
    calls.add('permission');
    if (permissionGate case final gate?) return gate.future;
    return permissions.isEmpty
        ? MicrophonePermission.granted
        : permissions.removeAt(0);
  }

  @override
  Future<void> openSettings() async => calls.add('settings');

  @override
  Future<void> start(Duration limit) async {
    calls.add('start');
    await startGate?.future;
    if (startError case final code?) throw RecorderException(code);
  }

  @override
  Future<VoiceRecording?> stop() async {
    calls.add('stop');
    return audio = record();
  }

  @override
  Future<void> cancel() async {
    calls.add('cancel');
    await cancelGate?.future;
    if (cancelError case final error?) throw error;
    calls.add('released');
  }
}

class FakeTranscriber implements VoiceTranscriber {
  final calls = <String>[];
  Object? error;
  Object? loadError;
  String text = 'Πλήρωσα πέντε ευρώ για καφέ';
  Completer<void>? gate;

  @override
  Future<void> load() async {
    calls.add('load');
    if (loadError case final error?) throw error;
  }

  @override
  Future<void> unload() async => calls.add('unload');

  @override
  Future<String> transcribe(Int16List pcm) async {
    calls.add('transcribe ${pcm.length}');
    expect(pcm.any((sample) => sample != 0), true, reason: 'erased too early');
    final result = text;
    await gate?.future;
    if (error case final error?) throw error;
    return result;
  }
}
