import '../domain/geofence_event.dart';

/// Session-scoped arrival and dwell deduplicator for notification candidates.
///
/// Guarantees at most one `entered` candidate and at most one `dwelled`
/// candidate per exact `ruleId` within one explicit monitoring session.
/// `presentAtStart` and `exited` are never promoted to reminder candidates.
///
/// Batch acceptance is atomic: deduplication sets are committed only after
/// verifying [isBatchValid] immediately before committing. Rejected or
/// mid-batch-invalidated batches never consume future eligibility.
final class GeofenceSessionDeduplicator {
  final Set<String> _arrivalRuleIds = <String>{};
  final Set<String> _dwellRuleIds = <String>{};
  int _sessionRevision = 0;

  int get sessionRevision => _sessionRevision;

  /// Begins a new explicit monitoring session, clearing prior arrival and
  /// dwell deduplication state. Must NOT be called on temporary lifecycle
  /// pause/resume or rule metadata/geometry edits.
  void beginNewExplicitSession() {
    _sessionRevision += 1;
    _arrivalRuleIds.clear();
    _dwellRuleIds.clear();
  }

  /// Atomically filters [events] into session-deduplicated reminder candidates
  /// while enforcing synchronous [isBatchValid] checks.
  ///
  /// If [isBatchValid] returns `false` before, during, or immediately before
  /// commit, returns an empty list without mutating deduplication state.
  List<GeofenceEvent> consume({
    required Iterable<GeofenceEvent> events,
    required bool Function() isBatchValid,
  }) {
    if (!isBatchValid()) {
      return const <GeofenceEvent>[];
    }

    final pendingArrivals = <String>{};
    final pendingDwells = <String>{};
    final candidates = <GeofenceEvent>[];

    for (final event in events) {
      if (!isBatchValid()) {
        return const <GeofenceEvent>[];
      }
      switch (event.type) {
        case GeofenceEventType.entered:
          if (!_arrivalRuleIds.contains(event.ruleId) &&
              pendingArrivals.add(event.ruleId)) {
            candidates.add(event);
          }
        case GeofenceEventType.dwelled:
          if (!_dwellRuleIds.contains(event.ruleId) &&
              pendingDwells.add(event.ruleId)) {
            candidates.add(event);
          }
        case GeofenceEventType.presentAtStart:
        case GeofenceEventType.exited:
          break;
      }
    }

    // Final synchronous validity gate immediately before committing state.
    if (!isBatchValid()) {
      return const <GeofenceEvent>[];
    }

    _arrivalRuleIds.addAll(pendingArrivals);
    _dwellRuleIds.addAll(pendingDwells);
    return candidates.isEmpty
        ? const <GeofenceEvent>[]
        : List<GeofenceEvent>.unmodifiable(candidates);
  }
}
