import '../domain/geofence_engine.dart';
import '../domain/geofence_event.dart';
import '../domain/geofence_policy.dart';
import '../domain/geofence_region.dart';
import '../domain/geofence_region_changes.dart';
import '../domain/geofence_state_machine.dart';
import '../domain/location_observation.dart';
import 'place_rules_sync_coordinator.dart';

/// Outcome of synchronizing [GeofenceRuleBinding] with
/// [PlaceRulesSyncCoordinator].
enum GeofenceBindingSyncResult {
  /// A current verified rule snapshot is applied and ready for observation
  /// processing.
  ready,

  /// No current verified rule snapshot is available (the coordinator is idle,
  /// busy, or unavailable).
  unavailable,

  /// This acquisition-period binding is permanently invalidated and cannot be
  /// reactivated.
  invalidated,
}

/// Immutable batch of raw domain [GeofenceEvent] instances emitted for one
/// processed observation under an authoritative snapshot revision.
///
/// Validity is short-lived and bound to the owning [GeofenceRuleBinding] and
/// its applied [PlaceRulesSnapshot] token. Callers must verify
/// [GeofenceRuleBinding.isCurrentBatch] immediately before synchronous
/// consumption, without an intervening `await`.
///
/// This type is a synchronous validity gate for raw domain events, not an
/// exactly-once delivery mechanism, notification contract, or session-level
/// deduplication layer.
final class GeofenceEventBatch {
  const GeofenceEventBatch._({
    required this.events,
    required this.revision,
    required this._owner,
    required this._snapshot,
  });

  /// Immutable list of raw domain events in deterministic exact rule-ID order.
  final List<GeofenceEvent> events;

  /// Authoritative in-memory snapshot revision under which [events] were
  /// produced.
  final int revision;

  final GeofenceRuleBinding _owner;
  final PlaceRulesSnapshot _snapshot;
}

/// Acquisition-period binding that connects verified
/// [PlaceRulesSyncCoordinator] snapshots to a privately owned [GeofenceEngine].
///
/// Represents one uninterrupted acquisition period:
/// - Starts with an empty private [GeofenceEngine]; no rule becomes active
///   until [synchronize] applies a current verified snapshot at an explicit
///   wall-clock and monotonic activation boundary.
/// - Reconciles active regions using continuity generations from
///   [PlaceRulesSnapshot.regionGenerations], forcing fresh state machines when
///   a generation changes even if numeric geometry is unchanged.
/// - Suppresses observation forwarding whenever rule authority is unavailable,
///   stale, unapplied, or continuity-interrupted, without caching or replaying
///   dropped observations.
/// - Forces a conservative full active-region reset on the next successful
///   [synchronize] whenever a newly ordered observation was skipped while the
///   safety gate was closed.
/// - Produces short-lived [GeofenceEventBatch] tokens whose validity is
///   rechecked synchronously through [isCurrentBatch].
///
/// Forced generation resets and continuity-interrupted resets are executed via
/// two synchronous [GeofenceEngine.reconcileRegions] calls at the exact same
/// `(now, elapsed)` boundary (first removing only the entries requiring a fresh
/// machine, then reconciling the full verified region set) rather than a single
/// engine transaction. No observation is processed between these two calls, and
/// any unexpected failure invalidates the binding and fails closed so a
/// partially applied region set is never exposed as ready.
///
/// Does not own or close the [PlaceRulesSyncCoordinator], repository, or
/// database, and initiates no asynchronous repository calls.
final class GeofenceRuleBinding {
  /// Creates an acquisition-period binding for [coordinator] starting at
  /// [sessionStartedAt] under [policy].
  ///
  /// Initializes a private [GeofenceEngine] with no active regions. The caller
  /// must invoke [synchronize] before observations can produce events.
  GeofenceRuleBinding({
    required this._coordinator,
    required DateTime sessionStartedAt,
    required GeofencePolicy policy,
  }) : _sessionStartedAt = sessionStartedAt.toUtc(),
       _engine = GeofenceEngine(
         regions: const <GeofenceRegion>[],
         sessionStartedAt: sessionStartedAt.toUtc(),
         policy: policy,
       );

