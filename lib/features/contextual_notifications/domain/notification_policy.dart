/// Immutable anti-spam, rate-limit, bounded-state, and capability-freshness
/// configuration for contextual notifications.
///
/// Defaults match the approved A7.2 policy:
/// - Global cooldown: 5 minutes
/// - Same-rule cooldown: 30 minutes
/// - Maximum 3 dispatch attempts per rolling 60-minute window
/// - Bounded in-memory rule tracking (default 128 entries)
/// - Bounded capability inspection freshness (default 60 seconds)
///
/// This model holds validated configuration only and performs no scheduling,
/// persistence, or platform calls.
final class ContextualNotificationPolicy {
  /// Creates a validated contextual notification policy.
  ///
  /// Errors name only the invalid parameter without disclosing values.
  ContextualNotificationPolicy({
    this.globalCooldown = const Duration(minutes: 5),
    this.ruleCooldown = const Duration(minutes: 30),
    this.rollingWindow = const Duration(minutes: 60),
    this.maxAttemptsPerWindow = 3,
    this.maxTrackedRules = 128,
    this.capabilityFreshness = const Duration(seconds: 60),
  }) {
    _requirePositive(globalCooldown, 'globalCooldown');
    _requirePositive(ruleCooldown, 'ruleCooldown');
    _requirePositive(rollingWindow, 'rollingWindow');
    if (maxAttemptsPerWindow < 1) {
      throw ArgumentError('Must be at least 1', 'maxAttemptsPerWindow');
    }
    if (maxTrackedRules < 1) {
      throw ArgumentError('Must be at least 1', 'maxTrackedRules');
    }
    _requirePositive(capabilityFreshness, 'capabilityFreshness');
  }

  /// Minimum monotonic duration between any two dispatch attempts.
  final Duration globalCooldown;

  /// Minimum monotonic duration between dispatch attempts for the same rule ID.
  final Duration ruleCooldown;

  /// Rolling monotonic window length over which [maxAttemptsPerWindow] applies.
  final Duration rollingWindow;

  /// Maximum dispatch attempts allowed within any rolling [rollingWindow].
  final int maxAttemptsPerWindow;

  /// Upper bound on retained per-rule cooldown entries in memory.
  final int maxTrackedRules;

  /// Maximum monotonic age for a platform capability check to remain usable
  /// without a fresh non-prompting recheck.
  final Duration capabilityFreshness;

  static void _requirePositive(Duration value, String name) {
    if (value <= Duration.zero) {
      throw ArgumentError('Must be positive', name);
    }
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is ContextualNotificationPolicy &&
          other.globalCooldown == globalCooldown &&
          other.ruleCooldown == ruleCooldown &&
          other.rollingWindow == rollingWindow &&
          other.maxAttemptsPerWindow == maxAttemptsPerWindow &&
          other.maxTrackedRules == maxTrackedRules &&
          other.capabilityFreshness == capabilityFreshness;

  @override
  int get hashCode => Object.hash(
    globalCooldown,
    ruleCooldown,
    rollingWindow,
    maxAttemptsPerWindow,
    maxTrackedRules,
    capabilityFreshness,
  );
}
