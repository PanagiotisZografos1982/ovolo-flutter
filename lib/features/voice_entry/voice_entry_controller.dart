import 'dart:async';

import 'package:flutter/foundation.dart';

import 'parsing/voice_expense_parser.dart';
import 'services/speech_recognition_service.dart';
import 'voice_entry_result.dart';

enum VoiceEntryState { idle, starting, listening, finishing, ready, error }

/// State of the voice entry page, from the microphone to a confirmed amount.
///
/// One controller may outlive many visits to the page. Whoever creates it
/// disposes it.
class VoiceEntryController extends ChangeNotifier {
  VoiceEntryController({
    SpeechRecognitionService? service,
    DateTime Function()? now,
  }) : _service = service ?? SpeechRecognitionService(),
       _now = now ?? DateTime.now;

  final SpeechRecognitionService _service;
  final DateTime Function() _now;

  VoiceEntryState _state = VoiceEntryState.idle;
  VoiceExpenseParseResult? _parsed;
  SpeechFailure? _failure;
  Duration _elapsed = Duration.zero;
  bool _reachedLimit = false;
  bool _cancelling = false;
  bool _disposed = false;

  VoiceEntryState get state => _state;

  /// The suggestions for the current text, or null while there is no text.
  VoiceExpenseParseResult? get parsed => _parsed;
  String get transcript => _parsed?.transcript ?? '';

  /// How long the current recording has lasted, in whole seconds.
  Duration get elapsed => _elapsed;
  Duration get limit => _service.limit;

  bool get canUseMicrophone =>
      !_cancelling && (!_active || _state == VoiceEntryState.listening);
  bool get canCancel => _active && !_cancelling;
  bool get canUseTranscriptActions =>
      !_active && !_cancelling && _parsed != null;

  /// Whether only the system settings can enable the microphone now.
  bool get needsSettings =>
      _state == VoiceEntryState.error &&
      _failure == SpeechFailure.permissionBlocked;

  bool get _active => switch (_state) {
    VoiceEntryState.starting ||
    VoiceEntryState.listening ||
    VoiceEntryState.finishing => true,
    _ => false,
  };

  String get statusText => switch (_state) {
    _ when _cancelling => 'Ακύρωση…',
    VoiceEntryState.idle => 'Πατήστε το μικρόφωνο και πείτε το έξοδο.',
    VoiceEntryState.starting => 'Προετοιμασία μικροφώνου…',
    VoiceEntryState.listening => 'Μιλήστε τώρα.',
    VoiceEntryState.finishing => 'Αναγνώριση κειμένου…',
    VoiceEntryState.ready when _reachedLimit =>
      'Η εγγραφή σταμάτησε στα ${limit.inSeconds} δευτερόλεπτα. '
          'Ελέγξτε το κείμενο.',
    VoiceEntryState.ready => 'Ελέγξτε το κείμενο και το ποσό.',
    VoiceEntryState.error => errorMessage!,
  };

  String? get errorMessage => switch (_state == VoiceEntryState.error
      ? _failure
      : null) {
    null => null,
    SpeechFailure.busy => 'Το μικρόφωνο είναι απασχολημένο. Δοκιμάστε ξανά.',
    SpeechFailure.permissionDenied =>
      'Χρειάζεται άδεια μικροφώνου για τη φωνητική καταχώρηση.',
    SpeechFailure.permissionBlocked =>
      'Η άδεια μικροφώνου είναι απενεργοποιημένη. '
          'Ενεργοποιήστε την από τις ρυθμίσεις.',
    SpeechFailure.microphoneUnavailable =>
      'Δεν ήταν δυνατή η λήψη ήχου από το μικρόφωνο. Δοκιμάστε ξανά.',
    SpeechFailure.noSignal =>
      'Το μικρόφωνο δεν έδωσε ήχο. Ελέγξτε αν είναι κλειστό ή αν το '
          'χρησιμοποιεί άλλη εφαρμογή.',
    SpeechFailure.tooShort => 'Η εγγραφή ήταν πολύ σύντομη. Δοκιμάστε ξανά.',
    SpeechFailure.noSpeech => 'Δεν αναγνωρίστηκε ομιλία. Δοκιμάστε ξανά.',
    SpeechFailure.interrupted =>
      'Η εγγραφή διακόπηκε και ο ήχος διαγράφηκε. Δοκιμάστε ξανά.',
    SpeechFailure.recognitionFailed =>
      'Η αναγνώριση ομιλίας απέτυχε. Δοκιμάστε ξανά.',
  };

