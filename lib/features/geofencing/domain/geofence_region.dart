/// Immutable circular geofence geometry for one enabled place rule.
///
/// Contains only the geometric identity required by the geofencing domain
/// engine. Carries no display labels, category IDs, enabled flags, notification
/// content, or database metadata.
///
/// Contains sensitive coordinates: keep in memory only and do not log.
final class GeofenceRegion {
  /// Creates a validated geofence region.
  ///
  /// Errors name only the invalid parameter without disclosing coordinates,
  /// radius, or rule identifier values.
  GeofenceRegion({
    required this.ruleId,
    required this.latitude,
    required this.longitude,
    required this.radiusMeters,
  }) {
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

  /// Exact identifier of the enabled place rule.
  final String ruleId;

  /// Center latitude in degrees within `[-90, 90]`.
  final double latitude;

  /// Center longitude in degrees within `[-180, 180]`.
  final double longitude;

  /// Positive finite radius in meters.
  final double radiusMeters;
}
