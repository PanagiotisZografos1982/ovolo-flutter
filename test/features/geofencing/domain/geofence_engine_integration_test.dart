import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:ovolo/features/geofencing/domain/geofence_engine.dart';
import 'package:ovolo/features/geofencing/domain/geofence_event.dart';
import 'package:ovolo/features/geofencing/domain/geofence_policy.dart';
import 'package:ovolo/features/geofencing/domain/geofence_region.dart';
import 'package:ovolo/features/geofencing/domain/geofence_state_machine.dart';
import 'package:ovolo/features/geofencing/domain/location_observation.dart';

void main() {
  const lon = 23.7300;
  const latA = 37.9800;
  const latAEdge =
      37.9809; // ~100.08 m north of latA (uncertain for r=100, a=10)
  const latB = 37.9850; // ~556 m north of latA
  const latFar = 38.0100; // ~3,336 m north of latA

  final sessionStart = DateTime.utc(2027, 1, 1, 12, 0, 0);

  LocationObservation makeObservation({
    required double latitude,
    double longitude = lon,
    double? accuracyMeters = 10,
    required Duration receivedAt,
    required DateTime timestamp,
    AuthorizationPrecision precision = AuthorizationPrecision.precise,
    bool isMocked = false,
  }) => LocationObservation(
    latitude: latitude,
    longitude: longitude,
    accuracyMeters: accuracyMeters,
    timestamp: timestamp,
    receivedAt: receivedAt,
    precision: precision,
    isMocked: isMocked,
  );

  List<GeofenceEvent> send(
    GeofenceEngine engine, {
    required int seconds,
    required double latitude,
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
        timestamp ?? callerNow.subtract(const Duration(seconds: 2));
    return engine.processObservation(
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

  test('Scenario A: complete visit lifecycle and re-entry visit', () {
    final engine = GeofenceEngine(
      regions: [
        GeofenceRegion(
          ruleId: 'cafe',
          latitude: latA,
          longitude: lon,
          radiusMeters: 100,
        ),
      ],
      sessionStartedAt: sessionStart,
      policy: GeofencePolicy(),
    );

    // 1. Establish silent outside baseline.
    expect(send(engine, seconds: 5, latitude: latFar), isEmpty);
    expect(send(engine, seconds: 10, latitude: latFar), isEmpty);
    expect(engine.states, {'cafe': GeofenceState.outside});

    // 2. Confirm entry at 20 s (local now normalized to UTC, distinct from source).
    expect(send(engine, seconds: 15, latitude: latA), isEmpty);
    final enterNow = sessionStart.add(const Duration(seconds: 20));
    final entered = send(
      engine,
      seconds: 20,
      latitude: latA,
      now: enterNow.toLocal(),
      timestamp: enterNow.subtract(const Duration(seconds: 3)),
    );
    expect(entered.length, 1);
    expect(entered.single.ruleId, 'cafe');
    expect(entered.single.type, GeofenceEventType.entered);
    expect(entered.single.occurredAt, enterNow);
    expect(engine.states, {'cafe': GeofenceState.inside});

    // 3. Accumulate continuous inside evidence and emit dwelled at 50 s.
    expect(send(engine, seconds: 30, latitude: latA), isEmpty);
    expect(send(engine, seconds: 40, latitude: latA), isEmpty);
    final dwellNow = sessionStart.add(const Duration(seconds: 50));
    final dwelled = send(engine, seconds: 50, latitude: latA, now: dwellNow);
    expect(dwelled.length, 1);
    expect(dwelled.single.ruleId, 'cafe');
    expect(dwelled.single.type, GeofenceEventType.dwelled);
    expect(dwelled.single.occurredAt, dwellNow);

    // 4. Confirm exit at 60 s.
    expect(send(engine, seconds: 55, latitude: latFar), isEmpty);
    final exitNow = sessionStart.add(const Duration(seconds: 60));
    final exited = send(engine, seconds: 60, latitude: latFar, now: exitNow);
    expect(exited.length, 1);
    expect(exited.single.type, GeofenceEventType.exited);
    expect(exited.single.occurredAt, exitNow);
    expect(engine.states, {'cafe': GeofenceState.outside});

    // 5. Re-enter and reach a fresh dwell event in the new visit.
    expect(send(engine, seconds: 65, latitude: latA), isEmpty);
    final reentered = send(engine, seconds: 70, latitude: latA);
    expect(reentered.single.type, GeofenceEventType.entered);
    expect(send(engine, seconds: 80, latitude: latA), isEmpty);
    expect(send(engine, seconds: 90, latitude: latA), isEmpty);
    final secondDwell = send(engine, seconds: 100, latitude: latA);
    expect(secondDwell.single.ruleId, 'cafe');
    expect(secondDwell.single.type, GeofenceEventType.dwelled);
    expect(
      secondDwell.single.occurredAt,
      sessionStart.add(const Duration(seconds: 100)),
    );
  });

  test(
    'Scenario B: overlapping regions with simultaneous and mixed event batches',
    () {
      final engine = GeofenceEngine(
        regions: [
          GeofenceRegion(
            ruleId: 'z-campus',
            latitude: latA,
            longitude: lon,
            radiusMeters: 1000,
          ),
          GeofenceRegion(
            ruleId: 'm-shop-b',
            latitude: latB,
            longitude: lon,
            radiusMeters: 100,
          ),
          GeofenceRegion(
            ruleId: 'a-shop-a',
            latitude: latA,
            longitude: lon,
            radiusMeters: 100,
          ),
        ],
        sessionStartedAt: sessionStart,
        policy: GeofencePolicy(),
      );

      // Start at latA: a-shop-a and z-campus confirm presentAtStart; m-shop-b confirms outside.
      expect(send(engine, seconds: 5, latitude: latA), isEmpty);
      final initial = send(engine, seconds: 10, latitude: latA);
      expect(initial.map((e) => (e.ruleId, e.type)).toList(), [
        ('a-shop-a', GeofenceEventType.presentAtStart),
        ('z-campus', GeofenceEventType.presentAtStart),
      ]);

      expect(send(engine, seconds: 20, latitude: latA), isEmpty);
      expect(send(engine, seconds: 30, latitude: latA), isEmpty);

      // Move to latB: simultaneous exited (a-shop-a), entered (m-shop-b), dwelled (z-campus).
      expect(send(engine, seconds: 35, latitude: latB), isEmpty);
      final mixed = send(engine, seconds: 40, latitude: latB);
      expect(mixed.map((e) => (e.ruleId, e.type)).toList(), [
        ('a-shop-a', GeofenceEventType.exited),
        ('m-shop-b', GeofenceEventType.entered),
        ('z-campus', GeofenceEventType.dwelled),
      ]);

      // Continue at latB until 70 s: m-shop-b dwells independently while z-campus stays silent.
      expect(send(engine, seconds: 50, latitude: latB), isEmpty);
      expect(send(engine, seconds: 60, latitude: latB), isEmpty);
      final shopBDwell = send(engine, seconds: 70, latitude: latB);
      expect(shopBDwell.map((e) => (e.ruleId, e.type)).toList(), [
        ('m-shop-b', GeofenceEventType.dwelled),
      ]);
    },
  );

  test('Scenario C: boundary uncertainty interrupts affected region only', () {
    final engine = GeofenceEngine(
      regions: [
        GeofenceRegion(
          ruleId: 'boundary',
          latitude: latA,
          longitude: lon,
          radiusMeters: 100,
        ),
        GeofenceRegion(
          ruleId: 'enclosing',
          latitude: latA,
          longitude: lon,
          radiusMeters: 500,
        ),
      ],
      sessionStartedAt: sessionStart,
      policy: GeofencePolicy(),
    );

    // Alternating inside / uncertain / outside at boundary prevents confirmation
    // on boundary, while enclosing sees decisive inside at both latA and latAEdge.
    expect(send(engine, seconds: 5, latitude: latA), isEmpty);
    final at10 = send(engine, seconds: 10, latitude: latAEdge);
    expect(at10.map((e) => (e.ruleId, e.type)).toList(), [
      ('enclosing', GeofenceEventType.presentAtStart),
    ]);
    expect(engine.states, {
      'boundary': GeofenceState.unknown,
      'enclosing': GeofenceState.inside,
    });

    // Alternating inside -> uncertain -> outside -> uncertain prevents any
    // confirmation on boundary, while enclosing stays decisively inside at
    // latA, latAEdge, and 150 m north (37.98135).
    const lat150mNorth = 37.98135;
    expect(send(engine, seconds: 15, latitude: lat150mNorth), isEmpty);
    expect(send(engine, seconds: 20, latitude: latAEdge), isEmpty);
    expect(send(engine, seconds: 25, latitude: latA), isEmpty);
    expect(send(engine, seconds: 30, latitude: latAEdge), isEmpty);
    expect(engine.states, {
      'boundary': GeofenceState.unknown,
      'enclosing': GeofenceState.inside,
    });

    // Two consecutive inside fixes at 35 s and 40 s confirm boundary while
    // enclosing simultaneously reaches 30 s continuous dwell (10 s -> 40 s).
    expect(send(engine, seconds: 35, latitude: latA), isEmpty);
    final at40 = send(engine, seconds: 40, latitude: latA);
    expect(at40.map((e) => (e.ruleId, e.type)).toList(), [
      ('boundary', GeofenceEventType.presentAtStart),
      ('enclosing', GeofenceEventType.dwelled),
    ]);

    // Uncertain at 50 s interrupts boundary's dwell (started at 40 s), so dwell
    // restarts at 55 s and completes at 85 s.
    expect(send(engine, seconds: 50, latitude: latAEdge), isEmpty);
    expect(send(engine, seconds: 55, latitude: latA), isEmpty);
    expect(send(engine, seconds: 65, latitude: latA), isEmpty);
    expect(send(engine, seconds: 75, latitude: latA), isEmpty);
    final at85 = send(engine, seconds: 85, latitude: latA);
    expect(at85.map((e) => (e.ruleId, e.type)).toList(), [
      ('boundary', GeofenceEventType.dwelled),
    ]);
  });

  test('Scenario D: invalid, mocked, pre-session, stale, future and reordered observations', () {
    final engine = GeofenceEngine(
      regions: [
        GeofenceRegion(
          ruleId: 'place-1',
          latitude: latA,
          longitude: lon,
          radiusMeters: 100,
        ),
      ],
      sessionStartedAt: sessionStart,
      policy: GeofencePolicy(),
    );

    // Pre-session, approximate, unknown, mocked, null/excessive accuracy, stale, future.
    expect(
      send(
        engine,
        seconds: 2,
        latitude: latA,
        timestamp: sessionStart.subtract(const Duration(seconds: 1)),
      ),
      isEmpty,
    );
    expect(
      send(
        engine,
        seconds: 4,
        latitude: latA,
        precision: AuthorizationPrecision.approximate,
      ),
      isEmpty,
    );
    expect(
      send(
        engine,
        seconds: 6,
        latitude: latA,
        precision: AuthorizationPrecision.unknown,
      ),
      isEmpty,
    );
    expect(send(engine, seconds: 8, latitude: latA, isMocked: true), isEmpty);
    expect(
      send(engine, seconds: 10, latitude: latA, accuracyMeters: null),
      isEmpty,
    );
    expect(
      send(engine, seconds: 12, latitude: latA, accuracyMeters: 75),
      isEmpty,
    );
    expect(
      send(
        engine,
        seconds: 20,
        latitude: latA,
        timestamp: sessionStart.add(const Duration(seconds: 5)),
      ),
      isEmpty,
    );
    // Rejected future timestamp (+60 s) must not poison the watermark.
    expect(
      send(
        engine,
        seconds: 25,
        latitude: latA,
        timestamp: sessionStart.add(const Duration(seconds: 85)),
      ),
      isEmpty,
    );
    expect(engine.states, {'place-1': GeofenceState.unknown});

    // Valid fix at 30 s succeeds, duplicates/regressed receipts do not confirm,
    // and valid fix at 35 s confirms presentAtStart.
    final ts30 = sessionStart.add(const Duration(seconds: 29));
    expect(send(engine, seconds: 30, latitude: latA, timestamp: ts30), isEmpty);
    expect(send(engine, seconds: 31, latitude: latA, timestamp: ts30), isEmpty);
    expect(
      send(
        engine,
        seconds: 30,
        latitude: latA,
        timestamp: sessionStart.add(const Duration(seconds: 30)),
        now: sessionStart.add(const Duration(seconds: 32)),
      ),
      isEmpty,
    );
    expect(
      send(
        engine,
        seconds: 28,
        latitude: latA,
        timestamp: sessionStart.add(const Duration(seconds: 31)),
        now: sessionStart.add(const Duration(seconds: 33)),
      ),
      isEmpty,
    );

    final confirmed = send(engine, seconds: 35, latitude: latA);
    expect(confirmed.single.type, GeofenceEventType.presentAtStart);
  });

  test('Scenario E: evidence expiration preserves replay watermarks and re-establishes presentAtStart', () {
    final engine = GeofenceEngine(
      regions: [
        GeofenceRegion(
          ruleId: 'place-1',
          latitude: latA,
          longitude: lon,
          radiusMeters: 100,
        ),
      ],
      sessionStartedAt: sessionStart,
      policy: GeofencePolicy(),
    );

    final ts10 = sessionStart.add(const Duration(seconds: 9));
    expect(send(engine, seconds: 5, latitude: latA), isEmpty);
    expect(
      send(engine, seconds: 10, latitude: latA, timestamp: ts10).single.type,
      GeofenceEventType.presentAtStart,
    );

    // Exactly at maxObservationGap (10 s + 15 s = 25 s): state preserved.
    engine.expireEvidence(elapsed: const Duration(seconds: 25));
    expect(engine.states, {'place-1': GeofenceState.inside});

    // Past maxObservationGap: resets to unknown without fabricating exited/dwelled.
    engine.expireEvidence(elapsed: const Duration(seconds: 26));
    expect(engine.states, {'place-1': GeofenceState.unknown});

    // Replaying old source timestamp (ts10) or older receivedAt (20 s) is blocked.
    expect(
      send(
        engine,
        seconds: 20,
        latitude: latA,
        now: sessionStart.add(const Duration(seconds: 26)),
      ),
      isEmpty,
    );
    expect(send(engine, seconds: 27, latitude: latA, timestamp: ts10), isEmpty);
    expect(engine.states, {'place-1': GeofenceState.unknown});

    // Fresh observations re-establish presence with presentAtStart (raw domain
    // events may repeat after evidence loss; A6.7 handles session deduplication).
    expect(send(engine, seconds: 30, latitude: latA), isEmpty);
    final reestablished = send(engine, seconds: 35, latitude: latA);
    expect(reestablished.single.type, GeofenceEventType.presentAtStart);
  });

  test('Scenario F: wall-clock regression invalidates confirmed, active-dwell and pending regions atomically', () {
    final engine = GeofenceEngine(
      regions: [
        GeofenceRegion(
          ruleId: 'active-dwell',
          latitude: latA,
          longitude: lon,
          radiusMeters: 100,
        ),
        GeofenceRegion(
          ruleId: 'pending-entry',
          latitude: latB,
          longitude: lon,
          radiusMeters: 100,
        ),
      ],
      sessionStartedAt: sessionStart,
      policy: GeofencePolicy(),
    );

    // Confirm active-dwell inside and pending-entry outside at 10 s.
    expect(send(engine, seconds: 5, latitude: latA), isEmpty);
    expect(
      send(engine, seconds: 10, latitude: latA).single.ruleId,
      'active-dwell',
    );
    // Accumulate dwell evidence on active-dwell at 20 s.
    expect(send(engine, seconds: 20, latitude: latA), isEmpty);
    // Start a pending entry on pending-entry (and pending exit on active-dwell) at 25 s.
    expect(send(engine, seconds: 25, latitude: latB), isEmpty);

    // Regress caller wall clock at 30 s -> atomic invalidation, zero escaping events.
    final onRegression = send(
      engine,
      seconds: 30,
      latitude: latB,
      now: sessionStart.add(const Duration(seconds: 24)),
    );
    expect(onRegression, isEmpty);
    expect(engine.requiresNewAcquisitionPeriod, isTrue);
    expect(engine.states, {
      'active-dwell': GeofenceState.unknown,
      'pending-entry': GeofenceState.unknown,
    });

    // Subsequent valid observations cannot reactivate the invalidated engine.
    expect(send(engine, seconds: 35, latitude: latA), isEmpty);
    expect(send(engine, seconds: 40, latitude: latA), isEmpty);
    expect(engine.states, {
      'active-dwell': GeofenceState.unknown,
      'pending-entry': GeofenceState.unknown,
    });
  });

  test('Scenario G: retained state maps, event lists and caller collections remain isolated', () {
    final callerRegions = [
      GeofenceRegion(
        ruleId: 'place-1',
        latitude: latA,
        longitude: lon,
        radiusMeters: 100,
      ),
    ];
    final engine = GeofenceEngine(
      regions: callerRegions,
      sessionStartedAt: sessionStart,
      policy: GeofencePolicy(),
    );

    // Mutating caller-owned region list has no effect on active engine.
    callerRegions.add(
      GeofenceRegion(
        ruleId: 'injected',
        latitude: latB,
        longitude: lon,
        radiusMeters: 100,
      ),
    );
    final s0 = engine.states;
    expect(s0, {'place-1': GeofenceState.unknown});

    final e1 = send(engine, seconds: 5, latitude: latA);
    final e2 = send(engine, seconds: 10, latitude: latA);
    final s1 = engine.states;

    engine.expireEvidence(elapsed: const Duration(seconds: 30));
    final s2 = engine.states;

    // Earlier snapshots remain frozen.
    expect(s0, {'place-1': GeofenceState.unknown});
    expect(s1, {'place-1': GeofenceState.inside});
    expect(s2, {'place-1': GeofenceState.unknown});

    // All returned collections reject mutation.
    expect(() => s0['place-1'] = GeofenceState.inside, throwsUnsupportedError);
    expect(() => s1.clear(), throwsUnsupportedError);
    expect(() => e1.add(e2.single), throwsUnsupportedError);
    expect(() => e2.clear(), throwsUnsupportedError);
  });

  test('Scenario H: geographic boundaries across antimeridian, small/large radii and poles', () {
    final engine = GeofenceEngine(
      regions: [
        // Antimeridian-crossing region: 0.001 deg across 180 is ~111 m.
        GeofenceRegion(
          ruleId: 'antimeridian',
          latitude: 0,
          longitude: 179.9995,
          radiusMeters: 200,
        ),
        // Very small radius relative to 10 m accuracy (cannot classify inside).
        GeofenceRegion(
          ruleId: 'tiny-radius',
          latitude: 0,
          longitude: -179.9995,
          radiusMeters: 5,
        ),
        // Large valid finite radius (500 km).
        GeofenceRegion(
          ruleId: 'large-radius',
          latitude: 0,
          longitude: 179.9995,
          radiusMeters: 500000,
        ),
        // North pole region.
        GeofenceRegion(
          ruleId: 'north-pole',
          latitude: 90,
          longitude: 0,
          radiusMeters: 500,
        ),
      ],
      sessionStartedAt: sessionStart,
      policy: GeofencePolicy(),
    );

    // Observations on the western side of the antimeridian (-179.9995):
    // - antimeridian: ~111 m + 10 m < 200 m -> inside
    // - tiny-radius: 0 m + 10 m >= 5 m -> uncertain (remains unknown)
    // - large-radius: ~111 m + 10 m < 500 km -> inside
    // - north-pole: ~10,007 km -> outside
    expect(
      send(engine, seconds: 5, latitude: 0, longitude: -179.9995),
      isEmpty,
    );
    final at10 = send(engine, seconds: 10, latitude: 0, longitude: -179.9995);
    expect(at10.map((e) => (e.ruleId, e.type)).toList(), [
      ('antimeridian', GeofenceEventType.presentAtStart),
      ('large-radius', GeofenceEventType.presentAtStart),
    ]);
    expect(engine.states, {
      'antimeridian': GeofenceState.inside,
      'large-radius': GeofenceState.inside,
      'north-pole': GeofenceState.outside,
      'tiny-radius': GeofenceState.unknown,
    });

    // Move to North Pole with different longitude (90, 135):
    // - north-pole: ~0 m -> entered
    // - antimeridian & large-radius: ~10,007 km -> exited
    // - tiny-radius: ~10,007 km -> outside (silent baseline)
    expect(send(engine, seconds: 15, latitude: 90, longitude: 135), isEmpty);
    final atPole = send(engine, seconds: 20, latitude: 90, longitude: 135);
    expect(atPole.map((e) => (e.ruleId, e.type)).toList(), [
      ('antimeridian', GeofenceEventType.exited),
      ('large-radius', GeofenceEventType.exited),
      ('north-pole', GeofenceEventType.entered),
    ]);
    expect(engine.states, {
      'antimeridian': GeofenceState.outside,
      'large-radius': GeofenceState.outside,
      'north-pole': GeofenceState.inside,
      'tiny-radius': GeofenceState.outside,
    });

    // Jump to near-antipodal South Pole (-89.999, 180): north-pole exits cleanly.
    expect(
      send(engine, seconds: 25, latitude: -89.999, longitude: 180),
      isEmpty,
    );
    final atSouth = send(
      engine,
      seconds: 30,
      latitude: -89.999,
      longitude: 180,
    );
    expect(atSouth.map((e) => (e.ruleId, e.type)).toList(), [
      ('north-pole', GeofenceEventType.exited),
    ]);
  });

  test('deterministic invariants hold across seeded sequence and reversed region input', () {
    final rng = math.Random(42);
    final policy = GeofencePolicy();
    final regions = [
      GeofenceRegion(
        ruleId: 'r-delta',
        latitude: latB,
        longitude: lon,
        radiusMeters: 150,
      ),
      GeofenceRegion(
        ruleId: 'r-alpha',
        latitude: latA,
        longitude: lon,
        radiusMeters: 100,
      ),
      GeofenceRegion(
        ruleId: 'r-gamma',
        latitude: latA,
        longitude: lon,
        radiusMeters: 800,
      ),
      GeofenceRegion(
        ruleId: 'r-beta',
        latitude: latAEdge,
        longitude: lon,
        radiusMeters: 80,
      ),
    ];
    final knownIds = regions.map((r) => r.ruleId).toSet();

    final forwardEngine = GeofenceEngine(
      regions: regions,
      sessionStartedAt: sessionStart,
      policy: policy,
    );
    final reversedEngine = GeofenceEngine(
      regions: regions.reversed.toList(),
      sessionStartedAt: sessionStart,
      policy: policy,
    );
    final sortedRegions = List<GeofenceRegion>.of(regions)
      ..sort((a, b) => a.ruleId.compareTo(b.ruleId));
    final soloMachines = [
      for (final r in sortedRegions)
        GeofenceStateMachine(
          ruleId: r.ruleId,
          latitude: r.latitude,
          longitude: r.longitude,
          radiusMeters: r.radiusMeters,
          sessionStartedAt: sessionStart,
          policy: policy,
        ),
    ];

    const candidateLats = [latA, latAEdge, latB, latFar];
    var elapsedSeconds = 0;
    var lastProcessedNow = sessionStart;

    for (var step = 0; step < 120; step++) {
      // Periodically invoke expireEvidence without observations.
      if (step > 0 && step % 17 == 0) {
        elapsedSeconds += rng.nextBool() ? 6 : 20;
        final elapsed = Duration(seconds: elapsedSeconds);
        final beforeStates = forwardEngine.states;
        forwardEngine.expireEvidence(elapsed: elapsed);
        reversedEngine.expireEvidence(elapsed: elapsed);
        for (final machine in soloMachines) {
          machine.expireEvidence(elapsed: elapsed);
        }
        // Expiration may only reset states to unknown, never enter/exit.
        for (final entry in forwardEngine.states.entries) {
          if (entry.value != beforeStates[entry.key]) {
            expect(entry.value, GeofenceState.unknown);
          }
        }
        expect(forwardEngine.states, reversedEngine.states);
        continue;
      }

      // Advance time; occasionally inject duplicate receipt or long gap.
      final roll = rng.nextInt(12);
      final isDuplicateReceipt = roll == 0 && elapsedSeconds > 0;
      if (!isDuplicateReceipt) {
        elapsedSeconds += roll == 1 ? 18 : 5;
      }
      final receivedAt = Duration(seconds: elapsedSeconds);
      final now = sessionStart.add(receivedAt);
      lastProcessedNow = now;

      final lat = candidateLats[rng.nextInt(candidateLats.length)];
      final precision = roll == 2
          ? AuthorizationPrecision.approximate
          : AuthorizationPrecision.precise;
      final isMocked = roll == 3;
      final accuracy = roll == 4 ? 75.0 : 10.0;
      final timestamp = roll == 5
          ? now.add(const Duration(seconds: 30))
          : now.subtract(Duration(seconds: roll == 6 ? 12 : 1));

      final observation = makeObservation(
        latitude: lat,
        accuracyMeters: accuracy,
        receivedAt: receivedAt,
        timestamp: timestamp,
        precision: precision,
        isMocked: isMocked,
      );

      final forwardEvents = forwardEngine.processObservation(
        observation: observation,
        now: now,
      );
      final reversedEvents = reversedEngine.processObservation(
        observation: observation,
        now: now,
      );
      final soloEvents = <GeofenceEvent>[
        for (final machine in soloMachines)
          ?machine.processObservation(observation: observation, now: now),
      ];

      // Invariant 1: at most one event per rule, all IDs known, sorted order.
      final seenRuleIds = <String>{};
      for (var i = 0; i < forwardEvents.length; i++) {
        final event = forwardEvents[i];
        expect(knownIds.contains(event.ruleId), isTrue);
        expect(seenRuleIds.add(event.ruleId), isTrue);
        expect(event.occurredAt, now);
        if (i > 0) {
          expect(
            forwardEvents[i - 1].ruleId.compareTo(event.ruleId),
            lessThan(0),
          );
        }
      }

      // Invariant 2: input-order independence and single-rule orchestration parity.
      expect(
        forwardEvents.map((e) => (e.ruleId, e.type, e.occurredAt)).toList(),
        reversedEvents.map((e) => (e.ruleId, e.type, e.occurredAt)).toList(),
      );
      expect(
        forwardEvents.map((e) => (e.ruleId, e.type, e.occurredAt)).toList(),
        soloEvents.map((e) => (e.ruleId, e.type, e.occurredAt)).toList(),
      );
      expect(forwardEngine.states, reversedEngine.states);
      expect(forwardEngine.states, {
        for (final m in soloMachines) m.ruleId: m.state,
      });
    }

    // Invariant 3: wall-clock regression invalidates permanently; never resumes.
    elapsedSeconds += 5;
    final regressedNow = lastProcessedNow.subtract(const Duration(seconds: 1));
    final onRegression = forwardEngine.processObservation(
      observation: makeObservation(
        latitude: latA,
        receivedAt: Duration(seconds: elapsedSeconds),
        timestamp: regressedNow,
      ),
      now: regressedNow,
    );
    expect(onRegression, isEmpty);
    expect(forwardEngine.requiresNewAcquisitionPeriod, isTrue);
    expect(forwardEngine.states.values, everyElement(GeofenceState.unknown));

    for (var i = 1; i <= 10; i++) {
      elapsedSeconds += 5;
      final later = sessionStart.add(Duration(seconds: elapsedSeconds));
      expect(
        forwardEngine.processObservation(
          observation: makeObservation(
            latitude: latA,
            receivedAt: Duration(seconds: elapsedSeconds),
            timestamp: later.subtract(const Duration(seconds: 1)),
          ),
          now: later,
        ),
        isEmpty,
      );
      expect(forwardEngine.states.values, everyElement(GeofenceState.unknown));
    }
  });
}
