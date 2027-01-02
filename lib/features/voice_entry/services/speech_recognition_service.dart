import 'dart:async';

import 'voice_recorder.dart';
import 'voice_transcriber.dart';

enum SpeechFailure {
  /// Another attempt is still active.
  busy,
  permissionDenied,

  /// Only the system settings can grant the permission now.
  permissionBlocked,
  microphoneUnavailable,

  /// The microphone delivered only zeros: switched off or used by a call.
  noSignal,
  tooShort,
  noSpeech,

  /// The app was hidden, or another app needed the microphone.
  interrupted,
  recognitionFailed,
}

/// How one recognition attempt ended.
sealed class SpeechOutcome {
  const SpeechOutcome();
}

final class SpeechRecognized extends SpeechOutcome {
  const SpeechRecognized(this.transcript, {this.reachedLimit = false});

  /// Never blank.
  final String transcript;

  /// Whether the recording was ended by the time limit.
  final bool reachedLimit;
}

final class SpeechFailed extends SpeechOutcome {
  const SpeechFailed(this.failure);
  final SpeechFailure failure;
}

final class SpeechCancelled extends SpeechOutcome {
  const SpeechCancelled();
}

class _Attempt {
  /// Completes with null when the recording should be transcribed, or with the
  /// outcome that ends it.
  final recorded = Completer<SpeechOutcome?>();

  /// Completes when the attempt is over, before any cleanup has finished.
  final ended = Completer<SpeechOutcome>();

  /// Whether recorder events belong to this attempt and not to an earlier one.
  bool listening = false;
  bool finishing = false;
}

/// Records one utterance and recognizes it offline.
///
/// Every attempt returns its own outcome, so the result of an old attempt can
/// never be taken for a newer one. Audio stays in memory and is overwritten once
/// it has been recognized or discarded.
class SpeechRecognitionService {
  SpeechRecognitionService({
    VoiceRecorder? recorder,
    VoiceTranscriber? transcriber,
    this.limit = const Duration(seconds: 30),
  }) : _recorder = recorder ?? AndroidVoiceRecorder(),
       _transcriber = transcriber ?? TinyAsrTranscriber() {
    _events = _recorder.events.listen(_onEvent);
  }

  /// Whether this device can run the bundled recognizer.
  static bool get isSupported => TinyAsrTranscriber.isSupported;

  static const _minimum = Duration(milliseconds: 300);

  final VoiceRecorder _recorder;
  final VoiceTranscriber _transcriber;

  /// The longest recording.
  final Duration limit;

  late final StreamSubscription<RecorderEvent> _events;
  _Attempt? _attempt;
  void Function(Duration elapsed)? _onProgress;
  bool _disposed = false;

  /// Completes when the last discarded recording has freed the microphone.
  Future<void> _released = Future.value();

  /// Runs one attempt until [stop], the time [limit], [cancel] or a failure.
  ///
  /// Call only after a user action: it can show the permission dialog.
  /// [onListening] means that speech is recorded from now on, [onFinishing] that
  /// the recording has ended and is being recognized. Neither is called after
  /// the attempt is over. Never throws.
  Future<SpeechOutcome> recognize({
    void Function()? onListening,
    void Function(Duration elapsed)? onProgress,
    void Function()? onFinishing,
  }) async {
    if (_attempt != null || _disposed) {
      return const SpeechFailed(SpeechFailure.busy);
    }
    final attempt = _attempt = _Attempt();
    _onProgress = onProgress;
    unawaited(
      _run(attempt, onListening, onFinishing).then(
        (outcome) => _end(attempt, outcome),
        onError: (_) =>
            _end(attempt, const SpeechFailed(SpeechFailure.recognitionFailed)),
      ),
    );
    return attempt.ended.future;
  }

  void _end(_Attempt attempt, SpeechOutcome outcome) {
    if (attempt.ended.isCompleted) return;
    if (!attempt.recorded.isCompleted) attempt.recorded.complete(outcome);
    _attempt = null;
    _onProgress = null;
    attempt.ended.complete(outcome);
  }

  Future<SpeechOutcome> _run(
    _Attempt attempt,
    void Function()? onListening,
    void Function()? onFinishing,
  ) async {
    bool over() => attempt.ended.isCompleted;
    const cancelled = SpeechCancelled();

    final permission = await _recorder.requestPermission();
    if (over()) return cancelled;
    if (permission != MicrophonePermission.granted) {
      return SpeechFailed(
        permission == MicrophonePermission.denied
            ? SpeechFailure.permissionDenied
            : SpeechFailure.permissionBlocked,
      );
    }
    // Loads while the user speaks. An error is reported by transcribe().
    _transcriber.load().ignore();
    await _released;
    if (over()) return cancelled;
    try {
      await _recorder.start(limit);
    } on RecorderException catch (e) {
      return SpeechFailed(
        e.code == 'permission'
            ? SpeechFailure.permissionDenied
            : SpeechFailure.microphoneUnavailable,
      );
    }
    if (over()) return cancelled;
    attempt.listening = true;
    onListening?.call();

    final early = await attempt.recorded.future;
    if (early != null) return early;
    attempt.finishing = true;
    onFinishing?.call();
    final audio = await _recorder.stop();
    if (audio == null) return const SpeechFailed(SpeechFailure.interrupted);
    try {
      if (over()) return cancelled;
      if (audio.duration < _minimum) {
        return const SpeechFailed(SpeechFailure.tooShort);
      }
      if (audio.peak == 0) return const SpeechFailed(SpeechFailure.noSignal);
      final text = await _transcriber.transcribe(audio.pcm);
      return text.trim().isEmpty
          ? const SpeechFailed(SpeechFailure.noSpeech)
          : SpeechRecognized(text, reachedLimit: audio.reachedLimit);
    } finally {
      audio.erase();
    }
  }

  /// Ends the recording and recognizes it.
  void stop() {
    final attempt = _attempt;
    if (attempt != null && !attempt.recorded.isCompleted) {
      attempt.recorded.complete(null);
    }
  }

  /// Ends the attempt now and discards its audio and any later transcript.
  ///
  /// Completes when the microphone is free.
  Future<void> cancel() => _discard(const SpeechCancelled());

  /// Call when the app is hidden. Ends a recording and frees the model.
  ///
  /// A recording that is already being recognized is allowed to finish.
  Future<void> suspend() async {
    final attempt = _attempt;
    await (attempt != null && attempt.finishing
        ? attempt.ended.future
        : _discard(const SpeechFailed(SpeechFailure.interrupted)));
    await _transcriber.unload();
  }

  /// Frees the native model. The next attempt loads it again.
  Future<void> release() => _transcriber.unload();

  Future<void> openSettings() => _recorder.openSettings();

  Future<void> _discard(SpeechOutcome outcome) {
    final attempt = _attempt;
    if (attempt == null) return _released;
    _end(attempt, outcome);
    // A failure here must not block the next attempt: start() reports it.
    return _released = _recorder.cancel().onError((_, _) {});
  }

  void _onEvent(RecorderEvent event) {
    final attempt = _attempt;
    if (attempt == null || !attempt.listening || attempt.recorded.isCompleted) {
      return;
    }
    switch (event) {
      case RecorderProgress(:final elapsed):
        _onProgress?.call(elapsed);
      case RecorderLimitReached():
        attempt.recorded.complete(null);
      case RecorderInterrupted():
        _end(attempt, const SpeechFailed(SpeechFailure.interrupted));
    }
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    await _events.cancel();
    await Future.wait([cancel(), _transcriber.unload()]);
  }
}
