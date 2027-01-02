import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:ovolo/features/geofencing/domain/geofence_geometry.dart';
import 'package:ovolo/features/geofencing/domain/location_observation.dart';

void main() {
  const nonfinite = [double.nan, double.infinity, double.negativeInfinity];

  // Independent spherical reference constants derived from R = 6,371,000 m.
  const oneDegreeArcMeters = 2 * math.pi * 6371000.0 / 360.0;
  const quarterCircumferenceMeters = math.pi * 6371000.0 / 2.0;
  const halfCircumferenceMeters = math.pi * 6371000.0;

  Matcher throwsErrorFor(String field) =>
      throwsA(isA<ArgumentError>().having((e) => e.name, 'name', field));

  group('haversineDistanceMeters', () {
    test('returns zero for identical coordinates', () {
      for (final (lat, lon) in [
        (0.0, 0.0),
        (-0.0, 0.0),
        (37.9838, 23.7275),
        (-90.0, -180.0),
        (90.0, 180.0),
      ]) {
        expect(
          haversineDistanceMeters(
            latitude1: lat,
            longitude1: lon,
            latitude2: lat,
            longitude2: lon,
          ),
          0.0,
        );
      }
    });

    test('computes known approximate equatorial distance', () {
      final distance = haversineDistanceMeters(
        latitude1: 0,
        longitude1: 0,
        latitude2: 0,
        longitude2: 1,
      );

      expect(distance, closeTo(oneDegreeArcMeters, 0.1));
      expect(distance, closeTo(111194.93, 0.1));
    });

    test('computes short local meridional and east-west distances', () {
      final north100m = haversineDistanceMeters(
        latitude1: 37.98,
        longitude1: 23.73,
        latitude2: 37.981,
        longitude2: 23.73,
      );
      expect(north100m, closeTo(111.19, 0.1));

      final north10m = haversineDistanceMeters(
        latitude1: 37.98,
        longitude1: 23.73,
        latitude2: 37.9801,
        longitude2: 23.73,
      );
      expect(north10m, closeTo(11.12, 0.05));

      // At 37.98 deg N, 0.001 deg east is ~111.195 * cos(37.98 deg) ~= 87.65 m.
      final eastAtMidLatitude = haversineDistanceMeters(
        latitude1: 37.98,
        longitude1: 23.73,
        latitude2: 37.98,
        longitude2: 23.731,
      );
      expect(eastAtMidLatitude, closeTo(87.65, 0.5));
    });

    test(
      'is symmetric for arbitrary, cross-hemisphere and antimeridian pairs',
      () {
        const pairs = [
          (37.9838, 23.7275, 40.6401, 22.9444),
          (-33.8688, 151.2093, 51.5074, -0.1278),
          (10.0, 179.9, 10.0, -179.9),
        ];

        for (final (lat1, lon1, lat2, lon2) in pairs) {
          final forward = haversineDistanceMeters(
            latitude1: lat1,
            longitude1: lon1,
            latitude2: lat2,
            longitude2: lon2,
          );
          final reverse = haversineDistanceMeters(
            latitude1: lat2,
            longitude1: lon2,
            latitude2: lat1,
            longitude2: lon1,
          );
          expect(forward, reverse);
        }
      },
    );

    test('measures antimeridian crossings along the shorter arc', () {
      final equatorialCrossing = haversineDistanceMeters(
        latitude1: 0,
        longitude1: 179.9,
        latitude2: 0,
        longitude2: -179.9,
      );
      expect(equatorialCrossing, closeTo(0.2 * oneDegreeArcMeters, 0.1));
      expect(equatorialCrossing, lessThan(25000));

      // At 60 deg N, 1 deg longitude is approximately half the equatorial arc.
      final northernCrossing = haversineDistanceMeters(
        latitude1: 60,
        longitude1: 179.5,
        latitude2: 60,
        longitude2: -179.5,
      );
      expect(northernCrossing, closeTo(55597, 5));

      final sameAntimeridianPoint = haversineDistanceMeters(
        latitude1: 0,
        longitude1: 180,
        latitude2: 0,
        longitude2: -180,
      );
      expect(sameAntimeridianPoint, 0.0);
    });

    test('handles polar coordinates accurately', () {
      final northPoleDifferentLongitudes = haversineDistanceMeters(
        latitude1: 90,
        longitude1: 0,
        latitude2: 90,
        longitude2: 135,
      );
      expect(northPoleDifferentLongitudes, closeTo(0.0, 1e-6));
      expect(northPoleDifferentLongitudes, greaterThanOrEqualTo(0.0));

      final southPoleDifferentLongitudes = haversineDistanceMeters(
        latitude1: -90,
        longitude1: -45,
        latitude2: -90,
        longitude2: 120,
      );
      expect(southPoleDifferentLongitudes, closeTo(0.0, 1e-6));
      expect(southPoleDifferentLongitudes, greaterThanOrEqualTo(0.0));

      final equatorToNorthPole = haversineDistanceMeters(
        latitude1: 0,
        longitude1: 0,
        latitude2: 90,
        longitude2: 0,
      );
      expect(equatorToNorthPole, closeTo(quarterCircumferenceMeters, 1.0));

      final nearNorthPole = haversineDistanceMeters(
        latitude1: 89.999,
        longitude1: 0,
        latitude2: 90,
        longitude2: 180,
      );
      expect(nearNorthPole, closeTo(111.19, 0.1));
    });

    test('handles antipodal and nearly antipodal coordinates without NaN', () {
      const antipodalPairs = [
        (0.0, 0.0, 0.0, 180.0),
        (90.0, 0.0, -90.0, 0.0),
        (37.98, 23.73, -37.98, -156.27),
      ];

      for (final (lat1, lon1, lat2, lon2) in antipodalPairs) {
        final distance = haversineDistanceMeters(
          latitude1: lat1,
          longitude1: lon1,
          latitude2: lat2,
          longitude2: lon2,
        );
        expect(distance.isFinite, isTrue);
        expect(distance, closeTo(halfCircumferenceMeters, 1.0));
      }

      const nearlyAntipodalPairs = [
        (0.0, 0.0, 0.0, 179.9999999),
        (37.98, 23.73, -37.9799999, -156.2699999),
      ];

      for (final (lat1, lon1, lat2, lon2) in nearlyAntipodalPairs) {
        final distance = haversineDistanceMeters(
          latitude1: lat1,
          longitude1: lon1,
          latitude2: lat2,
          longitude2: lon2,
        );
        expect(distance.isFinite, isTrue);
        expect(distance, greaterThanOrEqualTo(0.0));
        expect(distance, closeTo(halfCircumferenceMeters, 1.0));
      }
    });

    test('accepts all inclusive coordinate boundary combinations', () {
      const corners = [
        (-90.0, -180.0),
        (-90.0, 180.0),
        (90.0, -180.0),
        (90.0, 180.0),
      ];

      for (final (lat1, lon1) in corners) {
        for (final (lat2, lon2) in corners) {
          final distance = haversineDistanceMeters(
            latitude1: lat1,
            longitude1: lon1,
            latitude2: lat2,
            longitude2: lon2,
          );
          expect(distance.isFinite, isTrue);
          expect(distance, greaterThanOrEqualTo(0.0));
        }
      }
    });

    test('rejects out-of-range, NaN and infinite coordinates', () {
      for (final invalidLat in [-90.0001, 90.0001, ...nonfinite]) {
        expect(
          () => haversineDistanceMeters(
            latitude1: invalidLat,
            longitude1: 0,
            latitude2: 0,
            longitude2: 0,
          ),
          throwsErrorFor('latitude1'),
        );
        expect(
          () => haversineDistanceMeters(
            latitude1: 0,
            longitude1: 0,
            latitude2: invalidLat,
            longitude2: 0,
          ),
          throwsErrorFor('latitude2'),
        );
      }

      for (final invalidLon in [-180.0001, 180.0001, ...nonfinite]) {
        expect(
          () => haversineDistanceMeters(
            latitude1: 0,
            longitude1: invalidLon,
            latitude2: 0,
            longitude2: 0,
          ),
          throwsErrorFor('longitude1'),
        );
        expect(
          () => haversineDistanceMeters(
            latitude1: 0,
            longitude1: 0,
            latitude2: 0,
            longitude2: invalidLon,
          ),
          throwsErrorFor('longitude2'),
        );
      }
    });

    test('does not disclose coordinates in validation errors', () {
      final invalidCalls = {
        '91.234567': () => haversineDistanceMeters(
          latitude1: 91.234567,
          longitude1: 23.7275,
          latitude2: 37.9838,
          longitude2: 23.7275,
        ),
        '-181.654321': () => haversineDistanceMeters(
          latitude1: 37.9838,
          longitude1: -181.654321,
          latitude2: 37.9838,
          longitude2: 23.7275,
        ),
        '-92.111222': () => haversineDistanceMeters(
          latitude1: 37.9838,
          longitude1: 23.7275,
          latitude2: -92.111222,
          longitude2: 23.7275,
        ),
        '182.333444': () => haversineDistanceMeters(
          latitude1: 37.9838,
          longitude1: 23.7275,
          latitude2: 37.9838,
          longitude2: 182.333444,
        ),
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
    });
  });

  group('classifyGeofence', () {
    test('classifies clearly inside and clearly outside observations', () {
      expect(
        classifyGeofence(
          distanceMeters: 0,
          radiusMeters: 50,
          accuracyMeters: 10,
        ),
        ObservationClassification.inside,
      );
      expect(
        classifyGeofence(
          distanceMeters: 30,
          radiusMeters: 50,
          accuracyMeters: 15,
        ),
        ObservationClassification.inside,
      );
      expect(
        classifyGeofence(
          distanceMeters: 70,
          radiusMeters: 50,
          accuracyMeters: 15,
        ),
        ObservationClassification.outside,
      );
    });

    test('classifies accuracy overlapping the boundary as uncertain', () {
      // Distance is inside radius, but accuracy reaches across the boundary.
      expect(
        classifyGeofence(
          distanceMeters: 45,
          radiusMeters: 50,
          accuracyMeters: 10,
        ),
        ObservationClassification.uncertain,
      );
      // Distance is outside radius, but accuracy reaches inside the boundary.
      expect(
        classifyGeofence(
          distanceMeters: 55,
          radiusMeters: 50,
          accuracyMeters: 10,
        ),
        ObservationClassification.uncertain,
      );
      // Distance lies exactly on the radius.
      expect(
        classifyGeofence(
          distanceMeters: 50,
          radiusMeters: 50,
          accuracyMeters: 1,
        ),
        ObservationClassification.uncertain,
      );
    });

    test('treats exact equality on either boundary as uncertain', () {
      // distance + accuracy == radius
      expect(
        classifyGeofence(
          distanceMeters: 40,
          radiusMeters: 50,
          accuracyMeters: 10,
        ),
        ObservationClassification.uncertain,
      );
      // distance - accuracy == radius
      expect(
        classifyGeofence(
          distanceMeters: 60,
          radiusMeters: 50,
          accuracyMeters: 10,
        ),
        ObservationClassification.uncertain,
      );
    });

    test('handles accuracy larger than radius', () {
      expect(
        classifyGeofence(
          distanceMeters: 0,
          radiusMeters: 20,
          accuracyMeters: 30,
        ),
        ObservationClassification.uncertain,
      );
      expect(
        classifyGeofence(
          distanceMeters: 50,
          radiusMeters: 20,
          accuracyMeters: 30,
        ),
        ObservationClassification.uncertain,
      );
      expect(
        classifyGeofence(
          distanceMeters: 50.1,
          radiusMeters: 20,
          accuracyMeters: 30,
        ),
        ObservationClassification.outside,
      );
    });

    test('supports very small positive and very large finite radii', () {
      expect(
        classifyGeofence(
          distanceMeters: 0.1,
          radiusMeters: 0.5,
          accuracyMeters: 0.2,
        ),
        ObservationClassification.inside,
      );
      expect(
        classifyGeofence(
          distanceMeters: 0,
          radiusMeters: double.minPositive,
          accuracyMeters: 1,
        ),
        ObservationClassification.uncertain,
      );
      expect(
        classifyGeofence(
          distanceMeters: 1000,
          radiusMeters: 1e7,
          accuracyMeters: 50,
        ),
        ObservationClassification.inside,
      );
      expect(
        classifyGeofence(
          distanceMeters: 10,
          radiusMeters: double.maxFinite,
          accuracyMeters: 5,
        ),
        ObservationClassification.inside,
      );
    });

    test('handles floating-point edge cases conservatively', () {
      // 0.1 + 0.2 is slightly above 0.3 in IEEE-754 -> remains uncertain.
      expect(
        classifyGeofence(
          distanceMeters: 0.1,
          radiusMeters: 0.3,
          accuracyMeters: 0.2,
        ),
        ObservationClassification.uncertain,
      );
      // 0.3 - 0.1 is slightly below 0.2 in IEEE-754 -> remains uncertain.
      expect(
        classifyGeofence(
          distanceMeters: 0.3,
          radiusMeters: 0.2,
          accuracyMeters: 0.1,
        ),
        ObservationClassification.uncertain,
      );
      // Overflow of distance + accuracy to +infinity never classifies inside.
      expect(
        classifyGeofence(
          distanceMeters: 1e308,
          radiusMeters: double.maxFinite,
          accuracyMeters: 1e308,
        ),
        ObservationClassification.uncertain,
      );
      // Below ULP at large radius, distance == radius stays uncertain.
      expect(
        classifyGeofence(
          distanceMeters: 1e16,
          radiusMeters: 1e16,
          accuracyMeters: 1,
        ),
        ObservationClassification.uncertain,
      );
    });

    test('rejects invalid distance, radius or accuracy without value leak', () {
      for (final invalidDistance in [-0.1, -100.5, ...nonfinite]) {
        expect(
          () => classifyGeofence(
            distanceMeters: invalidDistance,
            radiusMeters: 50,
            accuracyMeters: 10,
          ),
          throwsErrorFor('distanceMeters'),
        );
      }

      for (final invalidRadius in [0.0, -5.25, ...nonfinite]) {
        expect(
          () => classifyGeofence(
            distanceMeters: 10,
            radiusMeters: invalidRadius,
            accuracyMeters: 10,
          ),
          throwsErrorFor('radiusMeters'),
        );
      }

      for (final invalidAccuracy in [0.0, -3.75, ...nonfinite]) {
        expect(
          () => classifyGeofence(
            distanceMeters: 10,
            radiusMeters: 50,
            accuracyMeters: invalidAccuracy,
          ),
          throwsErrorFor('accuracyMeters'),
        );
      }

      final sensitiveCalls = {
        '-12.3456': () => classifyGeofence(
          distanceMeters: -12.3456,
          radiusMeters: 50,
          accuracyMeters: 10,
        ),
        '-45.6789': () => classifyGeofence(
          distanceMeters: 10,
          radiusMeters: -45.6789,
          accuracyMeters: 10,
        ),
        '-9.8765': () => classifyGeofence(
          distanceMeters: 10,
          radiusMeters: 50,
          accuracyMeters: -9.8765,
        ),
      };

      sensitiveCalls.forEach((sensitiveValue, call) {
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
    });
  });
}
