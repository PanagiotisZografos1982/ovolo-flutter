import 'package:flutter/services.dart';

const _channel = MethodChannel('com.hci77.ovolo/files');

/// Lets the user choose where to save [csv], with [name] as the first choice.
///
/// Returns false when the user cancels. Throws a [PlatformException] when the
/// file could not be written.
Future<bool> saveCsvFile({required String name, required String csv}) async {
  final saved = await _channel.invokeMethod<bool>('saveText', {
    'name': name,
    'mimeType': 'text/csv',
    'text': csv,
  });
  return saved ?? false;
}
