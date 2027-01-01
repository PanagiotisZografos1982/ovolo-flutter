import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:ovolo/features/contextual_notifications/domain/notification_candidate.dart';
import 'package:ovolo/features/contextual_notifications/domain/notification_dispatch_outcome.dart';
import 'package:ovolo/features/contextual_notifications/domain/notification_message.dart';
import 'package:ovolo/features/contextual_notifications/policy/notification_dispatch_contract.dart';

void main() {
  final candidate = NotificationCandidate(
    ruleId: 'rule-1',
    trigger: ContextualNotificationTrigger.entered,
    occurredAt: DateTime.utc(2027, 1, 1, 12),
  );
  final message = NotificationMessage(
    title: 'Μια στιγμή πριν από την αγορά',
    body: 'Σκέψου αν η επόμενη αγορά σου ταιριάζει στους οικονομικούς σου στόχους.',
    trigger: ContextualNotificationTrigger.entered,
  );

  group('NotificationDispatchRequest & NotificationDispatchHandle', () {
    test('constructs with valid positive 32-bit notification IDs', () async {
      final completer = Completer<NotificationPlatformDispatchOutcome>();
      final request = NotificationDispatchRequest(
        notificationId: 77000,
        candidate: candidate,
        message: message,
      );
      final handle = NotificationDispatchHandle(
        notificationId: 77000,
        completion: completer.future,
      );

      expect(request.notificationId, 77000);
      expect(request.candidate, candidate);
      expect(request.message, message);
      expect(handle.notificationId, 77000);

      completer.complete(NotificationPlatformDispatchOutcome.completed);
      expect(
        await handle.completion,
        NotificationPlatformDispatchOutcome.completed,
      );
    });

    test('rejects invalid notificationId boundaries', () {
      for (final invalidId in [
        0,
        -1,
        NotificationDispatchRecord.maxAndroidNotificationId + 1,
      ]) {
        expect(
          () => NotificationDispatchRequest(
            notificationId: invalidId,
            candidate: candidate,
            message: message,
          ),
          throwsA(
            isA<ArgumentError>().having((e) => e.name, 'name', 'notificationId'),
          ),
        );
        expect(
          () => NotificationDispatchHandle(
            notificationId: invalidId,
            completion: Future<NotificationPlatformDispatchOutcome>.value(
              NotificationPlatformDispatchOutcome.failed,
            ),
          ),
          throwsA(
            isA<ArgumentError>().having((e) => e.name, 'name', 'notificationId'),
          ),
        );
      }
    });
  });
}