  void _publish() {
    if (!_disposed) notifyListeners();
  }

  /// Records a new utterance. Call only from a user action.
  ///
  /// The earlier text disappears at once, so it can never be confirmed in place
  /// of a recording that failed. Only an explicit cancellation restores it.
  Future<void> start() async {
    if (_disposed || _active || _cancelling) return;
    final (previous, previousLimit) = (_parsed, _reachedLimit);
    _parsed = null;
    _failure = null;
    _reachedLimit = false;
    _elapsed = Duration.zero;
    _enter(VoiceEntryState.starting);
    final outcome = await _service.recognize(
      onListening: () => _enter(VoiceEntryState.listening),
      onProgress: _onProgress,
      onFinishing: () => _enter(VoiceEntryState.finishing),
    );
    if (_disposed) return;
    switch (outcome) {
      case SpeechRecognized(:final transcript, :final reachedLimit):
        _reachedLimit = reachedLimit;
        _parse(transcript);
        _enter(VoiceEntryState.ready);
      case SpeechCancelled():
        _parsed = previous;
        _reachedLimit = previousLimit;
        _enter(_parsed == null ? VoiceEntryState.idle : VoiceEntryState.ready);
      case SpeechFailed(:final failure):
        _failure = failure;
        _enter(VoiceEntryState.error);
    }
  }

  void _enter(VoiceEntryState state) {
    _state = state;
    _publish();
  }

  void _onProgress(Duration elapsed) {
    if (elapsed.inSeconds == _elapsed.inSeconds) return;
    _elapsed = Duration(seconds: elapsed.inSeconds);
    _publish();
  }

  void _parse(String transcript) =>
      _parsed = parseVoiceExpense(transcript, referenceDate: _now());

  /// Ends the recording and recognizes it.
  void stop() {
    if (_state == VoiceEntryState.listening) _service.stop();
  }

  /// Discards the recording, or the text that is being prepared.
  Future<void> cancel() async {
    if (!canCancel) return;
    _cancelling = true;
    final released = _service.cancel();
    _publish();
    await released;
    _cancelling = false;
    _publish();
  }

  /// Replaces the recognized text. Its fields are read again.
  void editTranscript(String text) {
    if (_disposed || _active || text == transcript) return;
    _reachedLimit = false;
    _failure = null;
    if (text.trim().isEmpty) {
      _parsed = null;
      return _enter(VoiceEntryState.idle);
    }
    _parse(text);
    _enter(VoiceEntryState.ready);
  }

  /// The result for the current text with the amount that the user confirmed.
  VoiceEntryResult? confirm(int amountCents) {
    final parsed = _parsed;
    return parsed == null || _active
        ? null
        : VoiceEntryResult(parsed: parsed, confirmedAmountCents: amountCents);
  }

  Future<void> openSettings() => _service.openSettings();

  /// Call when the app is hidden. Nothing is recorded in the background.
  Future<void> onHidden() => _service.suspend();

  /// Call when the page closes. Ends an active attempt, frees the model and
  /// forgets the text.
  Future<void> close() async {
    await cancel();
    if (_disposed) return;
    if (!_active) {
      _parsed = null;
      _failure = null;
      _reachedLimit = false;
      _enter(VoiceEntryState.idle);
    }
    await _service.release();
  }

  @override
  void dispose() {
    _disposed = true;
    _service.dispose().ignore();
    super.dispose();
  }
}
