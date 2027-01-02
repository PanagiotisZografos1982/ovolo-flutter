import '../../../core/models/expense_category.dart';
import '../../geofencing/domain/geofence_event.dart';
import '../domain/notification_capability.dart';
import '../domain/notification_candidate.dart';
import '../domain/notification_dispatch_outcome.dart';
import '../domain/notification_eligibility.dart';
import '../domain/notification_policy.dart';
import 'notification_dispatch_contract.dart';

/// Injectable monotonic clock reading function.
typedef NotificationMonotonicClock = Duration Function();

final Stopwatch _sharedNotificationMonotonic = Stopwatch()..start();

/// Default shared process-wide monotonic clock for A7 components so policy,
/// gateway, and controller always share one monotonic origin unless overridden.
Duration defaultContextualNotificationMonotonicClock() =>
    _sharedNotificationMonotonic.elapsed;

/// Immutable precondition snapshot evaluated synchronously by
/// [NotificationEligibilityEngine].
///
/// Carries no widgets, plugins, coordinates, or raw location observations.
final class NotificationEvaluationContext {
  /// Creates a precondition snapshot for one synchronous batch evaluation.
  NotificationEvaluationContext({
    required this.isConsentEnabled,
    required this.isAppInForeground,
    required this.isMonitoringSessionActive,
    required this.isRuleAuthorityAvailable,
    required this.capability,
    this.isOwnerDisposed = false,
    this.isDispatchInFlight = false,
    this.monitoringSessionRevision,
    Iterable<String>? authoritativeEnabledRuleIds,
  }) : authoritativeEnabledRuleIds = authoritativeEnabledRuleIds == null
           ? null
           : Set<String>.unmodifiable(authoritativeEnabledRuleIds);

  /// Whether the contextual notifications owner has been disposed.
  final bool isOwnerDisposed;

  /// Whether explicit user consent for contextual notifications is enabled.
  final bool isConsentEnabled;

  /// Whether the app lifecycle is currently resumed in the foreground.
  final bool isAppInForeground;

  /// Whether an explicit A6 monitoring session is currently active.
  final bool isMonitoringSessionActive;

  /// Optional A6 monitoring session revision (`>= 1` when active). Changing the
  /// revision across sessions never resets rate-limit or cooldown state.
  final int? monitoringSessionRevision;

  /// Whether a current verified `PlaceRulesSyncCoordinator` snapshot is
  /// available right now.
  final bool isRuleAuthorityAvailable;

  /// Optional set of exact currently enabled rule IDs in the authoritative
  /// snapshot. When non-null, candidates whose `ruleId` is absent are
  /// suppressed with [NotificationSuppressionReason.ruleAuthorityUnavailable].
  final Set<String>? authoritativeEnabledRuleIds;

  /// Latest observed platform notification capability snapshot.
  final NotificationCapabilitySnapshot capability;

  /// Whether an external asynchronous dispatch coordinator currently holds an
  /// in-flight native call.
  final bool isDispatchInFlight;
}

/// Single-use, non-forgeable reservation token issued atomically when
/// [NotificationEligibilityEngine] selects a candidate and reserves rate-limit
/// budget prior to native dispatch.
final class NotificationDispatchReservation {
  const NotificationDispatchReservation._({
    required this.reservationId,
    required this.candidate,
    required this.reservedAt,
    required this._owner,
  });

  /// Strictly increasing in-memory identifier for this reservation.
  final int reservationId;

  /// Selected candidate approved for immediate dispatch.
  final NotificationCandidate candidate;

  /// Monotonic clock reading at which cooldown and rolling-window budget were
  /// atomically reserved.
  final Duration reservedAt;

  final NotificationEligibilityEngine _owner;
}

/// Immutable result of one atomic batch evaluation and optional budget
/// reservation.
final class NotificationReservationOutcome {
  const NotificationReservationOutcome({
    required this.decision,
    this.reservation,
  });

  /// Full eligibility and suppression breakdown for the evaluated batch.
  final NotificationBatchDecision decision;

  /// Active budget reservation iff [decision.hasSelection] is `true`; otherwise
  /// `null`.
  final NotificationDispatchReservation? reservation;

  /// Whether a candidate was selected and budget was reserved.
  bool get hasReservation => reservation != null;
}

