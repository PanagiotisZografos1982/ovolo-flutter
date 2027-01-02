import 'dart:convert';
import 'dart:ffi';
import 'dart:typed_data';

final _lib = DynamicLibrary.open('libtinyasr.so');
final _libc = DynamicLibrary.open('libc.so');
final _malloc = _libc
    .lookupFunction<Pointer<Void> Function(Size), Pointer<Void> Function(int)>(
      'malloc',
    );
final _free = _libc
    .lookupFunction<Void Function(Pointer<Void>), void Function(Pointer<Void>)>(
      'free',
    );

typedef _P = Pointer<Void>;
typedef _S = Pointer<Uint8>;

final _load = _lib
    .lookupFunction<
      _P Function(_S, _S, _S, Size),
      _P Function(_S, _S, _S, int)
    >('tinyasr_load_file');
final _freeModels = _lib.lookupFunction<Void Function(_P), void Function(_P)>(
  'tinyasr_free',
);
final _fileNew = _lib
    .lookupFunction<
      _P Function(_P, _S, Uint32, _S, Size),
      _P Function(_P, _S, int, _S, int)
    >('tinyasr_file_new');
final _push = _lib
    .lookupFunction<
      Void Function(_P, Pointer<Float>, Size),
      void Function(_P, Pointer<Float>, int)
    >('tinyasr_file_push');
final _finish = _lib.lookupFunction<Void Function(_P), void Function(_P)>(
  'tinyasr_file_finish',
);
final _next = _lib.lookupFunction<_S Function(_P), _S Function(_P)>(
  'tinyasr_file_next',
);
final _progress = _lib.lookupFunction<Float Function(_P), double Function(_P)>(
  'tinyasr_file_progress',
);
final _freeFile = _lib.lookupFunction<Void Function(_P), void Function(_P)>(
  'tinyasr_file_free',
);

const _errorSize = 512;

_S _string(String s) {
  final bytes = utf8.encode(s);
  final p = _malloc(bytes.length + 1).cast<Uint8>();
  p.asTypedList(bytes.length + 1)
    ..setAll(0, bytes)
    ..[bytes.length] = 0;
  return p;
}

_S _errorBuffer() => _malloc(_errorSize).cast<Uint8>()..value = 0;

String _read(_S p) {
  var n = 0;
  while (p[n] != 0) {
    n++;
  }
  return utf8.decode(p.asTypedList(n), allowMalformed: true);
}

/// Joins the recognized words of the library's JSON pieces into one text.
String joinTinyAsrWords(Iterable<String> pieces) {
  final text = StringBuffer();
  for (final word in pieces.expand((piece) => jsonDecode(piece) as List)) {
    if (text.isNotEmpty && word['join'] != true) text.write(' ');
    text.write(word['text']);
  }
  return '$text';
}

/// The Greek TinyASR model with its voice activity detector.
///
/// Uses the evaluated configuration: Greek, default beam, one thread, the whole
/// recording at once. Calls block, so use it only on a background isolate.
final class TinyAsr implements Finalizable {
  /// Throws [StateError] if the files are missing or damaged.
  factory TinyAsr(String model, String vad) {
    final m = _string(model), v = _string(vad), error = _errorBuffer();
    try {
      final models = _load(m, v, error, _errorSize);
      if (models == nullptr) throw StateError('Load failed: ${_read(error)}');
      return TinyAsr._(models);
    } finally {
      for (final p in [m, v, error]) {
        _free(p.cast());
      }
    }
  }

  TinyAsr._(this._models) {
    _finalizer.attach(this, _models, detach: this);
  }

  // Also frees the model if the isolate is shut down without dispose().
  static final _finalizer = NativeFinalizer(_lib.lookup('tinyasr_free'));

  _P _models;

  /// The Greek text of PCM16 mono 16 kHz audio, empty if there is no speech.
  ///
  /// Throws [StateError] if the library did not process all of the audio, so
  /// that half an amount is never presented as the whole one.
  String transcribe(Int16List pcm) {
    final samples = _malloc(pcm.length * 4).cast<Float>();
    final view = samples.asTypedList(pcm.length);
    for (var i = 0; i < pcm.length; i++) {
      view[i] = pcm[i] / 32768.0;
    }
    final language = _string('el'), error = _errorBuffer();
    try {
      final file = _fileNew(_models, language, 0, error, _errorSize);
      if (file == nullptr) throw StateError('No recognizer: ${_read(error)}');
      try {
        _push(file, samples, pcm.length);
        _finish(file);
        final pieces = <String>[];
        for (var p = _next(file); p != nullptr; p = _next(file)) {
          pieces.add(_read(p));
        }
        if (_progress(file) < 1) throw StateError('Incomplete transcription');
        return joinTinyAsrWords(pieces);
      } finally {
        _freeFile(file);
      }
    } finally {
      view.fillRange(0, view.length, 0);
      for (final p in [samples, language, error]) {
        _free(p.cast());
      }
    }
  }

  void dispose() {
    if (_models == nullptr) return;
    _finalizer.detach(this);
    _freeModels(_models);
    _models = nullptr;
  }
}
