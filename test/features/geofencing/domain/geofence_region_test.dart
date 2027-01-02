import 'package:flutter_test/flutter_test.dart';
import 'package:ovolo/features/geofencing/domain/geofence_region.dart';

void main() {
  const nonfinite = [double.nan, double.infinity, double.negativeInfinity];

  GeofenceRegion makeRegion({
    String ruleId = 'place-1',
    double latitude = 37.98,
    double longitude = 23.73,
    double radiusMeters = 100,
  }) => GeofenceRegion(
    ruleId: ruleId,
    latitude: latitude,
    longitude: longitude,
    radiusMeters: radiusMeters,
  );

  Matcher throwsErrorFor(String field) =>
      throwsA(isA<ArgumentError>().having((e) => e.name, 'name', field));

  test('preserves valid fields and exact rule IDs', () {
    for (final id in ['a', ' padded ', 'Κανόνας-1', 'place/42']) {
      final region = makeRegion(
        ruleId: id,
        latitude: 37.5,
        longitude: -23.25,
        radiusMeters: 75.5,
      );
      expect(region.ruleId, id);
      expect(region.latitude, 37.5);
      expect(region.longitude, -23.25);
      expect(region.radiusMeters, 75.5);
    }
  });

  test('rejects blank and whitespace-only rule IDs', () {
    for (final blank in ['', ' ', '\t\n', '\u00A0']) {
      expect(() => makeRegion(ruleId: blank), throwsErrorFor('ruleId'));
    }
  });

  test('accepts inclusive coordinate boundaries', () {
    for (final (lat, lon) in [
      (0.0, 0.0),
      (-90.0, -180.0),
      (-90.0, 180.0),
      (90.0, -180.0),
      (90.0, 180.0),
    ]) {
      final region = makeRegion(latitude: lat, longitude: lon);
      expect(region.latitude, lat);
      expect(region.longitude, lon);
    }
  });

  test('rejects out-of-range, NaN and infinite coordinates', () {
    for (final invalidLat in [-90.0001, 90.0001, ...nonfinite]) {
      expect(
        () => makeRegion(latitude: invalidLat),
        throwsErrorFor('latitude'),
      );
    }
    for (final invalidLon in [-180.0001, 180.0001, ...nonfinite]) {
      expect(
        () => makeRegion(longitude: invalidLon),
        throwsErrorFor('longitude'),
      );
    }
  });

  test(
    'accepts small and large finite positive radii and rejects invalid ones',
    () {
      for (final validRadius in [
        double.minPositive,
        0.25,
        100.0,
        1e7,
        double.maxFinite,
      ]) {
        expect(makeRegion(radiusMeters: validRadius).radiusMeters, validRadius);
      }

      for (final invalidRadius in [0.0, -0.001, -50.0, ...nonfinite]) {
        expect(
          () => makeRegion(radiusMeters: invalidRadius),
          throwsErrorFor('radiusMeters'),
        );
      }
    },
  );

  test(
    'does not disclose coordinates, radius or IDs in diagnostics or errors',
    () {
      final region = makeRegion(
        ruleId: 'secret-place',
        latitude: 37.123456,
        longitude: 23.654321,
        radiusMeters: 88.875,
      );
      final description = region.toString();
      expect(description, isNot(contains('37.123456')));
      expect(description, isNot(contains('23.654321')));
      expect(description, isNot(contains('88.875')));

      final invalidCalls = {
        '91.234567': () => makeRegion(latitude: 91.234567),
        '-181.654321': () => makeRegion(longitude: -181.654321),
        '-42.9876': () => makeRegion(radiusMeters: -42.9876),
      };

      invalidCalls.forEach((sensitiveValue, call) {
        expect(
          call,
          throwsA(
            isA<ArgumentError>().having(
              (e) => e.toString(),
              'description',
              isNot(contains(sensitiveValue)),
            ),
          ),
        );
      });
    },
  );
}
