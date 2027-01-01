import 'notification_candidate.dart';
import 'notification_eligibility.dart';

/// Lifecycle outcome of a notification dispatch decision or attempt.
///
/// Explicitly separates policy suppression, synchronous Dart platform-call
/// initiation, native platform-call completion, failure, and uncertainty.
/// Neither [initiated] nor [platformCallCompleted] guarantees visual tray
/// display or user observation on Android, nor implies atomic revocability
/// once submitted to the OS.
enum NotificationDispatchStatus {
  /// Candidate or batch was suppressed prior to native dispatch; no rate-limit
  /// budget was consumed.
  suppressed,

  /// Rate-limit budget was reserved and the synchronous Dart platform call was
  /// initiated; native completion is still pending.
  initiated,

  /// Native platform call completed without error (submission to Android's
  /// notification manager returned). Does not prove visual visibility.
  platformCallCompleted,

  /// Native platform call threw or reported an error. Budget remains consumed;
  /// no automatic retry is permitted.
  platformCallFailed,

  /// Native platform call outcome could not be confirmed (for example,
  /// unsettled Future, disposal, or invalidation while in flight). Budget
  /// remains consumed; fails closed without retry.
  platformCallUncertain,
}

/// Immutable diagnostic record for one notification dispatch evaluation or
/// attempt.
///
/// Carries no coordinates, private place labels, or raw platform exception
/// strings.
final class NotificationDispatchRecord {
  /// Maximum positive signed 32-bit Android notification ID.
  static const int maxAndroidNotificationId = 0x7fffffff;

  NotificationDispatchRecord._({
    required this.status,
    required this.recordedAt,
    required this.budgetConsumed,
    this.candidate,
    this.suppressionReason,
    this.notificationId,
  }) {
    if (recordedAt.isNegative) {
      throw ArgumentError('Must be nonnegative', 'recordedAt');
    }
    if (notificationId != null &&
        (notificationId! < 1 || notificationId! > maxAndroidNotificationId)) {
      throw ArgumentError(
        'Must be a positive 32-bit integer',
        'notificationId',
      );
    }
  }

  /// Records a policy suppression that consumed no rate-limit budget.
  factory NotificationDispatchRecord.suppressed({
    required NotificationSuppressionReason reason,
    required Duration recordedAt,
    NotificationCandidate? candidate,
  }) => NotificationDispatchRecord._(
    status: NotificationDispatchStatus.suppressed,
    recordedAt: recordedAt,
    budgetConsumed: false,
    candidate: candidate,
    suppressionReason: reason,
  );

  /// Records synchronous Dart platform-call initiation after reserving budget.
  factory NotificationDispatchRecord.initiated({
    required NotificationCandidate candidate,
    required int notificationId,
    required Duration recordedAt,
  }) => NotificationDispatchRecord._(
    status: NotificationDispatchStatus.initiated,
    recordedAt: recordedAt,
    budgetConsumed: true,
    candidate: candidate,
    notificationId: notificationId,
  );

  /// Records normal completion of the native platform call.
  factory NotificationDispatchRecord.platformCallCompleted({
    required NotificationCandidate candidate,
    required int notificationId,
    required Duration recordedAt,
  }) => NotificationDispatchRecord._(
    status: NotificationDispatchStatus.platformCallCompleted,
    recordedAt: recordedAt,
    budgetConsumed: true,
    candidate: candidate,
    notificationId: notificationId,
  );

  /// Records a failed native platform call whose reserved budget remains spent.
  factory NotificationDispatchRecord.platformCallFailed({
    required NotificationCandidate candidate,
    required int notificationId,
    required Duration recordedAt,
  }) => NotificationDispatchRecord._(
    status: NotificationDispatchStatus.platformCallFailed,
    recordedAt: recordedAt,
    budgetConsumed: true,
    candidate: candidate,
    notificationId: notificationId,
  );

  /// Records an uncertain native dispatch outcome whose reserved budget
  /// remains spent.
  factory NotificationDispatchRecord.platformCallUncertain({
    required NotificationCandidate candidate,
    required int notificationId,
    required Duration recordedAt,
  }) => NotificationDispatchRecord._(
    status: NotificationDispatchStatus.platformCallUncertain,
    recordedAt: recordedAt,
    budgetConsumed: true,
    candidate: candidate,
    notificationId: notificationId,
  );

  /// Dispatch outcome status.
  final NotificationDispatchStatus status;

  /// Associated candidate, or `null` for batch-level suppression.
  final NotificationCandidate? candidate;

  /// Suppression reason when [status] is [NotificationDispatchStatus.suppressed],
  /// otherwise `null`.
  final NotificationSuppressionReason? suppressionReason;

  /// Positive 32-bit Android notification ID when a dispatch attempt was made,
  /// otherwise `null`.
  final int? notificationId;

  /// Monotonic clock reading when this record was created.
  final Duration recordedAt;

  /// Whether this record consumed cooldown and rolling-window budget.
  final bool budgetConsumed;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is NotificationDispatchRecord &&
          other.status == status &&
          other.candidate == candidate &&
          other.suppressionReason == suppressionReason &&
          other.notificationId == notificationId &&
          other.recordedAt == recordedAt &&
          other.budgetConsumed == budgetConsumed;

  @override
  int get hashCode => Object.hash(
    status,
    candidate,
    suppressionReason,
    notificationId,
    recordedAt,
    budgetConsumed,
  );

  @override
  String toString() =>
      'NotificationDispatchRecord(status: ${status.name}, '
      'budgetConsumed: $budgetConsumed, '
      'suppressionReason: ${suppressionReason?.name}, '
      'hasNotificationId: ${notificationId != null})';
}
