import 'package:flutter_test/flutter_test.dart';
import 'package:ovolo/core/models/expense_category.dart';
import 'package:ovolo/features/contextual_notifications/domain/notification_capability.dart';
import 'package:ovolo/features/contextual_notifications/domain/notification_candidate.dart';
import 'package:ovolo/features/contextual_notifications/domain/notification_dispatch_outcome.dart';
import 'package:ovolo/features/contextual_notifications/domain/notification_eligibility.dart';
import 'package:ovolo/features/contextual_notifications/domain/notification_policy.dart';
import 'package:ovolo/features/contextual_notifications/policy/notification_dispatch_contract.dart';
import 'package:ovolo/features/contextual_notifications/policy/notification_eligibility_engine.dart';
import 'package:ovolo/features/geofencing/domain/geofence_event.dart';

void main() {
  final wall = DateTime.utc(2027, 1, 1, 12, 0);

  NotificationCandidate makeCandidate(
    String ruleId, {
    ContextualNotificationTrigger trigger =
        ContextualNotificationTrigger.entered,
    String? categoryId,
  }) => NotificationCandidate(
    ruleId: ruleId,
    trigger: trigger,
    occurredAt: wall,
    categoryId: categoryId,
  );

  NotificationEvaluationContext readyContext({
    required Duration checkedAt,
    bool isConsentEnabled = true,
    bool isAppInForeground = true,
    bool isMonitoringSessionActive = true,
    int? monitoringSessionRevision = 1,
    bool isRuleAuthorityAvailable = true,
    Iterable<String>? authoritativeEnabledRuleIds,
    NotificationCapabilitySnapshot? capability,
    bool isOwnerDisposed = false,
    bool isDispatchInFlight = false,
  }) => NotificationEvaluationContext(
    isOwnerDisposed: isOwnerDisposed,
    isConsentEnabled: isConsentEnabled,
    isAppInForeground: isAppInForeground,
    isMonitoringSessionActive: isMonitoringSessionActive,
    monitoringSessionRevision: monitoringSessionRevision,
    isRuleAuthorityAvailable: isRuleAuthorityAvailable,
    authoritativeEnabledRuleIds: authoritativeEnabledRuleIds,
    capability:
        capability ??
        NotificationCapabilitySnapshot(
          status: NotificationCapabilityStatus.ready,
          checkedAt: checkedAt,
        ),
    isDispatchInFlight: isDispatchInFlight,
  );

  group('Preconditions and capability freshness', () {
    test('suppresses batch without consuming budget when preconditions fail', () {
      var now = const Duration(seconds: 10);
      final engine = NotificationEligibilityEngine(monotonicClock: () => now);
      final candidates = [makeCandidate('rule-1')];

      final cases = <(String, NotificationEvaluationContext, NotificationSuppressionReason)>[
        (
          'owner disposed',
          readyContext(checkedAt: now, isOwnerDisposed: true),
          NotificationSuppressionReason.ownerDisposed,
        ),
        (
          'consent disabled',
          readyContext(checkedAt: now, isConsentEnabled: false),
          NotificationSuppressionReason.consentDisabled,
        ),
        (
          'app not in foreground',
          readyContext(checkedAt: now, isAppInForeground: false),
          NotificationSuppressionReason.appNotInForeground,
        ),
        (
          'monitoring session inactive',
          readyContext(checkedAt: now, isMonitoringSessionActive: false),
          NotificationSuppressionReason.monitoringSessionInactive,
        ),
        (
          'monitoring session revision zero',
          readyContext(checkedAt: now, monitoringSessionRevision: 0),
          NotificationSuppressionReason.monitoringSessionInactive,
        ),
        (
          'rule authority unavailable',
          readyContext(checkedAt: now, isRuleAuthorityAvailable: false),
          NotificationSuppressionReason.ruleAuthorityUnavailable,
        ),
        (
          'capability unknown',
          readyContext(
            checkedAt: now,
            capability: const NotificationCapabilitySnapshot.unknown(),
          ),
          NotificationSuppressionReason.capabilityUnavailable,
        ),
        (
          'capability channel blocked',
          readyContext(
            checkedAt: now,
            capability: NotificationCapabilitySnapshot(
              status: NotificationCapabilityStatus.channelBlocked,
              checkedAt: now,
            ),
          ),
          NotificationSuppressionReason.capabilityUnavailable,
        ),
        (
          'external dispatch in flight',
          readyContext(checkedAt: now, isDispatchInFlight: true),
          NotificationSuppressionReason.dispatchInFlight,
        ),
      ];

      for (final (label, context, expectedReason) in cases) {
        final outcome = engine.evaluateAndReserve(
          candidates: candidates,
          context: context,
        );
        expect(outcome.hasReservation, isFalse, reason: label);
        expect(outcome.decision.hasSelection, isFalse, reason: label);
        expect(
          outcome.decision.suppressions.single.reason,
          expectedReason,
          reason: label,
        );
      }

      expect(engine.lastAttemptAt, isNull);
      expect(engine.trackedRuleCount, 0);
      expect(engine.trackedRollingAttemptCount, 0);
    });

    test('enforces exact capability freshness boundary (60s inclusive, 60s+1us stale)', () {
      var now = const Duration(seconds: 100);
      final engine = NotificationEligibilityEngine(monotonicClock: () => now);
      final snapshot = NotificationCapabilitySnapshot(
        status: NotificationCapabilityStatus.ready,
        checkedAt: const Duration(seconds: 40),
      );

      // Age = 60s exact -> ready
      final atBoundary = engine.evaluateAndReserve(
        candidates: [makeCandidate('rule-1')],
        context: readyContext(checkedAt: now, capability: snapshot),
      );
      expect(atBoundary.hasReservation, isTrue);
      engine.settleReservation(
        reservation: atBoundary.reservation!,
        outcome: NotificationPlatformDispatchOutcome.completed,
        notificationId: 77000,
      );

      // Advance past global cooldown; snapshot checked at 400s, now = 460s+1us -> stale
      now = const Duration(seconds: 460, microseconds: 1);
      final staleSnapshot = NotificationCapabilitySnapshot(
        status: NotificationCapabilityStatus.ready,
        checkedAt: const Duration(seconds: 400),
      );
      final staleOutcome = engine.evaluateAndReserve(
        candidates: [makeCandidate('rule-2')],
        context: readyContext(checkedAt: now, capability: staleSnapshot),
      );
      expect(staleOutcome.hasReservation, isFalse);
      expect(
        staleOutcome.decision.suppressions.single.reason,
        NotificationSuppressionReason.capabilityUnavailable,
      );
    });
  });

  group('Exact cooldown and rolling-window boundaries', () {
    test('enforces exact 5-minute global cooldown half-open boundary', () {
      var now = const Duration(minutes: 10);
      final engine = NotificationEligibilityEngine(monotonicClock: () => now);

      final first = engine.evaluateAndReserve(
        candidates: [makeCandidate('rule-1')],
        context: readyContext(checkedAt: now),
      );
      expect(first.hasReservation, isTrue);
      engine.settleReservation(
        reservation: first.reservation!,
        outcome: NotificationPlatformDispatchOutcome.completed,
        notificationId: 77000,
      );

      // 1 microsecond before 5 minutes -> suppressed
      now = const Duration(minutes: 15) - const Duration(microseconds: 1);
      final tooEarly = engine.evaluateAndReserve(
        candidates: [makeCandidate('rule-2')],
        context: readyContext(checkedAt: now),
      );
      expect(tooEarly.hasReservation, isFalse);
      expect(
        tooEarly.decision.suppressions.single.reason,
        NotificationSuppressionReason.globalCooldownActive,
      );
      expect(
        tooEarly.decision.suppressions.single.retryAfter,
        const Duration(microseconds: 1),
      );

      // Exact 5 minutes -> eligible
      now = const Duration(minutes: 15);
      final exactBoundary = engine.evaluateAndReserve(
        candidates: [makeCandidate('rule-2')],
        context: readyContext(checkedAt: now),
      );
      expect(exactBoundary.hasReservation, isTrue);
      expect(exactBoundary.decision.selected!.candidate.ruleId, 'rule-2');
    });

    test('enforces exact 30-minute same-rule cooldown half-open boundary', () {
      var now = Duration.zero;
      final engine = NotificationEligibilityEngine(monotonicClock: () => now);

      final first = engine.evaluateAndReserve(
        candidates: [makeCandidate('rule-1')],
        context: readyContext(checkedAt: now),
      );
      expect(first.hasReservation, isTrue);
      engine.settleReservation(
        reservation: first.reservation!,
        outcome: NotificationPlatformDispatchOutcome.completed,
        notificationId: 77000,
      );

      // 1 microsecond before 30 minutes -> suppressed by ruleCooldownActive
      now = const Duration(minutes: 30) - const Duration(microseconds: 1);
      final tooEarly = engine.evaluateAndReserve(
        candidates: [makeCandidate('rule-1')],
        context: readyContext(checkedAt: now),
      );
      expect(tooEarly.hasReservation, isFalse);
      expect(
        tooEarly.decision.suppressions.single.reason,
        NotificationSuppressionReason.ruleCooldownActive,
      );
      expect(
        tooEarly.decision.suppressions.single.retryAfter,
        const Duration(microseconds: 1),
      );

      // Exact 30 minutes -> eligible again
      now = const Duration(minutes: 30);
      final exactBoundary = engine.evaluateAndReserve(
        candidates: [makeCandidate('rule-1')],
        context: readyContext(checkedAt: now),
      );
      expect(exactBoundary.hasReservation, isTrue);
      expect(exactBoundary.decision.selected!.candidate.ruleId, 'rule-1');
    });

    test('enforces exact 3-attempts per rolling 60-minute window boundary', () {
      var now = Duration.zero;
      final engine = NotificationEligibilityEngine(monotonicClock: () => now);

      // Attempt 1 at t = 0m, Attempt 2 at t = 5m, Attempt 3 at t = 10m
      for (var i = 0; i < 3; i++) {
        now = Duration(minutes: i * 5);
        final res = engine.evaluateAndReserve(
          candidates: [makeCandidate('rule-$i')],
          context: readyContext(checkedAt: now),
        );
        expect(res.hasReservation, isTrue);
        engine.settleReservation(
          reservation: res.reservation!,
          outcome: NotificationPlatformDispatchOutcome.completed,
          notificationId: 77000 + i,
        );
      }
      expect(engine.trackedRollingAttemptCount, 3);

      // At t = 12m (both global & rolling active) -> rollingLimitReached with 48m remaining
      now = const Duration(minutes: 12);
      final blockedEarly = engine.evaluateAndReserve(
        candidates: [makeCandidate('rule-3')],
        context: readyContext(checkedAt: now),
      );
      expect(blockedEarly.hasReservation, isFalse);
      expect(
        blockedEarly.decision.suppressions.single.reason,
        NotificationSuppressionReason.rollingLimitReached,
      );
      expect(
        blockedEarly.decision.suppressions.single.retryAfter,
        const Duration(minutes: 48),
      );

      // 1 microsecond before 60m -> still rollingLimitReached (retryAfter = 1us)
      now = const Duration(minutes: 60) - const Duration(microseconds: 1);
      final justBeforeExpiry = engine.evaluateAndReserve(
        candidates: [makeCandidate('rule-3')],
        context: readyContext(checkedAt: now),
      );
      expect(justBeforeExpiry.hasReservation, isFalse);
      expect(
        justBeforeExpiry.decision.suppressions.single.reason,
        NotificationSuppressionReason.rollingLimitReached,
      );
      expect(
        justBeforeExpiry.decision.suppressions.single.retryAfter,
        const Duration(microseconds: 1),
      );

      // Exact 60m -> attempt 1 expires, attempt 4 succeeds
      now = const Duration(minutes: 60);
      final fourth = engine.evaluateAndReserve(
        candidates: [makeCandidate('rule-3')],
        context: readyContext(checkedAt: now),
      );
      expect(fourth.hasReservation, isTrue);
      engine.settleReservation(
        reservation: fourth.reservation!,
        outcome: NotificationPlatformDispatchOutcome.completed,
        notificationId: 77003,
      );

      // At 65m - 1us -> attempt 2 (at 5m) has not expired yet -> rollingLimitReached
      now = const Duration(minutes: 65) - const Duration(microseconds: 1);
      final beforeSecondExpiry = engine.evaluateAndReserve(
        candidates: [makeCandidate('rule-4')],
        context: readyContext(checkedAt: now),
      );
      expect(beforeSecondExpiry.hasReservation, isFalse);
      expect(
        beforeSecondExpiry.decision.suppressions.single.reason,
        NotificationSuppressionReason.rollingLimitReached,
      );

      // Exact 65m -> attempt 2 expires and 5m global cooldown passed -> attempt 5 succeeds
      now = const Duration(minutes: 65);
      final fifth = engine.evaluateAndReserve(
        candidates: [makeCandidate('rule-4')],
        context: readyContext(checkedAt: now),
      );
      expect(fifth.hasReservation, isTrue);
      expect(engine.trackedRollingAttemptCount, 3);
    });
  });

  group('Candidate priority, batch limits, and rule-specific fallback', () {
    test('orders entered before dwelled then stable ruleId and selects at most one', () {
      var now = const Duration(seconds: 5);
      final engine = NotificationEligibilityEngine(monotonicClock: () => now);

      final outcome = engine.evaluateAndReserve(
        candidates: [
          makeCandidate('rule-a', trigger: ContextualNotificationTrigger.dwelled),
          makeCandidate('rule-b', trigger: ContextualNotificationTrigger.entered),
          makeCandidate('rule-a', trigger: ContextualNotificationTrigger.entered),
          makeCandidate('rule-c', trigger: ContextualNotificationTrigger.dwelled),
        ],
        context: readyContext(checkedAt: now),
      );

      expect(outcome.hasReservation, isTrue);
      expect(outcome.decision.selected!.candidate.ruleId, 'rule-a');
      expect(
        outcome.decision.selected!.candidate.trigger,
        ContextualNotificationTrigger.entered,
      );
      expect(outcome.decision.suppressions, hasLength(3));
      expect(
        outcome.decision.suppressions.every(
          (s) => s.reason == NotificationSuppressionReason.batchLimitReached,
        ),
        isTrue,
      );
      expect(
        outcome.decision.suppressions.map((s) => (s.candidate!.trigger, s.candidate!.ruleId)),
        [
          (ContextualNotificationTrigger.entered, 'rule-b'),
          (ContextualNotificationTrigger.dwelled, 'rule-a'),
          (ContextualNotificationTrigger.dwelled, 'rule-c'),
        ],
      );
    });

    test('considers next candidate when higher-priority candidate is rule-specifically suppressed', () {
      var now = Duration.zero;
      final engine = NotificationEligibilityEngine(monotonicClock: () => now);

      // Put rule-a on 30-minute cooldown
      final first = engine.evaluateAndReserve(
        candidates: [makeCandidate('rule-a')],
        context: readyContext(checkedAt: now),
      );
      engine.settleReservation(
        reservation: first.reservation!,
        outcome: NotificationPlatformDispatchOutcome.completed,
        notificationId: 77000,
      );

      // At t = 5m (global cooldown expired, rule-a still on 25m rule cooldown):
      // rule-b is disabled/absent from authoritativeEnabledRuleIds, rule-c is eligible!
      now = const Duration(minutes: 5);
      final second = engine.evaluateAndReserve(
        candidates: [
          makeCandidate('rule-a'),
          makeCandidate('rule-b'),
          makeCandidate('rule-c', trigger: ContextualNotificationTrigger.dwelled),
          makeCandidate('rule-d', trigger: ContextualNotificationTrigger.dwelled),
        ],
        context: readyContext(
          checkedAt: now,
          authoritativeEnabledRuleIds: {'rule-a', 'rule-c', 'rule-d'},
        ),
      );

      expect(second.hasReservation, isTrue);
      expect(second.decision.selected!.candidate.ruleId, 'rule-c');
      expect(
        second.decision.suppressions.map((s) => (s.candidate!.ruleId, s.reason)),
        [
          ('rule-a', NotificationSuppressionReason.ruleCooldownActive),
          ('rule-b', NotificationSuppressionReason.ruleAuthorityUnavailable),
          ('rule-d', NotificationSuppressionReason.batchLimitReached),
        ],
      );
    });
  });

  group('Budget reservation, failures, uncertainty, and single-flight locks', () {
    test('unsettled reservation blocks concurrent dispatch without duplicate reservation', () {
      var now = const Duration(minutes: 1);
      final engine = NotificationEligibilityEngine(monotonicClock: () => now);

      final first = engine.evaluateAndReserve(
        candidates: [makeCandidate('rule-1')],
        context: readyContext(checkedAt: now),
      );
      expect(first.hasReservation, isTrue);
      expect(engine.hasActiveReservation, isTrue);
      expect(engine.isReservationActive(first.reservation!), isTrue);

      // Even after cooldowns expire, unsettled reservation stays fail-closed!
      now = const Duration(hours: 2);
      final blocked = engine.evaluateAndReserve(
        candidates: [makeCandidate('rule-2')],
        context: readyContext(checkedAt: now),
      );
      expect(blocked.hasReservation, isFalse);
      expect(
        blocked.decision.suppressions.single.reason,
        NotificationSuppressionReason.dispatchInFlight,
      );
      expect(engine.trackedRuleCount, 0); // expired rule-1 pruned, rule-2 not reserved
      expect(engine.trackedRollingAttemptCount, 0);
    });

    test('failed and uncertain dispatch attempts consume budget permanently with no retries', () {
      var now = Duration.zero;
      final engine = NotificationEligibilityEngine(monotonicClock: () => now);

      // Attempt 1: failed
      final r1 = engine.evaluateAndReserve(
        candidates: [makeCandidate('rule-fail')],
        context: readyContext(checkedAt: now),
      );
      final rec1 = engine.settleReservation(
        reservation: r1.reservation!,
        outcome: NotificationPlatformDispatchOutcome.failed,
        notificationId: 77000,
      );
      expect(rec1!.status, NotificationDispatchStatus.platformCallFailed);
      expect(rec1.budgetConsumed, isTrue);
      expect(engine.hasActiveReservation, isFalse);

      // Immediately after failure -> globalCooldownActive (no retry!)
      now = const Duration(seconds: 10);
      final retryAttempt = engine.evaluateAndReserve(
        candidates: [makeCandidate('rule-fail')],
        context: readyContext(checkedAt: now),
      );
      expect(retryAttempt.hasReservation, isFalse);
      expect(
        retryAttempt.decision.suppressions.single.reason,
        NotificationSuppressionReason.globalCooldownActive,
      );

      // At 5m -> rule-fail still on same-rule cooldown; rule-uncertain succeeds then becomes uncertain
      now = const Duration(minutes: 5);
      final stillRuleBlocked = engine.evaluateAndReserve(
        candidates: [makeCandidate('rule-fail')],
        context: readyContext(checkedAt: now),
      );
      expect(
        stillRuleBlocked.decision.suppressions.single.reason,
        NotificationSuppressionReason.ruleCooldownActive,
      );

      final r2 = engine.evaluateAndReserve(
        candidates: [makeCandidate('rule-uncertain')],
        context: readyContext(checkedAt: now),
      );
      final rec2 = engine.settleReservation(
        reservation: r2.reservation!,
        outcome: NotificationPlatformDispatchOutcome.uncertain,
        notificationId: 77001,
      );
      expect(rec2!.status, NotificationDispatchStatus.platformCallUncertain);
      expect(rec2.budgetConsumed, isTrue);

      // Attempt 3 at 10m succeeds -> rolling count is now 3 (failed + uncertain + completed)
      now = const Duration(minutes: 10);
      final r3 = engine.evaluateAndReserve(
        candidates: [makeCandidate('rule-ok')],
        context: readyContext(checkedAt: now),
      );
      engine.settleReservation(
        reservation: r3.reservation!,
        outcome: NotificationPlatformDispatchOutcome.completed,
        notificationId: 77002,
      );

      // Attempt 4 at 15m -> blocked by rollingLimitReached (proving failed & uncertain consumed budget!)
      now = const Duration(minutes: 15);
      final r4 = engine.evaluateAndReserve(
        candidates: [makeCandidate('rule-fourth')],
        context: readyContext(checkedAt: now),
      );
      expect(r4.hasReservation, isFalse);
      expect(
        r4.decision.suppressions.single.reason,
        NotificationSuppressionReason.rollingLimitReached,
      );
    });

    test('ignores stale, duplicate, and foreign reservation settlements', () {
      var now = Duration.zero;
      final engineA = NotificationEligibilityEngine(monotonicClock: () => now);
      final engineB = NotificationEligibilityEngine(monotonicClock: () => now);

      final resA1 = engineA.evaluateAndReserve(
        candidates: [makeCandidate('rule-1')],
        context: readyContext(checkedAt: now),
      ).reservation!;
      final resB1 = engineB.evaluateAndReserve(
        candidates: [makeCandidate('rule-1')],
        context: readyContext(checkedAt: now),
      ).reservation!;

      // Foreign settlement on engineA ignored
      expect(
        engineA.settleReservation(
          reservation: resB1,
          outcome: NotificationPlatformDispatchOutcome.completed,
          notificationId: 77000,
        ),
        isNull,
      );
      expect(engineA.hasActiveReservation, isTrue);

      // Valid settlement succeeds once
      expect(
        engineA.settleReservation(
          reservation: resA1,
          outcome: NotificationPlatformDispatchOutcome.completed,
          notificationId: 77000,
        ),
        isNotNull,
      );
      // Duplicate settlement ignored
      expect(
        engineA.settleReservation(
          reservation: resA1,
          outcome: NotificationPlatformDispatchOutcome.failed,
          notificationId: 77000,
        ),
        isNull,
      );

      // Start resA2; stale resA1 must not unlock resA2
      now = const Duration(minutes: 5);
      final resA2 = engineA.evaluateAndReserve(
        candidates: [makeCandidate('rule-2')],
        context: readyContext(checkedAt: now),
      ).reservation!;
      expect(
        engineA.settleReservation(
          reservation: resA1,
          outcome: NotificationPlatformDispatchOutcome.completed,
          notificationId: 77000,
        ),
        isNull,
      );
      expect(engineA.isReservationActive(resA2), isTrue);
    });
  });

  group('Bounded rule-state tracking without evicting active cooldowns', () {
    test('never evicts active per-rule cooldowns when maxTrackedRules is exhausted', () {
      var now = Duration.zero;
      final engine = NotificationEligibilityEngine(
        policy: ContextualNotificationPolicy(
          globalCooldown: const Duration(seconds: 1),
          ruleCooldown: const Duration(minutes: 30),
          rollingWindow: const Duration(minutes: 60),
          maxAttemptsPerWindow: 200,
          maxTrackedRules: 2,
        ),
        monotonicClock: () => now,
      );

      // Fill both slots with active cooldowns
      final r1 = engine.evaluateAndReserve(
        candidates: [makeCandidate('rule-1')],
        context: readyContext(checkedAt: now),
      );
      engine.settleReservation(
        reservation: r1.reservation!,
        outcome: NotificationPlatformDispatchOutcome.completed,
        notificationId: 77000,
      );

      now = const Duration(seconds: 1);
      final r2 = engine.evaluateAndReserve(
        candidates: [makeCandidate('rule-2')],
        context: readyContext(checkedAt: now),
      );
      engine.settleReservation(
        reservation: r2.reservation!,
        outcome: NotificationPlatformDispatchOutcome.completed,
        notificationId: 77001,
      );
      expect(engine.trackedRuleCount, 2);

      // At t = 2s: new rule-3 must be suppressed rather than evicting rule-1 or rule-2
      now = const Duration(seconds: 2);
      final r3Blocked = engine.evaluateAndReserve(
        candidates: [makeCandidate('rule-3')],
        context: readyContext(checkedAt: now),
      );
      expect(r3Blocked.hasReservation, isFalse);
      expect(
        r3Blocked.decision.suppressions.single.reason,
        NotificationSuppressionReason.ruleCooldownActive,
      );
      expect(
        r3Blocked.decision.suppressions.single.retryAfter,
        const Duration(minutes: 30) - const Duration(seconds: 2),
      );
      expect(engine.trackedRuleCount, 2);

      // Verify rule-1's active cooldown was NOT evicted or bypassed
      now = const Duration(seconds: 3);
      final r1StillProtected = engine.evaluateAndReserve(
        candidates: [makeCandidate('rule-1')],
        context: readyContext(checkedAt: now),
      );
      expect(r1StillProtected.hasReservation, isFalse);
      expect(
        r1StillProtected.decision.suppressions.single.reason,
        NotificationSuppressionReason.ruleCooldownActive,
      );

      // At exact t = 30m0s: rule-1 expires and is safely purged, freeing 1 slot for rule-3
      now = const Duration(minutes: 30);
      final r3Admitted = engine.evaluateAndReserve(
        candidates: [makeCandidate('rule-3')],
        context: readyContext(checkedAt: now),
      );
      expect(r3Admitted.hasReservation, isTrue);
      expect(engine.trackedRuleCount, 2); // rule-2 (expires at 30m1s) + rule-3
      engine.settleReservation(
        reservation: r3Admitted.reservation!,
        outcome: NotificationPlatformDispatchOutcome.completed,
        notificationId: 77002,
      );

      // rule-2 is STILL active until 30m1s (never evicted!)
      now = const Duration(minutes: 30, milliseconds: 500);
      final r2StillActive = engine.evaluateAndReserve(
        candidates: [makeCandidate('rule-2')],
        context: readyContext(checkedAt: now),
      );
      expect(r2StillActive.hasReservation, isFalse);
    });

    test('default maxTrackedRules (128) remains strictly bounded over >128 rules', () {
      var now = Duration.zero;
      final engine = NotificationEligibilityEngine(
        policy: ContextualNotificationPolicy(
          globalCooldown: const Duration(seconds: 1),
          ruleCooldown: const Duration(minutes: 10),
          rollingWindow: const Duration(minutes: 60),
          maxAttemptsPerWindow: 500,
          maxTrackedRules: 128,
        ),
        monotonicClock: () => now,
      );

      // Fire 128 distinct rules within 128 seconds (all active simultaneously)
      for (var i = 0; i < 128; i++) {
        now = Duration(seconds: i);
        final res = engine.evaluateAndReserve(
          candidates: [makeCandidate('rule-$i')],
          context: readyContext(checkedAt: now),
        );
        expect(res.hasReservation, isTrue);
        engine.settleReservation(
          reservation: res.reservation!,
          outcome: NotificationPlatformDispatchOutcome.completed,
          notificationId: 77000 + i,
        );
      }
      expect(engine.trackedRuleCount, 128);

      // 129th rule while all 128 are active -> conservatively suppressed
      now = const Duration(seconds: 128);
      final blocked129 = engine.evaluateAndReserve(
        candidates: [makeCandidate('rule-128')],
        context: readyContext(checkedAt: now),
      );
      expect(blocked129.hasReservation, isFalse);
      expect(engine.trackedRuleCount, 128);

      // Advance past 10m so first batch expires -> all expired entries purged cleanly
      now = const Duration(minutes: 15);
      final afterExpiry = engine.evaluateAndReserve(
        candidates: [makeCandidate('rule-128')],
        context: readyContext(checkedAt: now),
      );
      expect(afterExpiry.hasReservation, isTrue);
      expect(engine.trackedRuleCount, 1);
    });
  });

  group('Clock regression, reentrancy, persistence scope, and raw GeofenceEvent handoff', () {
    test('fails closed on negative clock, throwing clock, and clock regression', () {
      var now = const Duration(seconds: -5);
      var shouldThrow = false;
      final engine = NotificationEligibilityEngine(
        monotonicClock: () {
          if (shouldThrow) {
            throw StateError('clock unavailable');
          }
          return now;
        },
      );

      final neg = engine.evaluateAndReserve(
        candidates: [makeCandidate('rule-1')],
        context: readyContext(checkedAt: Duration.zero),
      );
      expect(neg.hasReservation, isFalse);
      expect(
        neg.decision.suppressions.single.reason,
        NotificationSuppressionReason.clockRegression,
      );

      shouldThrow = true;
      final threw = engine.evaluateAndReserve(
        candidates: [makeCandidate('rule-1')],
        context: readyContext(checkedAt: Duration.zero),
      );
      expect(threw.hasReservation, isFalse);
      expect(
        threw.decision.suppressions.single.reason,
        NotificationSuppressionReason.clockRegression,
      );

      shouldThrow = false;
      now = const Duration(minutes: 10);
      final valid = engine.evaluateAndReserve(
        candidates: [makeCandidate('rule-1')],
        context: readyContext(checkedAt: now),
      );
      expect(valid.hasReservation, isTrue);
      engine.settleReservation(
        reservation: valid.reservation!,
        outcome: NotificationPlatformDispatchOutcome.completed,
        notificationId: 77000,
      );

      // Regress clock by 1 microsecond -> fail closed without mutating watermark
      now = const Duration(minutes: 10) - const Duration(microseconds: 1);
      final regressed = engine.evaluateAndReserve(
        candidates: [makeCandidate('rule-2')],
        context: readyContext(checkedAt: const Duration(minutes: 9)),
      );
      expect(regressed.hasReservation, isFalse);
      expect(
        regressed.decision.suppressions.single.reason,
        NotificationSuppressionReason.clockRegression,
      );
      expect(engine.lastObservedAt, const Duration(minutes: 10));

      // Return to 15m -> normal operation resumes, rule-1 still on 30m cooldown
      now = const Duration(minutes: 15);
      final afterRecovery = engine.evaluateAndReserve(
        candidates: [makeCandidate('rule-1')],
        context: readyContext(checkedAt: now),
      );
      expect(afterRecovery.hasReservation, isFalse);
      expect(
        afterRecovery.decision.suppressions.single.reason,
        NotificationSuppressionReason.ruleCooldownActive,
      );
    });

    test('blocks reentrant evaluation during candidate iteration or category resolution', () {
      var now = const Duration(seconds: 10);
      late NotificationEligibilityEngine engine;
      NotificationReservationOutcome? nestedOutcome;

      engine = NotificationEligibilityEngine(monotonicClock: () => now);

      Iterable<NotificationCandidate> reentrantCandidates() sync* {
        nestedOutcome = engine.evaluateAndReserve(
          candidates: [makeCandidate('rule-nested')],
          context: readyContext(checkedAt: now),
        );
        yield makeCandidate('rule-outer');
      }

      final outerOutcome = engine.evaluateAndReserve(
        candidates: reentrantCandidates(),
        context: readyContext(checkedAt: now),
      );

      expect(nestedOutcome, isNotNull);
      expect(nestedOutcome!.hasReservation, isFalse);
      expect(
        nestedOutcome!.decision.suppressions.single.reason,
        NotificationSuppressionReason.dispatchInFlight,
      );
      expect(outerOutcome.hasReservation, isTrue);
      expect(outerOutcome.decision.selected!.candidate.ruleId, 'rule-outer');
    });

    test('preserves rate limits across consent toggles and monitoring session restarts, resets on new owner', () {
      var now = Duration.zero;
      final engine = NotificationEligibilityEngine(monotonicClock: () => now);

      final first = engine.evaluateAndReserve(
        candidates: [makeCandidate('rule-1')],
        context: readyContext(checkedAt: now, monitoringSessionRevision: 1),
      );
      engine.settleReservation(
        reservation: first.reservation!,
        outcome: NotificationPlatformDispatchOutcome.completed,
        notificationId: 77000,
      );

      // Disable consent at t = 1m
      now = const Duration(minutes: 1);
      final disabled = engine.evaluateAndReserve(
        candidates: [makeCandidate('rule-2')],
        context: readyContext(
          checkedAt: now,
          isConsentEnabled: false,
          monitoringSessionRevision: 1,
        ),
      );
      expect(
        disabled.decision.suppressions.single.reason,
        NotificationSuppressionReason.consentDisabled,
      );

      // Re-enable consent + start new monitoring session revision 2 at t = 2m -> global cooldown preserved!
      now = const Duration(minutes: 2);
      final stillGlobalBlocked = engine.evaluateAndReserve(
        candidates: [makeCandidate('rule-2')],
        context: readyContext(
          checkedAt: now,
          isConsentEnabled: true,
          monitoringSessionRevision: 2,
        ),
      );
      expect(stillGlobalBlocked.hasReservation, isFalse);
      expect(
        stillGlobalBlocked.decision.suppressions.single.reason,
        NotificationSuppressionReason.globalCooldownActive,
      );

      // At t = 10m in session revision 3 -> same-rule cooldown for rule-1 still preserved!
      now = const Duration(minutes: 10);
      final stillRuleBlocked = engine.evaluateAndReserve(
        candidates: [makeCandidate('rule-1')],
        context: readyContext(checkedAt: now, monitoringSessionRevision: 3),
      );
      expect(stillRuleBlocked.hasReservation, isFalse);
      expect(
        stillRuleBlocked.decision.suppressions.single.reason,
        NotificationSuppressionReason.ruleCooldownActive,
      );

      // Owner recreation (simulating full process restart) starts fresh
      final recreatedEngine = NotificationEligibilityEngine(
        monotonicClock: () => now,
      );
      final afterRestart = recreatedEngine.evaluateAndReserve(
        candidates: [makeCandidate('rule-1')],
        context: readyContext(checkedAt: now, monitoringSessionRevision: 1),
      );
      expect(afterRestart.hasReservation, isTrue);
    });

    test('evaluateGeofenceEventsAndReserve filters unsupported triggers and handles category resolution safely', () {
      var now = const Duration(seconds: 5);
      final engine = NotificationEligibilityEngine(monotonicClock: () => now);
      var resolveCalls = 0;

      // Only unsupported events -> rejected without calling resolveCategoryId or consuming budget
      final unsupportedOnly = engine.evaluateGeofenceEventsAndReserve(
        events: [
          GeofenceEvent(
            ruleId: 'r1',
            type: GeofenceEventType.presentAtStart,
            occurredAt: wall,
          ),
          GeofenceEvent(
            ruleId: 'r2',
            type: GeofenceEventType.exited,
            occurredAt: wall,
          ),
        ],
        context: readyContext(checkedAt: now),
        resolveCategoryId: (_) {
          resolveCalls++;
          return ExpenseCategoryCatalog.coffee.id;
        },
      );
      expect(unsupportedOnly.hasReservation, isFalse);
      expect(unsupportedOnly.decision.suppressions, hasLength(2));
      expect(
        unsupportedOnly.decision.suppressions.every(
          (s) => s.reason == NotificationSuppressionReason.unsupportedTrigger,
        ),
        isTrue,
      );
      expect(resolveCalls, 0);

      // Suppressed by precondition -> resolveCategoryId must NOT be called
      final consentOff = engine.evaluateGeofenceEventsAndReserve(
        events: [
          GeofenceEvent(
            ruleId: 'r1',
            type: GeofenceEventType.entered,
            occurredAt: wall,
          ),
        ],
        context: readyContext(checkedAt: now, isConsentEnabled: false),
        resolveCategoryId: (_) {
          resolveCalls++;
          return ExpenseCategoryCatalog.coffee.id;
        },
      );
      expect(consentOff.hasReservation, isFalse);
      expect(resolveCalls, 0);

      // Mixed batch: throwing category resolver for r-bad falls through to r-good with unknown category sanitized to null
      final mixed = engine.evaluateGeofenceEventsAndReserve(
        events: [
          GeofenceEvent(
            ruleId: 'r-present',
            type: GeofenceEventType.presentAtStart,
            occurredAt: wall,
          ),
          GeofenceEvent(
            ruleId: 'r-bad',
            type: GeofenceEventType.entered,
            occurredAt: wall,
          ),
          GeofenceEvent(
            ruleId: 'r-good',
            type: GeofenceEventType.entered,
            occurredAt: wall,
          ),
        ],
        context: readyContext(checkedAt: now),
        resolveCategoryId: (ruleId) {
          resolveCalls++;
          if (ruleId == 'r-bad') {
            throw StateError('snapshot lost');
          }
          return 'unknown-category-string';
        },
      );
      expect(mixed.hasReservation, isTrue);
      expect(mixed.decision.selected!.candidate.ruleId, 'r-good');
      expect(mixed.decision.selected!.candidate.categoryId, isNull);
      expect(
        mixed.decision.suppressions.map((s) => s.reason),
        [
          NotificationSuppressionReason.unsupportedTrigger,
          NotificationSuppressionReason.ruleAuthorityUnavailable,
        ],
      );
      expect(resolveCalls, 2);
    });

    test('never queues or replays suppressed candidates later', () {
      var now = Duration.zero;
      final engine = NotificationEligibilityEngine(monotonicClock: () => now);

      // Suppressed while backgrounded
      final dropped = engine.evaluateAndReserve(
        candidates: [makeCandidate('rule-1')],
        context: readyContext(checkedAt: now, isAppInForeground: false),
      );
      expect(dropped.hasReservation, isFalse);

      // Returning to foreground with empty batch produces no delayed replay
      now = const Duration(seconds: 5);
      final emptyAfterResume = engine.evaluateAndReserve(
        candidates: const <NotificationCandidate>[],
        context: readyContext(checkedAt: now, isAppInForeground: true),
      );
      expect(emptyAfterResume.hasReservation, isFalse);
      expect(emptyAfterResume.decision.hasSelection, isFalse);
      expect(emptyAfterResume.decision.suppressions, isEmpty);
    });
  });
}
