import 'package:flutter_test/flutter_test.dart';
import 'package:ovolo/features/geofencing/domain/geofence_event.dart';
import 'package:ovolo/features/geofencing/domain/geofence_policy.dart';
import 'package:ovolo/features/geofencing/domain/geofence_state_machine.dart';
import 'package:ovolo/features/geofencing/domain/location_observation.dart';

void main() {
  const tick = Duration(microseconds: 1);
  const nonfinite = [double.nan, double.infinity, double.negativeInfinity];

  // Synthetic rule center (100 m radius) and test positions:
  // - inside: 0 m from center (0 + 10 < 100)
  // - uncertain: ~100.08 m north of center (accuracy 10 m straddles boundary)
  // - outside: ~222.39 m north of center (222.39 - 10 > 100)
  const centerLat = 37.9800;
  const centerLon = 23.7300;
  const uncertainLat = 37.9809;
  const outsideLat = 37.9820;
  const defaultRadius = 100.0;

  final sessionStart = DateTime.utc(2027, 1, 1, 12, 0, 0);

  Matcher throwsErrorFor(String field) =>
      throwsA(isA<ArgumentError>().having((e) => e.name, 'name', field));

  GeofenceStateMachine makeMachine({
    String ruleId = 'place-1',
    double latitude = centerLat,
    double longitude = centerLon,
    double radiusMeters = defaultRadius,
    DateTime? startedAt,
    GeofencePolicy? policy,
  }) => GeofenceStateMachine(
    ruleId: ruleId,
    latitude: latitude,
    longitude: longitude,
    radiusMeters: radiusMeters,
    sessionStartedAt: startedAt ?? sessionStart,
    policy: policy ?? GeofencePolicy(),
  );

  LocationObservation makeObservation({
    double latitude = centerLat,
    double longitude = centerLon,
    double? accuracyMeters = 10,
    required Duration receivedAt,
    DateTime? timestamp,
    AuthorizationPrecision precision = AuthorizationPrecision.precise,
    bool isMocked = false,
  }) => LocationObservation(
    latitude: latitude,
    longitude: longitude,
    accuracyMeters: accuracyMeters,
    timestamp: timestamp ?? sessionStart.add(receivedAt),
    receivedAt: receivedAt,
    precision: precision,
    isMocked: isMocked,
  );

  /// Sends a valid observation whose source timestamp is 1 s earlier than
  /// caller [now] unless [timestamp] or [now] is overridden.
  GeofenceEvent? send(
    GeofenceStateMachine machine, {
    required int seconds,
    double latitude = centerLat,
    double longitude = centerLon,
    double? accuracyMeters = 10,
    Duration? receivedAt,
    DateTime? timestamp,
    DateTime? now,
    AuthorizationPrecision precision = AuthorizationPrecision.precise,
    bool isMocked = false,
  }) {
    final elapsed = receivedAt ?? Duration(seconds: seconds);
    final callerNow = now ?? sessionStart.add(elapsed);
    final sourceTime =
        timestamp ?? callerNow.subtract(const Duration(seconds: 1));
    return machine.processObservation(
      observation: makeObservation(
        latitude: latitude,
        longitude: longitude,
        accuracyMeters: accuracyMeters,
        receivedAt: elapsed,
        timestamp: sourceTime,
        precision: precision,
        isMocked: isMocked,
      ),
      now: callerNow,
    );
  }

  group('construction', () {
    test('starts in unknown state with normalized UTC session start', () {
      final localStart = DateTime(2027, 7, 1, 15, 30, 0);
      final machine = makeMachine(ruleId: ' padded ', startedAt: localStart);

      expect(machine.ruleId, ' padded ');
      expect(machine.sessionStartedAt.isUtc, isTrue);
      expect(machine.sessionStartedAt.isAtSameMomentAs(localStart), isTrue);
      expect(machine.state, GeofenceState.unknown);
      expect(machine.pendingState, isNull);
      expect(machine.pendingConfirmations, 0);
      expect(machine.requiresNewAcquisitionPeriod, isFalse);
    });

    test('rejects blank rule IDs, invalid coordinates and invalid radii', () {
      for (final blank in ['', ' ', '\t\n', '\u00A0']) {
        expect(() => makeMachine(ruleId: blank), throwsErrorFor('ruleId'));
      }
      for (final badLat in [-90.0001, 90.0001, ...nonfinite]) {
        expect(() => makeMachine(latitude: badLat), throwsErrorFor('latitude'));
      }
      for (final badLon in [-180.0001, 180.0001, ...nonfinite]) {
        expect(
          () => makeMachine(longitude: badLon),
          throwsErrorFor('longitude'),
        );
      }
      for (final badRadius in [0.0, -5.0, ...nonfinite]) {
        expect(
          () => makeMachine(radiusMeters: badRadius),
          throwsErrorFor('radiusMeters'),
        );
      }
    });
  });

  group('confirmation and transitions', () {
    test('single observation is insufficient and tracks pending state', () {
      final machine = makeMachine();

      final event = send(machine, seconds: 5, latitude: centerLat);

      expect(event, isNull);
      expect(machine.state, GeofenceState.unknown);
      expect(machine.pendingState, GeofenceState.inside);
      expect(machine.pendingConfirmations, 1);
    });

    test(
      'confirms initial inside with presentAtStart and avoids duplicates',
      () {
        final machine = makeMachine();

        expect(send(machine, seconds: 5, latitude: centerLat), isNull);
        final event = send(machine, seconds: 10, latitude: centerLat);

        expect(event, isNotNull);
        expect(event!.ruleId, 'place-1');
        expect(event.type, GeofenceEventType.presentAtStart);
        expect(machine.state, GeofenceState.inside);
        expect(machine.pendingState, isNull);
        expect(machine.pendingConfirmations, 0);

        // Additional inside observations do not emit duplicate events.
        expect(send(machine, seconds: 15, latitude: centerLat), isNull);
        expect(send(machine, seconds: 20, latitude: centerLat), isNull);
        expect(machine.state, GeofenceState.inside);
        expect(machine.pendingConfirmations, 0);
      },
    );

    test(
      'confirms initial outside without event, then emits entered and exited',
      () {
        final machine = makeMachine();

        // Establish outside baseline silently.
        expect(send(machine, seconds: 5, latitude: outsideLat), isNull);
        expect(send(machine, seconds: 10, latitude: outsideLat), isNull);
        expect(machine.state, GeofenceState.outside);
        expect(machine.pendingState, isNull);

        // Extra outside observations remain silent.
        expect(send(machine, seconds: 15, latitude: outsideLat), isNull);
        expect(machine.state, GeofenceState.outside);

        // Two inside observations emit entered.
        expect(send(machine, seconds: 20, latitude: centerLat), isNull);
        expect(machine.state, GeofenceState.outside);
        expect(machine.pendingState, GeofenceState.inside);
        expect(machine.pendingConfirmations, 1);

        final entered = send(machine, seconds: 25, latitude: centerLat);
        expect(entered?.type, GeofenceEventType.entered);
        expect(machine.state, GeofenceState.inside);
        expect(machine.pendingState, isNull);
        expect(machine.pendingConfirmations, 0);

        // Two outside observations emit exited.
        expect(send(machine, seconds: 30, latitude: outsideLat), isNull);
        expect(machine.state, GeofenceState.inside);
        expect(machine.pendingState, GeofenceState.outside);
        expect(machine.pendingConfirmations, 1);

        final exited = send(machine, seconds: 35, latitude: outsideLat);
        expect(exited?.type, GeofenceEventType.exited);
        expect(machine.state, GeofenceState.outside);
        expect(machine.pendingState, isNull);
        expect(machine.pendingConfirmations, 0);
      },
    );

    test('respects custom requiredConfirmations greater than two', () {
      final machine = makeMachine(
        policy: GeofencePolicy(requiredConfirmations: 3),
      );

      expect(send(machine, seconds: 5, latitude: outsideLat), isNull);
      expect(machine.pendingConfirmations, 1);
      expect(send(machine, seconds: 10, latitude: outsideLat), isNull);
      expect(machine.pendingConfirmations, 2);
      expect(send(machine, seconds: 15, latitude: outsideLat), isNull);
      expect(machine.state, GeofenceState.outside);
      expect(machine.pendingConfirmations, 0);

      expect(send(machine, seconds: 20, latitude: centerLat), isNull);
      expect(machine.pendingConfirmations, 1);
      expect(send(machine, seconds: 25, latitude: centerLat), isNull);
      expect(machine.pendingConfirmations, 2);
      final entered = send(machine, seconds: 30, latitude: centerLat);
      expect(entered?.type, GeofenceEventType.entered);
      expect(machine.state, GeofenceState.inside);
      expect(machine.pendingConfirmations, 0);
    });

    test(
      'resets pending candidate on reversal and clears on confirmed match',
      () {
        final machine = makeMachine(
          policy: GeofencePolicy(requiredConfirmations: 3),
        );

        // Reversal while unknown switches candidate and resets count to 1.
        expect(send(machine, seconds: 5, latitude: centerLat), isNull);
        expect(send(machine, seconds: 10, latitude: centerLat), isNull);
        expect(machine.pendingState, GeofenceState.inside);
        expect(machine.pendingConfirmations, 2);

        expect(send(machine, seconds: 15, latitude: outsideLat), isNull);
        expect(machine.state, GeofenceState.unknown);
        expect(machine.pendingState, GeofenceState.outside);
        expect(machine.pendingConfirmations, 1);

        expect(send(machine, seconds: 20, latitude: outsideLat), isNull);
        expect(send(machine, seconds: 25, latitude: outsideLat), isNull);
        expect(machine.state, GeofenceState.outside);

        // Returning to confirmed state cancels pending opposite transition.
        expect(send(machine, seconds: 30, latitude: centerLat), isNull);
        expect(machine.pendingState, GeofenceState.inside);
        expect(machine.pendingConfirmations, 1);

        expect(send(machine, seconds: 35, latitude: outsideLat), isNull);
        expect(machine.state, GeofenceState.outside);
        expect(machine.pendingState, isNull);
        expect(machine.pendingConfirmations, 0);
      },
    );
  });

  group('uncertain and rejected observations', () {
    test(
      'uncertain observation clears pending without immediately changing state',
      () {
        final machine = makeMachine();

        // Pending while unknown is cleared by an uncertain observation.
        expect(send(machine, seconds: 5, latitude: centerLat), isNull);
        expect(machine.pendingConfirmations, 1);
        expect(send(machine, seconds: 10, latitude: uncertainLat), isNull);
        expect(machine.state, GeofenceState.unknown);
        expect(machine.pendingState, isNull);
        expect(machine.pendingConfirmations, 0);

        // Establish confirmed inside.
        expect(send(machine, seconds: 15, latitude: centerLat), isNull);
        expect(
          send(machine, seconds: 20, latitude: centerLat)?.type,
          GeofenceEventType.presentAtStart,
        );

        // Start outside candidate, then interrupt with uncertain observation.
        expect(send(machine, seconds: 25, latitude: outsideLat), isNull);
        expect(machine.pendingState, GeofenceState.outside);
        expect(send(machine, seconds: 30, latitude: uncertainLat), isNull);
        expect(machine.state, GeofenceState.inside);
        expect(machine.pendingState, isNull);
        expect(machine.pendingConfirmations, 0);
      },
    );

    test(
      'quality-rejected fresh observations clear pending and emit no events',
      () {
        final machine = makeMachine();

        // Confirm outside first.
        expect(send(machine, seconds: 5, latitude: outsideLat), isNull);
        expect(send(machine, seconds: 10, latitude: outsideLat), isNull);
        expect(machine.state, GeofenceState.outside);

        // Approximate authorization clears pending inside candidate.
        expect(send(machine, seconds: 15, latitude: centerLat), isNull);
        expect(machine.pendingConfirmations, 1);
        expect(
          send(
            machine,
            seconds: 20,
            latitude: centerLat,
            precision: AuthorizationPrecision.approximate,
          ),
          isNull,
        );
        expect(machine.state, GeofenceState.outside);
        expect(machine.pendingState, isNull);

        // Unknown authorization clears pending.
        expect(send(machine, seconds: 25, latitude: centerLat), isNull);
        expect(
          send(
            machine,
            seconds: 30,
            latitude: centerLat,
            precision: AuthorizationPrecision.unknown,
          ),
          isNull,
        );
        expect(machine.pendingState, isNull);

        // Null accuracy and excessive accuracy clear pending without throwing.
        expect(send(machine, seconds: 35, latitude: centerLat), isNull);
        expect(
          send(machine, seconds: 40, latitude: centerLat, accuracyMeters: null),
          isNull,
        );
        expect(machine.pendingState, isNull);

        expect(send(machine, seconds: 45, latitude: centerLat), isNull);
        expect(
          send(machine, seconds: 50, latitude: centerLat, accuracyMeters: 80),
          isNull,
        );
        expect(machine.pendingState, isNull);

        // Chronologically ordered stale timestamp clears pending.
        expect(
          send(
            machine,
            seconds: 55,
            latitude: centerLat,
            timestamp: sessionStart.add(const Duration(seconds: 50)),
          ),
          isNull,
        );
        expect(machine.pendingState, GeofenceState.inside);
        expect(
          send(
            machine,
            seconds: 62,
            latitude: centerLat,
            timestamp: sessionStart.add(const Duration(seconds: 51)),
          ),
          isNull,
        );
        expect(machine.state, GeofenceState.outside);
        expect(machine.pendingState, isNull);
      },
    );

    test('rejects mocked observations by default and allows with opt-in', () {
      final strictMachine = makeMachine();
      expect(send(strictMachine, seconds: 5, latitude: centerLat), isNull);
      expect(
        send(strictMachine, seconds: 10, latitude: centerLat, isMocked: true),
        isNull,
      );
      expect(strictMachine.state, GeofenceState.unknown);
      expect(strictMachine.pendingState, isNull);

      final optInMachine = makeMachine(
        policy: GeofencePolicy(acceptsMocked: true),
      );
      expect(
        send(optInMachine, seconds: 5, latitude: centerLat, isMocked: true),
        isNull,
      );
      final event = send(
        optInMachine,
        seconds: 10,
        latitude: centerLat,
        isMocked: true,
      );
      expect(event?.type, GeofenceEventType.presentAtStart);
      expect(optInMachine.state, GeofenceState.inside);
    });
  });

  group('ordering and replay protection', () {
    test('ignores duplicate and out-of-order source timestamps without clearing pending', () {
      final machine = makeMachine();
      final ts5 = sessionStart.add(const Duration(seconds: 5));

      expect(
        send(machine, seconds: 5, latitude: centerLat, timestamp: ts5),
        isNull,
      );
      expect(machine.pendingState, GeofenceState.inside);
      expect(machine.pendingConfirmations, 1);

      // Duplicate source timestamp at newer receipt time is ignored.
      expect(
        send(machine, seconds: 6, latitude: centerLat, timestamp: ts5),
        isNull,
      );
      expect(machine.state, GeofenceState.unknown);
      expect(machine.pendingState, GeofenceState.inside);
      expect(machine.pendingConfirmations, 1);

      // Out-of-order source timestamp (even if approximate) does not clear pending.
      expect(
        send(
          machine,
          seconds: 7,
          latitude: outsideLat,
          timestamp: ts5.subtract(const Duration(seconds: 2)),
          precision: AuthorizationPrecision.approximate,
        ),
        isNull,
      );
      expect(machine.pendingState, GeofenceState.inside);
      expect(machine.pendingConfirmations, 1);

      // Next strictly newer observation completes confirmation.
      final event = send(
        machine,
        seconds: 10,
        latitude: centerLat,
        timestamp: sessionStart.add(const Duration(seconds: 10)),
      );
      expect(event?.type, GeofenceEventType.presentAtStart);
    });

    test('ignores duplicate and out-of-order receipt times without clearing pending', () {
      final machine = makeMachine();

      expect(send(machine, seconds: 5, latitude: centerLat), isNull);
      expect(machine.pendingConfirmations, 1);

      // Duplicate receipt time with newer timestamp is rejected.
      expect(
        send(
          machine,
          seconds: 5,
          latitude: centerLat,
          timestamp: sessionStart.add(const Duration(seconds: 5)),
          now: sessionStart.add(const Duration(seconds: 6)),
        ),
        isNull,
      );
      expect(machine.state, GeofenceState.unknown);
      expect(machine.pendingConfirmations, 1);

      // Out-of-order receipt time is rejected without altering pending.
      expect(
        send(
          machine,
          seconds: 4,
          latitude: outsideLat,
          timestamp: sessionStart.add(const Duration(seconds: 6)),
          now: sessionStart.add(const Duration(seconds: 7)),
        ),
        isNull,
      );
      expect(machine.pendingState, GeofenceState.inside);
      expect(machine.pendingConfirmations, 1);

      // Newer receipt time confirms presence.
      final event = send(machine, seconds: 10, latitude: centerLat);
      expect(event?.type, GeofenceEventType.presentAtStart);
    });

    test('rejects pre-session observations without poisoning watermark', () {
      final machine = makeMachine();

      expect(
        send(
          machine,
          seconds: 2,
          latitude: centerLat,
          timestamp: sessionStart.subtract(tick),
        ),
        isNull,
      );
      expect(machine.state, GeofenceState.unknown);
      expect(machine.pendingConfirmations, 0);

      // Valid observation exactly at sessionStart still works afterward.
      expect(
        send(machine, seconds: 5, latitude: centerLat, timestamp: sessionStart),
        isNull,
      );
      expect(machine.pendingConfirmations, 1);
    });

    test(
      'rejected future timestamp does not poison accepted timestamp watermark',
      () {
        final machine = makeMachine();

        expect(send(machine, seconds: 5, latitude: centerLat), isNull);

        // Rejected because timestamp is 60 s ahead (> 5 s futureTolerance).
        expect(
          send(
            machine,
            seconds: 10,
            latitude: centerLat,
            timestamp: sessionStart.add(const Duration(seconds: 70)),
          ),
          isNull,
        );
        expect(machine.pendingConfirmations, 0);

        // Valid observations at 15 s and 20 s must NOT be suppressed by 70 s.
        expect(send(machine, seconds: 15, latitude: centerLat), isNull);
        expect(machine.pendingConfirmations, 1);
        final event = send(machine, seconds: 20, latitude: centerLat);
        expect(event?.type, GeofenceEventType.presentAtStart);
      },
    );

    test('prevents replay after evidence expiration and blocks stale elapsed arrivals', () {
      final machine = makeMachine();
      final ts10 = sessionStart.add(const Duration(seconds: 10));

      expect(send(machine, seconds: 5, latitude: centerLat), isNull);
      expect(
        send(machine, seconds: 10, latitude: centerLat, timestamp: ts10)?.type,
        GeofenceEventType.presentAtStart,
      );

      // Advance past maxObservationGap (15 s) to reset evidence to unknown.
      machine.expireEvidence(elapsed: const Duration(seconds: 30));
      expect(machine.state, GeofenceState.unknown);

      // Observation with receivedAt older than checkpoint (30 s) is ignored.
      expect(
        send(
          machine,
          seconds: 25,
          latitude: centerLat,
          timestamp: sessionStart.add(const Duration(seconds: 25)),
          now: sessionStart.add(const Duration(seconds: 30)),
        ),
        isNull,
      );
      expect(machine.pendingConfirmations, 0);

      // Replaying old source timestamp (ts10) at newer receivedAt is ignored.
      expect(
        send(
          machine,
          seconds: 31,
          latitude: centerLat,
          timestamp: ts10,
          now: sessionStart.add(const Duration(seconds: 31)),
        ),
        isNull,
      );
      expect(machine.pendingConfirmations, 0);

      // Fresh observation at receivedAt == checkpoint (if not yet processed)
      // or strictly after establishes new evidence cleanly.
      final freshMachine = makeMachine();
      freshMachine.expireEvidence(elapsed: const Duration(seconds: 20));
      expect(
        send(
          freshMachine,
          seconds: 19,
          latitude: centerLat,
          now: sessionStart.add(const Duration(seconds: 20)),
        ),
        isNull,
      );
      expect(freshMachine.pendingConfirmations, 0);

      expect(
        send(
          freshMachine,
          seconds: 20,
          latitude: centerLat,
          now: sessionStart.add(const Duration(seconds: 20)),
        ),
        isNull,
      );
      expect(freshMachine.pendingConfirmations, 1);
    });
  });

  group('gap and silence handling', () {
    test(
      'preserves evidence at or below maxObservationGap and resets above it',
      () {
        final machine = makeMachine();

        expect(send(machine, seconds: 5, latitude: centerLat), isNull);
        // Gap of 10 s (< 15 s): confirms presence.
        expect(
          send(machine, seconds: 15, latitude: centerLat)?.type,
          GeofenceEventType.presentAtStart,
        );
        expect(machine.state, GeofenceState.inside);

        // Gap of exactly 15 s (== maxObservationGap): stays inside.
        expect(send(machine, seconds: 30, latitude: centerLat), isNull);
        expect(machine.state, GeofenceState.inside);

        // Gap of 15 s + 1 us (> maxObservationGap): resets to unknown without
        // fabricating exited, and this inside fix starts a new baseline (count 1).
        final afterGap = send(
          machine,
          seconds: 45,
          receivedAt: const Duration(seconds: 45) + tick,
          latitude: centerLat,
        );
        expect(afterGap, isNull);
        expect(machine.state, GeofenceState.unknown);
        expect(machine.pendingState, GeofenceState.inside);
        expect(machine.pendingConfirmations, 1);

        // Second inside fix re-establishes presence with presentAtStart, not entered.
        final reestablished = send(machine, seconds: 50, latitude: centerLat);
        expect(reestablished?.type, GeofenceEventType.presentAtStart);
        expect(machine.state, GeofenceState.inside);
      },
    );

    test('expireEvidence resets on silence, is idempotent, and rejects invalid elapsed', () {
      final machine = makeMachine();

      expect(send(machine, seconds: 5, latitude: centerLat), isNull);
      expect(
        send(machine, seconds: 10, latitude: centerLat)?.type,
        GeofenceEventType.presentAtStart,
      );

      // Exactly at maxObservationGap (10 s + 15 s = 25 s): preserved.
      machine.expireEvidence(elapsed: const Duration(seconds: 25));
      expect(machine.state, GeofenceState.inside);

      // Repeated identical elapsed value is idempotent.
      machine.expireEvidence(elapsed: const Duration(seconds: 25));
      expect(machine.state, GeofenceState.inside);

      // Negative and regressed elapsed values throw without mutating state.
      expect(
        () => machine.expireEvidence(elapsed: -tick),
        throwsErrorFor('elapsed'),
      );
      expect(
        () =>
            machine.expireEvidence(elapsed: const Duration(seconds: 25) - tick),
        throwsErrorFor('elapsed'),
      );
      expect(machine.state, GeofenceState.inside);

      // Strictly past maxObservationGap resets to unknown with no event.
      machine.expireEvidence(elapsed: const Duration(seconds: 25) + tick);
      expect(machine.state, GeofenceState.unknown);
      expect(machine.pendingState, isNull);
      expect(machine.pendingConfirmations, 0);

      // Repeated expiration calls after reset remain safe.
      machine.expireEvidence(elapsed: const Duration(seconds: 25) + tick);
      machine.expireEvidence(elapsed: const Duration(seconds: 40));
      expect(machine.state, GeofenceState.unknown);
    });

    test(
      'prolonged uncertain observations do not preserve decisive evidence',
      () {
        final machine = makeMachine();

        expect(send(machine, seconds: 5, latitude: centerLat), isNull);
        expect(
          send(machine, seconds: 10, latitude: centerLat)?.type,
          GeofenceEventType.presentAtStart,
        );
        expect(machine.state, GeofenceState.inside);

        // Uncertain fixes at 15 s, 20 s, 25 s: gap <= 15 s, state stays inside.
        expect(send(machine, seconds: 15, latitude: uncertainLat), isNull);
        expect(send(machine, seconds: 20, latitude: uncertainLat), isNull);
        expect(send(machine, seconds: 25, latitude: uncertainLat), isNull);
        expect(machine.state, GeofenceState.inside);

        // At 26 s (16 s since last decisive fix at 10 s), state expires to unknown.
        expect(send(machine, seconds: 26, latitude: uncertainLat), isNull);
        expect(machine.state, GeofenceState.unknown);
        expect(machine.pendingState, isNull);
      },
    );
  });

  group('wall-clock discontinuities', () {
    test('invalidates cleanly when now precedes sessionStartedAt', () {
      final machine = makeMachine();

      final event = send(
        machine,
        seconds: 5,
        latitude: centerLat,
        now: sessionStart.subtract(const Duration(seconds: 1)),
      );

      expect(event, isNull);
      expect(machine.state, GeofenceState.unknown);
      expect(machine.pendingConfirmations, 0);
      expect(machine.requiresNewAcquisitionPeriod, isTrue);

      // Subsequent valid observations cannot generate events on invalidated machine.
      expect(send(machine, seconds: 10, latitude: centerLat), isNull);
      expect(send(machine, seconds: 15, latitude: centerLat), isNull);
      expect(machine.state, GeofenceState.unknown);
      expect(machine.requiresNewAcquisitionPeriod, isTrue);
    });

    test('invalidates on caller wall-clock regression after confirmed presence', () {
      final machine = makeMachine();

      expect(send(machine, seconds: 5, latitude: centerLat), isNull);
      expect(
        send(machine, seconds: 10, latitude: centerLat)?.type,
        GeofenceEventType.presentAtStart,
      );
      expect(machine.state, GeofenceState.inside);

      // Caller wall clock jumps backwards from T+10s to T+9s (local DateTime).
      final regressedLocalNow = sessionStart
          .add(const Duration(seconds: 9))
          .toLocal();
      final event = send(
        machine,
        seconds: 15,
        latitude: centerLat,
        now: regressedLocalNow,
      );

      expect(event, isNull);
      expect(machine.state, GeofenceState.unknown);
      expect(machine.pendingState, isNull);
      expect(machine.pendingConfirmations, 0);
      expect(machine.requiresNewAcquisitionPeriod, isTrue);

      // Further observations and valid expireEvidence calls produce no events.
      expect(send(machine, seconds: 20, latitude: centerLat), isNull);
      expect(send(machine, seconds: 25, latitude: centerLat), isNull);
      machine.expireEvidence(elapsed: const Duration(seconds: 50));
      expect(machine.state, GeofenceState.unknown);

      // A new machine for a new acquisition period starts independently.
      final replacement = makeMachine(
        startedAt: sessionStart.add(const Duration(seconds: 30)),
      );
      expect(replacement.state, GeofenceState.unknown);
      expect(replacement.requiresNewAcquisitionPeriod, isFalse);
    });

    test('invalidateAcquisitionPeriod is idempotent across pending, active dwell and post-dwell states', () {
      // 1. Invalidation while a transition is pending.
      final pendingMachine = makeMachine();
      expect(send(pendingMachine, seconds: 5, latitude: centerLat), isNull);
      expect(pendingMachine.pendingState, GeofenceState.inside);
      expect(pendingMachine.pendingConfirmations, 1);

      pendingMachine.invalidateAcquisitionPeriod();
      pendingMachine.invalidateAcquisitionPeriod();
      expect(pendingMachine.requiresNewAcquisitionPeriod, isTrue);
      expect(pendingMachine.state, GeofenceState.unknown);
      expect(pendingMachine.pendingState, isNull);
      expect(pendingMachine.pendingConfirmations, 0);
      expect(send(pendingMachine, seconds: 10, latitude: centerLat), isNull);

      // 2. Invalidation during confirmed inside and active dwell evidence.
      final activeDwellMachine = makeMachine();
      expect(send(activeDwellMachine, seconds: 5, latitude: centerLat), isNull);
      expect(
        send(activeDwellMachine, seconds: 10, latitude: centerLat)?.type,
        GeofenceEventType.presentAtStart,
      );
      expect(
        send(activeDwellMachine, seconds: 25, latitude: centerLat),
        isNull,
      );

      activeDwellMachine.invalidateAcquisitionPeriod();
      expect(activeDwellMachine.requiresNewAcquisitionPeriod, isTrue);
      expect(activeDwellMachine.state, GeofenceState.unknown);
      expect(activeDwellMachine.pendingState, isNull);
      expect(
        send(activeDwellMachine, seconds: 40, latitude: centerLat),
        isNull,
      );
      expect(
        send(activeDwellMachine, seconds: 45, latitude: centerLat),
        isNull,
      );

      // 3. Invalidation after dwell has already been emitted.
      final postDwellMachine = makeMachine();
      expect(send(postDwellMachine, seconds: 5, latitude: centerLat), isNull);
      expect(
        send(postDwellMachine, seconds: 10, latitude: centerLat)?.type,
        GeofenceEventType.presentAtStart,
      );
      expect(send(postDwellMachine, seconds: 25, latitude: centerLat), isNull);
      expect(
        send(postDwellMachine, seconds: 40, latitude: centerLat)?.type,
        GeofenceEventType.dwelled,
      );

      postDwellMachine.invalidateAcquisitionPeriod();
      postDwellMachine.invalidateAcquisitionPeriod();
      expect(postDwellMachine.requiresNewAcquisitionPeriod, isTrue);
      expect(postDwellMachine.state, GeofenceState.unknown);
      expect(send(postDwellMachine, seconds: 45, latitude: outsideLat), isNull);
      expect(send(postDwellMachine, seconds: 50, latitude: outsideLat), isNull);
    });
  });

  group('dwell detection', () {
    test('starts dwell at confirmed presence and emits at exact or post-threshold arrival', () {
      // Confirm via presentAtStart: unconfirmed fix at 5 s must not start dwell.
      final startMachine = makeMachine();
      expect(send(startMachine, seconds: 5, latitude: centerLat), isNull);
      expect(
        send(startMachine, seconds: 10, latitude: centerLat)?.type,
        GeofenceEventType.presentAtStart,
      );

      // 35 s is 30 s after first candidate (5 s) but only 25 s after confirmation (10 s).
      expect(send(startMachine, seconds: 20, latitude: centerLat), isNull);
      expect(send(startMachine, seconds: 30, latitude: centerLat), isNull);
      expect(send(startMachine, seconds: 35, latitude: centerLat), isNull);
      expect(
        send(
          startMachine,
          seconds: 39,
          receivedAt: const Duration(seconds: 40) - tick,
          latitude: centerLat,
        ),
        isNull,
      );

      // Exactly at 30 s after confirmation (40 s): emits dwelled.
      final dwellAtThreshold = send(
        startMachine,
        seconds: 40,
        latitude: centerLat,
      );
      expect(dwellAtThreshold?.ruleId, 'place-1');
      expect(dwellAtThreshold?.type, GeofenceEventType.dwelled);
      expect(
        dwellAtThreshold?.occurredAt,
        sessionStart.add(const Duration(seconds: 40)),
      );

      // Confirm via entered and emit when next valid observation arrives past threshold.
      final entryMachine = makeMachine();
      expect(send(entryMachine, seconds: 5, latitude: outsideLat), isNull);
      expect(send(entryMachine, seconds: 10, latitude: outsideLat), isNull);
      expect(send(entryMachine, seconds: 15, latitude: centerLat), isNull);
      expect(
        send(entryMachine, seconds: 20, latitude: centerLat)?.type,
        GeofenceEventType.entered,
      );

      expect(send(entryMachine, seconds: 30, latitude: centerLat), isNull);
      expect(send(entryMachine, seconds: 40, latitude: centerLat), isNull);
      final dwellPastThreshold = send(
        entryMachine,
        seconds: 52,
        latitude: centerLat,
      );
      expect(dwellPastThreshold?.type, GeofenceEventType.dwelled);
      expect(
        dwellPastThreshold?.occurredAt,
        sessionStart.add(const Duration(seconds: 52)),
      );
    });

    test('respects custom dwellDuration and requiredConfirmations', () {
      final machine = makeMachine(
        policy: GeofencePolicy(
          requiredConfirmations: 3,
          dwellDuration: const Duration(seconds: 12),
        ),
      );

      expect(send(machine, seconds: 5, latitude: centerLat), isNull);
      expect(send(machine, seconds: 10, latitude: centerLat), isNull);
      expect(
        send(machine, seconds: 15, latitude: centerLat)?.type,
        GeofenceEventType.presentAtStart,
      );

      expect(send(machine, seconds: 26, latitude: centerLat), isNull);
      final dwelled = send(machine, seconds: 27, latitude: centerLat);
      expect(dwelled?.type, GeofenceEventType.dwelled);
      expect(
        dwelled?.occurredAt,
        sessionStart.add(const Duration(seconds: 27)),
      );
    });

    test('interrupts dwell on uncertainty, quality rejection or unconfirmed outside and restarts fresh', () {
      final machine = makeMachine();
      expect(send(machine, seconds: 5, latitude: centerLat), isNull);
      expect(
        send(machine, seconds: 10, latitude: centerLat)?.type,
        GeofenceEventType.presentAtStart,
      );
      expect(send(machine, seconds: 20, latitude: centerLat), isNull);
      expect(send(machine, seconds: 30, latitude: centerLat), isNull);

      // 1. Uncertain observation interrupts dwell without leaving inside.
      expect(send(machine, seconds: 35, latitude: uncertainLat), isNull);
      expect(machine.state, GeofenceState.inside);
      // Valid inside at 40 s restarts timing at 40 s (old 20 s is not restored).
      expect(send(machine, seconds: 40, latitude: centerLat), isNull);
      expect(send(machine, seconds: 50, latitude: centerLat), isNull);

      // 2. Fresh quality-rejected observation interrupts dwell.
      expect(
        send(
          machine,
          seconds: 55,
          latitude: centerLat,
          precision: AuthorizationPrecision.approximate,
        ),
        isNull,
      );
      expect(machine.state, GeofenceState.inside);
      expect(send(machine, seconds: 60, latitude: centerLat), isNull);

      // 3. Single decisive outside observation interrupts dwell before exit.
      expect(send(machine, seconds: 70, latitude: outsideLat), isNull);
      expect(machine.state, GeofenceState.inside);
      expect(machine.pendingState, GeofenceState.outside);
      // Returning inside cancels pending outside and restarts dwell at 75 s.
      expect(send(machine, seconds: 75, latitude: centerLat), isNull);
      expect(machine.pendingState, isNull);

      expect(send(machine, seconds: 85, latitude: centerLat), isNull);
      expect(send(machine, seconds: 95, latitude: centerLat), isNull);
      expect(send(machine, seconds: 104, latitude: centerLat), isNull);
      expect(
        send(machine, seconds: 105, latitude: centerLat)?.type,
        GeofenceEventType.dwelled,
      );
    });

    test('ignores duplicate/out-of-order deliveries for dwell and avoids future-timestamp poisoning', () {
      final machine = makeMachine();
      expect(send(machine, seconds: 5, latitude: centerLat), isNull);
      expect(
        send(machine, seconds: 10, latitude: centerLat)?.type,
        GeofenceEventType.presentAtStart,
      );
      final ts20 = sessionStart.add(const Duration(seconds: 19));
      expect(
        send(machine, seconds: 20, latitude: centerLat, timestamp: ts20),
        isNull,
      );

      // Duplicate source timestamp, duplicate receipt, out-of-order receipt,
      // and out-of-order source timestamp within maxObservationGap neither
      // emit dwell nor clear dwell continuity.
      expect(
        send(machine, seconds: 25, latitude: centerLat, timestamp: ts20),
        isNull,
      );
      expect(
        send(
          machine,
          seconds: 25,
          latitude: centerLat,
          timestamp: sessionStart.add(const Duration(seconds: 24)),
          now: sessionStart.add(const Duration(seconds: 26)),
        ),
        isNull,
      );
      expect(
        send(
          machine,
          seconds: 22,
          latitude: centerLat,
          timestamp: sessionStart.add(const Duration(seconds: 24)),
          now: sessionStart.add(const Duration(seconds: 27)),
        ),
        isNull,
      );
      expect(
        send(
          machine,
          seconds: 28,
          latitude: centerLat,
          timestamp: ts20.subtract(const Duration(seconds: 1)),
        ),
        isNull,
      );

      expect(send(machine, seconds: 30, latitude: centerLat), isNull);
      expect(
        send(machine, seconds: 40, latitude: centerLat)?.type,
        GeofenceEventType.dwelled,
      );

      // Rejected future timestamp interrupts dwell without poisoning later fixes.
      final futureMachine = makeMachine();
      expect(send(futureMachine, seconds: 5, latitude: centerLat), isNull);
      expect(
        send(futureMachine, seconds: 10, latitude: centerLat)?.type,
        GeofenceEventType.presentAtStart,
      );
      expect(
        send(
          futureMachine,
          seconds: 15,
          latitude: centerLat,
          timestamp: sessionStart.add(const Duration(seconds: 90)),
        ),
        isNull,
      );
      expect(send(futureMachine, seconds: 20, latitude: centerLat), isNull);
      expect(send(futureMachine, seconds: 30, latitude: centerLat), isNull);
      expect(send(futureMachine, seconds: 40, latitude: centerLat), isNull);
      expect(
        send(futureMachine, seconds: 50, latitude: centerLat)?.type,
        GeofenceEventType.dwelled,
      );
    });

    test('duplicate arrival within gap keeps state but beyond gap expires without event and preserves watermarks', () {
      final machine = makeMachine();
      final ts10 = sessionStart.add(const Duration(seconds: 10));

      expect(send(machine, seconds: 5, latitude: centerLat), isNull);
      expect(
        send(machine, seconds: 10, latitude: centerLat, timestamp: ts10)?.type,
        GeofenceEventType.presentAtStart,
      );

      // Duplicate source timestamp within maxObservationGap (gap 10 s <= 15 s)
      // does not advance decisive evidence or emit dwell.
      expect(
        send(machine, seconds: 20, latitude: centerLat, timestamp: ts10),
        isNull,
      );
      expect(machine.state, GeofenceState.inside);

      // Duplicate source timestamp beyond maxObservationGap from last decisive
      // fix at 10 s (gap 16 s > 15 s) expires state to unknown without event.
      expect(
        send(machine, seconds: 26, latitude: centerLat, timestamp: ts10),
        isNull,
      );
      expect(machine.state, GeofenceState.unknown);
      expect(machine.pendingState, isNull);

      // Ordering watermarks survive the reset: replaying ts10 or an older
      // receivedAt still cannot establish new evidence.
      expect(
        send(machine, seconds: 27, latitude: centerLat, timestamp: ts10),
        isNull,
      );
      expect(
        send(
          machine,
          seconds: 24,
          latitude: centerLat,
          timestamp: sessionStart.add(const Duration(seconds: 24)),
          now: sessionStart.add(const Duration(seconds: 28)),
        ),
        isNull,
      );
      expect(machine.state, GeofenceState.unknown);
      expect(machine.pendingConfirmations, 0);
    });

    test('enforces maxObservationGap and never emits dwell from expireEvidence alone', () {
      // Exact maxObservationGap (15 s) preserves continuity across dwell.
      final boundaryMachine = makeMachine();
      expect(send(boundaryMachine, seconds: 5, latitude: centerLat), isNull);
      expect(
        send(boundaryMachine, seconds: 10, latitude: centerLat)?.type,
        GeofenceEventType.presentAtStart,
      );
      expect(send(boundaryMachine, seconds: 25, latitude: centerLat), isNull);
      expect(
        send(boundaryMachine, seconds: 40, latitude: centerLat)?.type,
        GeofenceEventType.dwelled,
      );

      // Silent elapsed advancement past dwellDuration never emits dwell alone.
      final shortDwellMachine = makeMachine(
        policy: GeofencePolicy(
          dwellDuration: const Duration(seconds: 5),
          maxObservationGap: const Duration(seconds: 15),
        ),
      );
      expect(send(shortDwellMachine, seconds: 5, latitude: centerLat), isNull);
      expect(
        send(shortDwellMachine, seconds: 10, latitude: centerLat)?.type,
        GeofenceEventType.presentAtStart,
      );
      shortDwellMachine.expireEvidence(elapsed: const Duration(seconds: 20));
      expect(shortDwellMachine.state, GeofenceState.inside);
      expect(
        send(shortDwellMachine, seconds: 22, latitude: centerLat)?.type,
        GeofenceEventType.dwelled,
      );

      // Expire visit past maxObservationGap resets state and allows a fresh visit.
      shortDwellMachine.expireEvidence(elapsed: const Duration(seconds: 40));
      expect(shortDwellMachine.state, GeofenceState.unknown);
      expect(send(shortDwellMachine, seconds: 45, latitude: centerLat), isNull);
      expect(
        send(shortDwellMachine, seconds: 50, latitude: centerLat)?.type,
        GeofenceEventType.presentAtStart,
      );
      expect(send(shortDwellMachine, seconds: 54, latitude: centerLat), isNull);
      expect(
        send(shortDwellMachine, seconds: 55, latitude: centerLat)?.type,
        GeofenceEventType.dwelled,
      );
    });

    test('deduplicates dwell per confirmed visit and rearms only after confirmed exit and re-entry', () {
      final machine = makeMachine();
      expect(send(machine, seconds: 5, latitude: centerLat), isNull);
      expect(
        send(machine, seconds: 10, latitude: centerLat)?.type,
        GeofenceEventType.presentAtStart,
      );
      expect(send(machine, seconds: 20, latitude: centerLat), isNull);
      expect(send(machine, seconds: 30, latitude: centerLat), isNull);
      expect(
        send(machine, seconds: 40, latitude: centerLat)?.type,
        GeofenceEventType.dwelled,
      );

      // Additional inside fixes produce no further dwell events.
      expect(send(machine, seconds: 50, latitude: centerLat), isNull);
      expect(send(machine, seconds: 60, latitude: centerLat), isNull);

      // Temporary uncertainty does not rearm the already-dwelled visit.
      expect(send(machine, seconds: 65, latitude: uncertainLat), isNull);
      for (var s = 70; s <= 110; s += 10) {
        expect(send(machine, seconds: s, latitude: centerLat), isNull);
      }

      // Fresh quality rejection does not rearm the visit.
      expect(
        send(
          machine,
          seconds: 115,
          latitude: centerLat,
          precision: AuthorizationPrecision.approximate,
        ),
        isNull,
      );
      for (var s = 120; s <= 160; s += 10) {
        expect(send(machine, seconds: s, latitude: centerLat), isNull);
      }

      // Unconfirmed outside candidate does not rearm the visit.
      expect(send(machine, seconds: 165, latitude: outsideLat), isNull);
      for (var s = 170; s <= 210; s += 10) {
        expect(send(machine, seconds: s, latitude: centerLat), isNull);
      }

      // Confirmed exit ends the visit; confirmed re-entry permits a new dwell.
      expect(send(machine, seconds: 215, latitude: outsideLat), isNull);
      expect(
        send(machine, seconds: 220, latitude: outsideLat)?.type,
        GeofenceEventType.exited,
      );
      expect(send(machine, seconds: 225, latitude: centerLat), isNull);
      expect(
        send(machine, seconds: 230, latitude: centerLat)?.type,
        GeofenceEventType.entered,
      );
      expect(send(machine, seconds: 240, latitude: centerLat), isNull);
      expect(send(machine, seconds: 250, latitude: centerLat), isNull);
      expect(
        send(machine, seconds: 260, latitude: centerLat)?.type,
        GeofenceEventType.dwelled,
      );
    });

    test('uses monotonic elapsed time rather than wall-clock jumps and clears dwell on regression', () {
      final machine = makeMachine();
      expect(send(machine, seconds: 5, latitude: centerLat), isNull);
      expect(
        send(machine, seconds: 10, latitude: centerLat)?.type,
        GeofenceEventType.presentAtStart,
      );

      // Forward wall-clock jump of +120 s with only 10 s of monotonic elapsed
      // time must NOT emit dwell prematurely.
      final jumpedNow1 = sessionStart.add(const Duration(seconds: 130));
      expect(
        send(
          machine,
          seconds: 20,
          latitude: centerLat,
          now: jumpedNow1,
          timestamp: jumpedNow1.subtract(const Duration(seconds: 1)),
        ),
        isNull,
      );
      final jumpedNow2 = sessionStart.add(const Duration(seconds: 140));
      expect(
        send(
          machine,
          seconds: 30,
          latitude: centerLat,
          now: jumpedNow2,
          timestamp: jumpedNow2.subtract(const Duration(seconds: 1)),
        ),
        isNull,
      );

      // At monotonic 40 s (30 s after confirmation at 10 s), emits dwelled
      // with caller UTC confirmation time (150 s).
      final jumpedNow3 = sessionStart.add(const Duration(seconds: 150));
      final dwelled = send(
        machine,
        seconds: 40,
        latitude: centerLat,
        now: jumpedNow3.toLocal(),
        timestamp: jumpedNow3.subtract(const Duration(seconds: 2)),
      );
      expect(dwelled?.type, GeofenceEventType.dwelled);
      expect(dwelled?.occurredAt.isUtc, isTrue);
      expect(dwelled?.occurredAt.isAtSameMomentAs(jumpedNow3), isTrue);

      // Wall-clock regression clears dwell evidence and invalidates machine.
      final regressedMachine = makeMachine();
      expect(send(regressedMachine, seconds: 5, latitude: centerLat), isNull);
      expect(
        send(regressedMachine, seconds: 10, latitude: centerLat)?.type,
        GeofenceEventType.presentAtStart,
      );
      expect(send(regressedMachine, seconds: 20, latitude: centerLat), isNull);
      expect(
        send(
          regressedMachine,
          seconds: 25,
          latitude: centerLat,
          now: sessionStart.add(const Duration(seconds: 19)),
        ),
        isNull,
      );
      expect(regressedMachine.state, GeofenceState.unknown);
      expect(regressedMachine.requiresNewAcquisitionPeriod, isTrue);

      for (var s = 30; s <= 70; s += 10) {
        expect(send(regressedMachine, seconds: s, latitude: centerLat), isNull);
      }
    });
  });

  group('event contract and privacy', () {
    test('uses UTC confirmation time rather than source timestamp for presentAtStart and dwelled', () {
      final machine = makeMachine();
      final sourceTime1 = sessionStart.add(const Duration(seconds: 2));
      final callerNow1 = sessionStart.add(const Duration(seconds: 5)).toLocal();
      final sourceTime2 = sessionStart.add(const Duration(seconds: 7));
      final callerNow2 = sessionStart
          .add(const Duration(seconds: 10))
          .toLocal();

      expect(
        send(
          machine,
          seconds: 5,
          latitude: centerLat,
          timestamp: sourceTime1,
          now: callerNow1,
        ),
        isNull,
      );
      final event = send(
        machine,
        seconds: 10,
        latitude: centerLat,
        timestamp: sourceTime2,
        now: callerNow2,
      );

      expect(event, isNotNull);
      expect(event!.ruleId, 'place-1');
      expect(event.type, GeofenceEventType.presentAtStart);
      expect(event.occurredAt.isUtc, isTrue);
      expect(event.occurredAt.isAtSameMomentAs(callerNow2), isTrue);
      expect(event.occurredAt.isAtSameMomentAs(sourceTime2), isFalse);

      // Continuous valid inside observations emit dwelled once at 40 s (30 s
      // after confirmation at 10 s) using UTC confirmation time, then stop.
      for (var s = 15; s <= 35; s += 5) {
        expect(send(machine, seconds: s, latitude: centerLat), isNull);
      }
      final dwellSource = sessionStart.add(const Duration(seconds: 37));
      final dwellNow = sessionStart.add(const Duration(seconds: 40)).toLocal();
      final dwellEvent = send(
        machine,
        seconds: 40,
        latitude: centerLat,
        timestamp: dwellSource,
        now: dwellNow,
      );
      expect(dwellEvent, isNotNull);
      expect(dwellEvent!.ruleId, 'place-1');
      expect(dwellEvent.type, GeofenceEventType.dwelled);
      expect(dwellEvent.occurredAt.isUtc, isTrue);
      expect(dwellEvent.occurredAt.isAtSameMomentAs(dwellNow), isTrue);
      expect(dwellEvent.occurredAt.isAtSameMomentAs(dwellSource), isFalse);

      for (var s = 45; s <= 60; s += 5) {
        expect(send(machine, seconds: s, latitude: centerLat), isNull);
      }
      expect(machine.state, GeofenceState.inside);
    });

    test(
      'does not disclose coordinates or radius in diagnostics or errors',
      () {
        final machine = makeMachine(
          latitude: 37.123456,
          longitude: 23.654321,
          radiusMeters: 77.75,
        );
        final description = machine.toString();
        expect(description, isNot(contains('37.123456')));
        expect(description, isNot(contains('23.654321')));
        expect(description, isNot(contains('77.75')));

        final sensitiveCalls = {
          '91.234567': () => makeMachine(latitude: 91.234567),
          '-181.654321': () => makeMachine(longitude: -181.654321),
          '-42.1234': () => makeMachine(radiusMeters: -42.1234),
        };

        sensitiveCalls.forEach((value, create) {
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
      },
    );
  });
}
