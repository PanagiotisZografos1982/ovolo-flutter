import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:ovolo/core/models/place_rule.dart';
import 'package:ovolo/features/geofencing/domain/geofence_engine.dart';
import 'package:ovolo/features/geofencing/domain/geofence_event.dart';
import 'package:ovolo/features/geofencing/domain/geofence_policy.dart';
import 'package:ovolo/features/geofencing/domain/geofence_region.dart';
import 'package:ovolo/features/geofencing/domain/geofence_state_machine.dart';
import 'package:ovolo/features/geofencing/domain/location_observation.dart';
import 'package:ovolo/features/geofencing/synchronization/geofence_rule_binding.dart';
import 'package:ovolo/features/geofencing/synchronization/place_rules_sync_coordinator.dart';

void main() {
  const lon = 23.7300;
  const latA = 37.9800;
  const latB = 37.9850;
  const latC = 37.9900;
  const latFar = 38.0100;

  final sessionStart = DateTime.utc(2027, 1, 1, 12, 0, 0);

  PlaceRule makeRule(
    String id, {
    String placeLabel = 'Καφέ δοκιμής',
    double latitude = latA,
    double longitude = lon,
    double radiusMeters = 100,
    String? categoryId = 'coffee',
    bool isEnabled = true,
  }) => PlaceRule(
    id: id,
    placeLabel: placeLabel,
    latitude: latitude,
    longitude: longitude,
    radiusMeters: radiusMeters,
    categoryId: categoryId,
    isEnabled: isEnabled,
  );

  LocationObservation makeObservation({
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
    final callerNow = (now ?? sessionStart.add(elapsed)).toUtc();
    final sourceTime =
        timestamp ?? callerNow.subtract(const Duration(seconds: 1));
    return LocationObservation(
      latitude: latitude,
      longitude: longitude,
      accuracyMeters: accuracyMeters,
      timestamp: sourceTime,
      receivedAt: elapsed,
      precision: precision,
      isMocked: isMocked,
    );
  }

  GeofenceEventBatch? send(
    GeofenceRuleBinding binding, {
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
    final observation = makeObservation(
      seconds: seconds,
      latitude: latitude,
      longitude: longitude,
      accuracyMeters: accuracyMeters,
      receivedAt: elapsed,
      timestamp: timestamp,
      now: callerNow,
      precision: precision,
      isMocked: isMocked,
    );
    return binding.processObservation(observation: observation, now: callerNow);
  }

  GeofenceBindingSyncResult syncAt(
    GeofenceRuleBinding binding,
    int seconds, {
    DateTime? now,
    Duration? elapsed,
  }) {
    final step = elapsed ?? Duration(seconds: seconds);
    return binding.synchronize(
      now: now ?? sessionStart.add(step),
      elapsed: step,
    );
  }

  group('initial activation', () {
    test('starts without authority, suppresses pre-sync observations, and enforces strict activation boundaries', () async {
      final store = _FakeRuleStore([
        makeRule('b-active', latitude: latA),
        makeRule('a-active', latitude: latA),
        makeRule('c-disabled', latitude: latA, isEnabled: false),
      ]);
      final coordinator = store.createCoordinator();
      final binding = GeofenceRuleBinding(
        coordinator: coordinator,
        sessionStartedAt: sessionStart,
        policy: GeofencePolicy(),
      );

      expect(binding.requiresNewAcquisitionPeriod, isFalse);
      expect(binding.states, isEmpty);

      // Coordinator is idle: synchronize returns unavailable without calling repo.
      expect(syncAt(binding, 0), GeofenceBindingSyncResult.unavailable);
      expect(store.loadCount, 0);

      // Refresh coordinator, but do NOT synchronize binding yet.
      await coordinator.refresh();
      expect(coordinator.state, PlaceRulesSyncState.ready);
      expect(send(binding, seconds: 5, latitude: latA), isNull);
      expect(binding.states, isEmpty);

      // Initial synchronize activates enabled rules at (T+10s, 10s).
      expect(syncAt(binding, 10), GeofenceBindingSyncResult.ready);
      expect(binding.states, {
        'a-active': GeofenceState.unknown,
        'b-active': GeofenceState.unknown,
      });

      // Pre-activation timestamp and exact boundary equality must NOT qualify.
      expect(
        send(
          binding,
          seconds: 10,
          receivedAt: const Duration(seconds: 10),
          timestamp: sessionStart.add(const Duration(seconds: 10)),
          now: sessionStart.add(const Duration(seconds: 10)),
        ),
        isNull,
      );
      expect(
        send(
          binding,
          seconds: 12,
          timestamp: sessionStart.add(const Duration(seconds: 10)),
        ),
        isNull,
      );
      expect(binding.states, {
        'a-active': GeofenceState.unknown,
        'b-active': GeofenceState.unknown,
      });

      // Two fresh observations strictly after (T+10s, 10s) confirm presentAtStart.
      expect(send(binding, seconds: 15, latitude: latA), isNull);
      final batch = send(binding, seconds: 20, latitude: latA);
      expect(batch, isNotNull);
      expect(batch!.revision, coordinator.snapshot!.revision);
      expect(batch.events.map((e) => (e.ruleId, e.type)).toList(), [
        ('a-active', GeofenceEventType.presentAtStart),
        ('b-active', GeofenceEventType.presentAtStart),
      ]);
      expect(binding.states, {
        'a-active': GeofenceState.inside,
        'b-active': GeofenceState.inside,
      });
    });

    test(
      'supports synchronizing against an empty verified rule snapshot',
      () async {
        final store = _FakeRuleStore(const []);
        final coordinator = store.createCoordinator();
        final binding = GeofenceRuleBinding(
          coordinator: coordinator,
          sessionStartedAt: sessionStart,
          policy: GeofencePolicy(),
        );

        await coordinator.refresh();
        expect(syncAt(binding, 5), GeofenceBindingSyncResult.ready);
        expect(binding.states, isEmpty);
        expect(send(binding, seconds: 10, latitude: latA), isNull);

        // Adding a rule later and syncing activates it cleanly.
        await coordinator.insertRule(makeRule('first', latitude: latA));
        expect(syncAt(binding, 15), GeofenceBindingSyncResult.ready);
        expect(binding.states, {'first': GeofenceState.unknown});

        expect(send(binding, seconds: 20, latitude: latA), isNull);
        final batch = send(binding, seconds: 25, latitude: latA);
        expect(batch, isNotNull);
        expect(batch!.events.single.ruleId, 'first');
        expect(batch.events.single.type, GeofenceEventType.presentAtStart);
      },
    );
  });

  group('ordinary reconciliation', () {
    test('preserves state, pending confirmations, and dwell continuity on metadata-only edits while handling additions and removals without exited events', () async {
      final store = _FakeRuleStore([
        makeRule('d-remove', latitude: latA, radiusMeters: 400),
        makeRule('b-dwell', latitude: latA, radiusMeters: 400),
        makeRule('c-meta', latitude: latA, radiusMeters: 400),
        makeRule('a-pending', latitude: latA, radiusMeters: 80),
      ]);
      final coordinator = store.createCoordinator();
      final binding = GeofenceRuleBinding(
        coordinator: coordinator,
        sessionStartedAt: sessionStart,
        policy: GeofencePolicy(),
      );
      await coordinator.refresh();
      expect(syncAt(binding, 0), GeofenceBindingSyncResult.ready);

      // 37.9820 is ~222 m north of latA: inside r=400, outside r=80.
      const latMid = 37.9820;
      expect(send(binding, seconds: 5, latitude: latMid), isNull);
      final initBatch = send(binding, seconds: 10, latitude: latMid);
      expect(initBatch!.events.map((e) => (e.ruleId, e.type)).toList(), [
        ('b-dwell', GeofenceEventType.presentAtStart),
        ('c-meta', GeofenceEventType.presentAtStart),
        ('d-remove', GeofenceEventType.presentAtStart),
      ]);
      expect(binding.states['a-pending'], GeofenceState.outside);

      // Move to latA at 20 s: 1/2 pending inside for a-pending, continuing inside for r=400.
      expect(send(binding, seconds: 20, latitude: latA), isNull);

      // Metadata-only edit on c-meta, remove d-remove, add e-added (no obs skipped!).
      await coordinator.updateRule(
        makeRule(
          'c-meta',
          latitude: latA,
          radiusMeters: 400,
          placeLabel: 'Νέο όνομα',
          categoryId: null,
        ),
      );
      await coordinator.deleteRule('d-remove');
      await coordinator.insertRule(
        makeRule('e-added', latitude: latA, radiusMeters: 400),
      );

      expect(syncAt(binding, 22), GeofenceBindingSyncResult.ready);
      expect(binding.states.keys.toList(), [
        'a-pending',
        'b-dwell',
        'c-meta',
        'e-added',
      ]);
      expect(binding.states['a-pending'], GeofenceState.outside);
      expect(binding.states['b-dwell'], GeofenceState.inside);
      expect(binding.states['c-meta'], GeofenceState.inside);
      expect(binding.states['e-added'], GeofenceState.unknown);

      // Next inside fix at 25 s: a-pending completes 2/2 -> entered (pending preserved!),
      // e-added is only 1/2 -> no event yet, d-remove never emitted exited.
      final at25 = send(binding, seconds: 25, latitude: latA);
      expect(at25!.events.map((e) => (e.ruleId, e.type)).toList(), [
        ('a-pending', GeofenceEventType.entered),
      ]);

      // At 30 s: e-added completes 2/2 -> presentAtStart.
      final at30 = send(binding, seconds: 30, latitude: latA);
      expect(at30!.events.map((e) => (e.ruleId, e.type)).toList(), [
        ('e-added', GeofenceEventType.presentAtStart),
      ]);

      // Keep inside at 35 s, then at 40 s (10 s + 30 s dwell): BOTH b-dwell and
      // metadata-edited c-meta emit dwelled in deterministic rule-ID order!
      expect(send(binding, seconds: 35, latitude: latA), isNull);
      final at40 = send(binding, seconds: 40, latitude: latA);
      expect(at40!.events.map((e) => (e.ruleId, e.type)).toList(), [
        ('b-dwell', GeofenceEventType.dwelled),
        ('c-meta', GeofenceEventType.dwelled),
      ]);
    });

    test('resets only the affected rule on geometry change while preserving unaffected machines', () async {
      final store = _FakeRuleStore([
        makeRule('a-geom', latitude: latA, radiusMeters: 100),
        makeRule('b-keep', latitude: latA, radiusMeters: 100),
      ]);
      final coordinator = store.createCoordinator();
      final binding = GeofenceRuleBinding(
        coordinator: coordinator,
        sessionStartedAt: sessionStart,
        policy: GeofencePolicy(),
      );

      await coordinator.refresh();
      expect(syncAt(binding, 0), GeofenceBindingSyncResult.ready);

      // Confirm both inside at 10 s (dwell anchor = 10 s).
      expect(send(binding, seconds: 5, latitude: latA), isNull);
      expect(send(binding, seconds: 10, latitude: latA)!.events.length, 2);
      expect(send(binding, seconds: 20, latitude: latA), isNull);

      // Geometry edit on a-geom only (radius 100 -> 150).
      await coordinator.updateRule(
        makeRule('a-geom', latitude: latA, radiusMeters: 150),
      );
      expect(syncAt(binding, 22), GeofenceBindingSyncResult.ready);
      expect(binding.states, {
        'a-geom': GeofenceState.unknown,
        'b-keep': GeofenceState.inside,
      });

      expect(send(binding, seconds: 25, latitude: latA), isNull);
      final at30 = send(binding, seconds: 30, latitude: latA);
      expect(at30!.events.map((e) => (e.ruleId, e.type)).toList(), [
        ('a-geom', GeofenceEventType.presentAtStart),
      ]);

      // At 40 s: b-keep completes its original dwell, while a-geom does not yet.
      final at40 = send(binding, seconds: 40, latitude: latA);
      expect(at40!.events.map((e) => (e.ruleId, e.type)).toList(), [
        ('b-keep', GeofenceEventType.dwelled),
      ]);
    });
  });

  group('generation mismatch', () {
    test('resets affected machines on queued disable/re-enable and delete/recreate with identical final geometry while preserving unaffected rules', () async {
      final store = _FakeRuleStore([
        makeRule('keep', latitude: latA, radiusMeters: 100),
        makeRule('toggle', latitude: latA, radiusMeters: 100),
        makeRule('recreate', latitude: latA, radiusMeters: 100),
      ]);
      final coordinator = store.createCoordinator();
      final binding = GeofenceRuleBinding(
        coordinator: coordinator,
        sessionStartedAt: sessionStart,
        policy: GeofencePolicy(),
      );

      await coordinator.refresh();
      expect(syncAt(binding, 0), GeofenceBindingSyncResult.ready);

      // Confirm all three inside at 10 s (dwell anchor = 10 s).
      expect(send(binding, seconds: 5, latitude: latA), isNull);
      expect(send(binding, seconds: 10, latitude: latA)!.events.length, 3);
      expect(send(binding, seconds: 20, latitude: latA), isNull);

      // Queue disable+re-enable for toggle and delete+recreate for recreate
      // in the same event-loop turn (identical final geometries, no skipped obs).
      final ops = Future.wait([
        coordinator.updateRule(
          makeRule(
            'toggle',
            latitude: latA,
            radiusMeters: 100,
            isEnabled: false,
          ),
        ),
        coordinator.updateRule(
          makeRule(
            'toggle',
            latitude: latA,
            radiusMeters: 100,
            isEnabled: true,
          ),
        ),
        coordinator.deleteRule('recreate'),
        coordinator.insertRule(
          makeRule('recreate', latitude: latA, radiusMeters: 100),
        ),
      ]);
      await ops;

      expect(syncAt(binding, 22), GeofenceBindingSyncResult.ready);
      expect(binding.states, {
        'keep': GeofenceState.inside,
        'recreate': GeofenceState.unknown,
        'toggle': GeofenceState.unknown,
      });

      // Boundary-equality fix at 22 s cannot establish evidence for reset rules.
      expect(
        send(
          binding,
          seconds: 22,
          timestamp: sessionStart.add(const Duration(seconds: 22)),
        ),
        isNull,
      );
      expect(binding.states['toggle'], GeofenceState.unknown);
      expect(binding.states['recreate'], GeofenceState.unknown);

      // Fresh fixes confirm recreate and toggle anew, while keep completes dwell at 40 s.
      expect(send(binding, seconds: 25, latitude: latA), isNull);
      final at30 = send(binding, seconds: 30, latitude: latA);
      expect(at30!.events.map((e) => (e.ruleId, e.type)).toList(), [
        ('recreate', GeofenceEventType.presentAtStart),
        ('toggle', GeofenceEventType.presentAtStart),
      ]);

      final at40 = send(binding, seconds: 40, latitude: latA);
      expect(at40!.events.map((e) => (e.ruleId, e.type)).toList(), [
        ('keep', GeofenceEventType.dwelled),
      ]);
    });

    test('forces fresh machines after failed authoritative read recovery and after thrown write with successful verification', () async {
      final store = _FakeRuleStore([makeRule('r1', latitude: latA)]);
      var failNextLoad = false;
      var failNextUpdate = false;

      final coordinator = PlaceRulesSyncCoordinator(
        loadRules: () async {
          if (failNextLoad) {
            failNextLoad = false;
            throw StateError('read failed');
          }
          return store.snapshotRules();
        },
        insertRule: (rule) async => store.insert(rule),
        updateRule: (rule) async {
          if (failNextUpdate) {
            failNextUpdate = false;
            throw StateError('write failed');
          }
          return store.update(rule);
        },
        deleteRule: (id) async => store.delete(id),
      );
      final binding = GeofenceRuleBinding(
        coordinator: coordinator,
        sessionStartedAt: sessionStart,
        policy: GeofencePolicy(),
      );

      await coordinator.refresh();
      expect(syncAt(binding, 0), GeofenceBindingSyncResult.ready);

      // Confirm r1 inside at 10 s.
      expect(send(binding, seconds: 5, latitude: latA), isNull);
      expect(
        send(binding, seconds: 10, latitude: latA)!.events.single.type,
        GeofenceEventType.presentAtStart,
      );

      // 1. Failed read -> unavailable -> recovery allocates fresh generation -> resets r1.
      failNextLoad = true;
      await expectLater(coordinator.refresh(), throwsStateError);
      expect(syncAt(binding, 12), GeofenceBindingSyncResult.unavailable);
      expect(send(binding, seconds: 13, latitude: latA), isNull);

      await coordinator.refresh();
      expect(syncAt(binding, 15), GeofenceBindingSyncResult.ready);
      expect(binding.states, {'r1': GeofenceState.unknown});

      // Re-confirm r1 inside at 25 s.
      expect(send(binding, seconds: 20, latitude: latA), isNull);
      expect(
        send(binding, seconds: 25, latitude: latA)!.events.single.type,
        GeofenceEventType.presentAtStart,
      );

      // 2. Thrown write followed by successful readback (no skipped observations):
      // coordinator allocates conservative fresh generation -> binding resets r1.
      failNextUpdate = true;
      await expectLater(
        coordinator.updateRule(
          makeRule('r1', latitude: latA, placeLabel: 'Other'),
        ),
        throwsStateError,
      );
      expect(coordinator.state, PlaceRulesSyncState.ready);
      expect(syncAt(binding, 28), GeofenceBindingSyncResult.ready);
      expect(binding.states, {'r1': GeofenceState.unknown});
    });

    test('preserves global accepted source watermark across forced remove/re-add reconciliation', () async {
      final store = _FakeRuleStore([makeRule('only-rule', latitude: latA)]);
      final coordinator = store.createCoordinator();
      final binding = GeofenceRuleBinding(
        coordinator: coordinator,
        sessionStartedAt: sessionStart,
        policy: GeofencePolicy(),
      );

      await coordinator.refresh();
      expect(syncAt(binding, 0), GeofenceBindingSyncResult.ready);

      // Accepted observation at now = T+20s with future-tolerated timestamp = T+24s
      // advances the engine's global accepted source watermark to T+24s.
      expect(
        send(
          binding,
          seconds: 20,
          latitude: latA,
          timestamp: sessionStart.add(const Duration(seconds: 24)),
          now: sessionStart.add(const Duration(seconds: 20)),
        ),
        isNull,
      );

      // Forced generation reset removes the ONLY rule (engine becomes temporarily
      // empty) and re-adds it at activation boundary (T+21s, 21s).
      await Future.wait([
        coordinator.updateRule(
          makeRule('only-rule', latitude: latA, isEnabled: false),
        ),
        coordinator.updateRule(
          makeRule('only-rule', latitude: latA, isEnabled: true),
        ),
      ]);
      expect(syncAt(binding, 21), GeofenceBindingSyncResult.ready);
      expect(binding.states, {'only-rule': GeofenceState.unknown});

      // Observation with timestamp = T+23s is strictly after activation (T+21s)
      // and receivedAt = 22s (> 21s), but MUST still be ignored because the global
      // accepted source watermark T+24s survived forced remove/re-add!
      expect(
        send(
          binding,
          seconds: 22,
          latitude: latA,
          timestamp: sessionStart.add(const Duration(seconds: 23)),
          now: sessionStart.add(const Duration(seconds: 22)),
        ),
        isNull,
      );
      expect(
        send(
          binding,
          seconds: 24,
          latitude: latA,
          timestamp: sessionStart.add(const Duration(seconds: 24)),
          now: sessionStart.add(const Duration(seconds: 24)),
        ),
        isNull,
      );
      expect(binding.states, {'only-rule': GeofenceState.unknown});

      // Observations strictly after T+24s ARE accepted and confirm presentAtStart.
      expect(
        send(
          binding,
          seconds: 26,
          latitude: latA,
          timestamp: sessionStart.add(const Duration(seconds: 25)),
          now: sessionStart.add(const Duration(seconds: 26)),
        ),
        isNull,
      );
      final confirmed = send(
        binding,
        seconds: 30,
        latitude: latA,
        timestamp: sessionStart.add(const Duration(seconds: 29)),
        now: sessionStart.add(const Duration(seconds: 30)),
      );
      expect(confirmed, isNotNull);
      expect(confirmed!.events.single.type, GeofenceEventType.presentAtStart);
    });
  });

  group('safety gate', () {
    test('closes synchronously on write/read, suppresses batches across intermediate queued readbacks and unavailable states, blocks unapplied snapshots, and restores on sync', () async {
      final store = _FakeRuleStore([makeRule('r1', latitude: latA)]);
      final write1Gate = Completer<void>();
      final write2Gate = Completer<void>();
      final readGate = Completer<void>();
      var failNextLoad = false;
      var gateNextLoad = false;

      final coordinator = PlaceRulesSyncCoordinator(
        loadRules: () async {
          if (gateNextLoad) {
            gateNextLoad = false;
            await readGate.future;
          }
          if (failNextLoad) {
            failNextLoad = false;
            throw StateError('load failure');
          }
          return store.snapshotRules();
        },
        insertRule: (rule) async {
          if (rule.id == 'r2') await write1Gate.future;
          if (rule.id == 'r3') await write2Gate.future;
          store.insert(rule);
        },
        updateRule: (rule) async => store.update(rule),
        deleteRule: (id) async => store.delete(id),
      );
      final binding = GeofenceRuleBinding(
        coordinator: coordinator,
        sessionStartedAt: sessionStart,
        policy: GeofencePolicy(),
      );

      await coordinator.refresh();
      expect(syncAt(binding, 0), GeofenceBindingSyncResult.ready);

      // Confirm r1 inside -> valid batch.
      expect(send(binding, seconds: 5, latitude: latA), isNull);
      final initialBatch = send(binding, seconds: 10, latitude: latA);
      expect(initialBatch, isNotNull);
      expect(binding.isCurrentBatch(initialBatch!), isTrue);

      // Queue two writes: gate closes IMMEDIATELY synchronously.
      final fWrite1 = coordinator.insertRule(makeRule('r2', latitude: latB));
      expect(binding.isCurrentBatch(initialBatch), isFalse);
      final fWrite2 = coordinator.insertRule(makeRule('r3', latitude: latC));

      expect(syncAt(binding, 11), GeofenceBindingSyncResult.unavailable);
      expect(send(binding, seconds: 12, latitude: latA), isNull);

      // Complete write 1 (and its intermediate readback): gate MUST stay closed
      // while write 2 remains queued!
      write1Gate.complete();
      await fWrite1;
      expect(coordinator.state, PlaceRulesSyncState.busy);
      expect(syncAt(binding, 13), GeofenceBindingSyncResult.unavailable);
      expect(send(binding, seconds: 14, latitude: latA), isNull);

      // Complete write 2 with failing readback -> coordinator unavailable.
      failNextLoad = true;
      write2Gate.complete();
      await fWrite2;
      expect(coordinator.state, PlaceRulesSyncState.unavailable);
      expect(syncAt(binding, 15), GeofenceBindingSyncResult.unavailable);
      expect(send(binding, seconds: 16, latitude: latA), isNull);

      // Start recovery refresh (gated read): no batch while read in flight.
      gateNextLoad = true;
      final fRefresh = coordinator.refresh();
      expect(coordinator.state, PlaceRulesSyncState.busy);
      expect(send(binding, seconds: 17, latitude: latA), isNull);

      readGate.complete();
      await fRefresh;
      expect(coordinator.state, PlaceRulesSyncState.ready);

      // Newly published snapshot is NOT applied yet -> processObservation MUST NOT run.
      expect(send(binding, seconds: 18, latitude: latA), isNull);

      // Synchronize restores processing (fresh machines due to skipped obs + failure).
      expect(syncAt(binding, 20), GeofenceBindingSyncResult.ready);
      expect(send(binding, seconds: 25, latitude: latA), isNull);
      final restoredBatch = send(binding, seconds: 30, latitude: latA);
      expect(restoredBatch, isNotNull);
      expect(binding.isCurrentBatch(restoredBatch!), isTrue);
      expect(restoredBatch.events.single.ruleId, 'r1');
      expect(
        restoredBatch.events.single.type,
        GeofenceEventType.presentAtStart,
      );
    });

    test('blocks processing against a newly published unapplied snapshot after refresh', () async {
      final store = _FakeRuleStore([makeRule('r1', latitude: latA)]);
      final coordinator = store.createCoordinator();
      final binding = GeofenceRuleBinding(
        coordinator: coordinator,
        sessionStartedAt: sessionStart,
        policy: GeofencePolicy(),
      );

      await coordinator.refresh();
      expect(syncAt(binding, 0), GeofenceBindingSyncResult.ready);
      expect(send(binding, seconds: 5, latitude: latA), isNull);
      expect(send(binding, seconds: 10, latitude: latA), isNotNull);

      // Refresh publishes a brand-new snapshot instance without calling binding.synchronize.
      await coordinator.refresh();
      expect(coordinator.state, PlaceRulesSyncState.ready);

      // Must reject processing until synchronize explicitly applies the new snapshot.
      expect(send(binding, seconds: 15, latitude: latA), isNull);

      // Because the 15 s observation was skipped, synchronize performs a fresh reset.
      expect(syncAt(binding, 16), GeofenceBindingSyncResult.ready);
      expect(binding.states, {'r1': GeofenceState.unknown});
    });
  });

  group('skipped observation recovery', () {
    test('interrupts continuity when a newly ordered observation is skipped while busy, clears stale pending and dwell evidence, never replays dropped observations, and enforces new activation boundaries', () async {
      final store = _FakeRuleStore([
        makeRule('dwell-rule', latitude: latA, radiusMeters: 400),
        makeRule('pending-rule', latitude: latA, radiusMeters: 80),
      ]);
      final updateGate = Completer<void>();
      final coordinator = PlaceRulesSyncCoordinator(
        loadRules: () async => store.snapshotRules(),
        insertRule: (rule) async => store.insert(rule),
        updateRule: (rule) async {
          await updateGate.future;
          return store.update(rule);
        },
        deleteRule: (id) async => store.delete(id),
      );
      final binding = GeofenceRuleBinding(
        coordinator: coordinator,
        sessionStartedAt: sessionStart,
        policy: GeofencePolicy(),
      );

      await coordinator.refresh();
      expect(syncAt(binding, 0), GeofenceBindingSyncResult.ready);

      // Confirm dwell-rule inside and pending-rule outside at 10 s (dwell anchor = 10 s).
      const latMid = 37.9820;
      expect(send(binding, seconds: 5, latitude: latMid), isNull);
      expect(
        send(binding, seconds: 10, latitude: latMid)!.events.single.ruleId,
        'dwell-rule',
      );

      // Keep dwell-rule alive at 20 s & 30 s, and start 1/2 pending inside on pending-rule at 30 s.
      expect(send(binding, seconds: 20, latitude: latMid), isNull);
      expect(send(binding, seconds: 30, latitude: latA), isNull);

      // Start a metadata-only write (same generation!) and drop a newly ordered observation at 35 s.
      final fUpdate = coordinator.updateRule(
        makeRule(
          'dwell-rule',
          latitude: latA,
          radiusMeters: 400,
          placeLabel: 'Μετονομασία',
        ),
      );
      expect(send(binding, seconds: 35, latitude: latA), isNull);

      updateGate.complete();
      expect(await fUpdate, isTrue);

      // Synchronize at 36 s MUST conservatively reset both rules despite identical generations.
      expect(syncAt(binding, 36), GeofenceBindingSyncResult.ready);
      expect(binding.states, {
        'dwell-rule': GeofenceState.unknown,
        'pending-rule': GeofenceState.unknown,
      });

      // Boundary-equality fix at 36 s is not accepted for newly reset machines.
      expect(
        send(
          binding,
          seconds: 36,
          timestamp: sessionStart.add(const Duration(seconds: 36)),
        ),
        isNull,
      );
      expect(binding.states, {
        'dwell-rule': GeofenceState.unknown,
        'pending-rule': GeofenceState.unknown,
      });

      // Single post-reset inside fix at 40 s MUST NOT complete stale dwell (10+30=40)
      // or stale 1/2 pending entry, proving dropped 35 s fix was not replayed either!
      expect(send(binding, seconds: 40, latitude: latA), isNull);
      expect(binding.states, {
        'dwell-rule': GeofenceState.unknown,
        'pending-rule': GeofenceState.unknown,
      });

      // Second fresh post-reset inside fix at 45 s confirms fresh presentAtStart.
      final at45 = send(binding, seconds: 45, latitude: latA);
      expect(at45!.events.map((e) => (e.ruleId, e.type)).toList(), [
        ('dwell-rule', GeofenceEventType.presentAtStart),
        ('pending-rule', GeofenceEventType.presentAtStart),
      ]);
    });

    test('preserves valid unaffected evidence across a short gate closure with no skipped observations and does not fabricate interruption on duplicate receipt rejection', () async {
      final store = _FakeRuleStore([
        makeRule('dwell-rule', latitude: latA, radiusMeters: 400),
        makeRule('pending-rule', latitude: latA, radiusMeters: 80),
      ]);
      final updateGate = Completer<void>();
      final coordinator = PlaceRulesSyncCoordinator(
        loadRules: () async => store.snapshotRules(),
        insertRule: (rule) async => store.insert(rule),
        updateRule: (rule) async {
          await updateGate.future;
          return store.update(rule);
        },
        deleteRule: (id) async => store.delete(id),
      );
      final binding = GeofenceRuleBinding(
        coordinator: coordinator,
        sessionStartedAt: sessionStart,
        policy: GeofencePolicy(),
      );

      await coordinator.refresh();
      expect(syncAt(binding, 0), GeofenceBindingSyncResult.ready);

      // Confirm dwell-rule inside and pending-rule outside at 10 s.
      const latMid = 37.9820;
      expect(send(binding, seconds: 5, latitude: latMid), isNull);
      expect(send(binding, seconds: 10, latitude: latMid), isNotNull);
      // Put pending-rule at 1/2 pending inside at 15 s.
      expect(send(binding, seconds: 15, latitude: latA), isNull);

      // Open a short metadata-only write gate.
      final fUpdate = coordinator.updateRule(
        makeRule(
          'dwell-rule',
          latitude: latA,
          radiusMeters: 400,
          placeLabel: 'Μικρή αλλαγή',
        ),
      );

      // Send duplicate (15 s) and regressed (14 s) receipts while busy:
      // must be rejected BEFORE the gate without fabricating continuity interruption!
      expect(
        send(
          binding,
          seconds: 15,
          latitude: latA,
          now: sessionStart.add(const Duration(seconds: 16)),
        ),
        isNull,
      );
      expect(
        send(
          binding,
          seconds: 14,
          latitude: latA,
          now: sessionStart.add(const Duration(seconds: 17)),
        ),
        isNull,
      );

      updateGate.complete();
      expect(await fUpdate, isTrue);

      // Synchronize at 18 s preserves both pending confirmation and dwell continuity!
      expect(syncAt(binding, 18), GeofenceBindingSyncResult.ready);
      final at20 = send(binding, seconds: 20, latitude: latA);
      expect(at20!.events.map((e) => (e.ruleId, e.type)).toList(), [
        ('pending-rule', GeofenceEventType.entered),
      ]);

      expect(send(binding, seconds: 30, latitude: latA), isNull);
      final at40 = send(binding, seconds: 40, latitude: latA);
      expect(at40!.events.map((e) => (e.ruleId, e.type)).toList(), [
        ('dwell-rule', GeofenceEventType.dwelled),
      ]);
    });
  });

  group('event batches', () {
    test('returns immutable UTC event batches with authoritative revision and rejects stale, recovered, foreign, and superseded batches', () async {
      final store = _FakeRuleStore([makeRule('r1', latitude: latA)]);
      final coordinator = store.createCoordinator();
      final bindingA = GeofenceRuleBinding(
        coordinator: coordinator,
        sessionStartedAt: sessionStart,
        policy: GeofencePolicy(),
      );
      final bindingB = GeofenceRuleBinding(
        coordinator: coordinator,
        sessionStartedAt: sessionStart,
        policy: GeofencePolicy(),
      );

      await coordinator.refresh();
      expect(syncAt(bindingA, 0), GeofenceBindingSyncResult.ready);
      expect(syncAt(bindingB, 0), GeofenceBindingSyncResult.ready);

      // Pass a non-UTC local DateTime to verify occurredAt is normalized to UTC.
      final localNow10 = sessionStart
          .add(const Duration(seconds: 10))
          .toLocal();
      expect(send(bindingA, seconds: 5, latitude: latA), isNull);
      final batchA1 = send(
        bindingA,
        seconds: 10,
        latitude: latA,
        now: localNow10,
      );
      expect(batchA1, isNotNull);
      expect(batchA1!.revision, coordinator.snapshot!.revision);
      expect(batchA1.events.single.ruleId, 'r1');
      expect(batchA1.events.single.type, GeofenceEventType.presentAtStart);
      expect(batchA1.events.single.occurredAt.isUtc, isTrue);
      expect(
        batchA1.events.single.occurredAt,
        sessionStart.add(const Duration(seconds: 10)),
      );
      expect(() => batchA1.events.clear(), throwsUnsupportedError);
      expect(bindingA.isCurrentBatch(batchA1), isTrue);

      // Foreign binding with the EXACT same coordinator, snapshot, and revision is rejected.
      expect(send(bindingB, seconds: 5, latitude: latA), isNull);
      final batchB1 = send(bindingB, seconds: 10, latitude: latA);
      expect(batchB1, isNotNull);
      expect(batchB1!.revision, batchA1.revision);
      expect(bindingA.isCurrentBatch(batchB1), isFalse);
      expect(bindingB.isCurrentBatch(batchA1), isFalse);
      expect(bindingB.isCurrentBatch(batchB1), isTrue);

      // Subsequent observation returning null supersedes previous batch.
      expect(send(bindingB, seconds: 15, latitude: latA), isNull);
      expect(bindingB.isCurrentBatch(batchB1), isFalse);

      // expireEvidence supersedes current batch.
      expect(bindingA.isCurrentBatch(batchA1), isTrue);
      bindingA.expireEvidence(elapsed: const Duration(seconds: 12));
      expect(bindingA.isCurrentBatch(batchA1), isFalse);

      // Produce exited event batch, then verify synchronize supersedes it.
      expect(send(bindingA, seconds: 15, latitude: latFar), isNull);
      final exitBatch = send(bindingA, seconds: 20, latitude: latFar);
      expect(exitBatch!.events.single.type, GeofenceEventType.exited);
      expect(bindingA.isCurrentBatch(exitBatch), isTrue);
      expect(syncAt(bindingA, 21), GeofenceBindingSyncResult.ready);
      expect(bindingA.isCurrentBatch(exitBatch), isFalse);

      // Produce entered event batch, then request a coordinator operation:
      // batch becomes invalid IMMEDIATELY and stays invalid even after recovery & sync!
      expect(send(bindingA, seconds: 25, latitude: latA), isNull);
      final enterBatch = send(bindingA, seconds: 30, latitude: latA);
      expect(enterBatch!.events.single.type, GeofenceEventType.entered);
      expect(bindingA.isCurrentBatch(enterBatch), isTrue);

      final fRefresh = coordinator.refresh();
      expect(bindingA.isCurrentBatch(enterBatch), isFalse);
      await fRefresh;
      expect(bindingA.isCurrentBatch(enterBatch), isFalse);
      expect(syncAt(bindingA, 32), GeofenceBindingSyncResult.ready);
      expect(bindingA.isCurrentBatch(enterBatch), isFalse);
    });
  });

  group('timing, invalidation, ownership and privacy', () {
    test('enforces receipt/elapsed watermarks, exact checkpoint equality, wall-clock precedence across unavailable and dropped paths, and extreme DateTime boundaries', () async {
      final store = _FakeRuleStore([makeRule('r1', latitude: latA)]);
      final coordinator = store.createCoordinator();
      final binding = GeofenceRuleBinding(
        coordinator: coordinator,
        sessionStartedAt: sessionStart,
        policy: GeofencePolicy(),
      );

      await coordinator.refresh();
      expect(syncAt(binding, 0), GeofenceBindingSyncResult.ready);
      expect(send(binding, seconds: 5, latitude: latA), isNull);
      final validBatch = send(binding, seconds: 10, latitude: latA);
      expect(validBatch, isNotNull);
      expect(binding.isCurrentBatch(validBatch!), isTrue);

      // Negative and regressed elapsed throw sanitized ArgumentError WITHOUT mutating state or batch validity.
      for (final badElapsed in [
        const Duration(milliseconds: -1),
        const Duration(seconds: 9),
      ]) {
        expect(
          () => binding.synchronize(
            now: sessionStart.add(const Duration(seconds: 11)),
            elapsed: badElapsed,
          ),
          throwsA(
            isA<ArgumentError>()
                .having((e) => e.name, 'name', 'elapsed')
                .having((e) => e.toString(), 'str', isNot(contains('37.98'))),
          ),
        );
        expect(
          () => binding.expireEvidence(elapsed: badElapsed),
          throwsA(
            isA<ArgumentError>().having((e) => e.name, 'name', 'elapsed'),
          ),
        );
      }
      expect(binding.isCurrentBatch(validBatch), isTrue);
      expect(binding.states, {'r1': GeofenceState.inside});

      // Advance elapsed checkpoint to 15 s via synchronize (same snapshot, unchanged r1).
      expect(syncAt(binding, 15), GeofenceBindingSyncResult.ready);
      // Observation older than elapsed checkpoint (14 s < 15 s) is ignored.
      expect(
        send(
          binding,
          seconds: 14,
          latitude: latFar,
          now: sessionStart.add(const Duration(seconds: 16)),
        ),
        isNull,
      );
      // Exact elapsed-checkpoint equality (15 s == 15 s) IS accepted for unchanged r1
      // (1/2 pending exit), proving it is NOT treated as a duplicate receipt!
      expect(
        send(
          binding,
          seconds: 15,
          latitude: latFar,
          now: sessionStart.add(const Duration(seconds: 16)),
        ),
        isNull,
      );
      final exitedAt20 = send(binding, seconds: 20, latitude: latFar);
      expect(exitedAt20!.events.single.type, GeofenceEventType.exited);

      // Dropped observation while gate closed MUST record its receipt watermark
      // so replaying the exact same receivedAt after syncing at that elapsed fails!
      final refreshFuture = coordinator.refresh();
      expect(send(binding, seconds: 25, latitude: latA), isNull);
      await refreshFuture;
      expect(syncAt(binding, 25), GeofenceBindingSyncResult.ready);
      // Replaying receivedAt = 25 s is rejected (duplicate receipt) and does not break state.
      expect(send(binding, seconds: 25, latitude: latA), isNull);

      // Wall-clock regression takes precedence over duplicate receipt rejection!
      expect(
        send(
          binding,
          seconds: 25,
          latitude: latA,
          now: sessionStart.add(const Duration(seconds: 24)),
        ),
        isNull,
      );
      expect(binding.requiresNewAcquisitionPeriod, isTrue);

      // Wall-clock regression while authority is unavailable invalidates immediately.
      final storeUnavailable = _FakeRuleStore([makeRule('r1', latitude: latA)]);
      final coordIdle = storeUnavailable.createCoordinator();
      final bindingUnavailable = GeofenceRuleBinding(
        coordinator: coordIdle,
        sessionStartedAt: sessionStart,
        policy: GeofencePolicy(),
      );
      expect(
        syncAt(bindingUnavailable, 5),
        GeofenceBindingSyncResult.unavailable,
      );
      expect(
        bindingUnavailable.synchronize(
          now: sessionStart.add(const Duration(seconds: 4)),
          elapsed: const Duration(seconds: 6),
        ),
        GeofenceBindingSyncResult.invalidated,
      );
      expect(bindingUnavailable.requiresNewAcquisitionPeriod, isTrue);

      // Wall-clock regression after a dropped observation invalidates immediately.
      final bindingDropped = GeofenceRuleBinding(
        coordinator: coordinator,
        sessionStartedAt: sessionStart,
        policy: GeofencePolicy(),
      );
      // Dropped observation at T+10s while unapplied advances binding's _lastCallerNow.
      expect(send(bindingDropped, seconds: 10, latitude: latA), isNull);
      expect(
        bindingDropped.synchronize(
          now: sessionStart.add(const Duration(seconds: 9)),
          elapsed: const Duration(seconds: 11),
        ),
        GeofenceBindingSyncResult.invalidated,
      );
      expect(bindingDropped.requiresNewAcquisitionPeriod, isTrue);

      // Extreme representable DateTime boundaries (min and max UTC) work without overflow.
      final minTime = DateTime.fromMillisecondsSinceEpoch(
        -8640000000000000,
        isUtc: true,
      );
      final minBinding = GeofenceRuleBinding(
        coordinator: coordinator,
        sessionStartedAt: minTime,
        policy: GeofencePolicy(),
      );
      expect(
        minBinding.synchronize(now: minTime, elapsed: Duration.zero),
        GeofenceBindingSyncResult.ready,
      );
      expect(
        minBinding.processObservation(
          observation: LocationObservation(
            latitude: latA,
            longitude: lon,
            accuracyMeters: 10,
            timestamp: minTime.add(const Duration(seconds: 1)),
            receivedAt: const Duration(seconds: 5),
            precision: AuthorizationPrecision.precise,
            isMocked: false,
          ),
          now: minTime.add(const Duration(seconds: 5)),
        ),
        isNull,
      );

      final maxTime = DateTime.fromMillisecondsSinceEpoch(
        8640000000000000,
        isUtc: true,
      );
      final nearMaxStart = maxTime.subtract(const Duration(seconds: 30));
      final maxBinding = GeofenceRuleBinding(
        coordinator: coordinator,
        sessionStartedAt: nearMaxStart,
        policy: GeofencePolicy(),
      );
      expect(
        maxBinding.synchronize(now: nearMaxStart, elapsed: Duration.zero),
        GeofenceBindingSyncResult.ready,
      );
      expect(
        maxBinding.processObservation(
          observation: LocationObservation(
            latitude: latA,
            longitude: lon,
            accuracyMeters: 10,
            timestamp: maxTime.subtract(const Duration(seconds: 10)),
            receivedAt: const Duration(seconds: 20),
            precision: AuthorizationPrecision.precise,
            isMocked: false,
          ),
          now: maxTime,
        ),
        isNull,
      );
      expect(maxBinding.requiresNewAcquisitionPeriod, isFalse);
    });

    test('supports explicit engine invalidation, permanent binding invalidation without closing coordinator, independent replacement binding, and coordinator closure invalidation', () async {
      // 1. Direct GeofenceEngine.invalidateAcquisitionPeriod() verification.
      final engine = GeofenceEngine(
        regions: [
          GeofenceRegion(
            ruleId: 'r1',
            latitude: latA,
            longitude: lon,
            radiusMeters: 100,
          ),
        ],
        sessionStartedAt: sessionStart,
        policy: GeofencePolicy(),
      );
      engine.processObservation(
        observation: makeObservation(seconds: 5),
        now: sessionStart.add(const Duration(seconds: 5)),
      );
      final confirmed = engine.processObservation(
        observation: makeObservation(seconds: 10),
        now: sessionStart.add(const Duration(seconds: 10)),
      );
      expect(confirmed.single.type, GeofenceEventType.presentAtStart);
      expect(engine.states, {'r1': GeofenceState.inside});
      expect(engine.requiresNewAcquisitionPeriod, isFalse);

      engine.invalidateAcquisitionPeriod();
      engine.invalidateAcquisitionPeriod(); // idempotent
      expect(engine.requiresNewAcquisitionPeriod, isTrue);
      expect(engine.states, {'r1': GeofenceState.unknown});
      expect(
        engine.processObservation(
          observation: makeObservation(seconds: 15),
          now: sessionStart.add(const Duration(seconds: 15)),
        ),
        isEmpty,
      );
      expect(
        engine.reconcileRegions(
          regions: const [],
          now: sessionStart.add(const Duration(seconds: 16)),
          elapsed: const Duration(seconds: 16),
        ),
        isNull,
      );

      // 2. Explicit binding invalidation does NOT close coordinator, never reactivates,
      //    and allows a fresh independent replacement binding to start a new period.
      final store = _FakeRuleStore([makeRule('r1', latitude: latA)]);
      final coordinator = store.createCoordinator();
      await coordinator.refresh();

      final binding1 = GeofenceRuleBinding(
        coordinator: coordinator,
        sessionStartedAt: sessionStart,
        policy: GeofencePolicy(),
      );
      expect(syncAt(binding1, 0), GeofenceBindingSyncResult.ready);
      expect(send(binding1, seconds: 5, latitude: latA), isNull);
      final b1Batch = send(binding1, seconds: 10, latitude: latA);
      expect(binding1.isCurrentBatch(b1Batch!), isTrue);

      binding1.invalidateAcquisitionPeriod();
      binding1.invalidateAcquisitionPeriod(); // idempotent
      expect(binding1.requiresNewAcquisitionPeriod, isTrue);
      expect(binding1.states, {'r1': GeofenceState.unknown});
      expect(binding1.isCurrentBatch(b1Batch), isFalse);
      expect(syncAt(binding1, 12), GeofenceBindingSyncResult.invalidated);
      expect(send(binding1, seconds: 15, latitude: latA), isNull);

      // Coordinator remains open and ready for a replacement binding!
      expect(coordinator.state, PlaceRulesSyncState.ready);
      final replacement = GeofenceRuleBinding(
        coordinator: coordinator,
        sessionStartedAt: sessionStart.add(const Duration(seconds: 20)),
        policy: GeofencePolicy(),
      );
      expect(
        replacement.synchronize(
          now: sessionStart.add(const Duration(seconds: 20)),
          elapsed: Duration.zero,
        ),
        GeofenceBindingSyncResult.ready,
      );
      expect(
        replacement.processObservation(
          observation: LocationObservation(
            latitude: latA,
            longitude: lon,
            accuracyMeters: 10,
            timestamp: sessionStart.add(const Duration(seconds: 24)),
            receivedAt: const Duration(seconds: 5),
            precision: AuthorizationPrecision.precise,
            isMocked: false,
          ),
          now: sessionStart.add(const Duration(seconds: 25)),
        ),
        isNull,
      );
      final repBatch = replacement.processObservation(
        observation: LocationObservation(
          latitude: latA,
          longitude: lon,
          accuracyMeters: 10,
          timestamp: sessionStart.add(const Duration(seconds: 29)),
          receivedAt: const Duration(seconds: 10),
          precision: AuthorizationPrecision.precise,
          isMocked: false,
        ),
        now: sessionStart.add(const Duration(seconds: 30)),
      );
      expect(repBatch, isNotNull);
      expect(replacement.isCurrentBatch(repBatch!), isTrue);

      // 3. Closing coordinator invalidates active bindings and prevents further batches.
      await coordinator.close();
      expect(replacement.isCurrentBatch(repBatch), isFalse);
      expect(
        replacement.processObservation(
          observation: LocationObservation(
            latitude: latA,
            longitude: lon,
            accuracyMeters: 10,
            timestamp: sessionStart.add(const Duration(seconds: 34)),
            receivedAt: const Duration(seconds: 15),
            precision: AuthorizationPrecision.precise,
            isMocked: false,
          ),
          now: sessionStart.add(const Duration(seconds: 35)),
        ),
        isNull,
      );
      expect(replacement.requiresNewAcquisitionPeriod, isTrue);

      // Closing also invalidates on synchronize and expireEvidence.
      final bindingClosedSync = GeofenceRuleBinding(
        coordinator: coordinator,
        sessionStartedAt: sessionStart,
        policy: GeofencePolicy(),
      );
      expect(
        syncAt(bindingClosedSync, 0),
        GeofenceBindingSyncResult.invalidated,
      );
      expect(bindingClosedSync.requiresNewAcquisitionPeriod, isTrue);

      final bindingClosedExpire = GeofenceRuleBinding(
        coordinator: coordinator,
        sessionStartedAt: sessionStart,
        policy: GeofencePolicy(),
      );
      bindingClosedExpire.expireEvidence(elapsed: const Duration(seconds: 1));
      expect(bindingClosedExpire.requiresNewAcquisitionPeriod, isTrue);
    });

    test('enforces ownership isolation, immutable state snapshots, zero repository calls, and privacy-safe diagnostics', () async {
      final store = _FakeRuleStore([
        makeRule(
          'secret-rule-id',
          placeLabel: 'Μυστικό Σπίτι',
          latitude: 37.123456,
          longitude: 23.654321,
        ),
      ]);
      final coordinator = store.createCoordinator();
      await coordinator.refresh();
      final loadsAfterRefresh = store.loadCount;

      final binding = GeofenceRuleBinding(
        coordinator: coordinator,
        sessionStartedAt: sessionStart,
        policy: GeofencePolicy(),
      );

      expect(syncAt(binding, 0), GeofenceBindingSyncResult.ready);
      expect(
        send(binding, seconds: 5, latitude: 37.123456, longitude: 23.654321),
        isNull,
      );
      final batch = send(
        binding,
        seconds: 10,
        latitude: 37.123456,
        longitude: 23.654321,
      );
      expect(batch, isNotNull);
      expect(binding.isCurrentBatch(batch!), isTrue);

      // Immutable defensive states snapshot.
      final statesSnapshot = binding.states;
      expect(
        () => statesSnapshot['other'] = GeofenceState.inside,
        throwsUnsupportedError,
      );

      // Binding operations never initiate repository reads or writes.
      binding.expireEvidence(elapsed: const Duration(seconds: 12));
      binding.invalidateAcquisitionPeriod();
      expect(store.loadCount, loadsAfterRefresh);
      expect(store.writeCount, 0);

      // Diagnostics do not disclose coordinates, timestamps, or labels.
      for (final text in [binding.toString(), batch.toString()]) {
        expect(text, isNot(contains('37.123456')));
        expect(text, isNot(contains('23.654321')));
        expect(text, isNot(contains('Μυστικό Σπίτι')));
        expect(text, isNot(contains('2027-01-01')));
      }
    });
  });
}

final class _FakeRuleStore {
  _FakeRuleStore(Iterable<PlaceRule> initial) : _rules = List.of(initial);

  final List<PlaceRule> _rules;
  int loadCount = 0;
  int writeCount = 0;

  List<PlaceRule> snapshotRules() {
    loadCount += 1;
    return List<PlaceRule>.of(_rules);
  }

  void insert(PlaceRule rule) {
    writeCount += 1;
    if (_rules.any((r) => r.id == rule.id)) {
      throw StateError('duplicate id');
    }
    _rules.add(rule);
  }

  bool update(PlaceRule rule) {
    writeCount += 1;
    final index = _rules.indexWhere((r) => r.id == rule.id);
    if (index == -1) return false;
    _rules[index] = rule;
    return true;
  }

  bool delete(String id) {
    writeCount += 1;
    final index = _rules.indexWhere((r) => r.id == id);
    if (index == -1) return false;
    _rules.removeAt(index);
    return true;
  }

  PlaceRulesSyncCoordinator createCoordinator() => PlaceRulesSyncCoordinator(
    loadRules: () async => snapshotRules(),
    insertRule: (rule) async => insert(rule),
    updateRule: (rule) async => update(rule),
    deleteRule: (id) async => delete(id),
  );
}
