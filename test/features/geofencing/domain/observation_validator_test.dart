import 'package:flutter_test/flutter_test.dart';
import 'package:ovolo/features/geofencing/domain/geofence_policy.dart';
import 'package:ovolo/features/geofencing/domain/location_observation.dart';
import 'package:ovolo/features/geofencing/domain/observation_validator.dart';

void main() {
  const tick = Duration(microseconds: 1);
  final defaultSessionStart = DateTime.utc(2027, 1, 1, 12, 0, 0);
  final defaultNow = DateTime.utc(2027, 1, 1, 12, 0, 20);
  final defaultPolicy = GeofencePolicy();

  LocationObservation makeObservation({
    double? accuracyMeters = 10,
    DateTime? timestamp,
    Duration receivedAt = const Duration(seconds: 20),
    AuthorizationPrecision precision = AuthorizationPrecision.precise,
    bool isMocked = false,
  }) => LocationObservation(
    latitude: 37.9838,
    longitude: 23.7275,
    accuracyMeters: accuracyMeters,
    timestamp: timestamp ?? defaultNow.subtract(const Duration(seconds: 2)),
    receivedAt: receivedAt,
    precision: precision,
    isMocked: isMocked,
  );

  ObservationRejectionReason? evaluate({
    LocationObservation? observation,
    GeofencePolicy? policy,
    DateTime? sessionStartedAt,
    DateTime? now,
  }) => validateObservation(
    observation: observation ?? makeObservation(),
    policy: policy ?? defaultPolicy,
    sessionStartedAt: sessionStartedAt ?? defaultSessionStart,
    now: now ?? defaultNow,
  );

  test('defines the eight rejection reasons in precedence order', () {
    expect(ObservationRejectionReason.values, [
      ObservationRejectionReason.approximatePrecision,
      ObservationRejectionReason.unknownPrecision,
      ObservationRejectionReason.mockedNotAllowed,
      ObservationRejectionReason.unknownAccuracy,
      ObservationRejectionReason.excessiveAccuracy,
      ObservationRejectionReason.beforeSession,
      ObservationRejectionReason.stale,
      ObservationRejectionReason.futureTimestamp,
    ]);
  });

  test('accepts a valid observation', () {
    expect(evaluate(), isNull);
  });

  test('rejects approximate and unknown authorization precision', () {
    expect(
      evaluate(
        observation: makeObservation(
          precision: AuthorizationPrecision.approximate,
        ),
      ),
      ObservationRejectionReason.approximatePrecision,
    );
    expect(
      evaluate(
        observation: makeObservation(precision: AuthorizationPrecision.unknown),
      ),
      ObservationRejectionReason.unknownPrecision,
    );
  });

  test('rejects mocked observations by default and accepts with opt-in', () {
    final mocked = makeObservation(isMocked: true);

    expect(
      evaluate(observation: mocked),
      ObservationRejectionReason.mockedNotAllowed,
    );
    expect(
      evaluate(
        observation: mocked,
        policy: GeofencePolicy(acceptsMocked: true),
      ),
      isNull,
    );
  });

  test('rejects null and zero accuracy', () {
    expect(
      evaluate(observation: makeObservation(accuracyMeters: null)),
      ObservationRejectionReason.unknownAccuracy,
    );
    expect(
      evaluate(observation: makeObservation(accuracyMeters: 0)),
      ObservationRejectionReason.unknownAccuracy,
    );
  });

  test('accepts accuracy at limit and rejects accuracy above limit', () {
    expect(evaluate(observation: makeObservation(accuracyMeters: 50)), isNull);
    expect(
      evaluate(observation: makeObservation(accuracyMeters: 50.0001)),
      ObservationRejectionReason.excessiveAccuracy,
    );
  });

  test('rejects timestamps before session start without futureTolerance', () {
    final now = defaultSessionStart.add(const Duration(seconds: 2));

    // Even 1 microsecond before sessionStartedAt is rejected; futureTolerance
    // does not relax the pre-session boundary.
    expect(
      evaluate(
        observation: makeObservation(
          timestamp: defaultSessionStart.subtract(tick),
        ),
        now: now,
      ),
      ObservationRejectionReason.beforeSession,
    );
    expect(
      evaluate(
        observation: makeObservation(timestamp: defaultSessionStart),
        now: now,
      ),
      isNull,
    );
  });

  test('enforces maximum observation age inclusively', () {
    final atLimit = defaultNow.subtract(defaultPolicy.maxObservationAge);
    final beyondLimit = atLimit.subtract(tick);

    expect(evaluate(observation: makeObservation(timestamp: atLimit)), isNull);
    expect(
      evaluate(observation: makeObservation(timestamp: beyondLimit)),
      ObservationRejectionReason.stale,
    );
  });

  test('enforces future timestamp tolerance inclusively', () {
    final withinTolerance = defaultNow.add(const Duration(seconds: 2));
    final atTolerance = defaultNow.add(defaultPolicy.futureTolerance);
    final beyondTolerance = atTolerance.add(tick);

    expect(
      evaluate(observation: makeObservation(timestamp: withinTolerance)),
      isNull,
    );
    expect(
      evaluate(observation: makeObservation(timestamp: atTolerance)),
      isNull,
    );
    expect(
      evaluate(observation: makeObservation(timestamp: beyondTolerance)),
      ObservationRejectionReason.futureTimestamp,
    );
  });

  test('compares equivalent UTC and local instants consistently', () {
    final sessionStartLocal = defaultSessionStart.toLocal();
    final nowLocal = defaultNow.toLocal();
    final exactAgeLimitUtc = defaultNow.subtract(
      defaultPolicy.maxObservationAge,
    );
    final exactAgeLimitLocal = exactAgeLimitUtc.toLocal();

    // Local observation timestamp vs UTC sessionStart & now.
    expect(
      evaluate(
        observation: makeObservation(timestamp: exactAgeLimitLocal),
        sessionStartedAt: defaultSessionStart,
        now: defaultNow,
      ),
      isNull,
    );

    // UTC observation timestamp vs local sessionStart & now.
    expect(
      evaluate(
        observation: makeObservation(timestamp: exactAgeLimitUtc),
        sessionStartedAt: sessionStartLocal,
        now: nowLocal,
      ),
      isNull,
    );

    // Boundary just past age limit still rejects with mixed representations.
    expect(
      evaluate(
        observation: makeObservation(
          timestamp: exactAgeLimitUtc.subtract(tick).toLocal(),
        ),
        sessionStartedAt: sessionStartLocal,
        now: defaultNow,
      ),
      ObservationRejectionReason.stale,
    );

    // Equal local/UTC session start instant is accepted when now == start.
    expect(
      evaluate(
        observation: makeObservation(timestamp: sessionStartLocal),
        sessionStartedAt: defaultSessionStart,
        now: defaultSessionStart.toLocal(),
      ),
      isNull,
    );
  });

  test('throws ArgumentError when now is earlier than sessionStartedAt', () {
    final earlierNow = defaultSessionStart.subtract(tick);

    expect(
      () => evaluate(
        // Even an otherwise invalid observation must not hide an invalid clock.
        observation: makeObservation(
          precision: AuthorizationPrecision.approximate,
        ),
        now: earlierNow,
      ),
      throwsA(
        isA<ArgumentError>()
            .having((e) => e.name, 'name', 'now')
            .having(
              (e) => e.toString(),
              'description',
              isNot(contains('2027')),
            ),
      ),
    );
  });

  test(
    'applies deterministic rejection precedence when multiple rules fail',
    () {
      final beforeStartAndStale = defaultSessionStart.subtract(
        const Duration(seconds: 30),
      );

      // 1. approximatePrecision beats mocked, unknownAccuracy, beforeSession.
      expect(
        evaluate(
          observation: makeObservation(
            precision: AuthorizationPrecision.approximate,
            isMocked: true,
            accuracyMeters: null,
            timestamp: beforeStartAndStale,
          ),
        ),
        ObservationRejectionReason.approximatePrecision,
      );

      // 2. unknownPrecision beats mocked, unknownAccuracy, beforeSession.
      expect(
        evaluate(
          observation: makeObservation(
            precision: AuthorizationPrecision.unknown,
            isMocked: true,
            accuracyMeters: 0,
            timestamp: beforeStartAndStale,
          ),
        ),
        ObservationRejectionReason.unknownPrecision,
      );

      // 3. mockedNotAllowed beats unknownAccuracy, excessiveAccuracy, beforeSession.
      expect(
        evaluate(
          observation: makeObservation(
            isMocked: true,
            accuracyMeters: null,
            timestamp: beforeStartAndStale,
          ),
        ),
        ObservationRejectionReason.mockedNotAllowed,
      );

      // 4. unknownAccuracy beats beforeSession, stale, futureTimestamp.
      expect(
        evaluate(
          observation: makeObservation(
            accuracyMeters: 0,
            timestamp: beforeStartAndStale,
          ),
        ),
        ObservationRejectionReason.unknownAccuracy,
      );

      // 5. excessiveAccuracy beats beforeSession, stale, futureTimestamp.
      expect(
        evaluate(
          observation: makeObservation(
            accuracyMeters: 75,
            timestamp: defaultNow.add(const Duration(minutes: 1)),
          ),
        ),
        ObservationRejectionReason.excessiveAccuracy,
      );

      // 6. beforeSession beats stale when timestamp predates session and exceeds maxAge.
      expect(
        evaluate(observation: makeObservation(timestamp: beforeStartAndStale)),
        ObservationRejectionReason.beforeSession,
      );
    },
  );

  test('respects custom policy limits', () {
    final strictPolicy = GeofencePolicy(
      maxAccuracyMeters: 15,
      maxObservationAge: const Duration(seconds: 4),
      futureTolerance: Duration.zero,
      acceptsMocked: true,
    );

    expect(
      evaluate(
        observation: makeObservation(
          isMocked: true,
          accuracyMeters: 15,
          timestamp: defaultNow.subtract(const Duration(seconds: 4)),
        ),
        policy: strictPolicy,
      ),
      isNull,
    );
    expect(
      evaluate(
        observation: makeObservation(
          accuracyMeters: 15.1,
          timestamp: defaultNow,
        ),
        policy: strictPolicy,
      ),
      ObservationRejectionReason.excessiveAccuracy,
    );
    expect(
      evaluate(
        observation: makeObservation(
          accuracyMeters: 10,
          timestamp: defaultNow.subtract(const Duration(seconds: 4) + tick),
        ),
        policy: strictPolicy,
      ),
      ObservationRejectionReason.stale,
    );
    expect(
      evaluate(
        observation: makeObservation(
          accuracyMeters: 10,
          timestamp: defaultNow.add(tick),
        ),
        policy: strictPolicy,
      ),
      ObservationRejectionReason.futureTimestamp,
    );
  });

  test('handles extreme representable DateTime boundaries without overflow', () {
    final minDateTime = DateTime.fromMillisecondsSinceEpoch(
      -8640000000000000,
      isUtc: true,
    );
    final maxDateTime = DateTime.fromMillisecondsSinceEpoch(
      8640000000000000,
      isUtc: true,
    );

    // Near maximum representable DateTime: adding futureTolerance must not throw.
    expect(
      evaluate(
        observation: makeObservation(timestamp: maxDateTime),
        sessionStartedAt: maxDateTime,
        now: maxDateTime,
      ),
      isNull,
    );
    expect(
      evaluate(
        observation: makeObservation(timestamp: maxDateTime),
        sessionStartedAt: maxDateTime.subtract(const Duration(seconds: 3)),
        now: maxDateTime.subtract(const Duration(seconds: 3)),
      ),
      isNull,
    );
    expect(
      evaluate(
        observation: makeObservation(timestamp: maxDateTime),
        sessionStartedAt: maxDateTime.subtract(const Duration(seconds: 6)),
        now: maxDateTime.subtract(const Duration(seconds: 6)),
      ),
      ObservationRejectionReason.futureTimestamp,
    );

    // Minimum representable DateTime with valid equal timestamp is accepted.
    expect(
      evaluate(
        observation: makeObservation(timestamp: minDateTime),
        sessionStartedAt: minDateTime,
        now: minDateTime,
      ),
      isNull,
    );

    // Full-range span between minDateTime and maxDateTime must not wrap int64.
    expect(
      evaluate(
        observation: makeObservation(timestamp: maxDateTime),
        sessionStartedAt: minDateTime,
        now: minDateTime,
      ),
      ObservationRejectionReason.futureTimestamp,
    );
    expect(
      evaluate(
        observation: makeObservation(timestamp: minDateTime),
        sessionStartedAt: minDateTime,
        now: maxDateTime,
      ),
      ObservationRejectionReason.stale,
    );
  });
}
