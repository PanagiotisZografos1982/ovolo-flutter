/// How precisely the user allowed the app to read the location.
///
/// Independent of the accuracy that a single measurement reports.
enum AuthorizationPrecision { precise, approximate, unknown }

/// Where one observation lies relative to one circular region.
///
/// This describes a single observation. It is not a confirmed presence state.
enum ObservationClassification {
  inside,
  outside,

  /// The reported accuracy does not allow a decision.
  uncertain,
}

/// One location measurement received during an acquisition session.
///
/// Only the structure is validated. An observation can be valid here and still
/// be unusable as evidence, for example because it is old, approximate, mocked
/// or has no known accuracy. Deciding that is left to the detection policy.
///
/// Contains sensitive coordinates: keep it in memory only and do not log it.
final class LocationObservation {
  /// Errors name the invalid field but leave out its value, because the value
  /// may be a coordinate.
  LocationObservation({
    required this.latitude,
    required this.longitude,
    required this.accuracyMeters,
    required DateTime timestamp,
    required this.receivedAt,
    required this.precision,
    required this.isMocked,
  }) : timestamp = timestamp.toUtc() {
    if (!latitude.isFinite || latitude.abs() > 90) {
      throw ArgumentError('Must be finite and between -90 and 90', 'latitude');
    }
    if (!longitude.isFinite || longitude.abs() > 180) {
      throw ArgumentError(
        'Must be finite and between -180 and 180',
        'longitude',
      );
    }
    final accuracy = accuracyMeters;
    if (accuracy != null && (!accuracy.isFinite || accuracy < 0)) {
      throw ArgumentError(
        'Must be null, or finite and nonnegative',
        'accuracyMeters',
      );
    }
    if (receivedAt.isNegative) {
      throw ArgumentError('Must be nonnegative', 'receivedAt');
    }
  }

  final double latitude;
  final double longitude;

  /// Estimated horizontal accuracy, not a guaranteed error bound.
  ///
  /// Null means that none was reported. Zero is preserved as received, but
  /// does not mean that the position is exact.
  final double? accuracyMeters;

  /// When the source determined the position, as wall-clock time in UTC.
  ///
  /// Can be wrong or move backwards. Use [receivedAt] to measure elapsed time.
  final DateTime timestamp;

  /// When the observation was received, as monotonic time since its
  /// acquisition session started.
  ///
  /// Not comparable between sessions.
  final Duration receivedAt;

  final AuthorizationPrecision precision;

  /// Whether the platform marked the position as mocked.
  ///
  /// False does not prove that the position is real.
  final bool isMocked;
}
