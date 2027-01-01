import '../domain/notification_candidate.dart';
import '../domain/notification_dispatch_outcome.dart';
import '../domain/notification_message.dart';

/// Asynchronous settlement outcome reported by a platform notification
/// dispatcher after synchronous platform-call initiation.
///
/// Explicitly separates native platform-call completion from visual display
/// guarantees; [completed] means only that the platform call returned without
/// error.
enum NotificationPlatformDispatchOutcome {
  /// The native platform call returned without error.
  completed,

  /// The native platform call threw or reported an error.
  failed,

  /// The native platform call could not be verified (for example, cancelled,
  /// invalidated, or abandoned before completion).
  uncertain,
}

/// Immutable payload passed to a [ContextualNotificationDispatcher] during an
/// accepted synchronous handoff.
final class NotificationDispatchRequest {
  /// Creates a validated dispatch request.
  NotificationDispatchRequest({
    required this.notificationId,
    required this.candidate,
    required this.message,
  }) {
    if (notificationId < 1 ||
        notificationId > NotificationDispatchRecord.maxAndroidNotificationId) {
      throw ArgumentError(
        'Must be a positive 32-bit integer',
        'notificationId',
      );
    }
  }

  /// Positive 32-bit Android notification ID allocated for this attempt.
  final int notificationId;

  /// Approved candidate that triggered this dispatch attempt.
  final NotificationCandidate candidate;

  /// Privacy-safe Greek notification message prepared for display.
  final NotificationMessage message;
}

/// Handle returned synchronously when a platform dispatch call has been
/// initiated.
///
/// Separates immediate Dart platform-call initiation (returning this handle)
/// from asynchronous native completion ([completion]).
final class NotificationDispatchHandle {
  /// Creates a validated dispatch handle.
  NotificationDispatchHandle({
    required this.notificationId,
    required this.completion,
  }) {
    if (notificationId < 1 ||
        notificationId > NotificationDispatchRecord.maxAndroidNotificationId) {
      throw ArgumentError(
        'Must be a positive 32-bit integer',
        'notificationId',
      );
    }
  }

  /// Positive 32-bit Android notification ID for this initiated dispatch.
  final int notificationId;

  /// Future resolving when the native platform call finishes, fails, or
  /// becomes uncertain. Must never throw unhandled errors if implemented per
  /// contract, though callers must still guard defensively.
  final Future<NotificationPlatformDispatchOutcome> completion;
}

/// Pure boundary separating synchronous policy reservation from asynchronous
/// native notification dispatch ownership.
///
/// Implementations (introduced in A7.6) MUST:
/// - Initiate the actual platform notification call synchronously before
///   returning [NotificationDispatchHandle] (no awaiting initialization,
///   permission prompts, channel creation, or database reads).
/// - Never automatically retry, schedule, or replay failed/uncertain attempts.
/// - Never claim atomic cancellation of an already-submitted OS notification or
///   guaranteed visual visibility.
abstract interface class ContextualNotificationDispatcher {
  /// Synchronously initiates immediate platform dispatch for [request] and
  /// returns a [NotificationDispatchHandle] tracking asynchronous completion.
  NotificationDispatchHandle startImmediateDispatch(
    NotificationDispatchRequest request,
  );
}
