import 'dart:math' as math;

import 'location_observation.dart';

/// Mean spherical Earth radius in meters used by [haversineDistanceMeters].
const double _earthRadiusMeters = 6371000.0;
const double _degreesToRadians = math.pi / 180.0;

/// Computes the approximate spherical surface distance in meters between two
/// geographic points using the Haversine formula.
///
/// This is an approximate spherical calculation with mean Earth radius
/// 6,371,000 meters, not a high-precision ellipsoidal geodesic.
///
/// Throws an [ArgumentError] without disclosing coordinate values if any
/// latitude is outside `[-90, 90]`, any longitude is outside `[-180, 180]`, or
/// any input is nonfinite.
double haversineDistanceMeters({
  required double latitude1,
  required double longitude1,
  required double latitude2,
  required double longitude2,
}) {
  _requireLatitude(latitude1, 'latitude1');
  _requireLongitude(longitude1, 'longitude1');
  _requireLatitude(latitude2, 'latitude2');
  _requireLongitude(longitude2, 'longitude2');

  if (latitude1 == latitude2 && longitude1 == longitude2) {
    return 0.0;
  }

  final lat1 = latitude1 * _degreesToRadians;
  final lat2 = latitude2 * _degreesToRadians;
  final deltaLat = (latitude2 - latitude1) * _degreesToRadians;

  // Wrap longitude difference to the shortest arc [-180, 180] degrees to
  // preserve precision across the antimeridian.
  var deltaLonDegrees = longitude2 - longitude1;
  if (deltaLonDegrees > 180) {
    deltaLonDegrees -= 360;
  } else if (deltaLonDegrees < -180) {
    deltaLonDegrees += 360;
  }
  final deltaLon = deltaLonDegrees * _degreesToRadians;

  final sinHalfLat = math.sin(deltaLat / 2);
  final sinHalfLon = math.sin(deltaLon / 2);
  final rawHaversine =
      sinHalfLat * sinHalfLat +
      math.cos(lat1) * math.cos(lat2) * sinHalfLon * sinHalfLon;
  final haversine = rawHaversine.clamp(0.0, 1.0);
  final centralAngle =
      2 * math.atan2(math.sqrt(haversine), math.sqrt(1 - haversine));
  return _earthRadiusMeters * centralAngle;
}

/// Classifies a single observation conservatively relative to a circular
/// geofence.
///
/// Returns [ObservationClassification.inside] only when
/// `distanceMeters + accuracyMeters < radiusMeters`,
/// [ObservationClassification.outside] only when
/// `distanceMeters - accuracyMeters > radiusMeters`, and
/// [ObservationClassification.uncertain] otherwise (including exact equality
/// on either boundary).
///
/// Reported accuracy is treated as an estimate, not a guaranteed geometric
/// error bound. Policy accuracy limits are enforced separately by the
/// observation validator, not here.
///
/// Throws an [ArgumentError] without disclosing input values if
/// [distanceMeters] is nonfinite or negative, or if [radiusMeters] or
/// [accuracyMeters] is nonfinite or not strictly positive.
ObservationClassification classifyGeofence({
  required double distanceMeters,
  required double radiusMeters,
  required double accuracyMeters,
}) {
  if (!distanceMeters.isFinite || distanceMeters < 0) {
    throw ArgumentError('Must be finite and nonnegative', 'distanceMeters');
  }
  if (!radiusMeters.isFinite || radiusMeters <= 0) {
    throw ArgumentError('Must be finite and positive', 'radiusMeters');
  }
  if (!accuracyMeters.isFinite || accuracyMeters <= 0) {
    throw ArgumentError('Must be finite and positive', 'accuracyMeters');
  }

  if (distanceMeters + accuracyMeters < radiusMeters) {
    return ObservationClassification.inside;
  }
  if (distanceMeters - accuracyMeters > radiusMeters) {
    return ObservationClassification.outside;
  }
  return ObservationClassification.uncertain;
}

void _requireLatitude(double value, String name) {
  if (!value.isFinite || value.abs() > 90) {
    throw ArgumentError('Must be finite and between -90 and 90', name);
  }
}

void _requireLongitude(double value, String name) {
  if (!value.isFinite || value.abs() > 180) {
    throw ArgumentError('Must be finite and between -180 and 180', name);
  }
}
