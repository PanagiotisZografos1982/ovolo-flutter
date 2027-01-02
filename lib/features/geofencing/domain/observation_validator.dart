import 'geofence_policy.dart';
import 'location_observation.dart';

/// Why a single [LocationObservation] failed stateless quality or timestamp
/// checks.
///
/// Passing these checks does not prove that an observation is trustworthy or
/// sufficient on its own to confirm a geofence state transition. Stateful
/// checks such as duplicate detection, ordering, observation gaps, and
/// confirmation counts are handled separately.
enum ObservationRejectionReason {
  approximatePrecision,
  unknownPrecision,
  mockedNotAllowed,
  unknownAccuracy,
  excessiveAccuracy,
  beforeSession,
  stale,
  futureTimestamp,
}

/// Evaluates stateless authorization, mocking, accuracy, and timestamp checks
/// for a single [observation] under [policy].
///
/// Returns `null` when [observation] passes all stateless checks, or the first
/// failing [ObservationRejectionReason] in deterministic precedence order:
/// 1. [ObservationRejectionReason.approximatePrecision]
/// 2. [ObservationRejectionReason.unknownPrecision]
/// 3. [ObservationRejectionReason.mockedNotAllowed]
/// 4. [ObservationRejectionReason.unknownAccuracy]
/// 5. [ObservationRejectionReason.excessiveAccuracy]
/// 6. [ObservationRejectionReason.beforeSession]
/// 7. [ObservationRejectionReason.stale]
/// 8. [ObservationRejectionReason.futureTimestamp]
///
/// Equality at `policy.maxAccuracyMeters`, `sessionStartedAt`,
/// `policy.maxObservationAge`, and `now + policy.futureTolerance` is accepted.
/// Wall-clock instants are compared independently of local versus UTC
/// representations.
///
/// Throws an [ArgumentError] without disclosing timestamp values if [now] is
/// earlier than [sessionStartedAt].
ObservationRejectionReason? validateObservation({
  required LocationObservation observation,
  required GeofencePolicy policy,
  required DateTime sessionStartedAt,
  required DateTime now,
}) {
  final sessionStartUtc = sessionStartedAt.toUtc();
  final nowUtc = now.toUtc();
  if (nowUtc.isBefore(sessionStartUtc)) {
    throw ArgumentError('Must not be earlier than sessionStartedAt', 'now');
  }

  switch (observation.precision) {
    case AuthorizationPrecision.approximate:
      return ObservationRejectionReason.approximatePrecision;
    case AuthorizationPrecision.unknown:
      return ObservationRejectionReason.unknownPrecision;
    case AuthorizationPrecision.precise:
      break;
  }

  if (observation.isMocked && !policy.acceptsMocked) {
    return ObservationRejectionReason.mockedNotAllowed;
  }

  final accuracy = observation.accuracyMeters;
  if (accuracy == null || accuracy <= 0) {
    return ObservationRejectionReason.unknownAccuracy;
  }
  if (accuracy > policy.maxAccuracyMeters) {
    return ObservationRejectionReason.excessiveAccuracy;
  }

  final timestampUtc = observation.timestamp.toUtc();
  if (timestampUtc.isBefore(sessionStartUtc)) {
    return ObservationRejectionReason.beforeSession;
  }

  if (_exceedsDuration(nowUtc, timestampUtc, policy.maxObservationAge)) {
    return ObservationRejectionReason.stale;
  }

  if (_exceedsDuration(timestampUtc, nowUtc, policy.futureTolerance)) {
    return ObservationRejectionReason.futureTimestamp;
  }

  return null;
}

const int _maxInt64 = 0x7fffffffffffffff;

/// Returns `true` iff `later - earlier > limit` without shifting a [DateTime]
/// past Dart's representable range or overflowing 64-bit signed microseconds.
bool _exceedsDuration(DateTime later, DateTime earlier, Duration limit) {
  if (!later.isAfter(earlier)) {
    return false;
  }
  final laterUs = later.microsecondsSinceEpoch;
  final earlierUs = earlier.microsecondsSinceEpoch;
  if (earlierUs < 0 && laterUs > _maxInt64 + earlierUs) {
    return true;
  }
  return later.difference(earlier) > limit;
}
