import 'voice_recorder.dart';

typedef VoiceModelPaths = ({String model, String vad});

/// Makes the models that are bundled with the Android app available as files.
///
/// The recognizer reads files, not app assets. The app copies each model once to
/// storage that is excluded from backups and checks it against its pinned hash.
final class VoiceModelStore {
  VoiceModelStore();

  static const model = (
    name: 'el.tzf',
    sha256: '1812d4438bf59356ffc03658f2a6889b59a7dec00269f3735a0c7465e55c5c6a',
  );
  static const vad = (
    name: 'silero_vad.onnx',
    sha256: 'f6f4407b41e05e277e7f5cfd9b9ae957b1dfe763c6076a934734c0b448e09b31',
  );

  Future<VoiceModelPaths>? _paths;

  /// Checks the files once per app start. A failure is tried again next time.
  Future<VoiceModelPaths> prepare() =>
      _paths ??= _prepare().onError<Object>((error, stackTrace) {
        _paths = null;
        Error.throwWithStackTrace(error, stackTrace);
      });

  Future<VoiceModelPaths> _prepare() async =>
      (model: await _file(model), vad: await _file(vad));

  Future<String> _file(({String name, String sha256}) file) async =>
      (await AndroidVoiceRecorder.channel.invokeMethod<String>('prepareModel', {
        'name': file.name,
        'sha256': file.sha256,
      }))!;
}
