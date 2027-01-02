/// Verified platform notification capability and readiness status.
///
/// Distinguishes only states the Android platform can reliably report. Never
/// fabricates distinctions (such as temporary vs permanent Android 13+
/// permission denial) that the OS does not directly provide.
enum NotificationCapabilityStatus {
  /// Capability has not been verified, was invalidated (for example on
  /// lifecycle suspension), or exceeded its bounded freshness window.
  /// Must fail closed and never allow dispatch.
  unknown,

  /// Current runtime platform is not supported (Android-only feature).
  unsupportedPlatform,

  /// Notification gateway/channel has not yet been initialized.
  uninitialized,

  /// Explicit Android 13+ permission request was denied or permission is not
  /// granted.
  permissionDenied,

  /// App-level notifications are disabled in Android system settings.
  globallyDisabled,

  /// The feature notification channel is disabled (`Importance.none` on
  /// Android 8.0+).
  channelBlocked,

  /// Gateway is initialized, channel is available and unblocked, and app
  /// notifications are enabled as of [NotificationCapabilitySnapshot.checkedAt].
  ready,

  /// Platform inspection failed or returned an inconclusive result.
  unavailable,
}

/// Immutable snapshot of platform notification capability at a monotonic
/// inspection timestamp.
final class NotificationCapabilitySnapshot {
  /// Creates a validated capability snapshot.
  ///
  /// When [status] is [NotificationCapabilityStatus.ready], [checkedAt] is
  /// required so bounded freshness can always be enforced.
  NotificationCapabilitySnapshot({required this.status, this.checkedAt}) {
    if (checkedAt != null && checkedAt!.isNegative) {
      throw ArgumentError('Must be nonnegative', 'checkedAt');
    }
    if (status == NotificationCapabilityStatus.ready && checkedAt == null) {
      throw ArgumentError(
        'Must be provided when status is ready',
        'checkedAt',
      );
    }
  }

  /// Conservative unverified capability snapshot that fails closed.
  const NotificationCapabilitySnapshot.unknown()
    : status = NotificationCapabilityStatus.unknown,
      checkedAt = null;

  /// Inspected capability status.
  final NotificationCapabilityStatus status;

  /// Monotonic clock reading when this snapshot was observed, or `null` when
  /// unverified.
  final Duration? checkedAt;

  /// Returns `true` iff [checkedAt] is present, [now] has not regressed below
  /// [checkedAt], and the elapsed age `now - checkedAt` does not exceed
  /// [maxAge].
  ///
  /// Throws a sanitized [ArgumentError] if [now] is negative or [maxAge] is
  /// not positive.
  bool isFreshAt({required Duration now, required Duration maxAge}) {
    if (now.isNegative) {
      throw ArgumentError('Must be nonnegative', 'now');
    }
    if (maxAge <= Duration.zero) {
      throw ArgumentError('Must be positive', 'maxAge');
    }
    final checked = checkedAt;
    if (checked == null) {
      return false;
    }
    if (now < checked) {
      return false;
    }
    return (now - checked) <= maxAge;
  }

  /// Returns `true` iff [status] is [NotificationCapabilityStatus.ready] and
  /// the snapshot remains within [maxAge] at monotonic time [now].
  bool isReadyAt({required Duration now, required Duration maxAge}) =>
      status == NotificationCapabilityStatus.ready &&
      isFreshAt(now: now, maxAge: maxAge);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is NotificationCapabilitySnapshot &&
          other.status == status &&
          other.checkedAt == checkedAt;

  @override
  int get hashCode => Object.hash(status, checkedAt);

  @override
  String toString() =>
      'NotificationCapabilitySnapshot(status: ${status.name}, '
      'hasCheckedAt: ${checkedAt != null})';
}
