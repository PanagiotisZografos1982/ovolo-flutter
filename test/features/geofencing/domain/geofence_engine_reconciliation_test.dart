import 'package:flutter_test/flutter_test.dart';
import 'package:ovolo/features/geofencing/domain/geofence_engine.dart';
import 'package:ovolo/features/geofencing/domain/geofence_event.dart';
import 'package:ovolo/features/geofencing/domain/geofence_policy.dart';
import 'package:ovolo/features/geofencing/domain/geofence_region.dart';
import 'package:ovolo/features/geofencing/domain/geofence_state_machine.dart';
import 'package:ovolo/features/geofencing/domain/location_observation.dart';

void main() {
  const tick = Duration(microseconds: 1);
  const lon = 23.7300;
  const latA = 37.9800;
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

  group('state preservation on unchanged regions', () {
    test('preserves confirmed state, pending confirmations, active dwell and dwell-emitted flag across new instances and reordering', () {
      final engine = makeEngine([
        makeRegion('dwell-active', latitude: latA, radiusMeters: 100),
        makeRegion('dwell-done', latitude: latA, radiusMeters: 100),
        makeRegion('outside-rule', latitude: latC, radiusMeters: 100),
        makeRegion('pending-rule', latitude: latB, radiusMeters: 100),
      ]);

      // Confirm dwell-done, dwell-active inside and outside-rule, pending-rule outside at 10 s.
      expect(send(engine, seconds: 5, latitude: latA), isEmpty);
      expect(send(engine, seconds: 10, latitude: latA).length, 2);

      // Advance dwell-done to emitted at 40 s (while dwell-active also dwells).
      // Let's separate dwell-done (already dwelled) from dwell-active (still accumulating):
      // Use a dedicated engine where one region has emitted dwell and another is accumulating.
      final separate = makeEngine([
        makeRegion('already-dwelled', latitude: latA, radiusMeters: 200),
        makeRegion('accumulating', latitude: latA, radiusMeters: 100),
        makeRegion('outside-stay', latitude: latC, radiusMeters: 100),
      ]);
      expect(send(separate, seconds: 5, latitude: latA), isEmpty);
      expect(send(separate, seconds: 10, latitude: latA).length, 2);
      // Interrupt accumulating at 20 s via boundary point (37.9809 is uncertain
      // for r=100 but decisively inside r=200), so already-dwelled dwells at 40 s
      // while accumulating restarts at 25 s and needs 55 s!
      expect(send(separate, seconds: 20, latitude: 37.9809), isEmpty);
      expect(send(separate, seconds: 25, latitude: latA), isEmpty);
      expect(send(separate, seconds: 35, latitude: latA), isEmpty);
      final at40 = send(separate, seconds: 40, latitude: latA);
      expect(at40.map((e) => (e.ruleId, e.type)).toList(), [
        ('already-dwelled', GeofenceEventType.dwelled),
      ]);

      // Start a pending exit candidate on outside-stay? Instead confirm pending
      // entry on a 4th region added earlier: keep pending check on engine above.
      // Start pending entry on pending-rule at 15 s on `engine` (confirmed outside at 10 s).
      expect(send(engine, seconds: 15, latitude: latB), isEmpty);
      // Reconcile `engine` with reordered brand-new equal instances at 18 s:
      // pending-rule must remain 1/2 pending inside so 20 s confirms entered!
      final noChangePlan = engine.reconcileRegions(
        regions: [
          makeRegion('pending-rule', latitude: latB, radiusMeters: 100),
          makeRegion('outside-rule', latitude: latC, radiusMeters: 100),
          makeRegion('dwell-done', latitude: latA, radiusMeters: 100),
          makeRegion('dwell-active', latitude: latA, radiusMeters: 100),
        ],
        now: sessionStart.add(const Duration(seconds: 18)),
        elapsed: const Duration(seconds: 18),
      );
      expect(noChangePlan, isNotNull);
      expect(noChangePlan!.hasChanges, isFalse);
      final enteredPending = send(engine, seconds: 20, latitude: latB);
      expect(
        enteredPending
            .where((e) => e.ruleId == 'pending-rule')
            .map((e) => e.type)
            .toList(),
        [GeofenceEventType.entered],
      );

      // Reconcile `separate` at 45 s with new equal instances in reversed order:
      // - already-dwelled must NOT emit a second dwell at 55 s or 75 s.
      // - accumulating must preserve its 25 s dwell start and emit at 55 s.
      // - outside-stay must remain confirmed outside.
      final plan = separate.reconcileRegions(
        regions: [
          makeRegion('outside-stay', latitude: latC, radiusMeters: 100),
          makeRegion('accumulating', latitude: latA, radiusMeters: 100),
          makeRegion('already-dwelled', latitude: latA, radiusMeters: 200),
        ],
        now: sessionStart.add(const Duration(seconds: 45)),
        elapsed: const Duration(seconds: 45),
      );
      expect(plan, isNotNull);
      expect(plan!.hasChanges, isFalse);
      expect(separate.states, {
        'accumulating': GeofenceState.inside,
        'already-dwelled': GeofenceState.inside,
        'outside-stay': GeofenceState.outside,
      });

      final at55 = send(separate, seconds: 55, latitude: latA);
      expect(at55.map((e) => (e.ruleId, e.type)).toList(), [
        ('accumulating', GeofenceEventType.dwelled),
      ]);
      expect(send(separate, seconds: 65, latitude: latA), isEmpty);
      expect(send(separate, seconds: 75, latitude: latA), isEmpty);
    });

    test('no-change reconciliation still advances elapsed checkpoint and expires stale evidence', () {
      final engine = makeEngine([makeRegion('a', latitude: latA)]);

      expect(send(engine, seconds: 5, latitude: latA), isEmpty);
      expect(send(engine, seconds: 10, latitude: latA).length, 1);
      expect(engine.states, {'a': GeofenceState.inside});

      // Exactly at maxObservationGap (10 + 15 = 25 s): preserved.
      final atLimit = engine.reconcileRegions(
        regions: [makeRegion('a', latitude: latA)],
        now: sessionStart.add(const Duration(seconds: 25)),
        elapsed: const Duration(seconds: 25),
      );
      expect(atLimit?.hasChanges, isFalse);
      expect(engine.states, {'a': GeofenceState.inside});

      // Past maxObservationGap (26 s): expires to unknown with no event.
      final pastLimit = engine.reconcileRegions(
        regions: [makeRegion('a', latitude: latA)],
        now: sessionStart.add(const Duration(seconds: 26)),
        elapsed: const Duration(seconds: 26),
      );
      expect(pastLimit?.hasChanges, isFalse);
      expect(engine.states, {'a': GeofenceState.unknown});
    });
  });

  group('adding, removing and replacing regions', () {
    test('adds regions to active and empty engines starting unknown without retroactive evaluation', () {
      // Add to initially empty engine after observations were processed.
      final emptyEngine = makeEngine(const []);
      expect(send(emptyEngine, seconds: 5, latitude: latA), isEmpty);
      expect(send(emptyEngine, seconds: 10, latitude: latA), isEmpty);

      final addPlan = emptyEngine.reconcileRegions(
        regions: [makeRegion('added-1', latitude: latA)],
        now: sessionStart.add(const Duration(seconds: 12)),
        elapsed: const Duration(seconds: 12),
      );
      expect(addPlan?.hasChanges, isTrue);
      expect(addPlan?.added.map((r) => r.ruleId).toList(), ['added-1']);
      expect(emptyEngine.states, {'added-1': GeofenceState.unknown});

      // Requires full confirmation count after activation.
      expect(send(emptyEngine, seconds: 15, latitude: latA), isEmpty);
      expect(emptyEngine.states, {'added-1': GeofenceState.unknown});
      final confirmed = send(emptyEngine, seconds: 20, latitude: latA);
      expect(confirmed.map((e) => (e.ruleId, e.type)).toList(), [
        ('added-1', GeofenceEventType.presentAtStart),
      ]);

      // Add second region while first is active without disturbing first.
      final addSecond = emptyEngine.reconcileRegions(
        regions: [
          makeRegion('added-1', latitude: latA),
          makeRegion('added-2', latitude: latA),
        ],
        now: sessionStart.add(const Duration(seconds: 22)),
        elapsed: const Duration(seconds: 22),
      );
      expect(addSecond?.added.map((r) => r.ruleId).toList(), ['added-2']);
      expect(addSecond?.unchanged.map((r) => r.ruleId).toList(), ['added-1']);
      expect(emptyEngine.states, {
        'added-1': GeofenceState.inside,
        'added-2': GeofenceState.unknown,
      });
    });

    test('removes confirmed, pending and all regions without exit and allows fresh re-add', () {
      final engine = makeEngine([
        makeRegion('confirmed-in', latitude: latA),
        makeRegion('pending-rule', latitude: latB),
      ]);

      expect(send(engine, seconds: 5, latitude: latA), isEmpty);
      expect(send(engine, seconds: 10, latitude: latA).length, 1);
      // Start pending entry on pending-rule.
      expect(send(engine, seconds: 15, latitude: latB), isEmpty);

      // Remove both regions -> no exited event, engine becomes empty cleanly.
      final removeAll = engine.reconcileRegions(
        regions: const [],
        now: sessionStart.add(const Duration(seconds: 18)),
        elapsed: const Duration(seconds: 18),
      );
      expect(removeAll?.removed.map((r) => r.ruleId).toList(), [
        'confirmed-in',
        'pending-rule',
      ]);
      expect(engine.regions, isEmpty);
      expect(engine.states, isEmpty);

      // Empty engine continues processing coherently.
      expect(send(engine, seconds: 20, latitude: latA), isEmpty);

      // Re-add previously removed ID -> starts fresh in unknown.
      final reAdd = engine.reconcileRegions(
        regions: [makeRegion('confirmed-in', latitude: latA)],
        now: sessionStart.add(const Duration(seconds: 22)),
        elapsed: const Duration(seconds: 22),
      );
      expect(reAdd?.added.map((r) => r.ruleId).toList(), ['confirmed-in']);
      expect(engine.states, {'confirmed-in': GeofenceState.unknown});

      expect(send(engine, seconds: 25, latitude: latA), isEmpty);
      final events = send(engine, seconds: 30, latitude: latA);
      expect(events.map((e) => (e.ruleId, e.type)).toList(), [
        ('confirmed-in', GeofenceEventType.presentAtStart),
      ]);
    });

    test('replaces latitude, longitude or radius resetting only affected regions without exit or dwell', () {
      final engine = makeEngine([
        makeRegion('keep', latitude: latA, radiusMeters: 100),
        makeRegion('lat-edit', latitude: latA, radiusMeters: 100),
        makeRegion('lon-edit', latitude: latA, radiusMeters: 100),
        makeRegion('rad-edit', latitude: latA, radiusMeters: 100),
      ]);

      expect(send(engine, seconds: 5, latitude: latA), isEmpty);
      expect(send(engine, seconds: 10, latitude: latA).length, 4);
      expect(send(engine, seconds: 20, latitude: latA), isEmpty);

      final plan = engine.reconcileRegions(
        regions: [
          makeRegion('keep', latitude: latA, radiusMeters: 100),
          makeRegion('lat-edit', latitude: latB, radiusMeters: 100),
          makeRegion('lon-edit', latitude: latA, longitude: lon + 0.01),
          makeRegion('rad-edit', latitude: latA, radiusMeters: 150),
        ],
        now: sessionStart.add(const Duration(seconds: 25)),
        elapsed: const Duration(seconds: 25),
      );

      expect(plan?.replaced.map((r) => r.ruleId).toList(), [
        'lat-edit',
        'lon-edit',
        'rad-edit',
      ]);
      expect(plan?.unchanged.map((r) => r.ruleId).toList(), ['keep']);
      expect(engine.states, {
        'keep': GeofenceState.inside,
        'lat-edit': GeofenceState.unknown,
        'lon-edit': GeofenceState.unknown,
        'rad-edit': GeofenceState.unknown,
      });

      // Keep continues its 10 s dwell uninterrupted and emits dwelled at 40 s,
      // while rad-edit confirms presentAtStart at 35 s (30 s + 35 s).
      expect(send(engine, seconds: 30, latitude: latA), isEmpty);
      final at35 = send(engine, seconds: 35, latitude: latA);
      expect(at35.map((e) => (e.ruleId, e.type)).toList(), [
        ('rad-edit', GeofenceEventType.presentAtStart),
      ]);
      final at40 = send(engine, seconds: 40, latitude: latA);
      expect(at40.map((e) => (e.ruleId, e.type)).toList(), [
        ('keep', GeofenceEventType.dwelled),
      ]);
    });
  });

  group('replay protection, activation boundaries and global watermark', () {
    test('enforces strict activation boundaries for new regions while allowing eligible unchanged regions', () {
      final engine = makeEngine([makeRegion('existing', latitude: latA)]);
      expect(send(engine, seconds: 5, latitude: latA), isEmpty);

      // Activate `new-rule` at now = 12 s, elapsed = 12 s.
      final activationNow = sessionStart.add(const Duration(seconds: 12));
      engine.reconcileRegions(
        regions: [
          makeRegion('existing', latitude: latA),
          makeRegion('new-rule', latitude: latA),
        ],
        now: activationNow,
        elapsed: const Duration(seconds: 12),
      );

      // 1. Exact activation elapsed (12 s) with newer timestamp (13 s):
      //    eligible for `existing` (confirms presentAtStart), INELIGIBLE for `new-rule`.
      final atExactElapsed = send(
        engine,
        seconds: 12,
        latitude: latA,
        now: sessionStart.add(const Duration(seconds: 13)),
        timestamp: sessionStart.add(const Duration(seconds: 13)),
      );
      expect(atExactElapsed.map((e) => (e.ruleId, e.type)).toList(), [
        ('existing', GeofenceEventType.presentAtStart),
      ]);
      expect(engine.states['new-rule'], GeofenceState.unknown);

      // Wait: use a second engine to also test timestamp < activationNow and
      // timestamp == activationNow with receivedAt > activationElapsed cleanly!
      final engine2 = makeEngine([makeRegion('existing', latitude: latA)]);
      expect(
        send(
          engine2,
          seconds: 5,
          latitude: latA,
          timestamp: sessionStart.add(const Duration(seconds: 5)),
        ),
        isEmpty,
      );
      engine2.reconcileRegions(
        regions: [
          makeRegion('existing', latitude: latA),
          makeRegion('new-rule', latitude: latA),
        ],
        now: activationNow,
        elapsed: const Duration(seconds: 12),
      );

      // Source timestamp before activation (11 s < 12 s) with newer receipt (13 s):
      // confirms `existing`, filtered out for `new-rule`.
      final beforeActivationTs = send(
        engine2,
        seconds: 13,
        latitude: latA,
        timestamp: sessionStart.add(const Duration(seconds: 11)),
      );
      expect(beforeActivationTs.map((e) => (e.ruleId, e.type)).toList(), [
        ('existing', GeofenceEventType.presentAtStart),
      ]);

      // Source timestamp EXACTLY at activation (12 s == 12 s) with newer receipt (14 s):
      // still ineligible for `new-rule`.
      expect(
        send(engine2, seconds: 14, latitude: latA, timestamp: activationNow),
        isEmpty,
      );
      expect(engine2.states['new-rule'], GeofenceState.unknown);

      // Strictly after both boundaries (receivedAt 15 s > 12 s, timestamp 12 s + 1 us > 12 s):
      // starts first confirmation on `new-rule`, and 16 s confirms it!
      expect(
        send(
          engine2,
          seconds: 15,
          latitude: latA,
          timestamp: activationNow.add(tick),
        ),
        isEmpty,
      );
      final confirmedNew = send(
        engine2,
        seconds: 16,
        latitude: latA,
        timestamp: sessionStart.add(const Duration(seconds: 15)),
      );
      expect(confirmedNew.map((e) => (e.ruleId, e.type)).toList(), [
        ('new-rule', GeofenceEventType.presentAtStart),
      ]);
    });

    test('blocks replay of previously accepted and future-tolerated timestamps across empty/re-added regions without poisoning on rejected future', () {
      final engine = makeEngine([makeRegion('a', latitude: latA)]);

      // Accept a valid future-tolerated observation at now = 10 s with timestamp = 14 s (+4 s <= 5 s).
      final futureToleratedTs = sessionStart.add(const Duration(seconds: 14));
      expect(
        send(
          engine,
          seconds: 10,
          latitude: latA,
          now: sessionStart.add(const Duration(seconds: 10)),
          timestamp: futureToleratedTs,
        ),
        isEmpty,
      );

      // Remove all regions at 11 s, then re-add `a` and add `b` at 12 s.
      // Global watermark (14 s) must survive becoming empty!
      engine.reconcileRegions(
        regions: const [],
        now: sessionStart.add(const Duration(seconds: 11)),
        elapsed: const Duration(seconds: 11),
      );
      engine.reconcileRegions(
        regions: [
          makeRegion('a', latitude: latA),
          makeRegion('b', latitude: latA),
        ],
        now: sessionStart.add(const Duration(seconds: 12)),
        elapsed: const Duration(seconds: 12),
      );

      // Replaying the previously accepted future-tolerated timestamp (14 s) at
      // receivedAt = 13 s (strictly > activation 12 s!) must be blocked globally!
      expect(
        send(
          engine,
          seconds: 13,
          latitude: latA,
          now: sessionStart.add(const Duration(seconds: 13)),
          timestamp: futureToleratedTs,
        ),
        isEmpty,
      );

      // Fresh rejected future timestamp (+60 s) at 15 s must NOT poison the watermark.
      expect(
        send(
          engine,
          seconds: 15,
          latitude: latA,
          timestamp: sessionStart.add(const Duration(seconds: 75)),
        ),
        isEmpty,
      );

      // Valid observations at 16 s (ts 15 s > 14 s) and 18 s (ts 17 s) confirm both.
      expect(
        send(
          engine,
          seconds: 16,
          latitude: latA,
          timestamp: sessionStart.add(const Duration(seconds: 15)),
        ),
        isEmpty,
      );
      final confirmed = send(
        engine,
        seconds: 18,
        latitude: latA,
        timestamp: sessionStart.add(const Duration(seconds: 17)),
      );
      expect(confirmed.map((e) => (e.ruleId, e.type)).toList(), [
        ('a', GeofenceEventType.presentAtStart),
        ('b', GeofenceEventType.presentAtStart),
      ]);

      // Empty engine also tracks accepted timestamps for later added regions.
      final emptyFirst = makeEngine(const []);
      expect(
        send(
          emptyFirst,
          seconds: 10,
          latitude: latA,
          now: sessionStart.add(const Duration(seconds: 10)),
          timestamp: futureToleratedTs,
        ),
        isEmpty,
      );
      emptyFirst.reconcileRegions(
        regions: [makeRegion('late', latitude: latA)],
        now: sessionStart.add(const Duration(seconds: 12)),
        elapsed: const Duration(seconds: 12),
      );
      expect(
        send(
          emptyFirst,
          seconds: 13,
          latitude: latA,
          now: sessionStart.add(const Duration(seconds: 13)),
          timestamp: futureToleratedTs,
        ),
        isEmpty,
      );
      expect(
        send(
          emptyFirst,
          seconds: 16,
          latitude: latA,
          timestamp: sessionStart.add(const Duration(seconds: 15)),
        ),
        isEmpty,
      );
      expect(emptyFirst.states, {'late': GeofenceState.unknown});
    });

    test('duplicate beyond gap expires evidence and fresh quality rejection interrupts eligible machines', () {
      final engine = makeEngine([makeRegion('a', latitude: latA)]);
      final ts10 = sessionStart.add(const Duration(seconds: 10));

      expect(send(engine, seconds: 5, latitude: latA), isEmpty);
      expect(
        send(engine, seconds: 10, latitude: latA, timestamp: ts10).length,
        1,
      );

      // Fresh quality-rejected observation interrupts active dwell on `a`
      // (confirmed at 10 s -> interrupted at 20 s -> restarted at 25 s -> dwells at 55 s).
      expect(
        send(
          engine,
          seconds: 20,
          latitude: latA,
          precision: AuthorizationPrecision.approximate,
        ),
        isEmpty,
      );
      expect(send(engine, seconds: 25, latitude: latA), isEmpty);
      expect(send(engine, seconds: 35, latitude: latA), isEmpty);
      expect(send(engine, seconds: 45, latitude: latA), isEmpty);
      final dwelled = send(engine, seconds: 55, latitude: latA);
      expect(dwelled.map((e) => (e.ruleId, e.type)).toList(), [
        ('a', GeofenceEventType.dwelled),
      ]);

      // Duplicate source timestamp arriving beyond maxObservationGap (72 - 55 = 17 s > 15 s)
      // still expires `a` to unknown without emitting an event.
      expect(
        send(engine, seconds: 72, latitude: latA, timestamp: ts10),
        isEmpty,
      );
      expect(engine.states, {'a': GeofenceState.unknown});
    });
  });

  group('atomicity, clock behavior and extreme boundaries', () {
    test('rejects duplicate IDs, negative elapsed and regressed elapsed without partial mutation or invalidation', () {
      final engine = makeEngine([makeRegion('a', latitude: latA)]);
      expect(send(engine, seconds: 5, latitude: latA), isEmpty);
      expect(send(engine, seconds: 10, latitude: latA).length, 1);

      // Duplicate proposed IDs (even alongside regressed now) throw without
      // invalidating or mutating active state.
      expect(
        () => engine.reconcileRegions(
          regions: [
            makeRegion('secret-dup', latitude: latA),
            makeRegion('secret-dup', latitude: latB),
          ],
          now: sessionStart.add(const Duration(seconds: 1)),
          elapsed: const Duration(seconds: 12),
        ),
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

      // Negative and regressed elapsed throw without mutating state.
      expect(
        () => engine.reconcileRegions(
          regions: [makeRegion('b', latitude: latB)],
          now: sessionStart.add(const Duration(seconds: 12)),
          elapsed: -tick,
        ),
        throwsA(isA<ArgumentError>().having((e) => e.name, 'name', 'elapsed')),
      );
      expect(
        () => engine.reconcileRegions(
          regions: [makeRegion('b', latitude: latB)],
          now: sessionStart.add(const Duration(seconds: 12)),
          elapsed: const Duration(seconds: 10) - tick,
        ),
        throwsA(isA<ArgumentError>().having((e) => e.name, 'name', 'elapsed')),
      );

      expect(engine.requiresNewAcquisitionPeriod, isFalse);
      expect(engine.regions.map((r) => r.ruleId).toList(), ['a']);
      expect(engine.states, {'a': GeofenceState.inside});

      // Observations older than reconciled elapsed checkpoint are rejected.
      engine.reconcileRegions(
        regions: [makeRegion('a', latitude: latA)],
        now: sessionStart.add(const Duration(seconds: 15)),
        elapsed: const Duration(seconds: 15),
      );
      expect(
        send(
          engine,
          seconds: 14,
          latitude: latFar,
          now: sessionStart.add(const Duration(seconds: 16)),
        ),
        isEmpty,
      );
      expect(engine.states, {'a': GeofenceState.inside});
    });

    test('invalidates all machines on clock regression during reconcile and never reactivates', () {
      final engine = makeEngine([
        makeRegion('a', latitude: latA),
        makeRegion('b', latitude: latB),
      ]);
      expect(send(engine, seconds: 5, latitude: latA), isEmpty);
      expect(send(engine, seconds: 10, latitude: latA).length, 1);

      // Valid request with regressed wall clock -> invalidates all, keeps
      // existing regions (does not apply proposed set), returns null.
      final result = engine.reconcileRegions(
        regions: [makeRegion('c', latitude: latC)],
        now: sessionStart.add(const Duration(seconds: 9)),
        elapsed: const Duration(seconds: 12),
      );
      expect(result, isNull);
      expect(engine.requiresNewAcquisitionPeriod, isTrue);
      expect(engine.regions.map((r) => r.ruleId).toList(), ['a', 'b']);
      expect(engine.states, {
        'a': GeofenceState.unknown,
        'b': GeofenceState.unknown,
      });

      // Further valid reconcile returns null without reactivation, while
      // invalid inputs still throw ArgumentError.
      expect(
        engine.reconcileRegions(
          regions: [makeRegion('c', latitude: latC)],
          now: sessionStart.add(const Duration(seconds: 20)),
          elapsed: const Duration(seconds: 20),
        ),
        isNull,
      );
      expect(
        () => engine.reconcileRegions(
          regions: [makeRegion('c')],
          now: sessionStart.add(const Duration(seconds: 20)),
          elapsed: -tick,
        ),
        throwsA(isA<ArgumentError>().having((e) => e.name, 'name', 'elapsed')),
      );
      expect(send(engine, seconds: 25, latitude: latA), isEmpty);
      expect(engine.states, {
        'a': GeofenceState.unknown,
        'b': GeofenceState.unknown,
      });

      // Independent replacement engine operates normally.
      final replacement = makeEngine([
        makeRegion('c', latitude: latC),
      ], startedAt: sessionStart.add(const Duration(seconds: 30)));
      expect(replacement.requiresNewAcquisitionPeriod, isFalse);
      expect(replacement.states, {'c': GeofenceState.unknown});
    });

    test('supports extreme representable DateTime boundaries during reconciliation', () {
      final minDateTime = DateTime.fromMillisecondsSinceEpoch(
        -8640000000000000,
        isUtc: true,
      );
      final maxDateTime = DateTime.fromMillisecondsSinceEpoch(
        8640000000000000,
        isUtc: true,
      );

      final minEngine = makeEngine([
        makeRegion('a', latitude: latA),
      ], startedAt: minDateTime);
      final minPlan = minEngine.reconcileRegions(
        regions: [
          makeRegion('a', latitude: latA),
          makeRegion('b', latitude: latB),
        ],
        now: minDateTime,
        elapsed: Duration.zero,
      );
      expect(minPlan?.added.map((r) => r.ruleId).toList(), ['b']);

      final maxEngine = makeEngine([
        makeRegion('a', latitude: latA),
      ], startedAt: maxDateTime.subtract(const Duration(seconds: 10)));
      final maxPlan = maxEngine.reconcileRegions(
        regions: [makeRegion('b', latitude: latA)],
        now: maxDateTime,
        elapsed: const Duration(seconds: 10),
      );
      expect(maxPlan?.added.map((r) => r.ruleId).toList(), ['b']);
      expect(maxPlan?.removed.map((r) => r.ruleId).toList(), ['a']);
    });
  });

  group('snapshots, isolation and mixed plans', () {
    test('isolates caller collections, returns immutable sorted snapshots, and preserves rule-ID event ordering', () {
      final engine = makeEngine([
        makeRegion('r-keep', latitude: latA),
        makeRegion('r-remove', latitude: latA),
        makeRegion('r-replace', latitude: latA, radiusMeters: 100),
      ]);
      expect(send(engine, seconds: 5, latitude: latA), isEmpty);
      expect(send(engine, seconds: 10, latitude: latA).length, 3);

      final regionsBefore = engine.regions;
      final statesBefore = engine.states;

      final callerList = [
        makeRegion('r-z-add', latitude: latA),
        makeRegion('r-replace', latitude: latA, radiusMeters: 200),
        makeRegion('r-keep', latitude: latA),
        makeRegion('r-a-add', latitude: latA),
      ];
      var iterations = 0;
      Iterable<GeofenceRegion> singlePass() sync* {
        iterations += 1;
        yield* callerList;
      }

      final plan = engine.reconcileRegions(
        regions: singlePass(),
        now: sessionStart.add(const Duration(seconds: 12)),
        elapsed: const Duration(seconds: 12),
      );
      expect(iterations, 1);

      // Mutating caller list after reconcile has no effect.
      callerList.clear();

      expect(plan, isNotNull);
      expect(plan!.added.map((r) => r.ruleId).toList(), ['r-a-add', 'r-z-add']);
      expect(plan.removed.map((r) => r.ruleId).toList(), ['r-remove']);
      expect(plan.replaced.map((r) => r.ruleId).toList(), ['r-replace']);
      expect(plan.unchanged.map((r) => r.ruleId).toList(), ['r-keep']);

      // Earlier snapshots remain frozen and immutable.
      expect(regionsBefore.map((r) => r.ruleId).toList(), [
        'r-keep',
        'r-remove',
        'r-replace',
      ]);
      expect(statesBefore, {
        'r-keep': GeofenceState.inside,
        'r-remove': GeofenceState.inside,
        'r-replace': GeofenceState.inside,
      });
      expect(() => regionsBefore.clear(), throwsUnsupportedError);
      expect(() => statesBefore.clear(), throwsUnsupportedError);
      expect(() => engine.regions.clear(), throwsUnsupportedError);
      expect(() => engine.states.clear(), throwsUnsupportedError);

      // Emitted event batch after reconciliation stays sorted by exact ruleId.
      expect(send(engine, seconds: 15, latitude: latA), isEmpty);
      final events = send(engine, seconds: 20, latitude: latA);
      expect(events.map((e) => (e.ruleId, e.type)).toList(), [
        ('r-a-add', GeofenceEventType.presentAtStart),
        ('r-replace', GeofenceEventType.presentAtStart),
        ('r-z-add', GeofenceEventType.presentAtStart),
      ]);
    });
  });
}
