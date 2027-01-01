import 'package:flutter_test/flutter_test.dart';
import 'package:ovolo/core/models/place_rule.dart';
import 'package:ovolo/features/geofencing/domain/geofence_region.dart';
import 'package:ovolo/features/geofencing/domain/geofence_region_changes.dart';
import 'package:ovolo/features/geofencing/synchronization/place_rule_region_mapper.dart';

void main() {
  GeofenceRegion makeRegion(
    String ruleId, {
    double latitude = 37.98,
    double longitude = 23.73,
    double radiusMeters = 100,
  }) => GeofenceRegion(
    ruleId: ruleId,
    latitude: latitude,
    longitude: longitude,
    radiusMeters: radiusMeters,
  );

  test('handles empty, all-added, all-removed and all-unchanged snapshots', () {
    final empty = compareGeofenceRegions(current: const [], next: const []);
    expect(empty.added, isEmpty);
    expect(empty.removed, isEmpty);
    expect(empty.replaced, isEmpty);
    expect(empty.unchanged, isEmpty);
    expect(empty.hasChanges, isFalse);

    final nextA = makeRegion('a');
    final nextB = makeRegion('b');
    final allAdded = compareGeofenceRegions(
      current: const [],
      next: [nextB, nextA],
    );
    expect(allAdded.added.map((r) => r.ruleId).toList(), ['a', 'b']);
    expect(identical(allAdded.added[0], nextA), isTrue);
    expect(allAdded.removed, isEmpty);
    expect(allAdded.replaced, isEmpty);
    expect(allAdded.unchanged, isEmpty);
    expect(allAdded.hasChanges, isTrue);

    final currA = makeRegion('a');
    final currB = makeRegion('b');
    final allRemoved = compareGeofenceRegions(
      current: [currB, currA],
      next: const [],
    );
    expect(allRemoved.removed.map((r) => r.ruleId).toList(), ['a', 'b']);
    expect(identical(allRemoved.removed[0], currA), isTrue);
    expect(allRemoved.added, isEmpty);
    expect(allRemoved.replaced, isEmpty);
    expect(allRemoved.unchanged, isEmpty);
    expect(allRemoved.hasChanges, isTrue);

    // Distinct GeofenceRegion instances with equal geometry classify as unchanged
    // and return the next region instances.
    final nextCopyA = makeRegion('a');
    final nextCopyB = makeRegion('b');
    final allUnchanged = compareGeofenceRegions(
      current: [currB, currA],
      next: [nextCopyA, nextCopyB],
    );
    expect(allUnchanged.added, isEmpty);
    expect(allUnchanged.removed, isEmpty);
    expect(allUnchanged.replaced, isEmpty);
    expect(allUnchanged.unchanged.map((r) => r.ruleId).toList(), ['a', 'b']);
    expect(identical(allUnchanged.unchanged[0], nextCopyA), isTrue);
    expect(allUnchanged.hasChanges, isFalse);
  });

  test('classifies mixed added, removed, replaced and unchanged groups with exact instances', () {
    final removedCurr = makeRegion('d-removed');
    final replacedCurr = makeRegion('b-replaced', radiusMeters: 100);
    final replacedNext = makeRegion('b-replaced', radiusMeters: 150);
    final unchangedCurr = makeRegion('c-unchanged');
    final unchangedNext = makeRegion('c-unchanged');
    final addedNext = makeRegion('a-added');

    final plan = compareGeofenceRegions(
      current: [removedCurr, unchangedCurr, replacedCurr],
      next: [unchangedNext, addedNext, replacedNext],
    );

    expect(plan.hasChanges, isTrue);
    expect(plan.added, [same(addedNext)]);
    expect(plan.removed, [same(removedCurr)]);
    expect(plan.replaced, [same(replacedNext)]);
    expect(plan.unchanged, [same(unchangedNext)]);
  });

  test('uses exact numeric geometry comparison across single, multi, tiny, antimeridian and signed-zero changes', () {
    final current = [
      makeRegion('lat-only', latitude: 37.98),
      makeRegion('lon-only', longitude: 23.73),
      makeRegion('rad-only', radiusMeters: 100),
      makeRegion('multi', latitude: 10, longitude: 20, radiusMeters: 30),
      makeRegion('tiny-diff', latitude: 37.98),
      makeRegion('antimeridian', longitude: 180.0),
      makeRegion('signed-zero', latitude: 0.0, longitude: -0.0),
      makeRegion('same-geom-1', latitude: 1, longitude: 2, radiusMeters: 3),
      makeRegion('same-geom-2', latitude: 1, longitude: 2, radiusMeters: 3),
      makeRegion(' padded '),
      makeRegion('padded'),
    ];

    final next = [
      makeRegion('lat-only', latitude: 37.99),
      makeRegion('lon-only', longitude: 23.74),
      makeRegion('rad-only', radiusMeters: 101),
      makeRegion('multi', latitude: 11, longitude: 21, radiusMeters: 31),
      makeRegion('tiny-diff', latitude: 37.98 + 1e-12),
      makeRegion('antimeridian', longitude: -180.0),
      makeRegion('signed-zero', latitude: -0.0, longitude: 0.0),
      makeRegion('same-geom-1', latitude: 1, longitude: 2, radiusMeters: 3),
      makeRegion('same-geom-2', latitude: 1, longitude: 2, radiusMeters: 3),
      makeRegion(' padded ', radiusMeters: 200),
      makeRegion('padded'),
    ];

    final plan = compareGeofenceRegions(current: current, next: next);

    expect(plan.hasChanges, isTrue);
    expect(plan.added, isEmpty);
    expect(plan.removed, isEmpty);
    expect(plan.replaced.map((r) => r.ruleId).toList(), [
      ' padded ',
      'antimeridian',
      'lat-only',
      'lon-only',
      'multi',
      'rad-only',
      'tiny-diff',
    ]);
    expect(plan.unchanged.map((r) => r.ruleId).toList(), [
      'padded',
      'same-geom-1',
      'same-geom-2',
      'signed-zero',
    ]);
  });

  test('rejects duplicate rule IDs independently in current and next without leaking values', () {
    expect(
      () => compareGeofenceRegions(
        current: [
          makeRegion('secret-curr', latitude: 37.123456, radiusMeters: 77.5),
          makeRegion('secret-curr', latitude: 38.0),
        ],
        next: [makeRegion('ok')],
      ),
      throwsA(
        isA<ArgumentError>()
            .having((e) => e.name, 'name', 'current')
            .having(
              (e) => e.toString(),
              'description',
              allOf(
                isNot(contains('secret-curr')),
                isNot(contains('37.123456')),
                isNot(contains('77.5')),
              ),
            ),
      ),
    );

    expect(
      () => compareGeofenceRegions(
        current: [makeRegion('ok')],
        next: [
          makeRegion('secret-next', longitude: 23.654321, radiusMeters: 99.25),
          makeRegion('secret-next', longitude: 24.0),
        ],
      ),
      throwsA(
        isA<ArgumentError>()
            .having((e) => e.name, 'name', 'next')
            .having(
              (e) => e.toString(),
              'description',
              allOf(
                isNot(contains('secret-next')),
                isNot(contains('23.654321')),
                isNot(contains('99.25')),
              ),
            ),
      ),
    );
  });

  test('produces deterministically sorted immutable snapshots isolated from caller mutations and diagnostics', () {
    final callerCurrent = [
      makeRegion('r-z', latitude: 37.123456, longitude: 23.654321),
      makeRegion('r-a'),
      makeRegion('r-m'),
    ];
    final callerNext = [
      makeRegion('r-y'),
      makeRegion('r-b'),
      makeRegion('r-m', radiusMeters: 250),
    ];

    final plan = compareGeofenceRegions(
      current: callerCurrent,
      next: callerNext,
    );

    // Mutating caller collections afterward cannot alter the plan.
    callerCurrent.clear();
    callerNext.clear();

    expect(plan.added.map((r) => r.ruleId).toList(), ['r-b', 'r-y']);
    expect(plan.removed.map((r) => r.ruleId).toList(), ['r-a', 'r-z']);
    expect(plan.replaced.map((r) => r.ruleId).toList(), ['r-m']);
    expect(plan.unchanged, isEmpty);

    expect(() => plan.added.clear(), throwsUnsupportedError);
    expect(() => plan.removed.clear(), throwsUnsupportedError);
    expect(() => plan.replaced.clear(), throwsUnsupportedError);
    expect(() => plan.unchanged.clear(), throwsUnsupportedError);

    expect(plan.toString(), isNot(contains('37.123456')));
    expect(plan.toString(), isNot(contains('23.654321')));
  });

  test('combined mapper and comparison separates metadata-only edits from geometry and enablement changes', () {
    final renameRule = PlaceRule(
      id: 'rule-rename',
      placeLabel: 'Παλιό καφέ',
      latitude: 37.9800,
      longitude: 23.7300,
      radiusMeters: 100,
      categoryId: 'coffee',
      isEnabled: true,
    );
    final recategorizeRule = PlaceRule(
      id: 'rule-category',
      placeLabel: 'Σούπερ μάρκετ',
      latitude: 37.9810,
      longitude: 23.7310,
      radiusMeters: 120,
      categoryId: 'supermarket',
      isEnabled: true,
    );
    final geometryRule = PlaceRule(
      id: 'rule-geometry',
      placeLabel: 'Γραφείο',
      latitude: 37.9820,
      longitude: 23.7320,
      radiusMeters: 150,
      categoryId: 'transportation',
      isEnabled: true,
    );
    final disableRule = PlaceRule(
      id: 'rule-disable',
      placeLabel: 'Εστιατόριο',
      latitude: 37.9830,
      longitude: 23.7330,
      radiusMeters: 90,
      categoryId: 'food',
      isEnabled: true,
    );
    final enableRule = PlaceRule(
      id: 'rule-enable',
      placeLabel: 'Γυμναστήριο',
      latitude: 37.9840,
      longitude: 23.7340,
      radiusMeters: 80,
      categoryId: null,
      isEnabled: false,
    );
    final deleteRule = PlaceRule(
      id: 'rule-delete',
      placeLabel: 'Παλιό κατάστημα',
      latitude: 37.9850,
      longitude: 23.7350,
      radiusMeters: 70,
      categoryId: 'uncategorized',
      isEnabled: true,
    );

    final originalRegions = mapEnabledPlaceRules([
      deleteRule,
      enableRule,
      disableRule,
      geometryRule,
      recategorizeRule,
      renameRule,
    ]);

    final updatedRules = [
      // Metadata-only changes: must remain unchanged.
      renameRule.copyWith(placeLabel: 'Νέο καφέ'),
      recategorizeRule.copyWith(categoryId: () => null),
      // Geometry change: must classify as replaced.
      geometryRule.copyWith(radiusMeters: 225),
      // Disable an enabled rule: must classify as removed.
      disableRule.copyWith(isEnabled: false),
      // Enable a previously disabled rule: must classify as added.
      enableRule.copyWith(isEnabled: true),
      // deleteRule omitted (deleted): must classify as removed.
      // Brand-new enabled rule: must classify as added.
      PlaceRule(
        id: 'rule-added',
        placeLabel: 'Νέα τοποθεσία',
        latitude: 37.9860,
        longitude: 23.7360,
        radiusMeters: 110,
        categoryId: 'coffee',
        isEnabled: true,
      ),
      // Brand-new disabled rule: excluded from active regions.
      PlaceRule(
        id: 'rule-added-disabled',
        placeLabel: 'Ανενεργή',
        latitude: 37.9870,
        longitude: 23.7370,
        radiusMeters: 60,
        categoryId: null,
        isEnabled: false,
      ),
    ];

    final nextRegions = mapEnabledPlaceRules(updatedRules);
    final plan = compareGeofenceRegions(
      current: originalRegions,
      next: nextRegions,
    );

    expect(plan.hasChanges, isTrue);
    expect(plan.added.map((r) => r.ruleId).toList(), [
      'rule-added',
      'rule-enable',
    ]);
    expect(plan.removed.map((r) => r.ruleId).toList(), [
      'rule-delete',
      'rule-disable',
    ]);
    expect(plan.replaced.map((r) => r.ruleId).toList(), ['rule-geometry']);
    expect(plan.replaced.single.radiusMeters, 225);
    expect(plan.unchanged.map((r) => r.ruleId).toList(), [
      'rule-category',
      'rule-rename',
    ]);
  });
}
