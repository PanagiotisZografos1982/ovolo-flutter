import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ovolo/core/app/app_dependencies.dart';
import 'package:ovolo/core/database/place_rule_mapper.dart';
import 'package:ovolo/core/database/place_rule_repository.dart';
import 'package:ovolo/core/models/place_rule.dart';
import 'package:ovolo/features/geofencing/domain/geofence_event.dart';
import 'package:ovolo/features/geofencing/domain/geofence_policy.dart';
import 'package:ovolo/features/geofencing/domain/geofence_state_machine.dart';
import 'package:ovolo/features/geofencing/domain/location_observation.dart';
import 'package:ovolo/features/geofencing/synchronization/geofence_rule_binding.dart';
import 'package:ovolo/features/geofencing/synchronization/place_rules_sync_coordinator.dart';
import 'package:ovolo/features/place_rules/place_rules_controller.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// End-to-end integration tests for the A6 synchronization stack against real
/// temporary SQLite databases using production schema, [AppDependencies],
/// [PlaceRuleRepository], [PlaceRulesController], [PlaceRulesSyncCoordinator],
/// [GeofenceRuleBinding], and [GeofenceEngine].
///
/// Location observations are deterministic synthetic inputs; fault-injection
/// and callback-gating tests wrap actual repository operations explicitly.
void main() {
  sqfliteFfiInit();

  const lon = 23.7300;
  const latA = 37.9800;
  const latMid = 37.9820; // ~222 m north of latA: inside r=400, outside r=80.
  const latFar = 38.0100;

  final sessionStart = DateTime.utc(2027, 1, 1, 12, 0, 0);

  late Directory tempDir;
  late String dbPath;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp(
      'ovolo_geofence_sqlite_integration_',
    );
    // Registered first so LIFO teardown deletes the directory last, after all
    // bindings, controllers, gates, coordinators, and databases are closed.
    addTearDown(() async {
      if (tempDir.existsSync()) {
        await tempDir.delete(recursive: true);
      }
    });
    dbPath = p.join(tempDir.path, 'ovolo.db');
  });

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

  List<Map<String, Object?>> asMaps(Iterable<PlaceRule> rules) =>
      rules.map(PlaceRuleMapper.toMap).toList();

  GeofenceEventBatch? send(
    GeofenceRuleBinding binding, {
    required int seconds,
    double latitude = latA,
    double longitude = lon,
    double? accuracyMeters = 10,
    Duration? receivedAt,
    DateTime? timestamp,
    DateTime? now,
    DateTime? origin,
  }) {
    final base = origin ?? sessionStart;
    final elapsed = receivedAt ?? Duration(seconds: seconds);
    final callerNow = now ?? base.add(elapsed);
    final sourceTime =
        timestamp ?? callerNow.toUtc().subtract(const Duration(seconds: 1));
    return binding.processObservation(
      observation: LocationObservation(
        latitude: latitude,
        longitude: longitude,
        accuracyMeters: accuracyMeters,
        timestamp: sourceTime,
        receivedAt: elapsed,
        precision: AuthorizationPrecision.precise,
        isMocked: false,
      ),
      now: callerNow,
    );
  }

  GeofenceBindingSyncResult syncAt(
    GeofenceRuleBinding binding,
    int seconds, {
    DateTime? now,
    Duration? elapsed,
    DateTime? origin,
  }) {
    final base = origin ?? sessionStart;
    final step = elapsed ?? Duration(seconds: seconds);
    return binding.synchronize(now: now ?? base.add(step), elapsed: step);
  }

  /// Opens a real [AppDependencies] against [dbPath] and registers strict LIFO
  /// teardown:
  /// 1. Invalidate binding(s)
  /// 2. Dispose controller(s)
  /// 3. Release any pending test gates
  /// 4. Close coordinator
  /// 5. Close AppDependencies
  Future<_IntegrationHarness> openHarness({
    PlaceRulesSyncCoordinator Function(PlaceRuleRepository repository)?
    buildCoordinator,
    List<Completer<void>> gates = const [],
    DateTime? startedAt,
    GeofencePolicy? policy,
    int controllerCount = 1,
  }) async {
    final dependencies = await AppDependencies.open(
      factory: databaseFactoryFfi,
      path: dbPath,
    );
    addTearDown(dependencies.close);

    final coordinator = buildCoordinator != null
        ? buildCoordinator(dependencies.placeRules)
        : PlaceRulesSyncCoordinator.fromRepository(dependencies.placeRules);
    addTearDown(coordinator.close);

    if (gates.isNotEmpty) {
      addTearDown(() {
        for (final gate in gates) {
          if (!gate.isCompleted) {
            gate.complete();
          }
        }
      });
    }

    final controllers = <PlaceRulesController>[];
    final disposedFlags = <bool>[];
    for (var i = 0; i < controllerCount; i++) {
      final controller = PlaceRulesController(
        loadRules: coordinator.refresh,
        insertRule: coordinator.insertRule,
        updateRule: coordinator.updateRule,
        deleteRule: coordinator.deleteRule,
      );
      controllers.add(controller);
      disposedFlags.add(false);
      final index = i;
      addTearDown(() {
        if (!disposedFlags[index]) {
          disposedFlags[index] = true;
          controller.dispose();
        }
      });
    }

    final binding = GeofenceRuleBinding(
      coordinator: coordinator,
      sessionStartedAt: startedAt ?? sessionStart,
      policy: policy ?? GeofencePolicy(),
    );
    addTearDown(binding.invalidateAcquisitionPeriod);

    return _IntegrationHarness(
      dependencies: dependencies,
      coordinator: coordinator,
      controllers: controllers,
      disposedFlags: disposedFlags,
      binding: binding,
    );
  }

  test('A: initializes empty SQLite database and runs real CRUD through coordinated controller and binding', () async {
    final harness = await openHarness();
    expect(File(dbPath).existsSync(), isTrue);
    expect(harness.coordinator.state, PlaceRulesSyncState.idle);

    await harness.controller.load();
    expect(harness.coordinator.state, PlaceRulesSyncState.ready);
    expect(harness.coordinator.snapshot!.rules, isEmpty);
    expect(harness.coordinator.snapshot!.regions, isEmpty);
    expect(syncAt(harness.binding, 0), GeofenceBindingSyncResult.ready);
    expect(harness.binding.states, isEmpty);

    // Create an enabled rule through the real A5 controller.
    final cafe = makeRule(
      'cafe-1',
      placeLabel: 'Κεντρικό Καφέ',
      latitude: latA,
      longitude: lon,
      radiusMeters: 100,
      categoryId: 'coffee',
      isEnabled: true,
    );
    expect(
      await harness.controller.createRule(cafe),
      PlaceRuleMutationResult.applied,
    );

    // Assert actual persisted row in SQLite.
    final persisted = (await harness.repository.getById('cafe-1'))!;
    expect(PlaceRuleMapper.toMap(persisted), PlaceRuleMapper.toMap(cafe));

    // Apply verified snapshot: rule starts unknown and requires fresh post-sync fixes.
    expect(syncAt(harness.binding, 5), GeofenceBindingSyncResult.ready);
    expect(harness.binding.states, {'cafe-1': GeofenceState.unknown});

    expect(
      send(
        harness.binding,
        seconds: 5,
        timestamp: sessionStart.add(const Duration(seconds: 5)),
      ),
      isNull,
    );
    expect(harness.binding.states, {'cafe-1': GeofenceState.unknown});

    expect(send(harness.binding, seconds: 10), isNull);
    final presenceBatch = send(harness.binding, seconds: 15);
    expect(presenceBatch, isNotNull);
    expect(harness.binding.isCurrentBatch(presenceBatch!), isTrue);
    expect(presenceBatch.events.single.ruleId, 'cafe-1');
    expect(presenceBatch.events.single.type, GeofenceEventType.presentAtStart);
    expect(harness.binding.states, {'cafe-1': GeofenceState.inside});

    // Disable through real controller: stays in snapshot.rules, excluded from regions,
    // and reconciliation emits no fabricated exited event.
    expect(
      await harness.controller.setRuleEnabled('cafe-1', false),
      PlaceRuleMutationResult.applied,
    );
    expect((await harness.repository.getById('cafe-1'))!.isEnabled, isFalse);
    expect(harness.coordinator.snapshot!.rules.map((r) => r.id).toList(), [
      'cafe-1',
    ]);
    expect(harness.coordinator.snapshot!.regions, isEmpty);
    expect(harness.coordinator.snapshot!.regionGenerations, isEmpty);
    expect(harness.binding.isCurrentBatch(presenceBatch), isFalse);

    expect(syncAt(harness.binding, 18), GeofenceBindingSyncResult.ready);
    expect(harness.binding.states, isEmpty);
    expect(send(harness.binding, seconds: 20), isNull);

    // Delete through real controller.
    expect(
      await harness.controller.deleteRule('cafe-1'),
      PlaceRuleMutationResult.applied,
    );
    expect(await harness.repository.getById('cafe-1'), isNull);
    expect(harness.coordinator.snapshot!.rules, isEmpty);
    expect(syncAt(harness.binding, 22), GeofenceBindingSyncResult.ready);
    expect(harness.binding.states, isEmpty);
  });

  test('B: preserves state and dwell on SQLite metadata edits while resetting changed geometry', () async {
    final harness = await openHarness();
    await harness.controller.load();

    final pendingRule = makeRule(
      'a-pending',
      placeLabel: 'Μικρή Ζώνη',
      latitude: latA,
      radiusMeters: 80,
    );
    final metaRule = makeRule(
      'b-meta',
      placeLabel: 'Παλιό Όνομα',
      latitude: latA,
      radiusMeters: 400,
      categoryId: 'coffee',
    );
    final geomRule = makeRule(
      'c-geom',
      placeLabel: 'Αλλαγή Ακτίνας',
      latitude: latA,
      radiusMeters: 400,
    );

    for (final rule in [pendingRule, metaRule, geomRule]) {
      expect(
        await harness.controller.createRule(rule),
        PlaceRuleMutationResult.applied,
      );
    }

    final initialGenerations = harness.coordinator.snapshot!.regionGenerations;
    expect(syncAt(harness.binding, 0), GeofenceBindingSyncResult.ready);

    // Confirm b-meta & c-geom inside and a-pending outside at 10 s (dwell anchor = 10 s).
    expect(send(harness.binding, seconds: 5, latitude: latMid), isNull);
    final startBatch = send(harness.binding, seconds: 10, latitude: latMid);
    expect(startBatch!.events.map((e) => (e.ruleId, e.type)).toList(), [
      ('b-meta', GeofenceEventType.presentAtStart),
      ('c-geom', GeofenceEventType.presentAtStart),
    ]);
    expect(harness.binding.states['a-pending'], GeofenceState.outside);

    // At 20 s inside latA: 1/2 pending entry for a-pending, continuing inside for b-meta & c-geom.
    expect(send(harness.binding, seconds: 20, latitude: latA), isNull);

    // Persist rename + category clearing on b-meta, and radius change on c-geom.
    expect(
      await harness.controller.updateRule(
        metaRule.copyWith(placeLabel: 'Νέο Όνομα', categoryId: () => null),
      ),
      PlaceRuleMutationResult.applied,
    );
    expect(
      await harness.controller.updateRule(geomRule.copyWith(radiusMeters: 450)),
      PlaceRuleMutationResult.applied,
    );

    // Verify persisted SQLite fields.
    final persistedMeta = (await harness.repository.getById('b-meta'))!;
    expect(persistedMeta.placeLabel, 'Νέο Όνομα');
    expect(persistedMeta.categoryId, isNull);
    expect((await harness.repository.getById('c-geom'))!.radiusMeters, 450);

    // Verify continuity generations: preserved for metadata edit, fresh for geometry change.
    final nextGenerations = harness.coordinator.snapshot!.regionGenerations;
    expect(nextGenerations['a-pending'], initialGenerations['a-pending']);
    expect(nextGenerations['b-meta'], initialGenerations['b-meta']);
    expect(
      nextGenerations['c-geom']!,
      greaterThan(initialGenerations['c-geom']!),
    );

    // Reconcile without skipped observations: a-pending and b-meta preserve evidence,
    // c-geom resets to unknown.
    expect(syncAt(harness.binding, 22), GeofenceBindingSyncResult.ready);
    expect(harness.binding.states, {
      'a-pending': GeofenceState.outside,
      'b-meta': GeofenceState.inside,
      'c-geom': GeofenceState.unknown,
    });

    final at25 = send(harness.binding, seconds: 25, latitude: latA);
    expect(at25!.events.map((e) => (e.ruleId, e.type)).toList(), [
      ('a-pending', GeofenceEventType.entered),
    ]);

    final at30 = send(harness.binding, seconds: 30, latitude: latA);
    expect(at30!.events.map((e) => (e.ruleId, e.type)).toList(), [
      ('c-geom', GeofenceEventType.presentAtStart),
    ]);

    expect(send(harness.binding, seconds: 35, latitude: latA), isNull);
    final at40 = send(harness.binding, seconds: 40, latitude: latA);
    expect(at40!.events.map((e) => (e.ruleId, e.type)).toList(), [
      ('b-meta', GeofenceEventType.dwelled),
    ]);
  });

  test('C: executes complete real-rule visit lifecycle outside -> entered -> dwelled -> exited', () async {
    final harness = await openHarness();
    await harness.controller.load();
    expect(
      await harness.controller.createRule(
        makeRule('visit-cafe', latitude: latA, radiusMeters: 100),
      ),
      PlaceRuleMutationResult.applied,
    );

    final expectedRevision = harness.coordinator.snapshot!.revision;
    expect(syncAt(harness.binding, 0), GeofenceBindingSyncResult.ready);

    // Outside baseline.
    expect(send(harness.binding, seconds: 5, latitude: latFar), isNull);
    expect(send(harness.binding, seconds: 10, latitude: latFar), isNull);
    expect(harness.binding.states, {'visit-cafe': GeofenceState.outside});

    // Entered at 20 s (pass local DateTime to verify UTC normalization).
    expect(send(harness.binding, seconds: 15, latitude: latA), isNull);
    final entered = send(
      harness.binding,
      seconds: 20,
      latitude: latA,
      now: sessionStart.add(const Duration(seconds: 20)).toLocal(),
    );
    expect(entered, isNotNull);
    expect(harness.binding.isCurrentBatch(entered!), isTrue);
    expect(entered.revision, expectedRevision);
    expect(entered.events.single.ruleId, 'visit-cafe');
    expect(entered.events.single.type, GeofenceEventType.entered);
    expect(entered.events.single.occurredAt.isUtc, isTrue);
    expect(
      entered.events.single.occurredAt,
      sessionStart.add(const Duration(seconds: 20)),
    );

    // Dwelled at 50 s (20 s + 30 s default dwellDuration).
    expect(send(harness.binding, seconds: 30, latitude: latA), isNull);
    expect(harness.binding.isCurrentBatch(entered), isFalse);
    expect(send(harness.binding, seconds: 40, latitude: latA), isNull);
    final dwelled = send(harness.binding, seconds: 50, latitude: latA);
    expect(dwelled, isNotNull);
    expect(harness.binding.isCurrentBatch(dwelled!), isTrue);
    expect(dwelled.revision, expectedRevision);
    expect(dwelled.events.single.ruleId, 'visit-cafe');
    expect(dwelled.events.single.type, GeofenceEventType.dwelled);
    expect(dwelled.events.single.occurredAt.isUtc, isTrue);
    expect(
      dwelled.events.single.occurredAt,
      sessionStart.add(const Duration(seconds: 50)),
    );

    // Exited at 60 s.
    expect(send(harness.binding, seconds: 55, latitude: latFar), isNull);
    expect(harness.binding.isCurrentBatch(dwelled), isFalse);
    final exited = send(harness.binding, seconds: 60, latitude: latFar);
    expect(exited, isNotNull);
    expect(harness.binding.isCurrentBatch(exited!), isTrue);
    expect(exited.events.single.ruleId, 'visit-cafe');
    expect(exited.events.single.type, GeofenceEventType.exited);
    expect(exited.events.single.occurredAt.isUtc, isTrue);
    expect(
      exited.events.single.occurredAt,
      sessionStart.add(const Duration(seconds: 60)),
    );
    expect(harness.binding.states, {'visit-cafe': GeofenceState.outside});
  });

  test('D: enforces synchronous gate and FIFO ordering during Completer-gated SQLite operations', () async {
    final insertBGate = Completer<void>();
    final insertCGate = Completer<void>();
    final log = <String>[];
    var activeOps = 0;
    var maxConcurrent = 0;

    Future<T> tracked<T>(String label, Future<T> Function() action) async {
      activeOps += 1;
      if (activeOps > maxConcurrent) maxConcurrent = activeOps;
      log.add('start:$label');
      try {
        return await action();
      } finally {
        log.add('end:$label');
        activeOps -= 1;
      }
    }

    final harness = await openHarness(
      gates: [insertBGate, insertCGate],
      buildCoordinator: (repository) => PlaceRulesSyncCoordinator(
        loadRules: () => tracked('getAll', repository.getAll),
        insertRule: (rule) => tracked('insert:${rule.id}', () async {
          if (rule.id == 'b') await insertBGate.future;
          if (rule.id == 'c') await insertCGate.future;
          await repository.insert(rule);
        }),
        updateRule: (rule) =>
            tracked('update:${rule.id}', () => repository.update(rule)),
        deleteRule: (id) =>
            tracked('delete:$id', () => repository.deleteById(id)),
      ),
    );

    await harness.repository.insert(makeRule('a', latitude: latA));
    await harness.coordinator.refresh();
    expect(syncAt(harness.binding, 0), GeofenceBindingSyncResult.ready);

    // Establish valid batch before enqueuing gated SQLite writes.
    expect(send(harness.binding, seconds: 5, latitude: latA), isNull);
    final validBatch = send(harness.binding, seconds: 10, latitude: latA);
    expect(harness.binding.isCurrentBatch(validBatch!), isTrue);
    log.clear();

    // Enqueue two real SQLite inserts synchronously: gate closes immediately!
    final fInsertB = harness.coordinator.insertRule(makeRule('b'));
    expect(harness.coordinator.state, PlaceRulesSyncState.busy);
    expect(harness.coordinator.snapshot, isNull);
    expect(harness.binding.isCurrentBatch(validBatch), isFalse);

    final fInsertC = harness.coordinator.insertRule(makeRule('c'));
    expect(syncAt(harness.binding, 11), GeofenceBindingSyncResult.unavailable);
    expect(send(harness.binding, seconds: 12, latitude: latA), isNull);

    // Release insert B and its authoritative readback while insert C remains queued:
    // intermediate success MUST NOT reopen the busy coordinator gate.
    insertBGate.complete();
    await fInsertB;
    expect(await harness.repository.getById('b'), isNotNull);
    expect(harness.coordinator.state, PlaceRulesSyncState.busy);
    expect(harness.coordinator.snapshot, isNull);
    expect(syncAt(harness.binding, 13), GeofenceBindingSyncResult.unavailable);
    expect(send(harness.binding, seconds: 14, latitude: latA), isNull);

    // Release insert C: queue drains strictly FIFO and publishes final snapshot.
    insertCGate.complete();
    await fInsertC;
    expect(maxConcurrent, 1);
    expect(log, [
      'start:insert:b',
      'end:insert:b',
      'start:getAll',
      'end:getAll',
      'start:insert:c',
      'end:insert:c',
      'start:getAll',
      'end:getAll',
    ]);
    expect(harness.coordinator.state, PlaceRulesSyncState.ready);
    expect((await harness.repository.getAll()).map((r) => r.id).toSet(), {
      'a',
      'b',
      'c',
    });

    // Newly published snapshot is NOT applied yet -> processObservation still blocked!
    expect(send(harness.binding, seconds: 15, latitude: latA), isNull);

    // Synchronize restores processing under the new authoritative snapshot.
    expect(syncAt(harness.binding, 16), GeofenceBindingSyncResult.ready);
    expect(send(harness.binding, seconds: 20, latitude: latA), isNull);
    final afterSync = send(harness.binding, seconds: 25, latitude: latA);
    expect(afterSync, isNotNull);
    expect(harness.binding.isCurrentBatch(afterSync!), isTrue);
    expect(afterSync.revision, harness.coordinator.snapshot!.revision);
    expect(afterSync.events.map((e) => e.ruleId).toList(), ['a', 'b', 'c']);
  });

  test('E: resets continuity on skipped observation while preserving source watermark, and preserves evidence on no-skip update', () async {
    final updateGate = Completer<void>();
    var gateUpdates = false;

    final harness = await openHarness(
      gates: [updateGate],
      buildCoordinator: (repository) => PlaceRulesSyncCoordinator(
        loadRules: repository.getAll,
        insertRule: repository.insert,
        updateRule: (rule) async {
          if (gateUpdates) {
            gateUpdates = false;
            await updateGate.future;
          }
          return repository.update(rule);
        },
        deleteRule: repository.deleteById,
      ),
    );

    await harness.controller.load();
    final dwellRule = makeRule('dwell-rule', latitude: latA, radiusMeters: 400);
    final pendingRule = makeRule(
      'pending-rule',
      latitude: latA,
      radiusMeters: 80,
    );
    await harness.controller.createRule(dwellRule);
    await harness.controller.createRule(pendingRule);
    expect(syncAt(harness.binding, 0), GeofenceBindingSyncResult.ready);

    // Confirm dwell-rule inside and pending-rule outside at 10 s.
    expect(send(harness.binding, seconds: 5, latitude: latMid), isNull);
    expect(send(harness.binding, seconds: 10, latitude: latMid), isNotNull);
    expect(send(harness.binding, seconds: 20, latitude: latMid), isNull);
    // At 30 s: 1/2 pending inside on pending-rule AND advance global source watermark
    // to T+33s (within 5 s futureTolerance).
    expect(
      send(
        harness.binding,
        seconds: 30,
        latitude: latA,
        timestamp: sessionStart.add(const Duration(seconds: 33)),
        now: sessionStart.add(const Duration(seconds: 30)),
      ),
      isNull,
    );

    // Hold a real SQLite metadata-only update and submit a newly ordered observation at 31 s.
    gateUpdates = true;
    final fUpdate = harness.controller.updateRule(
      dwellRule.copyWith(placeLabel: 'Μετονομασμένο'),
    );
    expect(send(harness.binding, seconds: 31, latitude: latA), isNull);

    updateGate.complete();
    expect(await fUpdate, PlaceRuleMutationResult.applied);

    // Synchronize at 32 s MUST reset both rules despite identical generation.
    expect(syncAt(harness.binding, 32), GeofenceBindingSyncResult.ready);
    expect(harness.binding.states, {
      'dwell-rule': GeofenceState.unknown,
      'pending-rule': GeofenceState.unknown,
    });

    // Boundary-equality fix at 32 s is rejected by new activation boundaries.
    expect(
      send(
        harness.binding,
        seconds: 32,
        latitude: latA,
        timestamp: sessionStart.add(const Duration(seconds: 32)),
      ),
      isNull,
    );
    // Fix at 34 s with timestamp T+33s is strictly after activation (T+32s),
    // yet MUST still be rejected by surviving global accepted source watermark T+33s!
    expect(
      send(
        harness.binding,
        seconds: 34,
        latitude: latA,
        timestamp: sessionStart.add(const Duration(seconds: 33)),
        now: sessionStart.add(const Duration(seconds: 34)),
      ),
      isNull,
    );
    expect(harness.binding.states, {
      'dwell-rule': GeofenceState.unknown,
      'pending-rule': GeofenceState.unknown,
    });

    // Single fresh fix at 35 s (timestamp T+34s) does NOT complete stale pending/dwell;
    // second fresh fix at 40 s confirms fresh presentAtStart.
    expect(
      send(
        harness.binding,
        seconds: 35,
        latitude: latA,
        timestamp: sessionStart.add(const Duration(seconds: 34)),
      ),
      isNull,
    );
    final at40 = send(harness.binding, seconds: 40, latitude: latA);
    expect(at40!.events.map((e) => (e.ruleId, e.type)).toList(), [
      ('dwell-rule', GeofenceEventType.presentAtStart),
      ('pending-rule', GeofenceEventType.presentAtStart),
    ]);

    // Part 2: Short metadata-only SQLite update with NO skipped observations preserves dwell.
    expect(send(harness.binding, seconds: 50, latitude: latA), isNull);
    expect(
      await harness.controller.updateRule(
        dwellRule.copyWith(placeLabel: 'Δεύτερη αλλαγή'),
      ),
      PlaceRuleMutationResult.applied,
    );
    expect(syncAt(harness.binding, 55), GeofenceBindingSyncResult.ready);
    expect(harness.binding.states['dwell-rule'], GeofenceState.inside);

    expect(send(harness.binding, seconds: 60, latitude: latA), isNull);
    final dwellAt70 = send(harness.binding, seconds: 70, latitude: latA);
    expect(dwellAt70!.events.map((e) => (e.ruleId, e.type)).toList(), [
      ('dwell-rule', GeofenceEventType.dwelled),
      ('pending-rule', GeofenceEventType.dwelled),
    ]);
  });

  test('F: detects hidden queued disable/re-enable and delete/recreate cycles in real SQLite', () async {
    var readbackCount = 0;
    var writeCount = 0;

    final harness = await openHarness(
      buildCoordinator: (repository) => PlaceRulesSyncCoordinator(
        loadRules: () async {
          readbackCount += 1;
          return repository.getAll();
        },
        insertRule: (rule) async {
          writeCount += 1;
          await repository.insert(rule);
        },
        updateRule: (rule) async {
          writeCount += 1;
          return repository.update(rule);
        },
        deleteRule: (id) async {
          writeCount += 1;
          return repository.deleteById(id);
        },
      ),
    );

    final keep = makeRule('keep', latitude: latA, radiusMeters: 100);
    final toggle = makeRule('toggle', latitude: latA, radiusMeters: 100);
    final recreate = makeRule('recreate', latitude: latA, radiusMeters: 100);

    for (final rule in [keep, toggle, recreate]) {
      await harness.repository.insert(rule);
    }
    await harness.coordinator.refresh();
    final genBefore = harness.coordinator.snapshot!.regionGenerations;
    expect(syncAt(harness.binding, 0), GeofenceBindingSyncResult.ready);

    // Confirm all three inside at 10 s (dwell anchor = 10 s).
    expect(send(harness.binding, seconds: 5, latitude: latA), isNull);
    expect(
      send(harness.binding, seconds: 10, latitude: latA)!.events.length,
      3,
    );
    expect(send(harness.binding, seconds: 20, latitude: latA), isNull);

    readbackCount = 0;
    writeCount = 0;

    // Enqueue disable+re-enable and delete+recreate against real SQLite without
    // syncing the binding to any intermediate state.
    await Future.wait([
      harness.coordinator.updateRule(toggle.copyWith(isEnabled: false)),
      harness.coordinator.updateRule(toggle.copyWith(isEnabled: true)),
      harness.coordinator.deleteRule('recreate'),
      harness.coordinator.insertRule(recreate),
    ]);

    expect(writeCount, 4);
    expect(readbackCount, 4);
    expect((await harness.repository.getEnabled()).length, 3);

    final genAfter = harness.coordinator.snapshot!.regionGenerations;
    expect(genAfter['keep'], genBefore['keep']);
    expect(genAfter['toggle']!, greaterThan(genBefore['toggle']!));
    expect(genAfter['recreate']!, greaterThan(genBefore['recreate']!));

    // Single synchronization resets toggle and recreate without synthetic exit/dwell,
    // while preserving keep's confirmed inside state and dwell timing.
    expect(syncAt(harness.binding, 22), GeofenceBindingSyncResult.ready);
    expect(harness.binding.states, {
      'keep': GeofenceState.inside,
      'recreate': GeofenceState.unknown,
      'toggle': GeofenceState.unknown,
    });

    expect(send(harness.binding, seconds: 25, latitude: latA), isNull);
    final at30 = send(harness.binding, seconds: 30, latitude: latA);
    expect(at30!.events.map((e) => (e.ruleId, e.type)).toList(), [
      ('recreate', GeofenceEventType.presentAtStart),
      ('toggle', GeofenceEventType.presentAtStart),
    ]);

    final at40 = send(harness.binding, seconds: 40, latitude: latA);
    expect(at40!.events.map((e) => (e.ruleId, e.type)).toList(), [
      ('keep', GeofenceEventType.dwelled),
    ]);
  });

  test('G: serializes multiple real A5 controllers sharing one coordinator against real SQLite', () async {
    final update1Gate = Completer<void>();
    var activeOps = 0;
    var maxConcurrent = 0;
    final order = <String>[];

    Future<T> tracked<T>(String label, Future<T> Function() fn) async {
      activeOps += 1;
      if (activeOps > maxConcurrent) maxConcurrent = activeOps;
      order.add(label);
      try {
        return await fn();
      } finally {
        activeOps -= 1;
      }
    }

    final harness = await openHarness(
      controllerCount: 2,
      gates: [update1Gate],
      buildCoordinator: (repository) => PlaceRulesSyncCoordinator(
        loadRules: () => tracked('getAll', repository.getAll),
        insertRule: (rule) =>
            tracked('insert:${rule.id}', () => repository.insert(rule)),
        updateRule: (rule) => tracked('update:${rule.id}', () async {
          if (rule.id == 'r1' && rule.placeLabel == 'Από Controller 1') {
            await update1Gate.future;
          }
          return repository.update(rule);
        }),
        deleteRule: (id) =>
            tracked('delete:$id', () => repository.deleteById(id)),
      ),
    );

    final controller1 = harness.controllers[0];
    final controller2 = harness.controllers[1];

    final r1 = makeRule('r1', placeLabel: 'Κανόνας 1', latitude: latA);
    final r2 = makeRule('r2', placeLabel: 'Κανόνας 2', latitude: latA);
    await harness.repository.insert(r1);
    await harness.repository.insert(r2);

    await controller1.load();
    await controller2.load();
    expect(syncAt(harness.binding, 0), GeofenceBindingSyncResult.ready);

    expect(send(harness.binding, seconds: 5, latitude: latA), isNull);
    final initialBatch = send(harness.binding, seconds: 10, latitude: latA);
    expect(harness.binding.isCurrentBatch(initialBatch!), isTrue);
    order.clear();

    // Launch concurrent mutations from two independent A5 controllers on different rules.
    final f1 = controller1.updateRule(
      r1.copyWith(placeLabel: 'Από Controller 1'),
    );
    expect(harness.binding.isCurrentBatch(initialBatch), isFalse);
    final f2 = controller2.updateRule(
      r2.copyWith(placeLabel: 'Από Controller 2'),
    );

    update1Gate.complete();
    expect(await f1, PlaceRuleMutationResult.applied);
    expect(await f2, PlaceRuleMutationResult.applied);

    expect(maxConcurrent, 1);
    expect(order.indexOf('update:r1'), lessThan(order.indexOf('update:r2')));

    // Real SQLite holds both persisted mutations.
    expect(
      (await harness.repository.getById('r1'))!.placeLabel,
      'Από Controller 1',
    );
    expect(
      (await harness.repository.getById('r2'))!.placeLabel,
      'Από Controller 2',
    );

    // Explicit refresh aligns both independent controllers with authoritative SQLite.
    await controller1.load();
    await controller2.load();
    final dbMaps = asMaps(await harness.repository.getAll());
    expect(asMaps(controller1.rules), dbMaps);
    expect(asMaps(controller2.rules), dbMaps);
    expect(harness.binding.isCurrentBatch(initialBatch), isFalse);
  });

  test('H: distinguishes coordinator internal readback failure from controller refresh failure after committed SQLite write', () async {
    var remainingReadFailures = 0;
    var insertCount = 0;

    final harness = await openHarness(
      buildCoordinator: (repository) => PlaceRulesSyncCoordinator(
        loadRules: () async {
          if (remainingReadFailures > 0) {
            remainingReadFailures -= 1;
            throw StateError('Synthetic readback failure');
          }
          return repository.getAll();
        },
        insertRule: (rule) async {
          insertCount += 1;
          await repository.insert(rule);
        },
        updateRule: repository.update,
        deleteRule: repository.deleteById,
      ),
    );

    await harness.controller.load();
    final r1 = makeRule('r1', latitude: latA);
    expect(
      await harness.controller.createRule(r1),
      PlaceRuleMutationResult.applied,
    );
    final genBefore = harness.coordinator.snapshot!.regionGenerations['r1']!;
    expect(syncAt(harness.binding, 0), GeofenceBindingSyncResult.ready);

    expect(send(harness.binding, seconds: 5, latitude: latA), isNull);
    final batchBefore = send(harness.binding, seconds: 10, latitude: latA);
    expect(harness.binding.isCurrentBatch(batchBefore!), isTrue);

    // Sub-case 1: Fail BOTH coordinator's internal post-write readback (#1) AND
    // PlaceRulesController's subsequent _refresh() (#2) -> appliedNotRefreshed.
    insertCount = 0;
    remainingReadFailures = 2;
    final r2 = makeRule('r2', latitude: latA);
    expect(
      await harness.controller.createRule(r2),
      PlaceRuleMutationResult.appliedNotRefreshed,
    );
    expect(insertCount, 1); // No automatic retry.
    expect(
      await harness.repository.getById('r2'),
      isNotNull,
    ); // Committed in SQLite.
    expect(harness.coordinator.state, PlaceRulesSyncState.unavailable);
    expect(harness.coordinator.snapshot, isNull);
    expect(harness.binding.isCurrentBatch(batchBefore), isFalse);
    expect(syncAt(harness.binding, 12), GeofenceBindingSyncResult.unavailable);

    // Explicit recovery refresh succeeds with conservative fresh generations.
    await harness.controller.load();
    expect(harness.coordinator.state, PlaceRulesSyncState.ready);
    final genAfterCase1 =
        harness.coordinator.snapshot!.regionGenerations['r1']!;
    expect(genAfterCase1, greaterThan(genBefore));
    expect(syncAt(harness.binding, 14), GeofenceBindingSyncResult.ready);
    expect(harness.binding.states['r1'], GeofenceState.unknown);

    // Sub-case 2: Fail ONLY coordinator's internal post-write readback (#1),
    // letting PlaceRulesController's own subsequent refresh (#2) succeed -> applied!
    insertCount = 0;
    remainingReadFailures = 1;
    final r3 = makeRule('r3', latitude: latA);
    expect(
      await harness.controller.createRule(r3),
      PlaceRuleMutationResult.applied,
    );
    expect(insertCount, 1);
    expect(await harness.repository.getById('r3'), isNotNull);
    expect(harness.coordinator.state, PlaceRulesSyncState.ready);
    expect(
      harness.coordinator.snapshot!.regionGenerations['r1']!,
      greaterThan(genAfterCase1),
    );
  });

  test('I: handles synthetic write exceptions thrown before and after real SQLite commit', () async {
    var insertAttempts = 0;
    var updateAttempts = 0;
    var failBeforeInsert = false;
    var failAfterUpdate = false;
    final preCommitError = StateError('Synthetic pre-commit failure');
    final postCommitError = StateError('Synthetic post-commit failure');

    final harness = await openHarness(
      buildCoordinator: (repository) => PlaceRulesSyncCoordinator(
        loadRules: repository.getAll,
        insertRule: (rule) async {
          insertAttempts += 1;
          if (failBeforeInsert) {
            throw preCommitError;
          }
          await repository.insert(rule);
        },
        updateRule: (rule) async {
          updateAttempts += 1;
          final updated = await repository.update(rule);
          if (failAfterUpdate) {
            throw postCommitError;
          }
          return updated;
        },
        deleteRule: repository.deleteById,
      ),
    );

    final r1 = makeRule('r1', placeLabel: 'Αρχικό', latitude: latA);
    await harness.controller.load();
    expect(
      await harness.controller.createRule(r1),
      PlaceRuleMutationResult.applied,
    );
    final genInitial = harness.coordinator.snapshot!.regionGenerations['r1']!;
    expect(syncAt(harness.binding, 0), GeofenceBindingSyncResult.ready);

    expect(send(harness.binding, seconds: 5, latitude: latA), isNull);
    expect(send(harness.binding, seconds: 10, latitude: latA), isNotNull);
    expect(harness.binding.states['r1'], GeofenceState.inside);

    // 1. Synthetic error thrown BEFORE SQLite insert: preserves exact error,
    //    no retry, nothing written, readback renews generation conservatively.
    insertAttempts = 0;
    failBeforeInsert = true;
    await expectLater(
      harness.coordinator.insertRule(makeRule('never-saved')),
      throwsA(same(preCommitError)),
    );
    failBeforeInsert = false;
    expect(insertAttempts, 1);
    expect(await harness.repository.getById('never-saved'), isNull);
    expect(harness.coordinator.state, PlaceRulesSyncState.ready);
    final genAfterPreFail =
        harness.coordinator.snapshot!.regionGenerations['r1']!;
    expect(genAfterPreFail, greaterThan(genInitial));

    expect(syncAt(harness.binding, 12), GeofenceBindingSyncResult.ready);
    expect(harness.binding.states['r1'], GeofenceState.unknown);

    // Re-confirm r1 inside at 22 s.
    expect(send(harness.binding, seconds: 17, latitude: latA), isNull);
    expect(send(harness.binding, seconds: 22, latitude: latA), isNotNull);
    expect(harness.binding.states['r1'], GeofenceState.inside);

    // 2. Synthetic error thrown AFTER SQLite update actually committed:
    //    controller reports writeFailed, no retry, SQLite has committed edit,
    //    coordinator readback publishes committed state with fresh generation.
    updateAttempts = 0;
    failAfterUpdate = true;
    expect(
      await harness.controller.updateRule(
        r1.copyWith(placeLabel: 'Αποθηκεύτηκε πριν το σφάλμα'),
      ),
      PlaceRuleMutationResult.writeFailed,
    );
    failAfterUpdate = false;
    expect(updateAttempts, 1);
    expect(harness.controller.state, PlaceRulesState.failure);
    expect(
      (await harness.repository.getById('r1'))!.placeLabel,
      'Αποθηκεύτηκε πριν το σφάλμα',
    );
    expect(harness.coordinator.state, PlaceRulesSyncState.ready);
    expect(
      harness.coordinator.snapshot!.rules.single.placeLabel,
      'Αποθηκεύτηκε πριν το σφάλμα',
    );
    expect(
      harness.coordinator.snapshot!.regionGenerations['r1']!,
      greaterThan(genAfterPreFail),
    );

    expect(syncAt(harness.binding, 25), GeofenceBindingSyncResult.ready);
    expect(harness.binding.states['r1'], GeofenceState.unknown);
  });

  test('J: reproduces real malformed-row readback under unmodified schema and recovers conservatively after repair', () async {
    final harness = await openHarness();
    await harness.controller.load();
    expect(
      await harness.controller.createRule(makeRule('r1', latitude: latA)),
      PlaceRuleMutationResult.applied,
    );
    final genBefore = harness.coordinator.snapshot!.regionGenerations['r1']!;
    expect(syncAt(harness.binding, 0), GeofenceBindingSyncResult.ready);

    expect(send(harness.binding, seconds: 5, latitude: latA), isNull);
    final validBatch = send(harness.binding, seconds: 10, latitude: latA);
    expect(harness.binding.isCurrentBatch(validBatch!), isTrue);

    // Test-only external-writer fault injection: insert a row whose category_id
    // satisfies the unmodified SQLite CHECK constraint (non-empty trimmed TEXT)
    // yet fails PlaceRuleMapper.fromMap / ExpenseCategoryCatalog validation.
    final externalDb = await databaseFactoryFfi.openDatabase(
      dbPath,
      options: OpenDatabaseOptions(singleInstance: false),
    );
    var externalClosed = false;
    addTearDown(() async {
      if (!externalClosed) {
        externalClosed = true;
        await externalDb.close();
      }
    });

    await externalDb.insert('place_rules', <String, Object?>{
      'id': 'malformed-cat',
      'place_label': 'Μη έγκυρη κατηγορία',
      'latitude': latA,
      'longitude': lon,
      'radius_meters': 100.0,
      'category_id': 'unknown_legacy_category',
      'is_enabled': 1,
    });

    // Real repository readback fails with FormatException; coordinator fails
    // closed without publishing any partial snapshot; binding blocks processing.
    await expectLater(
      harness.repository.getAll(),
      throwsA(isA<FormatException>()),
    );
    await expectLater(
      harness.coordinator.refresh(),
      throwsA(isA<FormatException>()),
    );
    expect(harness.coordinator.state, PlaceRulesSyncState.unavailable);
    expect(harness.coordinator.snapshot, isNull);
    expect(harness.binding.isCurrentBatch(validBatch), isFalse);
    expect(syncAt(harness.binding, 12), GeofenceBindingSyncResult.unavailable);
    expect(send(harness.binding, seconds: 13, latitude: latA), isNull);

    // Repair disposable test row and close external handle cleanly.
    await externalDb.update(
      'place_rules',
      <String, Object?>{'category_id': null},
      where: 'id = ?',
      whereArgs: ['malformed-cat'],
    );
    externalClosed = true;
    await externalDb.close();

    // Explicit refresh recovers authority with conservative fresh generations.
    await harness.coordinator.refresh();
    expect(harness.coordinator.state, PlaceRulesSyncState.ready);
    expect(
      harness.coordinator.snapshot!.regionGenerations['r1']!,
      greaterThan(genBefore),
    );
    expect(harness.coordinator.snapshot!.regionGenerations.keys.toList(), [
      'malformed-cat',
      'r1',
    ]);

    expect(syncAt(harness.binding, 15), GeofenceBindingSyncResult.ready);
    expect(harness.binding.states, {
      'malformed-cat': GeofenceState.unknown,
      'r1': GeofenceState.unknown,
    });
  });

  test('K: persists rules across full shutdown and independent database reopen without restoring ephemeral state or tokens', () async {
    final enabledRule = makeRule(
      'persisted-on',
      placeLabel: 'Ανοιχτή Περιοχή',
      latitude: latA,
      longitude: lon,
      radiusMeters: 125.5,
      categoryId: 'coffee',
      isEnabled: true,
    );
    final disabledRule = makeRule(
      'persisted-off',
      placeLabel: 'Κλειστή Περιοχή',
      latitude: latFar,
      longitude: lon,
      radiusMeters: 200,
      categoryId: null,
      isEnabled: false,
    );

    final first = await openHarness();
    await first.controller.load();
    expect(
      await first.controller.createRule(enabledRule),
      PlaceRuleMutationResult.applied,
    );
    expect(
      await first.controller.createRule(disabledRule),
      PlaceRuleMutationResult.applied,
    );

    final firstSnapshot = first.coordinator.snapshot!;
    expect(syncAt(first.binding, 0), GeofenceBindingSyncResult.ready);
    expect(send(first.binding, seconds: 5, latitude: latA), isNull);
    final firstBatch = send(first.binding, seconds: 10, latitude: latA);
    expect(first.binding.isCurrentBatch(firstBatch!), isTrue);
    expect(first.binding.states, {'persisted-on': GeofenceState.inside});

    // Strict ownership teardown order before reopening.
    await first.closeAll();
    await expectLater(
      first.repository.getAll(),
      throwsA(isA<DatabaseException>()),
    );

    // Reopen the same SQLite file independently.
    final restartStart = sessionStart.add(const Duration(minutes: 5));
    final second = await openHarness(startedAt: restartStart);
    await second.controller.load();

    final secondSnapshot = second.coordinator.snapshot!;
    expect(asMaps(secondSnapshot.rules), asMaps([enabledRule, disabledRule]));
    expect(secondSnapshot.regions.map((r) => r.ruleId).toList(), [
      'persisted-on',
    ]);
    expect(secondSnapshot.regionGenerations.keys.toList(), ['persisted-on']);

    // Old coordinator snapshot and old event batch are never valid after restart.
    expect(second.coordinator.isCurrent(firstSnapshot), isFalse);
    expect(second.binding.isCurrentBatch(firstBatch), isFalse);

    // Fresh binding starts unknown with no restored geographic or dwell evidence.
    expect(
      syncAt(second.binding, 0, origin: restartStart),
      GeofenceBindingSyncResult.ready,
    );
    expect(second.binding.states, {'persisted-on': GeofenceState.unknown});

    expect(
      send(second.binding, seconds: 5, latitude: latA, origin: restartStart),
      isNull,
    );
    final secondBatch = send(
      second.binding,
      seconds: 10,
      latitude: latA,
      origin: restartStart,
    );
    expect(secondBatch, isNotNull);
    expect(second.binding.isCurrentBatch(secondBatch!), isTrue);
    expect(secondBatch.events.single.ruleId, 'persisted-on');
    expect(secondBatch.events.single.type, GeofenceEventType.presentAtStart);
  });

  test('L: preserves accepted SQLite writes after controller disposal and enforces coordinator/database ownership boundaries', () async {
    final firstWriteGate = Completer<void>();
    final shutdownWriteGate = Completer<void>();

    final harness = await openHarness(
      controllerCount: 2,
      gates: [firstWriteGate, shutdownWriteGate],
      buildCoordinator: (repository) => PlaceRulesSyncCoordinator(
        loadRules: repository.getAll,
        insertRule: (rule) async {
          if (rule.id == 'after-dispose') await firstWriteGate.future;
          if (rule.id == 'during-close') await shutdownWriteGate.future;
          await repository.insert(rule);
        },
        updateRule: repository.update,
        deleteRule: repository.deleteById,
      ),
    );

    final controller1 = harness.controllers[0];
    final controller2 = harness.controllers[1];

    await harness.repository.insert(makeRule('initial', latitude: latA));
    await controller1.load();
    await controller2.load();
    expect(syncAt(harness.binding, 0), GeofenceBindingSyncResult.ready);

    // Start a real SQLite insert through controller1, then dispose controller1 mid-flight.
    final fCreate = controller1.createRule(makeRule('after-dispose'));
    harness.disposeControllerAt(0);

    firstWriteGate.complete();
    expect(await fCreate, PlaceRuleMutationResult.appliedNotRefreshed);

    // Accepted SQLite write completed; coordinator remains healthy for controller2 & binding.
    expect(await harness.repository.getById('after-dispose'), isNotNull);
    expect(harness.coordinator.state, PlaceRulesSyncState.ready);
    await controller2.load();
    expect(controller2.rules.map((r) => r.id).toSet(), {
      'initial',
      'after-dispose',
    });
    expect(syncAt(harness.binding, 5), GeofenceBindingSyncResult.ready);
    expect(harness.binding.states.keys.toList(), ['after-dispose', 'initial']);

    // Invalidating the binding and disposing controller2 do NOT close AppDependencies.
    harness.binding.invalidateAcquisitionPeriod();
    harness.disposeControllerAt(1);
    expect((await harness.repository.getAll()).length, 2);

    // Start a new binding and an in-flight write, then close the coordinator:
    // gate invalidates immediately, accepted work drains, and DB stays caller-owned.
    final secondBinding = GeofenceRuleBinding(
      coordinator: harness.coordinator,
      sessionStartedAt: sessionStart.add(const Duration(seconds: 10)),
      policy: GeofencePolicy(),
    );
    addTearDown(secondBinding.invalidateAcquisitionPeriod);
    expect(
      secondBinding.synchronize(
        now: sessionStart.add(const Duration(seconds: 10)),
        elapsed: Duration.zero,
      ),
      GeofenceBindingSyncResult.ready,
    );

    final fDuringClose = harness.coordinator.insertRule(
      makeRule('during-close'),
    );
    final fClose = harness.coordinator.close();
    expect(harness.coordinator.state, PlaceRulesSyncState.closed);
    expect(harness.coordinator.snapshot, isNull);
    expect(
      secondBinding.synchronize(
        now: sessionStart.add(const Duration(seconds: 12)),
        elapsed: const Duration(seconds: 2),
      ),
      GeofenceBindingSyncResult.invalidated,
    );
    expect(secondBinding.requiresNewAcquisitionPeriod, isTrue);

    shutdownWriteGate.complete();
    await fDuringClose;
    await fClose;

    // Drained write persisted, no snapshot published, and database remains open
    // until its actual owner (AppDependencies) closes it.
    expect(harness.coordinator.snapshot, isNull);
    expect((await harness.repository.getAll()).map((r) => r.id).toSet(), {
      'initial',
      'after-dispose',
      'during-close',
    });

    await harness.dependencies.close();
    await expectLater(
      harness.repository.getAll(),
      throwsA(isA<DatabaseException>()),
    );
  });
}

final class _IntegrationHarness {
  _IntegrationHarness({
    required this.dependencies,
    required this.coordinator,
    required this.controllers,
    required this.disposedFlags,
    required this.binding,
  });

  final AppDependencies dependencies;
  final PlaceRulesSyncCoordinator coordinator;
  final List<PlaceRulesController> controllers;
  final List<bool> disposedFlags;
  final GeofenceRuleBinding binding;

  PlaceRuleRepository get repository => dependencies.placeRules;
  PlaceRulesController get controller => controllers.first;

  void disposeControllerAt(int index) {
    if (!disposedFlags[index]) {
      disposedFlags[index] = true;
      controllers[index].dispose();
    }
  }

  Future<void> closeAll() async {
    binding.invalidateAcquisitionPeriod();
    for (var i = 0; i < controllers.length; i++) {
      disposeControllerAt(i);
    }
    await coordinator.close();
    await dependencies.close();
  }
}
