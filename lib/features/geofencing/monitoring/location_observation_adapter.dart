import 'package:geolocator/geolocator.dart';

import '../domain/location_observation.dart';

/// Maps a Geolocator [LocationAccuracyStatus] authorization value to the
/// domain [AuthorizationPrecision] contract.
///
/// Never infers precise authorization from measurement accuracy. `null` and
/// [LocationAccuracyStatus.unknown] map conservatively to
/// [AuthorizationPrecision.unknown].
AuthorizationPrecision mapAuthorizationPrecision(
  LocationAccuracyStatus? status,
) => switch (status) {
  LocationAccuracyStatus.precise => AuthorizationPrecision.precise,
  LocationAccuracyStatus.reduced => AuthorizationPrecision.approximate,
  LocationAccuracyStatus.unknown || null => AuthorizationPrecision.unknown,
};

/// Deterministically converts a Geolocator [position], caller-captured
/// monotonic [receivedAt], and explicitly supplied [precision] into a
/// structurally validated [LocationObservation].
///
/// Preserves raw coordinates, provider timestamp (normalized to UTC by
/// [LocationObservation]), `isMocked`, explicit [receivedAt], and explicit
/// [precision] without applying freshness, quality, duplicate, or geographic
/// policies (which remain owned by the domain validator and engine).
///
/// Accuracy handling for `geolocator_platform_interface 4.5.0`:
/// - When `position.hasAccuracy` is `true`, `position.accuracy` is preserved
///   verbatim—including `0.0`, which the domain validator rejects as unknown
///   accuracy.
/// - When `position.hasAccuracy` is `false`, `0.0` is an unmeasured platform
///   placeholder rather than a measurement, so valid nonnegative finite values
///   map to `null` (`accuracyMeters: null`).
/// - Non-finite or negative `position.accuracy` always fails structural
///   validation with a sanitized [ArgumentError], regardless of
///   `position.hasAccuracy`.
LocationObservation toLocationObservation(
  Position position, {
  required Duration receivedAt,
  required AuthorizationPrecision precision,
}) {
  final double? accuracyMeters;
  if (position.hasAccuracy) {
    accuracyMeters = position.accuracy;
  } else if (!position.accuracy.isFinite || position.accuracy < 0) {
    accuracyMeters = position.accuracy;
  } else {
    accuracyMeters = null;
  }

  return LocationObservation(
    latitude: position.latitude,
    longitude: position.longitude,
    accuracyMeters: accuracyMeters,
    timestamp: position.timestamp,
    receivedAt: receivedAt,
    precision: precision,
    isMocked: position.isMocked,
  );
}
