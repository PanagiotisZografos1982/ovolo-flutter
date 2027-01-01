import 'package:flutter/services.dart';

const _channel = MethodChannel('com.hci77.ovolo/settings');

/// Opens Ovolo's page in the device settings, where its permissions are.
///
/// Throws a [PlatformException] when the page cannot open.
Future<void> openAppSettings() =>
    _channel.invokeMethod<void>('openAppSettings');
