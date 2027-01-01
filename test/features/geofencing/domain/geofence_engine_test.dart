import 'package:flutter_test/flutter_test.dart';
import 'package:ovolo/features/geofencing/domain/geofence_engine.dart';
import 'package:ovolo/features/geofencing/domain/geofence_event.dart';
import 'package:ovolo/features/geofencing/domain/geofence_policy.dart';
import 'package:ovolo/features/geofencing/domain/geofence_region.dart';
import 'package:ovolo/features/geofencing/domain/geofence_state_machine.dart';
import 'package:ovolo/features/geofencing/domain/location_observation.dart';

void main() {
  const tick = Duration(microseconds: 1);

  // Synthetic coordinates (all on longitude 23.7300):
  // - pointA: 37.9800 (origin)
  // - pointAEdge: 37.9809 (~100.08 m north of pointA -> uncertain for r=100, acc=10)
  // - pointB: 37.9850 (~556 m north of pointA -> disjoint from pointA)
  // - pointC: 37.9900 (~1,112 m north of pointA -> disjoint from A and B)
  // - farPoint: 38.0100 (~3,336 m north -> outside A, B, and C)
  const lon = 23.7300;
  const latA = 37.9800;
  const latAEdge = 37.9809;
  const latB = 37.9850;
  const latC = 37.9900;
  const latFar = 38.0100;

  final sessionStart = DateTime.utc(2027, 1, 1, 12, 0, 0);

  GeofenceRegion makeRegion(
    String ruleId, {
    double latitude = latA,
    double longitude = lon,
    double radiusMeters = 100,
  }) => GeofenceRegion(
    ruleId: ruleId,
    latitude: latitude,
    longitude: longitude,
    radiusMeters: radiusMeters,
  );

  GeofenceEngine makeEngine(
    Iterable<GeofenceRegion> regions, {
    DateTime? startedAt,
    GeofencePolicy? policy,
  }) => GeofenceEngine(
    regions: regions,
    sessionStartedAt: startedAt ?? sessionStart,
    policy: policy ?? GeofencePolicy(),
  );

  List<GeofenceEvent> send(
    GeofenceEngine engine, {
    required int seconds,
    double latitude = latA,
    double longitude = lon,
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
    return engine.processObservation(
      observation: LocationObservation(
        latitude: latitude,
        longitude: longitude,
        accuracyMeters: accuracyMeters,
        timestamp: sourceTime,
        receivedAt: elapsed,
        precision: precision,
        isMocked: isMocked,
      ),
      now: callerNow,
    );
  }

  group('construction and ownership', () {
    test(
      'supports empty, single and multiple regions with UTC session start',
      () {
        final localStart = DateTime(2027, 7, 1, 15, 30, 0);
        final empty = makeEngine(const [], startedAt: localStart);
        expect(empty.sessionStartedAt.isUtc, isTrue);
        expect(empty.sessionStartedAt.isAtSameMomentAs(localStart), isTrue);
        expect(empty.states, isEmpty);
        expect(empty.requiresNewAcquisitionPeriod, isFalse);
        expect(send(empty, seconds: 5), isEmpty);

        final single = makeEngine([makeRegion('solo')]);
        expect(single.states, {'solo': GeofenceState.unknown});

        final multi = makeEngine([
          makeRegion('zeta', latitude: latC),
          makeRegion('alpha', latitude: latA),
          makeRegion('mid', latitude: latB),
        ]);
        expect(multi.states.keys.toList(), ['alpha', 'mid', 'zeta']);
        expect(multi.states.values, everyElement(GeofenceState.unknown));
      },
    );

    test('rejects duplicate exact rule IDs without leaking values and allows distinct padded IDs', () {
      expect(
        () => makeEngine([
          makeRegion('secret-dup', latitude: latA),
          makeRegion('secret-dup', latitude: latB),
        ]),
        throwsA(
          isA<ArgumentError>()
              .having((e) => e.name, 'name', 'regions')
              .having(
                (e) => e.toString(),
                'description',
                isNot(contains('secret-dup')),
              ),
        ),
      );

      // Exact IDs differ even if trimmed strings match, and identical geometry
      // with different IDs is valid.
      final engine = makeEngine([
        makeRegion(' rule ', latitude: latA, radiusMeters: 100),
        makeRegion('rule', latitude: latA, radiusMeters: 100),
      ]);
      expect(engine.states.keys.toList(), [' rule ', 'rule']);
    });

    test('defensively materializes input iterable once and orders deterministically', () {
      final callerList = [
        makeRegion('rule-c', latitude: latA),
        makeRegion('rule-a', latitude: latA),
        makeRegion('rule-b', latitude: latA),
      ];
      var iterations = 0;
      Iterable<GeofenceRegion> singlePass() sync* {
        iterations += 1;
        yield* callerList;
      }

      final engine = makeEngine(singlePass());
      expect(iterations, 1);

      // Mutating callerList after construction has no effect.
      callerList.clear();
      expect(engine.states.keys.toList(), ['rule-a', 'rule-b', 'rule-c']);

      expect(send(engine, seconds: 5, latitude: latA), isEmpty);
      final events = send(engine, seconds: 10, latitude: latA);
      expect(events.map((e) => e.ruleId).toList(), [
        'rule-a',
        'rule-b',
        'rule-c',
      ]);
      expect(
        events.map((e) => e.type),
        everyElement(GeofenceEventType.presentAtStart),
      );
    });
  });

  group('independent geographic evaluation and overlapping regions', () {
    test('evaluates disjoint and boundary regions independently on one observation', () {
      final engine = makeEngine([
        makeRegion('inside-rule', latitude: latAEdge, radiusMeters: 100),
        makeRegion('boundary-rule', latitude: latA, radiusMeters: 100),
        makeRegion('outside-rule', latitude: latC, radiusMeters: 100),
      ]);

      // Observation at latAEdge: inside inside-rule (0 m), uncertain for
      // boundary-rule (~100.08 m), outside outside-rule (~1 km).
      expect(send(engine, seconds: 5, latitude: latAEdge), isEmpty);
      final events = send(engine, seconds: 10, latitude: latAEdge);

      expect(events.length, 1);
      expect(events.single.ruleId, 'inside-rule');
      expect(events.single.type, GeofenceEventType.presentAtStart);
      expect(engine.states, {
        'boundary-rule': GeofenceState.unknown,
        'inside-rule': GeofenceState.inside,
        'outside-rule': GeofenceState.outside,
      });
    });

    test('emits simultaneous presentAtStart, entered, dwelled and exited for overlapping regions', () {
      final engine = makeEngine([
        makeRegion('b-wide', latitude: latA, radiusMeters: 200),
        makeRegion('a-tight', latitude: latA, radiusMeters: 100),
      ]);

      // Establish outside baseline for both.
      expect(send(engine, seconds: 5, latitude: latFar), isEmpty);
      expect(send(engine, seconds: 10, latitude: latFar), isEmpty);
      expect(engine.states, {
        'a-tight': GeofenceState.outside,
        'b-wide': GeofenceState.outside,
      });

      // Move inside both -> simultaneous entered in deterministic ID order.
      expect(send(engine, seconds: 15, latitude: latA), isEmpty);
      final entered = send(engine, seconds: 20, latitude: latA);
      expect(entered.map((e) => (e.ruleId, e.type)).toList(), [
        ('a-tight', GeofenceEventType.entered),
        ('b-wide', GeofenceEventType.entered),
      ]);

      // Stay inside for 30 s -> simultaneous dwelled.
      expect(send(engine, seconds: 30, latitude: latA), isEmpty);
      expect(send(engine, seconds: 40, latitude: latA), isEmpty);
      final dwelled = send(engine, seconds: 50, latitude: latA);
      expect(dwelled.map((e) => (e.ruleId, e.type)).toList(), [
        ('a-tight', GeofenceEventType.dwelled),
        ('b-wide', GeofenceEventType.dwelled),
      ]);

      // Move far outside both -> simultaneous exited.
      expect(send(engine, seconds: 55, latitude: latFar), isEmpty);
      final exited = send(engine, seconds: 60, latitude: latFar);
      expect(exited.map((e) => (e.ruleId, e.type)).toList(), [
        ('a-tight', GeofenceEventType.exited),
        ('b-wide', GeofenceEventType.exited),
      ]);
    });

    test('emits different event types from different regions on a single observation', () {
      // Geometry design around latA (origin) and latB (~556 m north):
      // - r1-exit: centered at latA (r=100) -> inside at latA, outside at latB.
      // - r2-enter: centered at latB (r=100) -> outside at latA, inside at latB.
      // - r3-dwell: centered at latA (r=1000) -> inside at BOTH latA and latB!
      final engine = makeEngine([
        makeRegion('r3-dwell', latitude: latA, radiusMeters: 1000),
        makeRegion('r2-enter', latitude: latB, radiusMeters: 100),
        makeRegion('r1-exit', latitude: latA, radiusMeters: 100),
      ]);

      // Confirm initial states at latA (10 s): r1-exit inside, r2-enter outside,
      // r3-dwell inside (dwell starts at 10 s for r3-dwell).
      expect(send(engine, seconds: 5, latitude: latA), isEmpty);
      final initial = send(engine, seconds: 10, latitude: latA);
      expect(initial.map((e) => (e.ruleId, e.type)).toList(), [
        ('r1-exit', GeofenceEventType.presentAtStart),
        ('r3-dwell', GeofenceEventType.presentAtStart),
      ]);
      expect(engine.states, {
        'r1-exit': GeofenceState.inside,
        'r2-enter': GeofenceState.outside,
        'r3-dwell': GeofenceState.inside,
      });

      // Stay at latA until 30 s (20 s of dwell for r1-exit & r3-dwell).
      expect(send(engine, seconds: 20, latitude: latA), isEmpty);
      expect(send(engine, seconds: 30, latitude: latA), isEmpty);

      // Move to latB at 35 s (1st confirmation for r1-exit outside & r2-enter inside;
      // still inside r3-dwell).
      expect(send(engine, seconds: 35, latitude: latB), isEmpty);

      // Second confirmation at latB at 40 s:
      // - r1-exit emits exited
      // - r2-enter emits entered
      // - r3-dwell reaches 40 - 10 = 30 s and emits dwelled!
      final combined = send(engine, seconds: 40, latitude: latB);
      expect(combined.map((e) => (e.ruleId, e.type)).toList(), [
        ('r1-exit', GeofenceEventType.exited),
        ('r2-enter', GeofenceEventType.entered),
        ('r3-dwell', GeofenceEventType.dwelled),
      ]);
      expect(engine.states, {
        'r1-exit': GeofenceState.outside,
        'r2-enter': GeofenceState.inside,
        'r3-dwell': GeofenceState.inside,
      });
    });

    test('maintains independent dwell timing when uncertainty interrupts only one region', () {
      final engine = makeEngine([
        makeRegion('edge-rule', latitude: latA, radiusMeters: 100),
        makeRegion('wide-rule', latitude: latA, radiusMeters: 500),
      ]);

      expect(send(engine, seconds: 5, latitude: latA), isEmpty);
      expect(send(engine, seconds: 10, latitude: latA).length, 2);

      // At 20 s, latAEdge is uncertain for edge-rule (interrupts its dwell)
      // but decisively inside wide-rule (continues its dwell uninterrupted).
      expect(send(engine, seconds: 20, latitude: latAEdge), isEmpty);
      expect(send(engine, seconds: 25, latitude: latA), isEmpty);
      expect(send(engine, seconds: 35, latitude: latA), isEmpty);

      // At 40 s: wide-rule reaches 30 s continuous dwell; edge-rule restarted at 25 s.
      final at40 = send(engine, seconds: 40, latitude: latA);
      expect(at40.map((e) => (e.ruleId, e.type)).toList(), [
        ('wide-rule', GeofenceEventType.dwelled),
      ]);

      // At 55 s: edge-rule reaches 30 s since 25 s and emits dwelled; wide-rule stays quiet.
      expect(send(engine, seconds: 50, latitude: latA), isEmpty);
      final at55 = send(engine, seconds: 55, latitude: latA);
      expect(at55.map((e) => (e.ruleId, e.type)).toList(), [
        ('edge-rule', GeofenceEventType.dwelled),
      ]);
    });
  });

  group('validation, ordering and replay', () {
    test(
      'enforces authorization, mocking and quality checks across all regions',
      () {
        final strict = makeEngine([makeRegion('a'), makeRegion('b')]);

        expect(send(strict, seconds: 5, latitude: latA), isEmpty);
        expect(
          send(
            strict,
            seconds: 10,
            latitude: latA,
            precision: AuthorizationPrecision.approximate,
          ),
          isEmpty,
        );
        expect(
          send(
            strict,
            seconds: 15,
            latitude: latA,
            precision: AuthorizationPrecision.unknown,
          ),
          isEmpty,
        );
        expect(
          send(strict, seconds: 20, latitude: latA, isMocked: true),
          isEmpty,
        );
        expect(
          send(strict, seconds: 25, latitude: latA, accuracyMeters: 100),
          isEmpty,
        );
        expect(strict.states, {
          'a': GeofenceState.unknown,
          'b': GeofenceState.unknown,
        });

        final optIn = makeEngine([
          makeRegion('a'),
          makeRegion('b'),
        ], policy: GeofencePolicy(acceptsMocked: true));
        expect(
          send(optIn, seconds: 5, latitude: latA, isMocked: true),
          isEmpty,
        );
        final events = send(optIn, seconds: 10, latitude: latA, isMocked: true);
        expect(events.length, 2);
      },
    );

    test('handles duplicate/out-of-order observations, future-timestamp non-poisoning, and gap expiration', () {
      final engine = makeEngine([makeRegion('a'), makeRegion('b')]);
      final ts5 = sessionStart.add(const Duration(seconds: 5));

      expect(send(engine, seconds: 5, latitude: latA, timestamp: ts5), isEmpty);

      // Duplicate receipt time and out-of-order receipt time are ignored without
      // clearing pending confirmations.
      expect(
        send(
          engine,
          seconds: 5,
          latitude: latA,
          timestamp: sessionStart.add(const Duration(seconds: 6)),
          now: sessionStart.add(const Duration(seconds: 6)),
        ),
        isEmpty,
      );
      expect(
        send(
          engine,
          seconds: 4,
          latitude: latFar,
          timestamp: sessionStart.add(const Duration(seconds: 6)),
          now: sessionStart.add(const Duration(seconds: 7)),
        ),
        isEmpty,
      );

      // Duplicate and out-of-order source timestamps within maxObservationGap
      // preserve pending confirmations.
      expect(send(engine, seconds: 8, latitude: latA, timestamp: ts5), isEmpty);
      expect(
        send(
          engine,
          seconds: 9,
          latitude: latFar,
          timestamp: ts5.subtract(const Duration(seconds: 1)),
        ),
        isEmpty,
      );

      // Confirm inside at 10 s.
      final ts10 = sessionStart.add(const Duration(seconds: 10));
      final confirmed = send(
        engine,
        seconds: 10,
        latitude: latA,
        timestamp: ts10,
      );
      expect(confirmed.length, 2);

      // Duplicate source timestamp arriving beyond maxObservationGap (26 - 10 > 15 s)
      // still triggers expiration to unknown without emitting events.
      expect(
        send(engine, seconds: 26, latitude: latA, timestamp: ts10),
        isEmpty,
      );
      expect(engine.states, {
        'a': GeofenceState.unknown,
        'b': GeofenceState.unknown,
      });

      // Rejected future timestamp does not poison accepted watermark.
      expect(
        send(
          engine,
          seconds: 30,
          latitude: latA,
          timestamp: sessionStart.add(const Duration(seconds: 120)),
        ),
        isEmpty,
      );
      expect(send(engine, seconds: 35, latitude: latA), isEmpty);
      final reconfirmed = send(engine, seconds: 40, latitude: latA);
      expect(reconfirmed.map((e) => (e.ruleId, e.type)).toList(), [
        ('a', GeofenceEventType.presentAtStart),
        ('b', GeofenceEventType.presentAtStart),
      ]);
    });
  });

  group('evidence expiration', () {
    test('expires regions independently based on each region last decisive time', () {
      final engine = makeEngine([
        makeRegion('edge-rule', latitude: latA, radiusMeters: 100),
        makeRegion('wide-rule', latitude: latA, radiusMeters: 500),
      ]);

      // Confirm both inside at 10 s.
      expect(send(engine, seconds: 5, latitude: latA), isEmpty);
      expect(send(engine, seconds: 10, latitude: latA).length, 2);

      // At 20 s, latAEdge is uncertain for edge-rule (last decisive stays 10 s)
      // and decisively inside for wide-rule (last decisive advances to 20 s).
      expect(send(engine, seconds: 20, latitude: latAEdge), isEmpty);

      // At 25 s: gap for edge-rule is exactly 15 s (preserved); wide-rule is 5 s.
      engine.expireEvidence(elapsed: const Duration(seconds: 25));
      engine.expireEvidence(elapsed: const Duration(seconds: 25));
      expect(engine.states, {
        'edge-rule': GeofenceState.inside,
        'wide-rule': GeofenceState.inside,
      });

      // At 26 s: edge-rule expires (16 s > 15 s) while wide-rule stays inside (6 s).
      engine.expireEvidence(elapsed: const Duration(seconds: 26));
      expect(engine.states, {
        'edge-rule': GeofenceState.unknown,
        'wide-rule': GeofenceState.inside,
      });

      // At 36 s: wide-rule expires (16 s > 15 s); no fabricated exited events.
      engine.expireEvidence(elapsed: const Duration(seconds: 36));
      expect(engine.states, {
        'edge-rule': GeofenceState.unknown,
        'wide-rule': GeofenceState.unknown,
      });

      // Replay prevention after expiration: stale receivedAt and old timestamp rejected.
      expect(
        send(
          engine,
          seconds: 30,
          latitude: latA,
          now: sessionStart.add(const Duration(seconds: 36)),
        ),
        isEmpty,
      );
      expect(
        send(
          engine,
          seconds: 37,
          latitude: latA,
          timestamp: sessionStart.add(const Duration(seconds: 10)),
        ),
        isEmpty,
      );
      expect(engine.states, {
        'edge-rule': GeofenceState.unknown,
        'wide-rule': GeofenceState.unknown,
      });
    });

    test('rejects negative and regressed elapsed checkpoints without partial mutation', () {
      final engine = makeEngine([makeRegion('a'), makeRegion('b')]);
      expect(send(engine, seconds: 5, latitude: latA), isEmpty);
      expect(send(engine, seconds: 10, latitude: latA).length, 2);

      engine.expireEvidence(elapsed: const Duration(seconds: 20));
      expect(engine.states, {
        'a': GeofenceState.inside,
        'b': GeofenceState.inside,
      });

      expect(
        () => engine.expireEvidence(elapsed: -tick),
        throwsA(isA<ArgumentError>().having((e) => e.name, 'name', 'elapsed')),
      );
      expect(
        () =>
            engine.expireEvidence(elapsed: const Duration(seconds: 20) - tick),
        throwsA(isA<ArgumentError>().having((e) => e.name, 'name', 'elapsed')),
      );
      expect(engine.states, {
        'a': GeofenceState.inside,
        'b': GeofenceState.inside,
      });

      // Empty engine enforces identical elapsed validation and idempotency.
      final empty = makeEngine(const []);
      empty.expireEvidence(elapsed: const Duration(seconds: 10));
      empty.expireEvidence(elapsed: const Duration(seconds: 10));
      expect(
        () => empty.expireEvidence(elapsed: -tick),
        throwsA(isA<ArgumentError>().having((e) => e.name, 'name', 'elapsed')),
      );
      expect(
        () => empty.expireEvidence(elapsed: const Duration(seconds: 9)),
        throwsA(isA<ArgumentError>().having((e) => e.name, 'name', 'elapsed')),
      );
    });
  });

  group('clock invalidation', () {
    test('invalidates all machines on now before session start and wall-clock regression', () {
      final earlyEngine = makeEngine([makeRegion('a'), makeRegion('b')]);
      expect(
        send(
          earlyEngine,
          seconds: 5,
          now: sessionStart.subtract(const Duration(seconds: 1)),
        ),
        isEmpty,
      );
      expect(earlyEngine.requiresNewAcquisitionPeriod, isTrue);
      expect(earlyEngine.states, {
        'a': GeofenceState.unknown,
        'b': GeofenceState.unknown,
      });
      expect(send(earlyEngine, seconds: 10), isEmpty);
      expect(send(earlyEngine, seconds: 15), isEmpty);

      // Wall-clock regression after confirmed states AND after a duplicate
      // receipt call that advanced engine _lastCallerNow must invalidate all machines.
      final engine = makeEngine([
        makeRegion('a', latitude: latA),
        makeRegion('b', latitude: latB),
      ]);
      expect(send(engine, seconds: 5, latitude: latA), isEmpty);
      expect(send(engine, seconds: 10, latitude: latA).length, 1);
      expect(engine.states, {
        'a': GeofenceState.inside,
        'b': GeofenceState.outside,
      });

      // Duplicate receipt at now = T+12s advances caller clock without calling machines.
      expect(
        send(
          engine,
          seconds: 10,
          latitude: latA,
          now: sessionStart.add(const Duration(seconds: 12)),
        ),
        isEmpty,
      );

      // Regression to T+11s (< T+12s, even though > machine's T+10s) invalidates
      // engine AND every internal machine with zero escaping events.
      expect(
        send(
          engine,
          seconds: 15,
          latitude: latA,
          now: sessionStart.add(const Duration(seconds: 11)),
        ),
        isEmpty,
      );
      expect(engine.requiresNewAcquisitionPeriod, isTrue);
      expect(engine.states, {
        'a': GeofenceState.unknown,
        'b': GeofenceState.unknown,
      });

      // Subsequent observations and valid expireEvidence produce no events.
      expect(send(engine, seconds: 20, latitude: latA), isEmpty);
      expect(send(engine, seconds: 25, latitude: latA), isEmpty);
      engine.expireEvidence(elapsed: const Duration(seconds: 40));
      expect(engine.states, {
        'a': GeofenceState.unknown,
        'b': GeofenceState.unknown,
      });

      // Replacement engine starts fresh independently.
      final replacement = makeEngine([
        makeRegion('a', latitude: latA),
      ], startedAt: sessionStart.add(const Duration(seconds: 30)));
      expect(replacement.requiresNewAcquisitionPeriod, isFalse);
      expect(replacement.states, {'a': GeofenceState.unknown});
    });

    test('invalidates empty engines consistently on clock discontinuities', () {
      final earlyEmpty = makeEngine(const []);
      expect(
        send(
          earlyEmpty,
          seconds: 5,
          now: sessionStart.subtract(const Duration(seconds: 1)),
        ),
        isEmpty,
      );
      expect(earlyEmpty.requiresNewAcquisitionPeriod, isTrue);

      final regressedEmpty = makeEngine(const []);
      expect(send(regressedEmpty, seconds: 10), isEmpty);
      expect(
        send(
          regressedEmpty,
          seconds: 15,
          now: sessionStart.add(const Duration(seconds: 9)),
        ),
        isEmpty,
      );
      expect(regressedEmpty.requiresNewAcquisitionPeriod, isTrue);
      regressedEmpty.expireEvidence(elapsed: const Duration(seconds: 30));
    });

    test(
      'invalidates cleanly at minimum representable sessionStartedAt boundary',
      () {
        final minDateTime = DateTime.fromMillisecondsSinceEpoch(
          -8640000000000000,
          isUtc: true,
        );
        final engine = makeEngine([
          makeRegion('a', latitude: latA),
          makeRegion('b', latitude: latB),
        ], startedAt: minDateTime);

        expect(
          send(
            engine,
            seconds: 5,
            latitude: latA,
            now: minDateTime.add(const Duration(seconds: 5)),
            timestamp: minDateTime.add(const Duration(seconds: 4)),
          ),
          isEmpty,
        );
        expect(
          send(
            engine,
            seconds: 10,
            latitude: latA,
            now: minDateTime.add(const Duration(seconds: 10)),
            timestamp: minDateTime.add(const Duration(seconds: 9)),
          ).length,
          1,
        );
        expect(engine.states, {
          'a': GeofenceState.inside,
          'b': GeofenceState.outside,
        });

        // Wall-clock regression at minDateTime sessionStart must not throw
        // DateTime out-of-range when invalidating internal machines.
        expect(
          send(
            engine,
            seconds: 15,
            latitude: latA,
            now: minDateTime.add(const Duration(seconds: 8)),
            timestamp: minDateTime.add(const Duration(seconds: 7)),
          ),
          isEmpty,
        );
        expect(engine.requiresNewAcquisitionPeriod, isTrue);
        expect(engine.states, {
          'a': GeofenceState.unknown,
          'b': GeofenceState.unknown,
        });
      },
    );
  });

  group('snapshots and privacy', () {
    test('returns immutable event lists and defensive immutable state snapshots', () {
      final engine = makeEngine([makeRegion('a', latitude: latA)]);

      final emptyEvents = send(engine, seconds: 5, latitude: latA);
      expect(
        () => emptyEvents.add(
          GeofenceEvent(
            ruleId: 'a',
            type: GeofenceEventType.entered,
            occurredAt: sessionStart,
          ),
        ),
        throwsUnsupportedError,
      );

      final snapshotBefore = engine.states;
      expect(snapshotBefore, {'a': GeofenceState.unknown});
      expect(
        () => snapshotBefore['a'] = GeofenceState.inside,
        throwsUnsupportedError,
      );

      final emitted = send(engine, seconds: 10, latitude: latA);
      expect(emitted.length, 1);
      expect(() => emitted.clear(), throwsUnsupportedError);

      // Previously captured snapshot remains unchanged after state transition.
      expect(snapshotBefore, {'a': GeofenceState.unknown});
      expect(engine.states, {'a': GeofenceState.inside});

      // Empty engine state map is also immutable.
      final emptyStates = makeEngine(const []).states;
      expect(
        () => emptyStates['x'] = GeofenceState.inside,
        throwsUnsupportedError,
      );
    });

    test('does not disclose coordinates in engine diagnostics', () {
      final engine = makeEngine([
        makeRegion(
          'secret-place',
          latitude: 37.123456,
          longitude: 23.654321,
          radiusMeters: 99.25,
        ),
      ]);
      final description = engine.toString();
      expect(description, isNot(contains('37.123456')));
      expect(description, isNot(contains('23.654321')));
      expect(description, isNot(contains('99.25')));
    });
  });
}
