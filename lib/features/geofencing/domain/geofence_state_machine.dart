import 'geofence_event.dart';
import 'geofence_geometry.dart';
import 'geofence_policy.dart';
import 'location_observation.dart';
import 'observation_validator.dart';

/// Confirmed geographic presence state for a single place rule.
///
/// Distinct from [ObservationClassification], which describes only a single
/// location observation rather than a confirmed state.
enum GeofenceState { unknown, outside, inside }

/// Deterministic single-rule geofence state machine for one fixed rule
/// geometry within one uninterrupted acquisition period.
///
/// Combines stateless observation validation, conservative geometric
/// classification, chronological and replay checks, consecutive-observation
/// confirmation, continuous monotonic dwell detection, evidence expiration,
/// and caller wall-clock regression handling. Generates
/// [GeofenceEventType.presentAtStart], [GeofenceEventType.entered],
/// [GeofenceEventType.dwelled], and [GeofenceEventType.exited].
///
/// Local visit dwell deduplication resets on confirmed exit or when geographic
/// evidence expires to [GeofenceState.unknown]; cross-period and
/// user-session deduplication are handled at a higher layer.
///
/// Keeps only bounded scalar state in memory, never retains observation
/// history, never logs sensitive data, and never accesses system clocks or
/// timers.
final class GeofenceStateMachine {
  /// Creates a state machine starting in [GeofenceState.unknown].
  ///
  /// Errors name only the invalid parameter without disclosing coordinates,
  /// radius, or rule identifier values.
  GeofenceStateMachine({
    required this.ruleId,
    required double latitude,
    required double longitude,
    required double radiusMeters,
    required DateTime sessionStartedAt,
    required this.policy,
  }) : _latitude = latitude,
       _longitude = longitude,
       _radiusMeters = radiusMeters,
       sessionStartedAt = sessionStartedAt.toUtc() {
    if (ruleId.trim().isEmpty) {
      throw ArgumentError('Must not be blank', 'ruleId');
    }
    if (!latitude.isFinite || latitude.abs() > 90) {
      throw ArgumentError('Must be finite and between -90 and 90', 'latitude');
    }
    if (!longitude.isFinite || longitude.abs() > 180) {
      throw ArgumentError(
        'Must be finite and between -180 and 180',
        'longitude',
      );
    }
    if (!radiusMeters.isFinite || radiusMeters <= 0) {
      throw ArgumentError('Must be finite and positive', 'radiusMeters');
    }
  }

  /// Exact identifier of the rule tracked by this machine.
  final String ruleId;

  /// Wall-clock start of this acquisition period in UTC.
  final DateTime sessionStartedAt;

  /// Immutable validation and confirmation policy for this machine.
  final GeofencePolicy policy;

  final double _latitude;
  final double _longitude;
  final double _radiusMeters;

  GeofenceState _state = GeofenceState.unknown;
  GeofenceState? _pendingState;
  int _pendingConfirmations = 0;
  bool _isInvalidated = false;

  DateTime? _lastCallerNow;
  Duration? _elapsedCheckpoint;
  Duration? _lastProcessedReceivedAt;
  DateTime? _lastAcceptedTimestamp;
  Duration? _lastDecisiveElapsed;
  Duration? _dwellEvidenceStartedAt;
  bool _dwellEmittedForVisit = false;

  /// Current confirmed geographic presence state.
  GeofenceState get state => _state;

  /// Candidate state currently accumulating consecutive confirmations, or
  /// `null` when no candidate is pending.
  ///
  /// When non-null, this is always [GeofenceState.inside] or
  /// [GeofenceState.outside].
  GeofenceState? get pendingState => _pendingState;

  /// Number of consecutive decisive observations accumulated for
  /// [pendingState], or `0` when no candidate is pending.
  int get pendingConfirmations => _pendingConfirmations;

  /// Whether a caller wall-clock discontinuity invalidated this
  /// acquisition-period machine.
  ///
  /// Once `true`, this machine will not generate further events and the caller
  /// must construct a new machine for a new acquisition period.
  bool get requiresNewAcquisitionPeriod => _isInvalidated;