/// Pure, deterministic eligibility and anti-spam policy engine for contextual
/// notifications.
///
/// Enforces all approved A7.2/A7.5 invariants without timers, plugins, SQLite,
/// candidate queues, or unbounded history:
/// - **Global cooldown:** half-open `[t, t + globalCooldown)`. Eligible again
///   at `now >= t + globalCooldown`.
/// - **Same-rule cooldown:** half-open `[t, t + ruleCooldown)`. Eligible again
///   at `now >= t + ruleCooldown`.
/// - **Rolling dispatch-attempt limit:** half-open `[t, t + rollingWindow)`.
///   An attempt at `t` expires at `now >= t + rollingWindow`.
/// - **Batch selection:** at most 1 candidate selected per batch, ordered by
///   `entered` before `dwelled`, then exact lexicographical `ruleId`.
/// - **Atomic reservation:** budget is reserved synchronously before native
///   dispatch; completed, failed, and uncertain attempts all keep their
///   consumed budget with zero automatic retries or replay.
/// - **Bounded rule tracking (`maxTrackedRules`):** expired entries are purged
///   first; active per-rule cooldown entries are NEVER evicted to admit new
///   rules. When all `maxTrackedRules` slots hold active cooldowns, new-rule
///   attempts are conservatively suppressed until an active cooldown expires.
/// - **Clock regression:** any negative reading, clock error, or monotonic
///   regression (`now < lastObservedAt`) fails closed with
///   [NotificationSuppressionReason.clockRegression] without mutating state.
/// - **Persistence scope:** rate limits survive consent toggles and A6
///   monitoring-session changes for the lifetime of this engine instance, and
///   reset only on owner recreation / full process restart.
final class NotificationEligibilityEngine {
  /// Creates a deterministic eligibility engine with optional [policy] and
  /// injectable [monotonicClock].
  NotificationEligibilityEngine({
    ContextualNotificationPolicy? policy,
    NotificationMonotonicClock? monotonicClock,
  }) : policy = policy ?? ContextualNotificationPolicy(),
       _monotonicClock =
           monotonicClock ?? defaultContextualNotificationMonotonicClock;

  /// Validated immutable policy configuration.
  final ContextualNotificationPolicy policy;

  final NotificationMonotonicClock _monotonicClock;

  Duration? _lastObservedAt;
  Duration? _lastGlobalAttemptAt;
  final List<Duration> _attemptTimestamps = <Duration>[];
  final Map<String, Duration> _ruleLastAttemptAt = <String, Duration>{};

  bool _isEvaluating = false;
  int _nextReservationId = 1;
  int? _activeReservationId;

  /// Latest valid monotonic reading observed by this engine, or `null` before
  /// the first valid evaluation.
  Duration? get lastObservedAt => _lastObservedAt;

  /// Monotonic timestamp of the most recent reserved dispatch attempt, or
  /// `null` if no dispatch attempt has been reserved.
  Duration? get lastAttemptAt => _lastGlobalAttemptAt;

  /// Whether an unsettled [NotificationDispatchReservation] is currently in
  /// flight on this engine.
  bool get hasActiveReservation => _activeReservationId != null;

  /// Current number of retained per-rule cooldown entries (always bounded by
  /// [ContextualNotificationPolicy.maxTrackedRules]).
  int get trackedRuleCount => _ruleLastAttemptAt.length;

  /// Current number of retained rolling-window attempt timestamps (always
  /// bounded by [ContextualNotificationPolicy.maxAttemptsPerWindow]).
  int get trackedRollingAttemptCount => _attemptTimestamps.length;

  /// Returns `true` iff [reservation] was issued by this engine and is the
  /// currently active, unsettled reservation.
  bool isReservationActive(NotificationDispatchReservation reservation) =>
      identical(reservation._owner, this) &&
      _activeReservationId == reservation.reservationId;

  /// Atomically evaluates [candidates] under [context] and reserves rate-limit
  /// budget for at most one eligible candidate.
  ///
  /// Never throws on clock failures, reentrant calls, or invalid state; fails
  /// closed and records deterministic suppression reasons instead.
  NotificationReservationOutcome evaluateAndReserve({
    required Iterable<NotificationCandidate> candidates,
    required NotificationEvaluationContext context,
  }) => _runGuardedEvaluation(
    context: context,
    extractSupportedCandidates: (now, suppressions) =>
        List<NotificationCandidate>.of(candidates),
  );

