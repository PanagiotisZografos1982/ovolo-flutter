import '../../../core/models/place_rule.dart';
import '../domain/geofence_region.dart';

/// Maps enabled [PlaceRule] records into an immutable, deterministically
/// ordered list of [GeofenceRegion] geometries.
///
/// Validates exact `id` uniqueness across all supplied rules — including
/// disabled records — before excluding disabled rules. Preserves exact rule
/// IDs, coordinates, and radii without rounding or normalization, and excludes
/// display metadata (`placeLabel`, `categoryId`).
///
/// Iterates [rules] once without mutating the caller's collection and returns
/// an unmodifiable list sorted by exact `ruleId.compareTo`.
///
/// Throws a sanitized [ArgumentError] without disclosing rule IDs, labels,
/// category IDs, coordinates, or radii if [rules] contains duplicate IDs.
List<GeofenceRegion> mapEnabledPlaceRules(Iterable<PlaceRule> rules) {
  final seenIds = <String>{};
  final enabledRegions = <GeofenceRegion>[];

  for (final rule in rules) {
    if (!seenIds.add(rule.id)) {
      throw ArgumentError('Must not contain duplicate rule IDs', 'rules');
    }
    if (!rule.isEnabled) {
      continue;
    }
    enabledRegions.add(
      GeofenceRegion(
        ruleId: rule.id,
        latitude: rule.latitude,
        longitude: rule.longitude,
        radiusMeters: rule.radiusMeters,
      ),
    );
  }

  if (enabledRegions.isEmpty) {
    return const <GeofenceRegion>[];
  }

  enabledRegions.sort((a, b) => a.ruleId.compareTo(b.ruleId));
  return List<GeofenceRegion>.unmodifiable(enabledRegions);
}
