import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:ovolo/features/geofencing/domain/geofence_policy.dart';
import 'package:ovolo/features/geofencing/domain/location_observation.dart';
import 'package:ovolo/features/geofencing/domain/observation_validator.dart';
import 'package:ovolo/features/geofencing/monitoring/location_observation_adapter.dart';

void main() {
  final sessionStart = DateTime.utc(2027, 1, 1, 12, 0, 0);

  Position makePosition({
    double latitude = 37.980123456,
    double longitude = 23.730654321,
    double accuracy = 12.75,
    bool hasAccuracy = true,
    DateTime? timestamp,
    bool isMocked = false,
  }) => Position(
    latitude: latitude,
    longitude: longitude,
    timestamp: timestamp ?? DateTime.utc(2027, 1, 1, 12, 0, 9),
    accuracy: accuracy,
    altitude: 0,
    altitudeAccuracy: 0,
    heading: 0,
    headingAccuracy: 0,
    speed: 0,
    speedAccuracy: 0,
    isMocked: isMocked,
    hasAccuracy: hasAccuracy,
  );

  group('authorization precision mapping', () {
    test(
      'maps installed LocationAccuracyStatus values and null conservatively',
      () {
        expect(
          mapAuthorizationPrecision(LocationAccuracyStatus.precise),
          AuthorizationPrecision.precise,
        );
        expect(
          mapAuthorizationPrecision(LocationAccuracyStatus.reduced),
          AuthorizationPrecision.approximate,
        );
        expect(
          mapAuthorizationPrecision(LocationAccuracyStatus.unknown),
          AuthorizationPrecision.unknown,
        );
        expect(mapAuthorizationPrecision(null), AuthorizationPrecision.unknown);
      },
    );
  });

  group('Position to LocationObservation conversion', () {
    test('preserves raw coordinates, accuracy, UTC-normalized provider timestamp, explicit receipt duration, precision, and coordinate bounds', () {
      final localProviderTime = DateTime.utc(
        2027,
        1,
        1,
        12,
        0,
        7,
        500,
      ).toLocal();
      final position = makePosition(
        latitude: 37.980123456789,
        longitude: 23.730987654321,
        accuracy: 12.75,
        hasAccuracy: true,
        timestamp: localProviderTime,
        isMocked: false,
      );

      final observation = toLocationObservation(
        position,
        receivedAt: const Duration(seconds: 15),
        precision: AuthorizationPrecision.precise,
      );

      expect(observation.latitude, 37.980123456789);
      expect(observation.longitude, 23.730987654321);
      expect(observation.accuracyMeters, 12.75);
      expect(observation.timestamp.isUtc, isTrue);
      expect(observation.timestamp.isAtSameMomentAs(localProviderTime), isTrue);
      expect(observation.receivedAt, const Duration(seconds: 15));
      expect(observation.precision, AuthorizationPrecision.precise);
      expect(observation.isMocked, isFalse);

      // Low measurement error does NOT infer precise authorization.
      for (final nonPrecise in [
        AuthorizationPrecision.approximate,
        AuthorizationPrecision.unknown,
      ]) {
        final adapted = toLocationObservation(
          makePosition(accuracy: 1.0, hasAccuracy: true),
          receivedAt: const Duration(seconds: 20),
          precision: nonPrecise,
        );
        expect(adapted.accuracyMeters, 1.0);
        expect(adapted.precision, nonPrecise);
      }

      // Inclusive legal coordinate boundaries are accepted verbatim.
      for (final (lat, lon) in [(-90.0, -180.0), (90.0, 180.0), (0.0, 0.0)]) {
        final bound = toLocationObservation(
          makePosition(latitude: lat, longitude: lon),
          receivedAt: Duration.zero,
          precision: AuthorizationPrecision.precise,
        );
        expect(bound.latitude, lat);
        expect(bound.longitude, lon);
      }
    });

    test('preserves missing, zero, and excessive accuracy, mocked flag, non-precise authorization, and old/future timestamps for domain validation', () {
      final defaultPolicy = GeofencePolicy();
      final now = sessionStart.add(const Duration(seconds: 20));

      // 1. Genuinely absent accuracy (from Android Position.fromMap without 'accuracy' key):
      //    hasAccuracy == false -> accuracyMeters == null -> rejected as unknownAccuracy.
      final missingAccuracyPosition = Position.fromMap(<String, Object?>{
        'latitude': 37.9800,
        'longitude': 23.7300,
        'timestamp': now
            .subtract(const Duration(seconds: 1))
            .millisecondsSinceEpoch,
        'is_mocked': false,
      });
      expect(missingAccuracyPosition.hasAccuracy, isFalse);
      expect(missingAccuracyPosition.accuracy, 0.0);
      final missingAccObs = toLocationObservation(
        missingAccuracyPosition,
        receivedAt: const Duration(seconds: 20),
        precision: AuthorizationPrecision.precise,
      );
      expect(missingAccObs.accuracyMeters, isNull);
      expect(
        validateObservation(
          observation: missingAccObs,
          policy: defaultPolicy,
          sessionStartedAt: sessionStart,
          now: now,
        ),
        ObservationRejectionReason.unknownAccuracy,
      );

      // 2. Reported zero accuracy (hasAccuracy == true, accuracy == 0.0):
      //    preserved as 0.0 -> rejected by domain validator as unknownAccuracy.
      final zeroAccObs = toLocationObservation(
        makePosition(
          accuracy: 0.0,
          hasAccuracy: true,
          timestamp: now.subtract(const Duration(seconds: 1)),
        ),
        receivedAt: const Duration(seconds: 20),
        precision: AuthorizationPrecision.precise,
      );
      expect(zeroAccObs.accuracyMeters, 0.0);
      expect(
        validateObservation(
          observation: zeroAccObs,
          policy: defaultPolicy,
          sessionStartedAt: sessionStart,
          now: now,
        ),
        ObservationRejectionReason.unknownAccuracy,
      );

      // 3. Excessive positive accuracy preserved and rejected as excessiveAccuracy.
      final highAccObs = toLocationObservation(
        makePosition(
          accuracy: 75.0,
          hasAccuracy: true,
          timestamp: now.subtract(const Duration(seconds: 1)),
        ),
        receivedAt: const Duration(seconds: 20),
        precision: AuthorizationPrecision.precise,
      );
      expect(highAccObs.accuracyMeters, 75.0);
      expect(
        validateObservation(
          observation: highAccObs,
          policy: defaultPolicy,
          sessionStartedAt: sessionStart,
          now: now,
        ),
        ObservationRejectionReason.excessiveAccuracy,
      );

      // 4. Mocked flag preserved: rejected by default policy, accepted with opt-in.
      final mockedObs = toLocationObservation(
        makePosition(
          accuracy: 10.0,
          hasAccuracy: true,
          timestamp: now.subtract(const Duration(seconds: 1)),
          isMocked: true,
        ),
        receivedAt: const Duration(seconds: 20),
        precision: AuthorizationPrecision.precise,
      );
      expect(mockedObs.isMocked, isTrue);
      expect(
        validateObservation(
          observation: mockedObs,
          policy: defaultPolicy,
          sessionStartedAt: sessionStart,
          now: now,
        ),
        ObservationRejectionReason.mockedNotAllowed,
      );
      expect(
        validateObservation(
          observation: mockedObs,
          policy: GeofencePolicy(acceptsMocked: true),
          sessionStartedAt: sessionStart,
          now: now,
        ),
        isNull,
      );

      // 5. Approximate and unknown authorization map structurally, fail domain validation.
      final approxObs = toLocationObservation(
        makePosition(
          accuracy: 5.0,
          hasAccuracy: true,
          timestamp: now.subtract(const Duration(seconds: 1)),
        ),
        receivedAt: const Duration(seconds: 20),
        precision: mapAuthorizationPrecision(LocationAccuracyStatus.reduced),
      );
      expect(
        validateObservation(
          observation: approxObs,
          policy: defaultPolicy,
          sessionStartedAt: sessionStart,
          now: now,
        ),
        ObservationRejectionReason.approximatePrecision,
      );

      final unknownObs = toLocationObservation(
        makePosition(
          accuracy: 5.0,
          hasAccuracy: true,
          timestamp: now.subtract(const Duration(seconds: 1)),
        ),
        receivedAt: const Duration(seconds: 20),
        precision: mapAuthorizationPrecision(null),
      );
      expect(
        validateObservation(
          observation: unknownObs,
          policy: defaultPolicy,
          sessionStartedAt: sessionStart,
          now: now,
        ),
        ObservationRejectionReason.unknownPrecision,
      );

      // 6. Stale and excessively future provider timestamps are preserved verbatim.
      final staleTime = now.subtract(const Duration(seconds: 11));
      final staleObs = toLocationObservation(
        makePosition(timestamp: staleTime),
        receivedAt: const Duration(seconds: 20),
        precision: AuthorizationPrecision.precise,
      );
      expect(staleObs.timestamp, staleTime);
      expect(
        validateObservation(
          observation: staleObs,
          policy: defaultPolicy,
          sessionStartedAt: sessionStart,
          now: now,
        ),
        ObservationRejectionReason.stale,
      );

      final futureTime = now.add(const Duration(seconds: 6));
      final futureObs = toLocationObservation(
        makePosition(timestamp: futureTime),
        receivedAt: const Duration(seconds: 20),
        precision: AuthorizationPrecision.precise,
      );
      expect(futureObs.timestamp, futureTime);
      expect(
        validateObservation(
          observation: futureObs,
          policy: defaultPolicy,
          sessionStartedAt: sessionStart,
          now: now,
        ),
        ObservationRejectionReason.futureTimestamp,
      );
    });

    test('rejects invalid coordinates, negative or non-finite accuracy, and negative receipt duration with sanitized errors', () {
      // Invalid latitudes (no coordinate disclosed in error).
      for (final badLat in [-90.0001, 90.0001, double.nan, double.infinity]) {
        expect(
          () => toLocationObservation(
            makePosition(latitude: badLat, longitude: 23.730654321),
            receivedAt: const Duration(seconds: 5),
            precision: AuthorizationPrecision.precise,
          ),
          throwsA(
            isA<ArgumentError>()
                .having((e) => e.name, 'name', 'latitude')
                .having(
                  (e) => e.toString(),
                  'description',
                  allOf(
                    isNot(contains('90.0001')),
                    isNot(contains('23.730654321')),
                  ),
                ),
          ),
        );
      }

      // Invalid longitudes (no coordinate disclosed in error).
      for (final badLon in [
        -180.0001,
        180.0001,
        double.nan,
        double.negativeInfinity,
      ]) {
        expect(
          () => toLocationObservation(
            makePosition(latitude: 37.980123456, longitude: badLon),
            receivedAt: const Duration(seconds: 5),
            precision: AuthorizationPrecision.precise,
          ),
          throwsA(
            isA<ArgumentError>()
                .having((e) => e.name, 'name', 'longitude')
                .having(
                  (e) => e.toString(),
                  'description',
                  allOf(
                    isNot(contains('180.0001')),
                    isNot(contains('37.980123456')),
                  ),
                ),
          ),
        );
      }

      // Negative or non-finite accuracy rejected regardless of hasAccuracy flag.
      for (final hasAccuracy in [true, false]) {
        for (final badAccuracy in [
          -0.01,
          -12.5,
          double.nan,
          double.infinity,
          double.negativeInfinity,
        ]) {
          expect(
            () => toLocationObservation(
              makePosition(accuracy: badAccuracy, hasAccuracy: hasAccuracy),
              receivedAt: const Duration(seconds: 5),
              precision: AuthorizationPrecision.precise,
            ),
            throwsA(
              isA<ArgumentError>()
                  .having((e) => e.name, 'name', 'accuracyMeters')
                  .having(
                    (e) => e.toString(),
                    'description',
                    allOf(
                      isNot(contains('-12.5')),
                      isNot(contains('37.980123456')),
                    ),
                  ),
            ),
          );
        }
      }

      // Negative monotonic receipt duration rejected with sanitized error.
      expect(
        () => toLocationObservation(
          makePosition(),
          receivedAt: const Duration(microseconds: -1),
          precision: AuthorizationPrecision.precise,
        ),
        throwsA(
          isA<ArgumentError>()
              .having((e) => e.name, 'name', 'receivedAt')
              .having(
                (e) => e.toString(),
                'description',
                isNot(contains('37.980123456')),
              ),
        ),
      );
    });
  });
}