  /// Synchronously maps raw A6 [events] into candidates, rejecting unsupported
  /// event types (`presentAtStart`, `exited`) with
  /// [NotificationSuppressionReason.unsupportedTrigger], and atomically
  /// evaluates and reserves budget for at most one eligible candidate.
  ///
  /// [resolveCategoryId] is invoked only after batch preconditions and global
  /// rate limits pass, and only for supported triggers.
  NotificationReservationOutcome evaluateGeofenceEventsAndReserve({
    required Iterable<GeofenceEvent> events,
    required NotificationEvaluationContext context,
    String? Function(String ruleId)? resolveCategoryId,
  }) => _runGuardedEvaluation(
    context: context,
    extractSupportedCandidates: (now, suppressions) {
      final supported = <NotificationCandidate>[];
      for (final event in events) {
        final trigger = ContextualNotificationTrigger.tryFromGeofenceEventType(
          event.type,
        );
        if (trigger == null) {
          suppressions.add(
            NotificationSuppressed(
              reason: NotificationSuppressionReason.unsupportedTrigger,
              evaluatedAt: now,
            ),
          );
          continue;
        }
        supported.add(
          NotificationCandidate(
            ruleId: event.ruleId,
            trigger: trigger,
            occurredAt: event.occurredAt,
          ),
        );
      }
      return supported;
    },
    enrichCandidate: resolveCategoryId == null
        ? null
        : (candidate) {
            final rawCategoryId = resolveCategoryId(candidate.ruleId);
            if (rawCategoryId == null ||
                !ExpenseCategoryCatalog.containsId(rawCategoryId)) {
              return candidate;
            }
            return NotificationCandidate(
              ruleId: candidate.ruleId,
              trigger: candidate.trigger,
              occurredAt: candidate.occurredAt,
              categoryId: rawCategoryId,
            );
          },
  );

  /// Settles an active [reservation] after asynchronous native dispatch finishes,
  /// fails, or becomes uncertain.
  ///
  /// Releases the engine's single-flight reservation lock ONLY when
  /// [reservation] is the currently active reservation issued by this engine.
  /// Ignores stale, foreign, or duplicate settlements (returning `null`).
  ///
  /// Reserved cooldown and rolling-window budget are NEVER refunded regardless
  /// of [outcome].
  NotificationDispatchRecord? settleReservation({
    required NotificationDispatchReservation reservation,
    required NotificationPlatformDispatchOutcome outcome,
    required int notificationId,
  }) {
    if (!isReservationActive(reservation)) {
      return null;
    }

    final recordedAt = _safeReadSettlementTimestamp(
      fallback: reservation.reservedAt,
    );
    final record = switch (outcome) {
      NotificationPlatformDispatchOutcome.completed =>
        NotificationDispatchRecord.platformCallCompleted(
          candidate: reservation.candidate,
          notificationId: notificationId,
          recordedAt: recordedAt,
        ),
      NotificationPlatformDispatchOutcome.failed =>
        NotificationDispatchRecord.platformCallFailed(
          candidate: reservation.candidate,
          notificationId: notificationId,
          recordedAt: recordedAt,
        ),
      NotificationPlatformDispatchOutcome.uncertain =>
        NotificationDispatchRecord.platformCallUncertain(
          candidate: reservation.candidate,
          notificationId: notificationId,
          recordedAt: recordedAt,
        ),
    };

    _activeReservationId = null;
    return record;
  }

