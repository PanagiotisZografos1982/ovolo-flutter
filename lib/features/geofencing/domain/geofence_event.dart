enum GeofenceEventType {
  /// The user was already inside when presence was first confirmed.
  ///
  /// The arrival itself was not observed.
  presentAtStart,

  /// A confirmed change from outside to inside.
  entered,

  /// Presence inside continued for the required duration.
  dwelled,

  /// A confirmed change from inside to outside.
  exited,
}

/// Something that was detected about one saved place rule.
///
/// Carries no location, place label or category. Consumers must look up the
/// current rule by [ruleId], because it may have been changed, disabled or
/// deleted since the event occurred.
///
/// Events exist only in memory. They are not unique identifiers, and nothing
/// here guarantees that an event is delivered exactly once.
final class GeofenceEvent {
  GeofenceEvent({
    required this.ruleId,
    required this.type,
    required DateTime occurredAt,
  }) : occurredAt = occurredAt.toUtc() {
    if (ruleId.trim().isEmpty) {
      throw ArgumentError.value(ruleId, 'ruleId', 'Must not be blank');
    }
  }

  /// The exact ID of the place rule, including any surrounding whitespace.
  final String ruleId;

  final GeofenceEventType type;

  /// Wall-clock time in UTC.
  final DateTime occurredAt;
}
