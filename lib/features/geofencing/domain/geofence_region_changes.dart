import 'geofence_region.dart';

/// Immutable classification of geographic changes between two [GeofenceRegion]
/// snapshots keyed by exact `ruleId`.
///
/// The four groups — [added], [removed], [replaced], and [unchanged] — are
/// mutually exclusive, together cover the union of rule IDs in the compared
/// snapshots, and are each sorted by exact `ruleId.compareTo`.
///
/// An [unchanged] classification means only that geographic geometry
/// (`latitude`, `longitude`, `radiusMeters`) is numerically equal; non-geometry
/// rule metadata (such as labels or categories) is resolved separately.
final class GeofenceRegionChanges {
  const GeofenceRegionChanges._({
    required this.added,
    required this.removed,
    required this.replaced,
    required this.unchanged,
  });

  /// Regions present only in the `next` snapshot (from `next`).
  final List<GeofenceRegion> added;

  /// Regions present only in the `current` snapshot (from `current`).
  final List<GeofenceRegion> removed;

  /// Regions present in both snapshots whose numeric geometry changed
  /// (returning the `next` region).
  final List<GeofenceRegion> replaced;

  /// Regions present in both snapshots whose numeric geometry is equal
  /// (returning the `next` region).
  final List<GeofenceRegion> unchanged;

  /// Whether any region was added, removed, or replaced.
  bool get hasChanges =>
      added.isNotEmpty || removed.isNotEmpty || replaced.isNotEmpty;
}

/// Computes a deterministic [GeofenceRegionChanges] plan from [current] to
/// [next] using exact `ruleId` identity and exact numeric geometry comparison.
///
/// Performs O(n + m) comparison using temporary ID-keyed maps before sorting
/// each output group by exact `ruleId.compareTo`. Validates duplicate exact
/// rule IDs independently in [current] and [next] and throws a sanitized
/// [ArgumentError] without disclosing rule IDs, coordinates, or radii.
///
/// Uses exact numeric equality without a geographic epsilon: numerically equal
/// `+0.0` and `-0.0` classify as unchanged, whereas distinct representations
/// such as longitude `180.0` versus `-180.0` classify conservatively as
/// replaced.
GeofenceRegionChanges compareGeofenceRegions({
  required Iterable<GeofenceRegion> current,
  required Iterable<GeofenceRegion> next,
}) {
  final currentById = _indexByRuleId(current, 'current');
  final nextById = _indexByRuleId(next, 'next');

  final added = <GeofenceRegion>[];
  final removed = <GeofenceRegion>[];
  final replaced = <GeofenceRegion>[];
  final unchanged = <GeofenceRegion>[];

  for (final entry in currentById.entries) {
    final nextRegion = nextById[entry.key];
    if (nextRegion == null) {
      removed.add(entry.value);
    } else if (_hasSameGeometry(entry.value, nextRegion)) {
      unchanged.add(nextRegion);
    } else {
      replaced.add(nextRegion);
    }
  }

  for (final entry in nextById.entries) {
    if (!currentById.containsKey(entry.key)) {
      added.add(entry.value);
    }
  }

  return GeofenceRegionChanges._(
    added: _freezeSorted(added),
    removed: _freezeSorted(removed),
    replaced: _freezeSorted(replaced),
    unchanged: _freezeSorted(unchanged),
  );
}

Map<String, GeofenceRegion> _indexByRuleId(
  Iterable<GeofenceRegion> regions,
  String parameterName,
) {
  final byId = <String, GeofenceRegion>{};
  for (final region in regions) {
    if (byId.containsKey(region.ruleId)) {
      throw ArgumentError('Must not contain duplicate rule IDs', parameterName);
    }
    byId[region.ruleId] = region;
  }
  return byId;
}

bool _hasSameGeometry(GeofenceRegion a, GeofenceRegion b) =>
    a.latitude == b.latitude &&
    a.longitude == b.longitude &&
    a.radiusMeters == b.radiusMeters;

List<GeofenceRegion> _freezeSorted(List<GeofenceRegion> regions) {
  if (regions.isEmpty) {
    return const <GeofenceRegion>[];
  }
  regions.sort((a, b) => a.ruleId.compareTo(b.ruleId));
  return List<GeofenceRegion>.unmodifiable(regions);
}