  final PlaceRulesSyncCoordinator _coordinator;
  final DateTime _sessionStartedAt;
  final GeofenceEngine _engine;

  bool _isInvalidated = false;
  DateTime? _lastCallerNow;
  Duration? _elapsedCheckpoint;
  Duration? _lastProcessedReceivedAt;
  PlaceRulesSnapshot? _appliedSnapshot;
  bool _continuityInterrupted = false;
  GeofenceEventBatch? _currentBatch;

  /// Whether this acquisition-period binding has been permanently invalidated.
  ///
  /// Once `true`, subsequent [synchronize] and [processObservation] calls
  /// cannot reactivate this binding, and callers must construct a new binding
  /// for a new acquisition period.
  bool get requiresNewAcquisitionPeriod => _isInvalidated;

  /// Immutable defensive snapshot of current internal confirmed states keyed by
  /// exact rule ID in deterministic rule-ID order.
  ///
  /// Represents internal detection evidence only and is not proof of currently
  /// verified rule authority; callers must never use [states] as an alternative
  /// to [synchronize] or [isCurrentBatch]. When invalidated, all retained
  /// entries report [GeofenceState.unknown].
  Map<String, GeofenceState> get states => _engine.states;

  /// Synchronously reconciles the owned engine with the coordinator's current
  /// verified snapshot at caller wall-clock time [now] and monotonic checkpoint
  /// [elapsed].
  ///
  /// Precedence:
  /// 1. Validates [elapsed] (nonnegative and not earlier than the current
  ///    elapsed checkpoint). Invalid values throw a sanitized [ArgumentError]
  ///    without mutating state.
  /// 2. If already invalidated, returns
  ///    [GeofenceBindingSyncResult.invalidated].
  /// 3. If the coordinator is [PlaceRulesSyncState.closed], permanently
  ///    invalidates this binding and returns
  ///    [GeofenceBindingSyncResult.invalidated].
  /// 4. If [now] precedes the acquisition start time or regresses below the
  ///    previous caller wall-clock time, permanently invalidates this binding
  ///    and returns [GeofenceBindingSyncResult.invalidated].
  /// 5. Conservatively invalidates any previous [GeofenceEventBatch] token and
  ///    advances caller wall-clock and elapsed checkpoints.
  /// 6. Reads the coordinator's current snapshot and verifies
  ///    [PlaceRulesSyncCoordinator.isCurrent]. If unavailable, delegates
  ///    ordinary evidence expiration to the engine and returns
  ///    [GeofenceBindingSyncResult.unavailable].
  /// 7. Prevalidates the region diff and generation map, performs
  ///    generation-aware (and continuity-interruption-aware) reconciliation,
  ///    rechecks snapshot currency, and returns
  ///    [GeofenceBindingSyncResult.ready]. Any unexpected failure invalidates
  ///    the binding and fails closed.
  GeofenceBindingSyncResult synchronize({
    required DateTime now,
    required Duration elapsed,
  }) {
    _validateElapsed(elapsed);

    if (_isInvalidated) {
      return GeofenceBindingSyncResult.invalidated;
    }

    if (_coordinator.state == PlaceRulesSyncState.closed) {
      invalidateAcquisitionPeriod();
      return GeofenceBindingSyncResult.invalidated;
    }

    final nowUtc = now.toUtc();
    if (_isWallClockRegression(nowUtc)) {
      invalidateAcquisitionPeriod();
      return GeofenceBindingSyncResult.invalidated;
    }

    _currentBatch = null;
    _lastCallerNow = nowUtc;
    _elapsedCheckpoint = elapsed;

    final currentSnapshot = _coordinator.snapshot;
    if (currentSnapshot == null || !_coordinator.isCurrent(currentSnapshot)) {
      _engine.expireEvidence(elapsed: elapsed);
      return GeofenceBindingSyncResult.unavailable;
    }

    final currentRegions = _engine.regions;
    final Set<String> forcedResetIds;
    try {
      final plan = compareGeofenceRegions(
        current: currentRegions,
        next: currentSnapshot.regions,
      );
      for (final region in currentSnapshot.regions) {
        if (!currentSnapshot.regionGenerations.containsKey(region.ruleId)) {
          throw StateError('Missing continuity generation for active region.');
        }
      }
      forcedResetIds = _computeForcedResetIds(
        unchangedRegions: plan.unchanged,
        nextGenerations: currentSnapshot.regionGenerations,
      );
    } catch (_) {
      invalidateAcquisitionPeriod();
      return GeofenceBindingSyncResult.invalidated;
    }

    try {
      if (forcedResetIds.isNotEmpty) {
        final preservedRegions = <GeofenceRegion>[
          for (final region in currentRegions)
            if (!forcedResetIds.contains(region.ruleId)) region,
        ];
        final removalResult = _engine.reconcileRegions(
          regions: preservedRegions,
          now: nowUtc,
          elapsed: elapsed,
        );
        if (removalResult == null || _engine.requiresNewAcquisitionPeriod) {
          invalidateAcquisitionPeriod();
          return GeofenceBindingSyncResult.invalidated;
        }
      }

      final applyResult = _engine.reconcileRegions(
        regions: currentSnapshot.regions,
        now: nowUtc,
        elapsed: elapsed,
      );
      if (applyResult == null || _engine.requiresNewAcquisitionPeriod) {
        invalidateAcquisitionPeriod();
        return GeofenceBindingSyncResult.invalidated;
      }
    } catch (_) {
      invalidateAcquisitionPeriod();
      return GeofenceBindingSyncResult.invalidated;
    }

    if (!_coordinator.isCurrent(currentSnapshot)) {
      if (_coordinator.state == PlaceRulesSyncState.closed) {
        invalidateAcquisitionPeriod();
        return GeofenceBindingSyncResult.invalidated;
      }
      _continuityInterrupted = true;
      return GeofenceBindingSyncResult.unavailable;
    }

    _appliedSnapshot = currentSnapshot;
    _continuityInterrupted = false;
    return GeofenceBindingSyncResult.ready;
  }

