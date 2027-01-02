import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'tinyasr.dart';
import 'voice_model_store.dart';

abstract interface class VoiceTranscriber {
  /// Loads the model if needed.
  Future<void> load();

  /// Recognizes PCM16 mono 16 kHz audio. Copies [pcm] before it returns.
  Future<String> transcribe(Int16List pcm);

  /// Frees the native model after the requests already made.
  ///
  /// The next [load] or [transcribe] loads it again.
  Future<void> unload();
}

/// Runs TinyASR offline on one background isolate, one request at a time.
final class TinyAsrTranscriber implements VoiceTranscriber {
  TinyAsrTranscriber({Future<VoiceModelPaths> Function()? prepareModels})
    : _prepareModels = prepareModels ?? VoiceModelStore().prepare;

  /// The native library is built for 64-bit ARM Android only.
  static final bool isSupported =
      Platform.isAndroid && Abi.current() == Abi.androidArm64;

  final Future<VoiceModelPaths> Function() _prepareModels;
  Future<SendPort>? _worker;
  final _pending = <int, Completer<Object?>>{};
  int _next = 0;

  Future<SendPort> _start() async {
    final ready = Completer<SendPort>();
    final port = ReceivePort();
    port.listen((message) {
      switch (message) {
        case final SendPort send:
          ready.complete(send);
        case (final int id, final Object? value, final String? error):
          final waiting = _pending.remove(id)!;
          error == null
              ? waiting.complete(value)
              : waiting.completeError(StateError(error));
      }
    });
    await Isolate.spawn(_run, (
      port.sendPort,
      Isolate.current.controlPort,
    ), debugName: 'tinyasr');
    return ready.future;
  }

  Future<Object?> _ask(Object command) async {
    final worker = await (_worker ??= _start());
    final id = _next++;
    final reply = _pending[id] = Completer();
    worker.send((id, command));
    return reply.future;
  }

  @override
  Future<void> load() async => _ask(await _prepareModels());

  @override
  Future<String> transcribe(Int16List pcm) async {
    final audio = TransferableTypedData.fromList([pcm]);
    return (await _ask((await _prepareModels(), audio)))! as String;
  }

  @override
  Future<void> unload() async {
    if (_worker != null) await _ask(_unload);
  }
}

const _unload = 'unload';

void _run((SendPort, SendPort) setup) {
  final (out, parent) = setup;
  TinyAsr? asr;
  TinyAsr load(VoiceModelPaths paths) =>
      asr ??= TinyAsr(paths.model, paths.vad);
  void unload() {
    asr?.dispose();
    asr = null;
  }

  final commands = ReceivePort();
  out.send(commands.sendPort);
  // This isolate outlives the main one when Android closes the screen but keeps
  // the process. Without this, every reopening would leave a model in memory.
  Isolate(parent).addOnExitListener(commands.sendPort);
  commands.listen((message) {
    if (message == null) {
      unload();
      return commands.close();
    }
    final (id, command) = message as (int, Object);
    try {
      Object? value;
      switch (command) {
        case final VoiceModelPaths paths:
          load(paths);
        case (final VoiceModelPaths paths, final TransferableTypedData audio):
          final pcm = audio.materialize().asInt16List();
          try {
            value = load(paths).transcribe(pcm);
          } finally {
            pcm.fillRange(0, pcm.length, 0);
          }
        case _unload:
          unload();
      }
      out.send((id, value, null));
    } catch (e) {
      out.send((id, null, '$e'));
    }
  });
}
