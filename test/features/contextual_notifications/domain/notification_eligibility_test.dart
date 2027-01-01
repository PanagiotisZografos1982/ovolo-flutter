import 'package:flutter_test/flutter_test.dart';
import 'package:ovolo/features/contextual_notifications/domain/notification_candidate.dart';
import 'package:ovolo/features/contextual_notifications/domain/notification_eligibility.dart';

void main() {
  final sampleCandidate = NotificationCandidate(
    ruleId: 'rule-1',
    trigger: ContextualNotificationTrigger.entered,
    occurredAt: DateTime.utc(2027, 1, 1, 12),
  );

  group('NotificationEligibilityDecision', () {
    test('accepts zero and positive monotonic timestamps and retryAfter', () {
      final eligible = NotificationEligible(
        candidate: sampleCandidate,
        evaluatedAt: Duration.zero,
      );
      expect(eligible.evaluatedAt, Duration.zero);
      expect(eligible.candidate, sampleCandidate);

      final suppressed = NotificationSuppressed(
        reason: NotificationSuppressionReason.globalCooldownActive,
        evaluatedAt: const Duration(seconds: 10),
        candidate: sampleCandidate,
        retryAfter: Duration.zero,
      );
      expect(suppressed.reason, NotificationSuppressionReason.globalCooldownActive);
      expect(suppressed.retryAfter, Duration.zero);
    });

    test('rejects negative evaluatedAt and negative retryAfter', () {
      expect(
        () => NotificationEligible(
          candidate: sampleCandidate,
          evaluatedAt: const Duration(microseconds: -1),
        ),
        throwsA(isA<ArgumentError>().having((e) => e.name, 'name', 'evaluatedAt')),
      );
      expect(
        () => NotificationSuppressed(
          reason: NotificationSuppressionReason.consentDisabled,
          evaluatedAt: const Duration(microseconds: -1),
        ),
        throwsA(isA<ArgumentError>().having((e) => e.name, 'name', 'evaluatedAt')),
      );
      expect(
        () => NotificationSuppressed(
          reason: NotificationSuppressionReason.ruleCooldownActive,
          evaluatedAt: const Duration(seconds: 5),
          retryAfter: const Duration(microseconds: -1),
        ),
        throwsA(isA<ArgumentError>().having((e) => e.name, 'name', 'retryAfter')),
      );
    });

    test('supports equality across eligible and suppressed decisions', () {
      final s1 = NotificationSuppressed(
        reason: NotificationSuppressionReason.rollingLimitReached,
        evaluatedAt: const Duration(minutes: 2),
        candidate: sampleCandidate,
        retryAfter: const Duration(minutes: 15),
      );
      final s2 = NotificationSuppressed(
        reason: NotificationSuppressionReason.rollingLimitReached,
        evaluatedAt: const Duration(minutes: 2),
        candidate: sampleCandidate,
        retryAfter: const Duration(minutes: 15),
      );
      expect(s1, equals(s2));
      expect(s1.hashCode, equals(s2.hashCode));
    });
  });

  group('NotificationBatchDecision', () {
    test('copies suppressions defensively into an unmodifiable list', () {
      final source = <NotificationSuppressed>[
        NotificationSuppressed(
          reason: NotificationSuppressionReason.ruleCooldownActive,
          evaluatedAt: const Duration(seconds: 30),
          candidate: sampleCandidate,
        ),
      ];
      final selected = NotificationEligible(
        candidate: NotificationCandidate(
          ruleId: 'rule-2',
          trigger: ContextualNotificationTrigger.entered,
          occurredAt: DateTime.utc(2027, 1, 1, 12),
        ),
        evaluatedAt: const Duration(seconds: 30),
      );

      final decision = NotificationBatchDecision(
        selected: selected,
        suppressions: source,
      );

      source.clear();
      expect(decision.hasSelection, isTrue);
      expect(decision.selected, selected);
      expect(decision.suppressions, hasLength(1));
      expect(
        () => decision.suppressions.add(
          NotificationSuppressed(
            reason: NotificationSuppressionReason.batchLimitReached,
            evaluatedAt: const Duration(seconds: 30),
          ),
        ),
        throwsUnsupportedError,
      );
    });

    test('represents empty or batch-suppressed outcomes cleanly', () {
      final empty = NotificationBatchDecision();
      expect(empty.hasSelection, isFalse);
      expect(empty.selected, isNull);
      expect(empty.suppressions, isEmpty);

      final batchBlocked = NotificationBatchDecision(
        suppressions: [
          NotificationSuppressed(
            reason: NotificationSuppressionReason.appNotInForeground,
            evaluatedAt: const Duration(seconds: 5),
          ),
        ],
      );
      expect(batchBlocked.hasSelection, isFalse);
      expect(batchBlocked.suppressions.single.candidate, isNull);
    });
  });
}