  /// Processes one [observation] at caller confirmation time [now] if and only
  /// if this binding is valid, synchronized, continuity-uninterrupted, and the
  /// applied snapshot remains current in the coordinator.
  ///
  /// Precedence:
  /// 1. Conservatively invalidates any previous [GeofenceEventBatch] token.
  /// 2. Returns `null` if already invalidated.
  /// 3. If the coordinator is closed, invalidates this binding and returns
  ///    `null`.
  /// 4. Validates caller wall-clock continuity ([now] must not precede the
  ///    acquisition start time or previous caller wall-clock time). Regression
  ///    invalidates this binding and returns `null`. This check takes
  ///    precedence over receipt-order rejection.
  /// 5. Ignores duplicate/regressed receipt times and observations earlier than
  ///    the latest elapsed checkpoint without marking a continuity
  ///    interruption.
  /// 6. Advances binding-level receipt and elapsed checkpoints.
  /// 7. Checks the synchronous safety gate (applied snapshot exists,
  ///    [PlaceRulesSyncCoordinator.isCurrent] is `true`, and no continuity
  ///    reset is pending). If closed, marks continuity interrupted, delegates
  ///    evidence expiration to the engine, does not store or replay the
  ///    observation, and returns `null`.
  /// 8. Forwards to the owned engine, verifies the engine did not invalidate
  ///    itself and the applied snapshot remains current, and returns a new
  ///    [GeofenceEventBatch] only when at least one event was emitted.
  GeofenceEventBatch? processObservation({
    required LocationObservation observation,
    required DateTime now,
  }) {
    _currentBatch = null;

    if (_isInvalidated) {
      return null;
    }

    if (_coordinator.state == PlaceRulesSyncState.closed) {
      invalidateAcquisitionPeriod();
      return null;
    }

    final nowUtc = now.toUtc();
    if (_isWallClockRegression(nowUtc)) {
      invalidateAcquisitionPeriod();
      return null;
    }
    _lastCallerNow = nowUtc;

    final receivedAt = observation.receivedAt;
    if (_lastProcessedReceivedAt != null &&
        receivedAt <= _lastProcessedReceivedAt!) {
      return null;
    }
    if (_elapsedCheckpoint != null && receivedAt < _elapsedCheckpoint!) {
      return null;
    }

    _lastProcessedReceivedAt = receivedAt;
    _elapsedCheckpoint = receivedAt;

    final applied = _appliedSnapshot;
    if (_continuityInterrupted ||
        applied == null ||
        !_coordinator.isCurrent(applied)) {
      _continuityInterrupted = true;
      _engine.expireEvidence(elapsed: receivedAt);
      return null;
    }

    final events = _engine.processObservation(
      observation: observation,
      now: nowUtc,
    );
    if (_engine.requiresNewAcquisitionPeriod) {
      invalidateAcquisitionPeriod();
      return null;
    }
    if (events.isEmpty) {
      return null;
    }
    if (!_coordinator.isCurrent(applied)) {
      if (_coordinator.state == PlaceRulesSyncState.closed) {
        invalidateAcquisitionPeriod();
      }
      return null;
    }

    final batch = GeofenceEventBatch._(
      events: events,
      revision: applied.revision,
      owner: this,
      snapshot: applied,
    );
    _currentBatch = batch;
    return batch;
  }

