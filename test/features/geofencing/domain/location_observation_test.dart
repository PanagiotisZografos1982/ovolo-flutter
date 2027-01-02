import 'package:flutter_test/flutter_test.dart';
import 'package:ovolo/features/geofencing/domain/location_observation.dart';

void main() {
  LocationObservation makeObservation({
    double latitude = 38,
    double longitude = 23,
    double? accuracyMeters = 5,
    DateTime? timestamp,
    Duration receivedAt = const Duration(seconds: 4),
    AuthorizationPrecision precision = AuthorizationPrecision.precise,
    bool isMocked = false,
  }) => LocationObservation(
    latitude: latitude,
    longitude: longitude,
    accuracyMeters: accuracyMeters,
    timestamp: timestamp ?? DateTime.utc(2027, 1, 1, 12),
    receivedAt: receivedAt,
    precision: precision,
    isMocked: isMocked,
  );

  Matcher throwsErrorFor(String field) =>
      throwsA(isA<ArgumentError>().having((e) => e.name, 'name', field));

  const nonfinite = [double.nan, double.infinity, double.negativeInfinity];

  test('preserves every supplied value', () {
    final observation = makeObservation(
      latitude: 37.5,
      longitude: -23.25,
      accuracyMeters: 12.5,
      receivedAt: const Duration(milliseconds: 4536),
    );

    expect(observation.latitude, 37.5);
    expect(observation.longitude, -23.25);
    expect(observation.accuracyMeters, 12.5);
    expect(observation.timestamp, DateTime.utc(2027, 1, 1, 12));
    expect(observation.receivedAt, const Duration(milliseconds: 4536));
    expect(observation.precision, AuthorizationPrecision.precise);
    expect(observation.isMocked, isFalse);
  });

  test('accepts zero and inclusive coordinate boundaries', () {
    for (final (lat, lon) in [(0.0, 0.0), (-90.0, -180.0), (90.0, 180.0)]) {
      final observation = makeObservation(latitude: lat, longitude: lon);
      expect(observation.latitude, lat);
      expect(observation.longitude, lon);
    }
  });

  test('rejects coordinates beyond either boundary', () {
    for (final sign in [-1, 1]) {
      expect(
        () => makeObservation(latitude: sign * 90.0001),
        throwsErrorFor('latitude'),
      );
      expect(
        () => makeObservation(longitude: sign * 180.0001),
        throwsErrorFor('longitude'),
      );
    }
  });

  test('rejects nonfinite coordinates and accuracy', () {
    for (final value in nonfinite) {
      expect(
        () => makeObservation(latitude: value),
        throwsErrorFor('latitude'),
      );
      expect(
        () => makeObservation(longitude: value),
        throwsErrorFor('longitude'),
      );
      expect(
        () => makeObservation(accuracyMeters: value),
        throwsErrorFor('accuracyMeters'),
      );
    }
  });

  test('rejects negative accuracy', () {
    expect(
      () => makeObservation(accuracyMeters: -0.1),
      throwsErrorFor('accuracyMeters'),
    );
  });

  test('represents missing, zero and very low accuracy', () {
    for (final accuracy in [null, 0.0, 5000.0]) {
      expect(
        makeObservation(accuracyMeters: accuracy).accuracyMeters,
        accuracy,
      );
    }
  });

  test('accepts a zero receipt time and rejects a negative one', () {
    expect(makeObservation(receivedAt: Duration.zero).receivedAt.inSeconds, 0);
    expect(
      () => makeObservation(receivedAt: const Duration(microseconds: -1)),
      throwsErrorFor('receivedAt'),
    );
  });

  test('normalizes a local timestamp to the same moment in UTC', () {
    final local = DateTime(2027, 7, 1, 15, 30, 10, 250);
    final timestamp = makeObservation(timestamp: local).timestamp;

    expect(timestamp.isUtc, isTrue);
    expect(timestamp.isAtSameMomentAs(local), isTrue);
  });

  test('does not judge how old or how far ahead a timestamp is', () {
    for (final year in [1970, 2500]) {
      final timestamp = DateTime.utc(year);
      expect(makeObservation(timestamp: timestamp).timestamp, timestamp);
    }
  });

  test('represents every precision with and without mocking', () {
    for (final precision in AuthorizationPrecision.values) {
      for (final isMocked in [true, false]) {
        final observation = makeObservation(
          precision: precision,
          isMocked: isMocked,
        );
        expect(observation.precision, precision);
        expect(observation.isMocked, isMocked);
      }
    }
  });

  test('does not disclose coordinates in its description', () {
    final description = makeObservation(
      latitude: 37.123456,
      longitude: 23.654321,
    ).toString();

    expect(description, isNot(contains('37.1')));
    expect(description, isNot(contains('23.6')));
  });

  test('does not disclose rejected values in errors', () {
    final invalid = {
      '91.234567': () => makeObservation(latitude: 91.234567),
      '181.234567': () => makeObservation(longitude: 181.234567),
      '-7.654321': () => makeObservation(accuracyMeters: -7.654321),
    };

    invalid.forEach((value, create) {
      expect(
        create,
        throwsA(
          isA<ArgumentError>().having(
            (e) => e.toString(),
            'description',
            isNot(contains(value)),
          ),
        ),
      );
    });
  });

  test('classification distinguishes exactly three outcomes', () {
    expect(ObservationClassification.values.map((value) => value.name), [
      'inside',
      'outside',
      'uncertain',
    ]);
  });
}
