import 'package:flutter_test/flutter_test.dart';
import 'package:ovolo/features/geofencing/domain/geofence_policy.dart';

void main() {
  const tick = Duration(microseconds: 1);

  Matcher throwsErrorFor(String field) =>
      throwsA(isA<ArgumentError>().having((e) => e.name, 'name', field));

  test('uses the approved defaults', () {
    final policy = GeofencePolicy();

    expect(policy.updateInterval, const Duration(seconds: 5));
    expect(policy.requiredConfirmations, 2);
    expect(policy.maxObservationAge, const Duration(seconds: 10));
    expect(policy.futureTolerance, const Duration(seconds: 5));
    expect(policy.maxObservationGap, const Duration(seconds: 15));
    expect(policy.maxAccuracyMeters, 50);
    expect(policy.dwellDuration, const Duration(seconds: 30));
    expect(policy.acceptsMocked, isFalse);
  });

  test('preserves a custom configuration', () {
    final policy = GeofencePolicy(
      updateInterval: const Duration(seconds: 2),
      requiredConfirmations: 4,
      maxObservationAge: const Duration(seconds: 7),
      futureTolerance: const Duration(seconds: 1),
      maxObservationGap: const Duration(seconds: 9),
      maxAccuracyMeters: 22.5,
      dwellDuration: const Duration(minutes: 3),
      acceptsMocked: true,
    );

    expect(policy.updateInterval, const Duration(seconds: 2));
    expect(policy.requiredConfirmations, 4);
    expect(policy.maxObservationAge, const Duration(seconds: 7));
    expect(policy.futureTolerance, const Duration(seconds: 1));
    expect(policy.maxObservationGap, const Duration(seconds: 9));
    expect(policy.maxAccuracyMeters, 22.5);
    expect(policy.dwellDuration, const Duration(minutes: 3));
    expect(policy.acceptsMocked, isTrue);
  });

  group('requires a positive duration for', () {
    final create = <String, GeofencePolicy Function(Duration)>{
      'updateInterval': (value) => GeofencePolicy(updateInterval: value),
      'maxObservationAge': (value) => GeofencePolicy(maxObservationAge: value),
      // The interval is minimal, so that only the gap itself can be invalid.
      'maxObservationGap': (value) =>
          GeofencePolicy(updateInterval: tick, maxObservationGap: value),
      'dwellDuration': (value) => GeofencePolicy(dwellDuration: value),
    };

    create.forEach((field, createWith) {
      test(field, () {
        expect(() => createWith(Duration.zero), throwsErrorFor(field));
        expect(() => createWith(-tick), throwsErrorFor(field));
        expect(() => createWith(tick), returnsNormally);
      });
    });
  });

  test('accepts zero future tolerance and rejects a negative one', () {
    expect(
      GeofencePolicy(futureTolerance: Duration.zero).futureTolerance,
      Duration.zero,
    );
    expect(
      () => GeofencePolicy(futureTolerance: -tick),
      throwsErrorFor('futureTolerance'),
    );
  });

  test('requires at least two confirming observations', () {
    for (final count in [-1, 0, 1]) {
      expect(
        () => GeofencePolicy(requiredConfirmations: count),
        throwsErrorFor('requiredConfirmations'),
      );
    }
    expect(GeofencePolicy(requiredConfirmations: 2).requiredConfirmations, 2);
  });

  test('requires a finite and positive accuracy limit', () {
    for (final value in [
      0.0,
      -1.0,
      double.nan,
      double.infinity,
      double.negativeInfinity,
    ]) {
      expect(
        () => GeofencePolicy(maxAccuracyMeters: value),
        throwsErrorFor('maxAccuracyMeters'),
      );
    }
    expect(GeofencePolicy(maxAccuracyMeters: 0.5).maxAccuracyMeters, 0.5);
  });

  test('rejects an observation gap shorter than the update interval', () {
    const interval = Duration(seconds: 20);

    // The default gap is also too short for this interval.
    expect(
      () => GeofencePolicy(updateInterval: interval),
      throwsErrorFor('maxObservationGap'),
    );
    expect(
      () => GeofencePolicy(
        updateInterval: interval,
        maxObservationGap: interval - tick,
      ),
      throwsErrorFor('maxObservationGap'),
    );
    expect(
      GeofencePolicy(
        updateInterval: interval,
        maxObservationGap: interval,
      ).maxObservationGap,
      interval,
    );
  });
}
