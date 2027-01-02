import 'geofence_event.dart';
import 'geofence_policy.dart';
import 'geofence_region.dart';
import 'geofence_region_changes.dart';
import 'geofence_state_machine.dart';
import 'location_observation.dart';
import 'observation_validator.dart';

/// Deterministic multi-rule geofence engine for an acquisition period with
/// support for dynamic region reconciliation.
///
/// Owns one private, independent [GeofenceStateMachine] per active
/// [GeofenceRegion], ordered deterministically by exact `ruleId`
/// (`String.compareTo`). Evaluates each incoming [LocationObservation] across
/// all eligible regions without duplicating geometry, validation, transition,
/// or dwell logic.
///
/// Emits raw domain events (`presentAtStart`, `entered`, `dwelled`, `exited`)
/// in deterministic rule-ID order. Cross-period and user-session deduplication
/// are handled at a higher layer.
///
/// Protection against replaying cached or pre-activation observations depends
/// on provider timestamps and caller-supplied timing; it does not prove
/// observation authenticity or detect cached fixes carrying misleading
/// timestamps.
///
/// Retains O(n) memory for `n` active regions and no observation, event, or
/// removed-rule history.
final class GeofenceEngine {
  /// Creates an engine for the supplied enabled [regions].
  ///
  /// Defensively materializes [regions] once without mutating the caller's
  /// collection and validates that all exact rule IDs are unique before
  /// creating internal state machines.
  ///
  /// Throws a sanitized [ArgumentError] if [regions] contains duplicate rule
  /// IDs.
  GeofenceEngine({
    required Iterable<GeofenceRegion> regions,
    required DateTime sessionStartedAt,
    required this.policy,
  }) : sessionStartedAt = sessionStartedAt.toUtc(),
       _entries = _buildInitialEntries(
         regions: regions,
         sessionStartedAt: sessionStartedAt.toUtc(),
         policy: policy,
       );

  /// Wall-clock start of this acquisition period in UTC.
  final DateTime sessionStartedAt;

  /// Immutable validation, confirmation, and dwell policy shared by all
  /// regions.
  final GeofencePolicy policy;

  List<_RegionEntry> _entries;

  bool _isInvalidated = false;
  DateTime? _lastCallerNow;
  Duration? _elapsedCheckpoint;
  Duration? _lastProcessedReceivedAt;
  DateTime? _lastAcceptedTimestamp;

  /// Immutable defensive snapshot of currently active regions sorted by exact
  /// rule ID.
  List<GeofenceRegion> get regions => _entries.isEmpty
      ? const <GeofenceRegion>[]
      : List<GeofenceRegion>.unmodifiable([
          for (final entry in _entries) entry.region,
        ]);

  /// Immutable defensive snapshot of current confirmed states keyed by exact
  /// rule ID in deterministic rule-ID order.
  ///
  /// Later observations, expiration calls, or reconciliations do not mutate
  /// previously returned snapshots.
  Map<String, GeofenceState> get states => _entries.isEmpty
      ? const <String, GeofenceState>{}
      : Map<String, GeofenceState>.unmodifiable({
          for (final entry in _entries)
            entry.region.ruleId: entry.machine.state,
        });

  /// Whether a caller wall-clock discontinuity invalidated this
  /// acquisition-period engine.
  ///
  /// Once `true`, all active regions are reset to [GeofenceState.unknown], no
  /// further events are emitted, reconciliation returns `null`, and the caller
  /// must construct a new engine for a new acquisition period.
  bool get requiresNewAcquisitionPeriod => _isInvalidated;

