import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ovolo/features/contextual_notifications/services/android_notification_platform.dart';
import 'package:ovolo/features/contextual_notifications/services/notification_channel_config.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('dexterous.com/flutter/local_notifications');

  late List<MethodCall> recordedCalls;
  late FlutterLocalNotificationsAndroidPlatform platform;

  setUp(() {
    recordedCalls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          recordedCalls.add(call);
          switch (call.method) {
            case 'initialize':
              return true;
            case 'createNotificationChannel':
              return null;
            case 'areNotificationsEnabled':
              return true;
            case 'requestNotificationsPermission':
              return true;
            case 'openAppNotificationSettings':
              return true;
            case 'getNotificationChannels':
              return <Map<String, Object?>>[
                <String, Object?>{
                  'id': ContextualNotificationChannelConfig.defaultChannelId,
                  'name':
                      ContextualNotificationChannelConfig.defaultChannelName,
                  'description': ContextualNotificationChannelConfig
                      .defaultChannelDescription,
                  'groupId': null,
                  'showBadge': false,
                  'importance': Importance.low.value,
                  'bypassDnd': false,
                  'playSound': false,
                  'sound': null,
                  'enableLights': false,
                  'enableVibration': false,
                  'vibrationPattern': null,
                  'ledColor': 0,
                  'audioAttributesUsage':
                      AudioAttributesUsage.notification.value,
                },
                <String, Object?>{
                  'id': 'blocked_channel',
                  'name': 'Blocked',
                  'description': 'Blocked',
                  'groupId': null,
                  'showBadge': false,
                  'importance': Importance.none.value,
                  'bypassDnd': false,
                  'playSound': false,
                  'sound': null,
                  'enableLights': false,
                  'enableVibration': false,
                  'vibrationPattern': null,
                  'ledColor': 0,
                  'audioAttributesUsage':
                      AudioAttributesUsage.notification.value,
                },
              ];
            case 'show':
              return null;
            default:
              return null;
          }
        });
    platform = FlutterLocalNotificationsAndroidPlatform(
      androidPlugin: AndroidFlutterLocalNotificationsPlugin(),
    );
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test('initialize and createNotificationChannel send approved non-intrusive config', () async {
    final config = ContextualNotificationChannelConfig();
    final initialized = await platform.initialize(
      defaultIconResourceName: config.smallIconResourceName,
    );
    expect(initialized, isTrue);

    await platform.createNotificationChannel(config);

    expect(recordedCalls.map((c) => c.method), [
      'initialize',
      'createNotificationChannel',
    ]);
    final initArgs = recordedCalls[0].arguments as Map<dynamic, dynamic>;
    expect(initArgs['defaultIcon'], 'ic_stat_ovolo_reminder');
    expect(initArgs.containsKey('dispatcher_handle'), isFalse);
    expect(initArgs.containsKey('callback_handle'), isFalse);

    final channelArgs = recordedCalls[1].arguments as Map<dynamic, dynamic>;
    expect(channelArgs['id'], 'ovolo_contextual_reminders');
    expect(channelArgs['name'], 'Ειδοποιήσεις συνειδητών αγορών');
    expect(
      channelArgs['description'],
      'Ήπιες τοπικές υπενθυμίσεις για συνειδητές αγορές όταν χρησιμοποιείς το Ovolo.',
    );
    expect(channelArgs['importance'], Importance.low.value);
    expect(channelArgs['playSound'], isFalse);
    expect(channelArgs['enableVibration'], isFalse);
    expect(channelArgs['enableLights'], isFalse);
    expect(channelArgs['showBadge'], isFalse);
  });

  test('getNotificationChannels maps Importance.none to isBlocked=true', () async {
    final channels = await platform.getNotificationChannels();

    expect(channels, isNotNull);
    expect(channels, hasLength(2));
    expect(channels![0].id, 'ovolo_contextual_reminders');
    expect(channels[0].isBlocked, isFalse);
    expect(channels[1].id, 'blocked_channel');
    expect(channels[1].isBlocked, isTrue);
  });

  test('showNotification initiates MethodChannel show synchronously with approved details', () async {
    final config = ContextualNotificationChannelConfig();
    var sawShowSynchronously = false;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          recordedCalls.add(call);
          if (call.method == 'show') {
            sawShowSynchronously = true;
          }
          return null;
        });

    // Do NOT await before asserting synchronous dispatch!
    final future = platform.showNotification(
      id: 77000,
      title: 'Μια στιγμή πριν από την αγορά',
      body: 'Σκέψου αν η επόμενη αγορά σου ταιριάζει στους οικονομικούς σου στόχους.',
      channelConfig: config,
    );

    expect(sawShowSynchronously, isTrue);
    await future;

    final showCall = recordedCalls.single;
    expect(showCall.method, 'show');
    final args = showCall.arguments as Map<dynamic, dynamic>;
    expect(args['id'], 77000);
    expect(args['title'], 'Μια στιγμή πριν από την αγορά');
    expect(args['payload'], '');

    final specifics = args['platformSpecifics'] as Map<dynamic, dynamic>;
    expect(specifics['icon'], 'ic_stat_ovolo_reminder');
    expect(specifics['channelId'], 'ovolo_contextual_reminders');
    expect(specifics['importance'], Importance.low.value);
    expect(specifics['priority'], Priority.low.value);
    expect(specifics['playSound'], isFalse);
    expect(specifics['enableVibration'], isFalse);
    expect(specifics['enableLights'], isFalse);
    expect(specifics['channelShowBadge'], isFalse);
    expect(specifics['silent'], isTrue);
    expect(specifics['visibility'], NotificationVisibility.private.index);
    expect(specifics['autoCancel'], isTrue);
    expect(
      specifics['channelAction'],
      AndroidNotificationChannelAction.createIfNotExists.index,
    );
  });

  test('delegates permission, enabled check, and settings calls cleanly', () async {
    expect(await platform.areNotificationsEnabled(), isTrue);
    expect(await platform.requestNotificationsPermission(), isTrue);
    expect(await platform.openAppNotificationSettings(), isTrue);
    expect(recordedCalls.map((c) => c.method), [
      'areNotificationsEnabled',
      'requestNotificationsPermission',
      'openAppNotificationSettings',
    ]);
  });
}
