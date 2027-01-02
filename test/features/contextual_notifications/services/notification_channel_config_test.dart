import 'package:flutter_test/flutter_test.dart';
import 'package:ovolo/features/contextual_notifications/domain/notification_dispatch_outcome.dart';
import 'package:ovolo/features/contextual_notifications/services/notification_channel_config.dart';

void main() {
  group('ContextualNotificationChannelConfig', () {
    test('uses approved A7.2 / A7.6 defaults', () {
      final config = ContextualNotificationChannelConfig();

      expect(config.channelId, 'ovolo_contextual_reminders');
      expect(config.channelName, 'Ειδοποιήσεις συνειδητών αγορών');
      expect(
        config.channelDescription,
        'Ήπιες τοπικές υπενθυμίσεις για συνειδητές αγορές όταν χρησιμοποιείς το Ovolo.',
      );
      expect(config.smallIconResourceName, 'ic_stat_ovolo_reminder');
      expect(config.minNotificationId, 77000);
      expect(config.maxNotificationId, 77999);
      expect(config.playSound, isFalse);
      expect(config.enableVibration, isFalse);
      expect(config.enableLights, isFalse);
      expect(config.showBadge, isFalse);
      expect(config.autoCancel, isTrue);
    });

    test('rejects blank strings and invalid ID ranges with sanitized errors', () {
      expect(
        () => ContextualNotificationChannelConfig(channelId: '   '),
        throwsA(isA<ArgumentError>().having((e) => e.name, 'name', 'channelId')),
      );
      expect(
        () => ContextualNotificationChannelConfig(channelName: ''),
        throwsA(
          isA<ArgumentError>().having((e) => e.name, 'name', 'channelName'),
        ),
      );
      expect(
        () => ContextualNotificationChannelConfig(channelDescription: ' '),
        throwsA(
          isA<ArgumentError>()
              .having((e) => e.name, 'name', 'channelDescription'),
        ),
      );
      expect(
        () => ContextualNotificationChannelConfig(smallIconResourceName: ''),
        throwsA(
          isA<ArgumentError>()
              .having((e) => e.name, 'name', 'smallIconResourceName'),
        ),
      );
      expect(
        () => ContextualNotificationChannelConfig(minNotificationId: 0),
        throwsA(
          isA<ArgumentError>()
              .having((e) => e.name, 'name', 'minNotificationId'),
        ),
      );
      expect(
        () => ContextualNotificationChannelConfig(
          minNotificationId: 77010,
          maxNotificationId: 77009,
        ),
        throwsA(
          isA<ArgumentError>()
              .having((e) => e.name, 'name', 'maxNotificationId'),
        ),
      );
      expect(
        () => ContextualNotificationChannelConfig(
          maxNotificationId:
              NotificationDispatchRecord.maxAndroidNotificationId + 1,
        ),
        throwsA(
          isA<ArgumentError>()
              .having((e) => e.name, 'name', 'maxNotificationId'),
        ),
      );
    });
  });

  group('NotificationIdAllocator', () {
    test('allocates sequentially within 77000..77999 and wraps deterministically', () {
      final allocator = NotificationIdAllocator.fromConfig(
        ContextualNotificationChannelConfig(),
      );

      expect(allocator.nextId(), 77000);
      expect(allocator.nextId(), 77001);

      final smallRange = NotificationIdAllocator(minId: 77998, maxId: 77999);
      expect(smallRange.nextId(), 77998);
      expect(smallRange.nextId(), 77999);
      expect(smallRange.nextId(), 77998);
    });

    test('rejects invalid bounds', () {
      expect(
        () => NotificationIdAllocator(minId: 0, maxId: 10),
        throwsA(isA<ArgumentError>().having((e) => e.name, 'name', 'minId')),
      );
      expect(
        () => NotificationIdAllocator(minId: 10, maxId: 9),
        throwsA(isA<ArgumentError>().having((e) => e.name, 'name', 'maxId')),
      );
    });
  });
}