  /// Synchronously reconciles the engine's active regions to [regions] at
  /// caller wall-clock time [now] and monotonic elapsed checkpoint [elapsed].
  ///
  /// Validation and invalidation precedence:
  /// 1. Validates `elapsed` (nonnegative and not earlier than the current
  ///    elapsed checkpoint) and materializes/validates [regions] for duplicate
  ///    exact rule IDs via [compareGeofenceRegions]. Failures throw a sanitized
  ///    [ArgumentError] without mutating live state.
  /// 2. If [requiresNewAcquisitionPeriod] is already `true`, returns `null`
  ///    without reactivating or mutating state.
  /// 3. If [now] precedes [sessionStartedAt] or regresses below the previous
  ///    caller wall-clock time, invalidates all active machines, clears
  ///    geographic evidence without applying [regions], and returns `null`.
  /// 4. Atomically applies the computed [GeofenceRegionChanges] plan:
  ///    - Unchanged regions preserve their exact state machines, confirmed
  ///      states, pending confirmations, dwell evidence, dwell-emitted flags,
  ///      and activation boundaries, while advancing evidence expiration to
  ///      [elapsed].
  ///    - Added and replaced regions receive fresh [GeofenceStateMachine]
  ///      instances starting in [GeofenceState.unknown] with strict activation
  ///      boundaries (`receivedAt > elapsed` and `timestamp > now.toUtc()`).
  ///    - Removed and replaced old machines are invalidated without emitting
  ///      `exited`.
  ///    - Global observation-ordering watermarks are preserved.
  ///
  /// Never emits a [GeofenceEvent]. Returns the applied [GeofenceRegionChanges]
  /// (including a no-change plan), or `null` when invalidated.
  GeofenceRegionChanges? reconcileRegions({
    required Iterable<GeofenceRegion> regions,
    required DateTime now,
    required Duration elapsed,
  }) {
    _validateElapsed(elapsed);
    final proposed = List<GeofenceRegion>.of(regions, growable: false);
    final GeofenceRegionChanges plan;
    try {
      plan = compareGeofenceRegions(
        current: [for (final entry in _entries) entry.region],
        next: proposed,
      );
    } on ArgumentError {
      throw ArgumentError('Must not contain duplicate rule IDs', 'regions');
    }

    if (_isInvalidated) {
      return null;
    }

    final nowUtc = now.toUtc();
    if (nowUtc.isBefore(sessionStartedAt) ||
        (_lastCallerNow != null && nowUtc.isBefore(_lastCallerNow!))) {
      _invalidateAll();
      return null;
    }

    final currentById = <String, _RegionEntry>{
      for (final entry in _entries) entry.region.ruleId: entry,
    };

    final nextEntries = <_RegionEntry>[];
    for (final unchangedRegion in plan.unchanged) {
      nextEntries.add(currentById[unchangedRegion.ruleId]!);
    }
    for (final addedRegion in plan.added) {
      nextEntries.add(
        _createActivatedEntry(
          region: addedRegion,
          activatedAtUtc: nowUtc,
          activatedElapsed: elapsed,
        ),
      );
    }
    for (final replacedRegion in plan.replaced) {
      nextEntries.add(
        _createActivatedEntry(
          region: replacedRegion,
          activatedAtUtc: nowUtc,
          activatedElapsed: elapsed,
        ),
      );
    }
    nextEntries.sort((a, b) => a.region.ruleId.compareTo(b.region.ruleId));

    // Commit atomically after all new entries have been prepared.
    _lastCallerNow = nowUtc;
    _elapsedCheckpoint = elapsed;

    for (final unchangedRegion in plan.unchanged) {
      currentById[unchangedRegion.ruleId]!.machine.expireEvidence(
        elapsed: elapsed,
      );
    }
    for (final removedRegion in plan.removed) {
      currentById[removedRegion.ruleId]!.machine.invalidateAcquisitionPeriod();
    }
    for (final replacedRegion in plan.replaced) {
      currentById[replacedRegion.ruleId]!.machine.invalidateAcquisitionPeriod();
    }

    _entries = nextEntries.isEmpty
        ? const <_RegionEntry>[]
        : List<_RegionEntry>.unmodifiable(nextEntries);
    return plan;
  }

  /// Processes one shared [observation] at caller confirmation time [now]
  /// across all active, eligible regions.
  ///
  /// Returns an immutable list of all emitted [GeofenceEvent] instances in
  /// deterministic exact rule-ID order (at most one event per region).
  ///
  /// Precedence:
  /// 1. Invalidated guard.
  /// 2. Caller wall-clock validation (precedes receipt-order checks).
  /// 3. Monotonic receipt ordering and elapsed-checkpoint validation.
  /// 4. Advance shared receipt and elapsed checkpoints.
  /// 5. Expire stale evidence across all active machines before source
  ///    deduplication.
  /// 6. Global accepted source-timestamp ordering check (preserved even when
  ///    no regions are active).
  /// 7. Stateless validation via [validateObservation] (updates global
  ///    accepted source watermark only when valid) and forwarding to eligible
  ///    region machines. Fresh quality-rejected observations still reach
  ///    eligible machines so pending confirmation and dwell continuity are
  ///    interrupted as specified.
  List<GeofenceEvent> processObservation({
    required LocationObservation observation,
    required DateTime now,
  }) {
    if (_isInvalidated) {
      return const <GeofenceEvent>[];
    }

    final nowUtc = now.toUtc();
    if (nowUtc.isBefore(sessionStartedAt) ||
        (_lastCallerNow != null && nowUtc.isBefore(_lastCallerNow!))) {
      _invalidateAll();
      return const <GeofenceEvent>[];
    }
    _lastCallerNow = nowUtc;

    final receivedAt = observation.receivedAt;
    if (_lastProcessedReceivedAt != null &&
        receivedAt <= _lastProcessedReceivedAt!) {
      return const <GeofenceEvent>[];
    }
    if (_elapsedCheckpoint != null && receivedAt < _elapsedCheckpoint!) {
      return const <GeofenceEvent>[];
    }

    _lastProcessedReceivedAt = receivedAt;
    _elapsedCheckpoint = receivedAt;

    for (final entry in _entries) {
      entry.machine.expireEvidence(elapsed: receivedAt);
    }

    final timestampUtc = observation.timestamp.toUtc();
    if (_lastAcceptedTimestamp != null &&
        !timestampUtc.isAfter(_lastAcceptedTimestamp!)) {
      return const <GeofenceEvent>[];
    }

    final rejection = validateObservation(
      observation: observation,
      policy: policy,
      sessionStartedAt: sessionStartedAt,
      now: nowUtc,
    );
    if (rejection == null) {
      _lastAcceptedTimestamp = timestampUtc;
    }

    if (_entries.isEmpty) {
      return const <GeofenceEvent>[];
    }

    final events = <GeofenceEvent>[];
    for (final entry in _entries) {
      if (!entry.acceptsObservation(
        timestampUtc: timestampUtc,
        receivedAt: receivedAt,
      )) {
        continue;
      }
      final event = entry.machine.processObservation(
        observation: observation,
        now: nowUtc,
      );
      if (event != null) {
        events.add(event);
      }
    }
    return events.isEmpty
        ? const <GeofenceEvent>[]
        : List<GeofenceEvent>.unmodifiable(events);
  }

