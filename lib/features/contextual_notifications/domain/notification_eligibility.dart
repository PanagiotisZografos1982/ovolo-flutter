import 'notification_candidate.dart';

/// Deterministic reasons why a candidate or batch was suppressed without
/// initiating native notification dispatch.
enum NotificationSuppressionReason {
  /// Notification consent is OFF or explicitly disabled.
  consentDisabled,

  /// Event type is not a supported trigger (`entered` or `dwelled`).
  unsupportedTrigger,

  /// No active explicit A6 monitoring session matches the current handoff.
  monitoringSessionInactive,

  /// Application lifecycle is not currently resumed in the foreground.
  appNotInForeground,

  /// Authoritative place-rule snapshot is unavailable, stale, or the rule is
  /// disabled or removed.
  ruleAuthorityUnavailable,

  /// Platform capability is unsupported, uninitialized, denied, globally
  /// disabled, channel-blocked, unknown, stale, or failed.
  capabilityUnavailable,

  /// Monotonic clock regressed relative to previously observed time.
  clockRegression,

  /// Another dispatch attempt is currently in flight (single-flight guard).
  dispatchInFlight,

  /// Global cooldown since the last dispatch attempt has not expired.
  globalCooldownActive,

  /// Same-rule cooldown for this rule ID has not expired.
  ruleCooldownActive,

  /// Maximum dispatch attempts within the rolling window have been reached.
  rollingLimitReached,

  /// Another higher-priority candidate in the same batch was already selected.
  batchLimitReached,

  /// Contextual notifications owner has been disposed.
  ownerDisposed,
}

/// Result of evaluating eligibility for a notification candidate or batch.
sealed class NotificationEligibilityDecision {
  NotificationEligibilityDecision({required this.evaluatedAt}) {
    if (evaluatedAt.isNegative) {
      throw ArgumentError('Must be nonnegative', 'evaluatedAt');
    }
  }

  /// Monotonic clock reading at which eligibility was evaluated.
  final Duration evaluatedAt;
}

/// Decision approving exactly one [candidate] for immediate dispatch.
final class NotificationEligible extends NotificationEligibilityDecision {
  NotificationEligible({required this.candidate, required super.evaluatedAt});

  /// The selected candidate approved for dispatch.
  final NotificationCandidate candidate;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is NotificationEligible &&
          other.candidate == candidate &&
          other.evaluatedAt == evaluatedAt;

  @override
  int get hashCode => Object.hash(candidate, evaluatedAt);
}

/// Decision suppressing a candidate or whole batch for a specific [reason].
final class NotificationSuppressed extends NotificationEligibilityDecision {
  NotificationSuppressed({
    required this.reason,
    required super.evaluatedAt,
    this.candidate,
    this.retryAfter,
  }) {
    if (retryAfter != null && retryAfter!.isNegative) {
      throw ArgumentError('Must be nonnegative', 'retryAfter');
    }
  }

  /// Deterministic cause of suppression.
  final NotificationSuppressionReason reason;

  /// Associated candidate when suppression applies to a specific candidate, or
  /// `null` for batch-level suppression.
  final NotificationCandidate? candidate;

  /// Optional remaining cooldown or rolling-window duration for diagnostics
  /// only. Never used for scheduling or delayed replay.
  final Duration? retryAfter;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is NotificationSuppressed &&
          other.reason == reason &&
          other.candidate == candidate &&
          other.evaluatedAt == evaluatedAt &&
          other.retryAfter == retryAfter;

  @override
  int get hashCode => Object.hash(reason, candidate, evaluatedAt, retryAfter);
}

/// Immutable evaluation outcome for one candidate batch.
///
/// Guarantees at most one [selected] candidate and an unmodifiable list of
/// [suppressions].
final class NotificationBatchDecision {
  NotificationBatchDecision({
    this.selected,
    Iterable<NotificationSuppressed> suppressions =
        const <NotificationSuppressed>[],
  }) : suppressions = List<NotificationSuppressed>.unmodifiable(suppressions);

  /// The single candidate approved for dispatch in this batch, or `null` if no
  /// candidate is eligible.
  final NotificationEligible? selected;

  /// Immutable list of recorded suppressions for this batch.
  final List<NotificationSuppressed> suppressions;

  /// Whether a candidate was selected for immediate dispatch.
  bool get hasSelection => selected != null;
}