  NotificationReservationOutcome _runGuardedEvaluation({
    required NotificationEvaluationContext context,
    required List<NotificationCandidate> Function(
      Duration now,
      List<NotificationSuppressed> suppressions,
    )
    extractSupportedCandidates,
    NotificationCandidate Function(NotificationCandidate candidate)?
    enrichCandidate,
  }) {
    if (_isEvaluating) {
      return _batchSuppressed(
        reason: NotificationSuppressionReason.dispatchInFlight,
        evaluatedAt: _lastObservedAt ?? Duration.zero,
      );
    }

    _isEvaluating = true;
    try {
      if (context.isOwnerDisposed) {
        return _batchSuppressed(
          reason: NotificationSuppressionReason.ownerDisposed,
          evaluatedAt: _lastObservedAt ?? Duration.zero,
        );
      }

      final now = _readValidatedMonotonicNow();
      if (now == null) {
        return _batchSuppressed(
          reason: NotificationSuppressionReason.clockRegression,
          evaluatedAt: _lastObservedAt ?? Duration.zero,
        );
      }

      _lastObservedAt = now;
      _pruneExpiredState(now);

      final suppressions = <NotificationSuppressed>[];
      final candidates = extractSupportedCandidates(now, suppressions);

      if (candidates.isEmpty) {
        return NotificationReservationOutcome(
          decision: NotificationBatchDecision(suppressions: suppressions),
        );
      }

      final preconditionFailure = _checkBatchPreconditions(
        context: context,
        now: now,
      );
      if (preconditionFailure != null) {
        return NotificationReservationOutcome(
          decision: NotificationBatchDecision(
            suppressions: [
              ...suppressions,
              NotificationSuppressed(
                reason: preconditionFailure,
                evaluatedAt: now,
              ),
            ],
          ),
        );
      }

      final globalLimitSuppression = _checkGlobalRateLimits(now);
      if (globalLimitSuppression != null) {
        return NotificationReservationOutcome(
          decision: NotificationBatchDecision(
            suppressions: [...suppressions, globalLimitSuppression],
          ),
        );
      }

      candidates.sort(NotificationCandidate.comparePriority);

      NotificationEligible? selected;
      NotificationDispatchReservation? reservation;

      for (final rawCandidate in candidates) {
        if (selected != null) {
          suppressions.add(
            NotificationSuppressed(
              reason: NotificationSuppressionReason.batchLimitReached,
              evaluatedAt: now,
              candidate: rawCandidate,
            ),
          );
          continue;
        }

        if (context.authoritativeEnabledRuleIds != null &&
            !context.authoritativeEnabledRuleIds!.contains(
              rawCandidate.ruleId,
            )) {
          suppressions.add(
            NotificationSuppressed(
              reason: NotificationSuppressionReason.ruleAuthorityUnavailable,
              evaluatedAt: now,
              candidate: rawCandidate,
            ),
          );
          continue;
        }

        final existingRuleAttempt = _ruleLastAttemptAt[rawCandidate.ruleId];
        if (existingRuleAttempt != null) {
          suppressions.add(
            NotificationSuppressed(
              reason: NotificationSuppressionReason.ruleCooldownActive,
              evaluatedAt: now,
              candidate: rawCandidate,
              retryAfter: policy.ruleCooldown - (now - existingRuleAttempt),
            ),
          );
          continue;
        }

        // Bounded per-rule tracking: expired entries have already been pruned.
        // Never evict an active per-rule cooldown to make room for a new rule.
        if (_ruleLastAttemptAt.length >= policy.maxTrackedRules) {
          suppressions.add(
            NotificationSuppressed(
              reason: NotificationSuppressionReason.ruleCooldownActive,
              evaluatedAt: now,
              candidate: rawCandidate,
              retryAfter: _earliestActiveRuleExpiry(now),
            ),
          );
          continue;
        }

        NotificationCandidate candidate = rawCandidate;
        if (enrichCandidate != null) {
          try {
            candidate = enrichCandidate(rawCandidate);
          } catch (_) {
            suppressions.add(
              NotificationSuppressed(
                reason: NotificationSuppressionReason.ruleAuthorityUnavailable,
                evaluatedAt: now,
                candidate: rawCandidate,
              ),
            );
            continue;
          }
        }

        // Atomically reserve cooldown, rolling-window, and single-flight budget
        // before returning to the caller for immediate native dispatch.
        _reserveBudget(candidate: candidate, now: now);
        final reservationId = _nextReservationId++;
        _activeReservationId = reservationId;
        selected = NotificationEligible(candidate: candidate, evaluatedAt: now);
        reservation = NotificationDispatchReservation._(
          reservationId: reservationId,
          candidate: candidate,
          reservedAt: now,
          owner: this,
        );
      }

      return NotificationReservationOutcome(
        decision: NotificationBatchDecision(
          selected: selected,
          suppressions: suppressions,
        ),
        reservation: reservation,
      );
    } finally {
      _isEvaluating = false;
    }
  }

