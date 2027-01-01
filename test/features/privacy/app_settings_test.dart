import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ovolo/features/privacy/app_settings.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('asks Android to open the app settings', () async {
    const channel = MethodChannel('com.hci77.ovolo/settings');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final methods = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      methods.add(call.method);
      return null;
    });

    await openAppSettings();

    expect(methods, ['openAppSettings']);
  });
}
