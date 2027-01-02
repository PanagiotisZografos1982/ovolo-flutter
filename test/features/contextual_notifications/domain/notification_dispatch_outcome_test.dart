import 'package:flutter_test/flutter_test.dart';
import 'package:ovolo/features/contextual_notifications/domain/notification_candidate.dart';
import 'package:ovolo/features/contextual_notifications/domain/notification_dispatch_outcome.dart';
import 'package:ovolo/features/contextual_notifications/domain/notification_eligibility.dart';

void main() {
  final candidate = NotificationCandidate(
    ruleId: 'private-rule-id',
    trigger: ContextualNotificationTrigger.entered,
    occurredAt: DateTime.utc(2027, 1, 1, 14),
  );

  group('NotificationDispatchRecord', () {
    test('suppressed record consumes no budget and has no notification ID', () {
      final record = NotificationDispatchRecord.suppressed(
        reason: NotificationSuppressionReason.globalCooldownActive,
        recordedAt: Duration.zero,
        candidate: candidate,
      );

      expect(record.status, NotificationDispatchStatus.suppressed);
      expect(record.budgetConsumed, isFalse);
      expect(record.notificationId, isNull);
      expect(
        record.suppressionReason,
        NotificationSuppressionReason.globalCooldownActive,
      );
      expect(record.candidate, candidate);
    });

    test('distinguishes initiated, completed, failed, and uncertain attempts', () {
      final initiated = NotificationDispatchRecord.initiated(
        candidate: candidate,
        notificationId: 77000,
        recordedAt: const Duration(seconds: 1),
      );
      final completed = NotificationDispatchRecord.platformCallCompleted(
        candidate: candidate,
        notificationId: 77000,
        recordedAt: const Duration(seconds: 2),
      );
      final failed = NotificationDispatchRecord.platformCallFailed(
        candidate: candidate,
        notificationId: 77001,
        recordedAt: const Duration(seconds: 3),
      );
      final uncertain = NotificationDispatchRecord.platformCallUncertain(
        candidate: candidate,
        notificationId: 77002,
        recordedAt: const Duration(seconds: 4),
      );

      for (final attempt in [initiated, completed, failed, uncertain]) {
        expect(attempt.budgetConsumed, isTrue);
        expect(attempt.suppressionReason, isNull);
        expect(attempt.candidate, candidate);
        expect(attempt.notificationId, isNotNull);
        expect(attempt.toString(), isNot(contains('private-rule-id')));
      }

      expect(initiated.status, NotificationDispatchStatus.initiated);
      expect(completed.status, NotificationDispatchStatus.platformCallCompleted);
      expect(failed.status, NotificationDispatchStatus.platformCallFailed);
      expect(uncertain.status, NotificationDispatchStatus.platformCallUncertain);
    });

    test('validates recordedAt and 32-bit positive notificationId boundaries', () {
      expect(
        () => NotificationDispatchRecord.suppressed(
          reason: NotificationSuppressionReason.consentDisabled,
          recordedAt: const Duration(microseconds: -1),
        ),
        throwsA(isA<ArgumentError>().having((e) => e.name, 'name', 'recordedAt')),
      );

      // Valid min and max 32-bit signed positive IDs.
      expect(
        NotificationDispatchRecord.initiated(
          candidate: candidate,
          notificationId: 1,
          recordedAt: Duration.zero,
        ).notificationId,
        1,
      );
      expect(
        NotificationDispatchRecord.initiated(
          candidate: candidate,
          notificationId: NotificationDispatchRecord.maxAndroidNotificationId,
          recordedAt: Duration.zero,
        ).notificationId,
        0x7fffffff,
      );

      for (final invalidId in [0, -1, 0x80000000]) {
        expect(
          () => NotificationDispatchRecord.initiated(
            candidate: candidate,
            notificationId: invalidId,
            recordedAt: Duration.zero,
          ),
          throwsA(
            isA<ArgumentError>().having((e) => e.name, 'name', 'notificationId'),
          ),
        );
      }
    });

    test('supports value equality and hashCode', () {
      final a = NotificationDispatchRecord.platformCallFailed(
        candidate: candidate,
        notificationId: 77005,
        recordedAt: const Duration(seconds: 9),
      );
      final b = NotificationDispatchRecord.platformCallFailed(
        candidate: candidate,
        notificationId: 77005,
        recordedAt: const Duration(seconds: 9),
      );
      expect(a, equals(b));
      expect(a.hashCode, equals(b.hashCode));
    });
  });
}