  /// Processes one location observation at caller confirmation time [now].
  ///
  /// Returns at most one [GeofenceEvent] when a state confirmation occurs, or
  /// `null` otherwise.
  ///
  /// Ordering and validation precedence:
  /// 1. If [requiresNewAcquisitionPeriod] is `true`, ignore and return `null`.
  /// 2. If [now] precedes [sessionStartedAt] or regresses below the previous
  ///    caller [now], invalidate this machine, clear geographic evidence, and
  ///    return `null`.
  /// 3. Reject duplicate or out-of-order monotonic receipt times
  ///    (`receivedAt <= lastProcessedReceivedAt`) and observations older than
  ///    the current elapsed checkpoint (`receivedAt < elapsedCheckpoint`)
  ///    without altering pending confirmation or dwell evidence.
  /// 4. Advance monotonic checkpoints and expire stale geographic and dwell
  ///    evidence if `receivedAt - lastDecisiveElapsed > policy.maxObservationGap`
  ///    (this applies even if the arriving observation is then rejected as a
  ///    duplicate source timestamp).
  /// 5. Reject duplicate or out-of-order source timestamps
  ///    (`timestamp <= lastAcceptedTimestamp`) without adding, clearing, or
  ///    restarting any remaining pending confirmation or dwell evidence.
  /// 6. Run [validateObservation]. Quality- or timestamp-rejected observations
  ///    clear pending confirmations, interrupt dwell continuity (without
  ///    clearing the per-visit dwell-emitted flag), do not advance the accepted
  ///    source timestamp watermark, and skip geometric classification.
  /// 7. Advance the accepted source timestamp watermark and classify the
  ///    observation conservatively via [haversineDistanceMeters] and
  ///    [classifyGeofence].
  /// 8. Apply confirmation, transition, and dwell rules. Uncertain
  ///    observations clear pending confirmations and interrupt dwell continuity
  ///    without clearing the per-visit dwell-emitted flag.
  GeofenceEvent? processObservation({
    required LocationObservation observation,
    required DateTime now,
  }) {
    if (_isInvalidated) {
      return null;
    }

    final nowUtc = now.toUtc();
    if (nowUtc.isBefore(sessionStartedAt) ||
        (_lastCallerNow != null && nowUtc.isBefore(_lastCallerNow!))) {
      _invalidate();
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
    _expireIfGapExceeded(receivedAt);

    final timestampUtc = observation.timestamp.toUtc();
    if (_lastAcceptedTimestamp != null &&
        !timestampUtc.isAfter(_lastAcceptedTimestamp!)) {
      return null;
    }

    final rejection = validateObservation(
      observation: observation,
      policy: policy,
      sessionStartedAt: sessionStartedAt,
      now: nowUtc,
    );
    if (rejection != null) {
      _clearPending();
      _interruptDwell();
      return null;
    }

    _lastAcceptedTimestamp = timestampUtc;

    final distanceMeters = haversineDistanceMeters(
      latitude1: observation.latitude,
      longitude1: observation.longitude,
      latitude2: _latitude,
      longitude2: _longitude,
    );
    final classification = classifyGeofence(
      distanceMeters: distanceMeters,
      radiusMeters: _radiusMeters,
      accuracyMeters: observation.accuracyMeters!,
    );

    if (classification == ObservationClassification.uncertain) {
      _clearPending();
      _interruptDwell();
      return null;
    }

    final targetState = classification == ObservationClassification.inside
        ? GeofenceState.inside
        : GeofenceState.outside;
    return _applyDecisiveObservation(
      targetState: targetState,
      receivedAt: receivedAt,
      confirmedAtUtc: nowUtc,
    );
  }

  /// Advances the monotonic elapsed-time checkpoint during stream silence and
  /// expires geographic evidence if the gap since the last decisive
  /// observation strictly exceeds [GeofencePolicy.maxObservationGap].
  ///
  /// Idempotent for repeated identical [elapsed] values. Never generates an
  /// event and preserves ordering watermarks.
  ///
  /// Throws an [ArgumentError] without mutating state or fabricating
  /// transitions if [elapsed] is negative or earlier than the current elapsed
  /// checkpoint.
  void expireEvidence({required Duration elapsed}) {
    if (elapsed.isNegative) {
      throw ArgumentError('Must be nonnegative', 'elapsed');
    }
    if (_elapsedCheckpoint != null && elapsed < _elapsedCheckpoint!) {
      throw ArgumentError(
        'Must not be earlier than the current elapsed checkpoint',
        'elapsed',
      );
    }

    _elapsedCheckpoint = elapsed;
    if (_isInvalidated) {
      return;
    }
    _expireIfGapExceeded(elapsed);
  }

  /// Permanently invalidates this acquisition-period machine.
  ///
  /// Idempotent and synchronous. Clears confirmed geographic state to
  /// [GeofenceState.unknown], clears pending confirmations, dwell evidence,
  /// local dwell deduplication state, and active decisive-evidence timing, and
  /// sets [requiresNewAcquisitionPeriod] to `true`. Never emits an event and
  /// cannot be reactivated; start a new acquisition period with a new machine.
  void invalidateAcquisitionPeriod() => _invalidate();

  GeofenceEvent? _applyDecisiveObservation({
    required GeofenceState targetState,
    required Duration receivedAt,
    required DateTime confirmedAtUtc,
  }) {
    _lastDecisiveElapsed = receivedAt;

    if (targetState == _state) {
      _clearPending();
      if (_state == GeofenceState.inside) {
        return _evaluateDwell(
          receivedAt: receivedAt,
          confirmedAtUtc: confirmedAtUtc,
        );
      }
      return null;
    }

    if (_state == GeofenceState.inside) {
      _interruptDwell();
    }

    if (_pendingState == targetState) {
      _pendingConfirmations += 1;
    } else {
      _pendingState = targetState;
      _pendingConfirmations = 1;
    }

    if (_pendingConfirmations < policy.requiredConfirmations) {
      return null;
    }

    final previousState = _state;
    _state = targetState;
    _clearPending();

    if (_state == GeofenceState.inside) {
      _dwellEvidenceStartedAt = receivedAt;
      _dwellEmittedForVisit = false;
    } else {
      _clearDwellState();
    }

    final eventType = _eventTypeForTransition(previousState, _state);
    if (eventType == null) {
      return null;
    }
    return GeofenceEvent(
      ruleId: ruleId,
      type: eventType,
      occurredAt: confirmedAtUtc,
    );
  }

  GeofenceEvent? _evaluateDwell({
    required Duration receivedAt,
    required DateTime confirmedAtUtc,
  }) {
    if (_dwellEmittedForVisit) {
      return null;
    }
    final startedAt = _dwellEvidenceStartedAt;
    if (startedAt == null) {
      _dwellEvidenceStartedAt = receivedAt;
      return null;
    }
    if (receivedAt - startedAt < policy.dwellDuration) {
      return null;
    }
    _dwellEmittedForVisit = true;
    return GeofenceEvent(
      ruleId: ruleId,
      type: GeofenceEventType.dwelled,
      occurredAt: confirmedAtUtc,
    );
  }

  GeofenceEventType? _eventTypeForTransition(
    GeofenceState from,
    GeofenceState to,
  ) {
    if (from == GeofenceState.unknown && to == GeofenceState.inside) {
      return GeofenceEventType.presentAtStart;
    }
    if (from == GeofenceState.outside && to == GeofenceState.inside) {
      return GeofenceEventType.entered;
    }
    if (from == GeofenceState.inside && to == GeofenceState.outside) {
      return GeofenceEventType.exited;
    }
    return null;
  }

  void _expireIfGapExceeded(Duration elapsed) {
    final lastDecisive = _lastDecisiveElapsed;
    if (lastDecisive == null) {
      return;
    }
    if (elapsed - lastDecisive > policy.maxObservationGap) {
      _clearGeographicEvidence();
    }
  }

  void _invalidate() {
    _isInvalidated = true;
    _clearGeographicEvidence();
  }

  void _clearGeographicEvidence() {
    _state = GeofenceState.unknown;
    _clearPending();
    _clearDwellState();
    _lastDecisiveElapsed = null;
  }

  void _interruptDwell() {
    _dwellEvidenceStartedAt = null;
  }

  void _clearDwellState() {
    _dwellEvidenceStartedAt = null;
    _dwellEmittedForVisit = false;
  }

  void _clearPending() {
    _pendingState = null;
    _pendingConfirmations = 0;
  }
}