  /// Synchronously verifies that [batch] belongs to this active binding, has
  /// not been superseded, and was produced under the exact snapshot that is
  /// still current in the coordinator.
  bool isCurrentBatch(GeofenceEventBatch batch) =>
      !_isInvalidated &&
      identical(_currentBatch, batch) &&
      identical(batch._owner, this) &&
      _appliedSnapshot != null &&
      identical(_appliedSnapshot, batch._snapshot) &&
      _coordinator.isCurrent(batch._snapshot);

  /// Advances the monotonic elapsed-time checkpoint and expires stale
  /// geographic and dwell evidence without emitting events.
  ///
  /// Throws a sanitized [ArgumentError] without mutating state if [elapsed] is
  /// negative or earlier than the current elapsed checkpoint. Valid calls
  /// conservatively invalidate any previous [GeofenceEventBatch] token.
  void expireEvidence({required Duration elapsed}) {
    _validateElapsed(elapsed);

    _currentBatch = null;
    _elapsedCheckpoint = elapsed;
    if (_isInvalidated) {
      _engine.expireEvidence(elapsed: elapsed);
      return;
    }
    if (_coordinator.state == PlaceRulesSyncState.closed) {
      invalidateAcquisitionPeriod();
      _engine.expireEvidence(elapsed: elapsed);
      return;
    }
    _engine.expireEvidence(elapsed: elapsed);
  }

  /// Permanently invalidates this acquisition-period binding and its owned
  /// engine without closing the external [PlaceRulesSyncCoordinator].
  ///
  /// Synchronous and idempotent. Clears the applied snapshot token, pending
  /// continuity state, and current event-batch validity, and emits no events.
  void invalidateAcquisitionPeriod() {
    _isInvalidated = true;
    _appliedSnapshot = null;
    _continuityInterrupted = false;
    _currentBatch = null;
    _engine.invalidateAcquisitionPeriod();
  }

  Set<String> _computeForcedResetIds({
    required List<GeofenceRegion> unchangedRegions,
    required Map<String, int> nextGenerations,
  }) {
    if (unchangedRegions.isEmpty) {
      return const <String>{};
    }
    if (_continuityInterrupted) {
      return {for (final region in unchangedRegions) region.ruleId};
    }
    final previousGenerations = _appliedSnapshot?.regionGenerations;
    if (previousGenerations == null) {
      return {for (final region in unchangedRegions) region.ruleId};
    }
    final forced = <String>{};
    for (final region in unchangedRegions) {
      final previousGeneration = previousGenerations[region.ruleId];
      final nextGeneration = nextGenerations[region.ruleId];
      if (previousGeneration == null || previousGeneration != nextGeneration) {
        forced.add(region.ruleId);
      }
    }
    return forced;
  }

  bool _isWallClockRegression(DateTime nowUtc) =>
      nowUtc.isBefore(_sessionStartedAt) ||
      (_lastCallerNow != null && nowUtc.isBefore(_lastCallerNow!));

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
}
