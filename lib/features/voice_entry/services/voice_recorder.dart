import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/services.dart';

enum MicrophonePermission {
  granted,
  denied,

  /// Android will not show its dialog again. Only the settings can change it.
  blocked,
}

/// Audio handed over after a completed recording. It exists only in memory.
final class VoiceRecording {
  VoiceRecording(this.pcm, {required this.peak, this.reachedLimit = false});

  static const sampleRate = 16000;

  /// PCM16 mono samples at [sampleRate].
  final Int16List pcm;

  /// The largest absolute sample.
  final int peak;
  final bool reachedLimit;

  Duration get duration =>
      Duration(milliseconds: pcm.length * 1000 ~/ sampleRate);

  /// Overwrites the samples. Call as soon as they are no longer needed.
  void erase() => pcm.fillRange(0, pcm.length, 0);
}

sealed class RecorderEvent {
  const RecorderEvent();
}

final class RecorderProgress extends RecorderEvent {
  const RecorderProgress(this.elapsed);
  final Duration elapsed;
}

/// The maximum duration was reached. The audio is complete and can be fetched.
final class RecorderLimitReached extends RecorderEvent {
  const RecorderLimitReached();
}

/// The recording ended early and its audio was discarded.
final class RecorderInterrupted extends RecorderEvent {
  const RecorderInterrupted();
}

final class RecorderException implements Exception {
  const RecorderException(this.code);

  /// "permission" or "unavailable".
  final String code;

  @override
  String toString() => 'RecorderException($code)';
}

abstract interface class VoiceRecorder {
  Stream<RecorderEvent> get events;

  /// Shows the system dialog when needed.
  Future<MicrophonePermission> requestPermission();
  Future<void> openSettings();

  /// Throws [RecorderException] if the microphone cannot be used.
  Future<void> start(Duration limit);

  /// Ends the recording. Null if it was interrupted and there is no audio.
  Future<VoiceRecording?> stop();

  /// Discards the audio and completes when the microphone is free.
  Future<void> cancel();
}

/// Records through the app's VoiceRecorderPlugin on Android.
final class AndroidVoiceRecorder implements VoiceRecorder {
  AndroidVoiceRecorder() {
    channel.setMethodCallHandler((call) async {
      final event = (call.arguments as Map).cast<String, Object?>();
      _events.add(switch (event['event']) {
        'level' => RecorderProgress(
          Duration(milliseconds: event['ms']! as int),
        ),
        'limit' => const RecorderLimitReached(),
        _ => const RecorderInterrupted(),
      });
    });
  }

  static const channel = MethodChannel('ovolo/voice_recorder');

  final _events = StreamController<RecorderEvent>.broadcast(sync: true);

  @override
  Stream<RecorderEvent> get events => _events.stream;

  @override
  Future<MicrophonePermission> requestPermission() async => MicrophonePermission
      .values
      .byName((await channel.invokeMethod<String>('permission'))!);

  @override
  Future<void> openSettings() => channel.invokeMethod('settings');

  @override
  Future<void> start(Duration limit) async {
    try {
      await channel.invokeMethod<void>('start', {
        'max_ms': limit.inMilliseconds,
      });
    } on PlatformException catch (e) {
      throw RecorderException(e.code);
    }
  }

  @override
  Future<VoiceRecording?> stop() async {
    final reply = await channel.invokeMapMethod<String, Object?>('stop');
    if (reply == null) return null;
    // Flutter delivers a read-only buffer. Copy it, so that the audio can be
    // erased later and the samples are aligned.
    final bytes = Uint8List.fromList(reply['pcm']! as Uint8List);
    return VoiceRecording(
      bytes.buffer.asInt16List(),
      peak: reply['peak']! as int,
      reachedLimit: reply['hit_limit']! as bool,
    );
  }

  @override
  Future<void> cancel() => channel.invokeMethod('cancel');
}