  /// Advances the monotonic elapsed-time checkpoint and expires stale
  /// geographic and dwell evidence across all active regions.
  ///
  /// Validates [elapsed] before mutating any internal machine to prevent
  /// partial expiration. Repeated identical [elapsed] values are idempotent.
  /// Never generates events and preserves all ordering watermarks.
  ///
  /// Throws a sanitized [ArgumentError] if [elapsed] is negative or earlier
  /// than the current engine elapsed checkpoint.
  void expireEvidence({required Duration elapsed}) {
    _validateElapsed(elapsed);

    _elapsedCheckpoint = elapsed;
    if (_isInvalidated) {
      return;
    }
    for (final entry in _entries) {
      entry.machine.expireEvidence(elapsed: elapsed);
    }
  }

  /// Permanently invalidates this acquisition-period engine without requiring
  /// an observation or synthetic timestamp.
  ///
  /// Synchronous and idempotent. Sets [requiresNewAcquisitionPeriod] to `true`,
  /// clears geographic and dwell evidence of all active state machines by
  /// delegating to [_invalidateAll], and emits no events. Once invalidated,
  /// the engine cannot be reactivated.
  void invalidateAcquisitionPeriod() {
    _invalidateAll();
  }

  void _validateElapsed(Duration elapsed) {
    if (elapsed.isNegative) {
      throw ArgumentError('Must be nonnegative', 'elapsed');
    }
    if (_elapsedCheckpoint != null && elapsed < _elapsedCheckpoint!) {
      throw ArgumentError(
        'Must not be earlier than the current elapsed checkpoint',
        'elapsed',
      );
    }
  }

  void _invalidateAll() {
    _isInvalidated = true;
    for (final entry in _entries) {
      entry.machine.invalidateAcquisitionPeriod();
    }
  }

  _RegionEntry _createActivatedEntry({
    required GeofenceRegion region,
    required DateTime activatedAtUtc,
    required Duration activatedElapsed,
  }) {
    final machine = GeofenceStateMachine(
      ruleId: region.ruleId,
      latitude: region.latitude,
      longitude: region.longitude,
      radiusMeters: region.radiusMeters,
      sessionStartedAt: sessionStartedAt,
      policy: policy,
    )..expireEvidence(elapsed: activatedElapsed);
    return _RegionEntry(
      region: region,
      machine: machine,
      activatedAtUtc: activatedAtUtc,
      activatedElapsed: activatedElapsed,
    );
  }

  static List<_RegionEntry> _buildInitialEntries({
    required Iterable<GeofenceRegion> regions,
    required DateTime sessionStartedAt,
    required GeofencePolicy policy,
  }) {
    final materialized = List<GeofenceRegion>.of(regions, growable: false);
    final seenIds = <String>{};
    for (final region in materialized) {
      if (!seenIds.add(region.ruleId)) {
        throw ArgumentError('Must not contain duplicate rule IDs', 'regions');
      }
    }

    if (materialized.isEmpty) {
      return const <_RegionEntry>[];
    }

    final sorted = List<GeofenceRegion>.of(materialized)
      ..sort((a, b) => a.ruleId.compareTo(b.ruleId));

    return List<_RegionEntry>.unmodifiable([
      for (final region in sorted)
        _RegionEntry(
          region: region,
          machine: GeofenceStateMachine(
            ruleId: region.ruleId,
            latitude: region.latitude,
            longitude: region.longitude,
            radiusMeters: region.radiusMeters,
            sessionStartedAt: sessionStartedAt,
            policy: policy,
          ),
        ),
    ]);
  }
}

final class _RegionEntry {
  const _RegionEntry({
    required this.region,
    required this.machine,
    this.activatedAtUtc,
    this.activatedElapsed,
  });

  final GeofenceRegion region;
  final GeofenceStateMachine machine;
  final DateTime? activatedAtUtc;
  final Duration? activatedElapsed;

  bool acceptsObservation({
    required DateTime timestampUtc,
    required Duration receivedAt,
  }) {
    final minTimestamp = activatedAtUtc;
    final minElapsed = activatedElapsed;
    if (minTimestamp == null || minElapsed == null) {
      return true;
    }
    return receivedAt > minElapsed && timestampUtc.isAfter(minTimestamp);
  }
}
