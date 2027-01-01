import 'package:flutter_test/flutter_test.dart';
import 'package:ovolo/core/models/place_rule.dart';
import 'package:ovolo/features/geofencing/domain/geofence_region.dart';
import 'package:ovolo/features/geofencing/synchronization/place_rule_region_mapper.dart';

void main() {
  PlaceRule makeRule({
    required String id,
    String placeLabel = 'Καφέ δοκιμής',
    double latitude = 37.9838123456,
    double longitude = 23.7275987654,
    double radiusMeters = 125.375,
    String? categoryId = 'coffee',
    bool isEnabled = true,
  }) => PlaceRule(
    id: id,
    placeLabel: placeLabel,
    latitude: latitude,
    longitude: longitude,
    radiusMeters: radiusMeters,
    categoryId: categoryId,
    isEnabled: isEnabled,
  );

  test('returns empty immutable list for empty or all-disabled inputs', () {
    final fromEmpty = mapEnabledPlaceRules(const []);
    expect(fromEmpty, isEmpty);
    expect(
      () => fromEmpty.add(
        GeofenceRegion(
          ruleId: 'x',
          latitude: 0,
          longitude: 0,
          radiusMeters: 10,
        ),
      ),
      throwsUnsupportedError,
    );

    final fromAllDisabled = mapEnabledPlaceRules([
      makeRule(id: 'a', isEnabled: false),
      makeRule(id: 'b', isEnabled: false),
    ]);
    expect(fromAllDisabled, isEmpty);
    expect(() => fromAllDisabled.clear(), throwsUnsupportedError);
  });

  test('maps only enabled rules preserving exact IDs, coordinates, bounds and radii', () {
    final regions = mapEnabledPlaceRules([
      makeRule(
        id: 'padded-disabled',
        isEnabled: false,
        latitude: 10,
        longitude: 20,
      ),
      makeRule(
        id: ' padded ',
        placeLabel: 'Μυστικό όνομα',
        latitude: -90.0,
        longitude: -180.0,
        radiusMeters: double.minPositive,
        categoryId: 'supermarket',
      ),
      makeRule(
        id: 'Κανόνας-1',
        placeLabel: 'Ακριβής θέση',
        latitude: 37.9838123456789,
        longitude: 23.7275987654321,
        radiusMeters: 75.125,
        categoryId: null,
      ),
      makeRule(
        id: 'max-bounds',
        latitude: 90.0,
        longitude: 180.0,
        radiusMeters: double.maxFinite,
        categoryId: 'transportation',
      ),
    ]);

    expect(regions.map((r) => r.ruleId).toList(), [
      ' padded ',
      'max-bounds',
      'Κανόνας-1',
    ]);

    expect(regions[0].latitude, -90.0);
    expect(regions[0].longitude, -180.0);
    expect(regions[0].radiusMeters, double.minPositive);

    expect(regions[1].latitude, 90.0);
    expect(regions[1].longitude, 180.0);
    expect(regions[1].radiusMeters, double.maxFinite);

    expect(regions[2].latitude, 37.9838123456789);
    expect(regions[2].longitude, 23.7275987654321);
    expect(regions[2].radiusMeters, 75.125);

    // Metadata (labels/categories) is excluded from GeofenceRegion diagnostics.
    for (final region in regions) {
      expect(region.toString(), isNot(contains('Μυστικό όνομα')));
      expect(region.toString(), isNot(contains('supermarket')));
    }
  });

  test(
    'keeps distinct IDs with identical geometry and padded vs unpadded IDs',
    () {
      final regions = mapEnabledPlaceRules([
        makeRule(
          id: 'rule-2',
          latitude: 37.98,
          longitude: 23.73,
          radiusMeters: 50,
        ),
        makeRule(
          id: 'rule-1',
          latitude: 37.98,
          longitude: 23.73,
          radiusMeters: 50,
        ),
        makeRule(
          id: ' rule-1 ',
          latitude: 37.98,
          longitude: 23.73,
          radiusMeters: 50,
        ),
      ]);

      expect(regions.map((r) => r.ruleId).toList(), [
        ' rule-1 ',
        'rule-1',
        'rule-2',
      ]);
    },
  );

  test('rejects duplicate rule IDs including disabled records without leaking sensitive values', () {
    final duplicateCases = [
      // Two enabled rules with the same ID.
      [
        makeRule(
          id: 'secret-dup-1',
          placeLabel: 'Secret Cafe',
          latitude: 37.123456,
          longitude: 23.654321,
          radiusMeters: 88.5,
          categoryId: 'coffee',
        ),
        makeRule(id: 'secret-dup-1', latitude: 38.0, longitude: 24.0),
      ],
      // One enabled and one disabled rule with the same ID.
      [
        makeRule(id: 'secret-dup-2', isEnabled: true),
        makeRule(id: 'secret-dup-2', isEnabled: false),
      ],
      // Two disabled rules with the same ID.
      [
        makeRule(id: 'secret-dup-3', isEnabled: false),
        makeRule(id: 'secret-dup-3', isEnabled: false),
      ],
    ];

    for (final rules in duplicateCases) {
      expect(
        () => mapEnabledPlaceRules(rules),
        throwsA(
          isA<ArgumentError>()
              .having((e) => e.name, 'name', 'rules')
              .having(
                (e) => e.toString(),
                'description',
                allOf(
                  isNot(contains('secret-dup')),
                  isNot(contains('Secret Cafe')),
                  isNot(contains('coffee')),
                  isNot(contains('37.123456')),
                  isNot(contains('23.654321')),
                  isNot(contains('88.5')),
                ),
              ),
        ),
      );
    }
  });

  test('sorts deterministically, reads iterable once, returns immutable list and isolates caller list', () {
    final callerList = [
      makeRule(id: 'zeta'),
      makeRule(id: 'alpha'),
      makeRule(id: 'mid'),
    ];
    var iterations = 0;
    Iterable<PlaceRule> singlePass() sync* {
      iterations += 1;
      yield* callerList;
    }

    final result = mapEnabledPlaceRules(singlePass());
    expect(iterations, 1);
    expect(result.map((r) => r.ruleId).toList(), ['alpha', 'mid', 'zeta']);

    // Mutating callerList does not affect the returned snapshot.
    callerList.clear();
    expect(result.map((r) => r.ruleId).toList(), ['alpha', 'mid', 'zeta']);

    // Returned list is unmodifiable.
    expect(() => result.removeLast(), throwsUnsupportedError);
  });
}