  NotificationReservationOutcome _batchSuppressed({
    required NotificationSuppressionReason reason,
    required Duration evaluatedAt,
    Duration? retryAfter,
  }) => NotificationReservationOutcome(
    decision: NotificationBatchDecision(
      suppressions: [
        NotificationSuppressed(
          reason: reason,
          evaluatedAt: evaluatedAt,
          retryAfter: retryAfter,
        ),
      ],
    ),
  );

  Duration? _readValidatedMonotonicNow() {
    final Duration reading;
    try {
      reading = _monotonicClock();
    } catch (_) {
      return null;
    }
    if (reading.isNegative) {
      return null;
    }
    if (_lastObservedAt != null && reading < _lastObservedAt!) {
      return null;
    }
    return reading;
  }

  Duration _safeReadSettlementTimestamp({required Duration fallback}) {
    final reading = _readValidatedMonotonicNow();
    if (reading == null) {
      return _lastObservedAt ?? fallback;
    }
    _lastObservedAt = reading;
    return reading;
  }

  void _pruneExpiredState(Duration now) {
    // Rolling window is half-open [t, t + rollingWindow): expires at >= window.
    while (_attemptTimestamps.isNotEmpty &&
        (now - _attemptTimestamps.first) >= policy.rollingWindow) {
      _attemptTimestamps.removeAt(0);
    }

    // Per-rule cooldown is half-open [t, t + ruleCooldown): expires at >= cooldown.
    if (_ruleLastAttemptAt.isNotEmpty) {
      _ruleLastAttemptAt.removeWhere(
        (_, lastAttempt) => (now - lastAttempt) >= policy.ruleCooldown,
      );
    }
  }

  NotificationSuppressionReason? _checkBatchPreconditions({
    required NotificationEvaluationContext context,
    required Duration now,
  }) {
    if (!context.isConsentEnabled) {
      return NotificationSuppressionReason.consentDisabled;
    }
    if (!context.isAppInForeground) {
      return NotificationSuppressionReason.appNotInForeground;
    }
    if (!context.isMonitoringSessionActive ||
        (context.monitoringSessionRevision != null &&
            context.monitoringSessionRevision! < 1)) {
      return NotificationSuppressionReason.monitoringSessionInactive;
    }
    if (!context.isRuleAuthorityAvailable) {
      return NotificationSuppressionReason.ruleAuthorityUnavailable;
    }
    if (!context.capability.isReadyAt(
      now: now,
      maxAge: policy.capabilityFreshness,
    )) {
      return NotificationSuppressionReason.capabilityUnavailable;
    }
    if (context.isDispatchInFlight || _activeReservationId != null) {
      return NotificationSuppressionReason.dispatchInFlight;
    }
    return null;
  }

  NotificationSuppressed? _checkGlobalRateLimits(Duration now) {
    // Check rolling-window attempt cap first so retryAfter reports the true
    // minimum wait when the rolling cap is saturated.
    if (_attemptTimestamps.length >= policy.maxAttemptsPerWindow) {
      final oldestActive = _attemptTimestamps.first;
      return NotificationSuppressed(
        reason: NotificationSuppressionReason.rollingLimitReached,
        evaluatedAt: now,
        retryAfter: policy.rollingWindow - (now - oldestActive),
      );
    }

    final lastGlobal = _lastGlobalAttemptAt;
    if (lastGlobal != null) {
      final elapsed = now - lastGlobal;
      if (elapsed < policy.globalCooldown) {
        return NotificationSuppressed(
          reason: NotificationSuppressionReason.globalCooldownActive,
          evaluatedAt: now,
          retryAfter: policy.globalCooldown - elapsed,
        );
      }
    }

    return null;
  }

  Duration _earliestActiveRuleExpiry(Duration now) {
    Duration? earliestRemaining;
    for (final lastAttempt in _ruleLastAttemptAt.values) {
      final remaining = policy.ruleCooldown - (now - lastAttempt);
      if (earliestRemaining == null || remaining < earliestRemaining) {
        earliestRemaining = remaining;
      }
    }
    return earliestRemaining != null && !earliestRemaining.isNegative
        ? earliestRemaining
        : Duration.zero;
  }

  void _reserveBudget({
    required NotificationCandidate candidate,
    required Duration now,
  }) {
    _lastGlobalAttemptAt = now;
    _attemptTimestamps.add(now);
    _ruleLastAttemptAt[candidate.ruleId] = now;
  }
}
