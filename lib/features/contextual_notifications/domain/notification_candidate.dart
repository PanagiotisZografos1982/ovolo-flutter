import '../../../core/models/expense_category.dart';
import '../../geofencing/domain/geofence_event.dart';

/// Supported contextual notification trigger types.
///
/// Only confirmed place arrivals ([entered]) and confirmed sustained presence
/// ([dwelled]) are eligible triggers. Initial presence (`presentAtStart`),
/// exits (`exited`), uncertain observations, and raw location updates are
/// explicitly excluded.
enum ContextualNotificationTrigger {
  /// A confirmed arrival at an enabled saved place.
  entered,

  /// Confirmed sustained presence at an enabled saved place.
  dwelled;

  /// Maps a supported [GeofenceEventType] to a [ContextualNotificationTrigger],
  /// returning `null` for unsupported event types (`presentAtStart`, `exited`).
  static ContextualNotificationTrigger? tryFromGeofenceEventType(
    GeofenceEventType type,
  ) => switch (type) {
    GeofenceEventType.entered => ContextualNotificationTrigger.entered,
    GeofenceEventType.dwelled => ContextualNotificationTrigger.dwelled,
    GeofenceEventType.presentAtStart || GeofenceEventType.exited => null,
  };
}

/// Immutable contextual notification candidate derived from a confirmed A6
/// arrival or dwell event.
///
/// Carries no coordinates, place labels, merchant names, or raw location data.
/// Any optional [categoryId] must belong to [ExpenseCategoryCatalog].
final class NotificationCandidate {
  /// Creates a validated notification candidate.
  ///
  /// Errors name only the invalid parameter without disclosing values.
  NotificationCandidate({
    required this.ruleId,
    required this.trigger,
    required DateTime occurredAt,
    this.categoryId,
  }) : occurredAt = occurredAt.toUtc() {
    if (ruleId.trim().isEmpty) {
      throw ArgumentError('Must not be blank', 'ruleId');
    }
    if (categoryId != null && !ExpenseCategoryCatalog.containsId(categoryId!)) {
      throw ArgumentError('Unknown expense category', 'categoryId');
    }
  }

  /// Creates a candidate from [event] if its type is supported (`entered` or
  /// `dwelled`), or returns `null` for unsupported event types
  /// (`presentAtStart`, `exited`).
  static NotificationCandidate? tryFromGeofenceEvent(
    GeofenceEvent event, {
    String? categoryId,
  }) {
    final trigger = ContextualNotificationTrigger.tryFromGeofenceEventType(
      event.type,
    );
    if (trigger == null) {
      return null;
    }
    return NotificationCandidate(
      ruleId: event.ruleId,
      trigger: trigger,
      occurredAt: event.occurredAt,
      categoryId: categoryId,
    );
  }

  /// Creates a candidate from [event], throwing a sanitized [ArgumentError]
  /// when [event.type] is unsupported (`presentAtStart` or `exited`).
  factory NotificationCandidate.fromGeofenceEvent(
    GeofenceEvent event, {
    String? categoryId,
  }) {
    final candidate = tryFromGeofenceEvent(event, categoryId: categoryId);
    if (candidate == null) {
      throw ArgumentError('Unsupported geofence event type', 'event');
    }
    return candidate;
  }

  /// Exact identifier of the authoritative place rule.
  final String ruleId;

  /// Supported trigger type (`entered` or `dwelled`).
  final ContextualNotificationTrigger trigger;

  /// Event wall-clock instant normalized to UTC.
  final DateTime occurredAt;

  /// Optional validated expense category ID from [ExpenseCategoryCatalog].
  final String? categoryId;

  /// Deterministic batch-selection ordering: `entered` before `dwelled`,
  /// followed by stable lexicographical exact [ruleId] ordering.
  static int comparePriority(
    NotificationCandidate a,
    NotificationCandidate b,
  ) {
    final triggerOrder = a.trigger.index.compareTo(b.trigger.index);
    if (triggerOrder != 0) {
      return triggerOrder;
    }
    return a.ruleId.compareTo(b.ruleId);
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is NotificationCandidate &&
          other.ruleId == ruleId &&
          other.trigger == trigger &&
          other.occurredAt == occurredAt &&
          other.categoryId == categoryId;

  @override
  int get hashCode => Object.hash(ruleId, trigger, occurredAt, categoryId);

  @override
  String toString() =>
      'NotificationCandidate(trigger: ${trigger.name}, '
      'hasCategory: ${categoryId != null})';
}
