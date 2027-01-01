import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ovolo/features/privacy/csv_file_saver.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('com.hci77.ovolo/files');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  Future<bool> save() => saveCsvFile(name: 'ovolo.csv', csv: 'Καφές;5,70');

  test('sends the name, type and text to Android', () async {
    final calls = <MethodCall>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return true;
    });

    expect(await save(), isTrue);
    expect(calls.single.method, 'saveText');
    expect(calls.single.arguments, {
      'name': 'ovolo.csv',
      'mimeType': 'text/csv',
      'text': 'Καφές;5,70',
    });
  });

  test('returns false when the user cancels', () async {
    messenger.setMockMethodCallHandler(channel, (_) async => false);

    expect(await save(), isFalse);
  });

  test('passes on a failed write', () {
    messenger.setMockMethodCallHandler(
      channel,
      (_) async => throw PlatformException(code: 'failed'),
    );

    expect(save(), throwsA(isA<PlatformException>()));
  });
}
