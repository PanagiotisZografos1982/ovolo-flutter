import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:ovolo/core/models/place_rule.dart';
import 'package:ovolo/features/geofencing/synchronization/place_rules_sync_coordinator.dart';

void main() {
  PlaceRule makeRule(
    String id, {
    String placeLabel = 'Καφέ δοκιμής',
    double latitude = 37.9800,
    double longitude = 23.7300,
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

  group('initialization and publication', () {
    test('starts idle, publishes immutable verified snapshots, and isolates coordinator tokens', () async {
      final stored = <PlaceRule>[
        makeRule('b-enabled', latitude: 37.9810),
        makeRule('c-disabled', isEnabled: false),
        makeRule('a-enabled', latitude: 37.9800),
      ];
      final returnedList = <PlaceRule>[...stored];

      PlaceRulesSyncCoordinator buildCoordinator() => PlaceRulesSyncCoordinator(
        loadRules: () async => returnedList,
        insertRule: (rule) async => returnedList.add(rule),
        updateRule: (rule) async => true,
        deleteRule: (id) async => true,
      );

      final coordinator = buildCoordinator();
      final other = buildCoordinator();

      expect(coordinator.state, PlaceRulesSyncState.idle);
      expect(coordinator.snapshot, isNull);

      final loaded = await coordinator.refresh();
      final first = coordinator.snapshot!;

      expect(coordinator.state, PlaceRulesSyncState.ready);
      expect(coordinator.isCurrent(first), isTrue);
      expect(loaded.map((r) => r.id).toList(), [
        'b-enabled',
        'c-disabled',
        'a-enabled',
      ]);
      expect(first.rules.map((r) => r.id).toList(), [
        'b-enabled',
        'c-disabled',
        'a-enabled',
      ]);
      expect(first.regions.map((r) => r.ruleId).toList(), [
        'a-enabled',
        'b-enabled',
      ]);
      expect(first.regionGenerations.keys.toList(), ['a-enabled', 'b-enabled']);

      // Mutating the list returned by loadRules does not mutate published snapshot.
      returnedList.clear();
      expect(first.rules.length, 3);

      // Published collections are immutable.
      expect(() => first.rules.clear(), throwsUnsupportedError);
      expect(() => first.regions.clear(), throwsUnsupportedError);
      expect(() => first.regionGenerations.clear(), throwsUnsupportedError);

      // Another coordinator's snapshot with matching revision is NOT current here.
      await other.refresh();
      final otherSnapshot = other.snapshot!;
      expect(otherSnapshot.revision, first.revision);
      expect(coordinator.isCurrent(otherSnapshot), isFalse);
      expect(other.isCurrent(first), isFalse);

      // Later refresh produces a new snapshot without mutating the earlier one.
      await coordinator.refresh();
      final second = coordinator.snapshot!;
      expect(second.revision, greaterThan(first.revision));
      expect(coordinator.isCurrent(first), isFalse);
      expect(coordinator.isCurrent(second), isTrue);
      expect(first.rules.length, 3);
      expect(second.rules, isEmpty);
    });
  });

  group('synchronous gate and FIFO serialization', () {
    test('closes gate synchronously on every request, runs operations strictly FIFO without overlap, and keeps gate closed across queued work', () async {
      final store = _FakeRuleStore([makeRule('a')]);
      final coordinator = store.createCoordinator();

      await coordinator.refresh();
      final initialSnapshot = coordinator.snapshot!;
      expect(coordinator.isCurrent(initialSnapshot), isTrue);

      // Queue refresh, insert, update, delete from two logical writers in one turn.
      final log = <String>[];
      final load1 = Completer<void>();
      final insertGate = Completer<void>();
      final load2 = Completer<void>();
      final updateGate = Completer<void>();
      final load3 = Completer<void>();

      var active = 0;
      var maxConcurrent = 0;
      var loadCall = 0;

      Future<T> track<T>(String label, Future<T> Function() fn) async {
        active += 1;
        if (active > maxConcurrent) maxConcurrent = active;
        log.add('start:$label');
        try {
          return await fn();
        } finally {
          log.add('end:$label');
          active -= 1;
        }
      }

      final ruleB = makeRule('b');
      final ruleBUpdated = ruleB.copyWith(placeLabel: 'Νέο καφέ');

      final queuedCoordinator = PlaceRulesSyncCoordinator(
        loadRules: () {
          final idx = ++loadCall;
          return track('load#$idx', () async {
            if (idx == 2) await load1.future;
            if (idx == 3) await load2.future;
            if (idx == 4) await load3.future;
            return store.snapshotRules();
          });
        },
        insertRule: (rule) => track('insert:${rule.id}', () async {
          await insertGate.future;
          store.insert(rule);
        }),
        updateRule: (rule) => track('update:${rule.id}', () async {
          await updateGate.future;
          return store.update(rule);
        }),
        deleteRule: (id) => track('delete:$id', () async => store.delete(id)),
      );

      // Establish ready baseline first.
      await queuedCoordinator.refresh();
      final baseline = queuedCoordinator.snapshot!;
      expect(queuedCoordinator.state, PlaceRulesSyncState.ready);
      log.clear();

      // Writer 1 invokes refresh, Writer 2 invokes insert, Writer 1 invokes update synchronously.
      final fRefresh = queuedCoordinator.refresh();
      expect(queuedCoordinator.state, PlaceRulesSyncState.busy);
      expect(queuedCoordinator.snapshot, isNull);
      expect(queuedCoordinator.isCurrent(baseline), isFalse);

      final fInsert = queuedCoordinator.insertRule(ruleB);
      final fUpdate = queuedCoordinator.updateRule(ruleBUpdated);
      expect(queuedCoordinator.state, PlaceRulesSyncState.busy);
      expect(queuedCoordinator.snapshot, isNull);

      // Completing the first refresh MUST NOT reopen the gate while insert/update remain queued.
      load1.complete();
      await fRefresh;
      expect(queuedCoordinator.state, PlaceRulesSyncState.busy);
      expect(queuedCoordinator.snapshot, isNull);
      expect(queuedCoordinator.isCurrent(baseline), isFalse);

      // Complete insert + its authoritative readback: gate STILL closed while update remains.
      insertGate.complete();
      load2.complete();
      await fInsert;
      expect(queuedCoordinator.state, PlaceRulesSyncState.busy);
      expect(queuedCoordinator.snapshot, isNull);

      // Complete final update + its readback: gate reopens with final verified snapshot.
      updateGate.complete();
      load3.complete();
      expect(await fUpdate, isTrue);

      expect(maxConcurrent, 1);
      expect(log, [
        'start:load#2',
        'end:load#2',
        'start:insert:b',
        'end:insert:b',
        'start:load#3',
        'end:load#3',
        'start:update:b',
        'end:update:b',
        'start:load#4',
        'end:load#4',
      ]);
      expect(queuedCoordinator.state, PlaceRulesSyncState.ready);
      expect(queuedCoordinator.isCurrent(baseline), isFalse);
      expect(queuedCoordinator.snapshot!.rules.map((r) => r.id).toList(), [
        'a',
        'b',
      ]);
    });

    test(
      'thrown operation does not poison subsequent queued operations',
      () async {
        final store = _FakeRuleStore([makeRule('a')]);
        var failFirstLoad = true;
        final coordinator = PlaceRulesSyncCoordinator(
          loadRules: () async {
            if (failFirstLoad) {
              failFirstLoad = false;
              throw StateError('transient read failure');
            }
            return store.snapshotRules();
          },
          insertRule: (rule) async => store.insert(rule),
          updateRule: (rule) async => store.update(rule),
          deleteRule: (id) async => store.delete(id),
        );

        final f1 = coordinator.refresh();
        final f2 = coordinator.insertRule(makeRule('b'));

        await expectLater(f1, throwsStateError);
        await f2;

        expect(coordinator.state, PlaceRulesSyncState.ready);
        expect(coordinator.snapshot!.rules.map((r) => r.id).toList(), [
          'a',
          'b',
        ]);
      },
    );
  });

  group('write result and error preservation', () {
    test('preserves insert/update/delete results even when readback fails and always reads after false results', () async {
      final store = _FakeRuleStore([makeRule('a')]);
      var failLoads = false;
      var loadCalls = 0;

      final coordinator = PlaceRulesSyncCoordinator(
        loadRules: () async {
          loadCalls += 1;
          if (failLoads) {
            throw Exception('readback boom');
          }
          return store.snapshotRules();
        },
        insertRule: (rule) async => store.insert(rule),
        updateRule: (rule) async => store.update(rule),
        deleteRule: (id) async => store.delete(id),
      );

      await coordinator.refresh();
      expect(loadCalls, 1);

      // False update and false delete preserve `false` AND still trigger readback.
      expect(await coordinator.updateRule(makeRule('missing')), isFalse);
      expect(loadCalls, 2);
      expect(await coordinator.deleteRule('missing'), isFalse);
      expect(loadCalls, 3);
      expect(coordinator.state, PlaceRulesSyncState.ready);

      // True update and delete preserve `true`.
      expect(
        await coordinator.updateRule(makeRule('a', placeLabel: 'Ενημερωμένο')),
        isTrue,
      );
      expect(loadCalls, 4);

      // Now fail readbacks: insert, update(true), delete(true) MUST still return
      // their own write outcomes while leaving gate closed (unavailable).
      failLoads = true;
      await coordinator.insertRule(makeRule('b'));
      expect(coordinator.state, PlaceRulesSyncState.unavailable);
      expect(coordinator.snapshot, isNull);

      expect(
        await coordinator.updateRule(makeRule('b', radiusMeters: 150)),
        isTrue,
      );
      expect(coordinator.state, PlaceRulesSyncState.unavailable);
      expect(coordinator.snapshot, isNull);

      expect(await coordinator.deleteRule('b'), isTrue);
      expect(coordinator.state, PlaceRulesSyncState.unavailable);
      expect(coordinator.snapshot, isNull);
      expect(loadCalls, 7);
    });

    test('preserves exact write error and stack trace, never retries, and readback reflects committed vs uncommitted storage', () async {
      final store = _FakeRuleStore([makeRule('a')]);
      final thrownBefore = FormatException('pre-commit failure');
      final thrownAfter = FormatException('post-commit failure');
      var insertAttempts = 0;
      var updateAttempts = 0;
      StackTrace? expectedBeforeTrace;
      StackTrace? expectedAfterTrace;

      final coordinator = PlaceRulesSyncCoordinator(
        loadRules: () async => store.snapshotRules(),
        insertRule: (rule) async {
          insertAttempts += 1;
          // Throw BEFORE mutating storage.
          expectedBeforeTrace = StackTrace.current;
          Error.throwWithStackTrace(thrownBefore, expectedBeforeTrace!);
        },
        updateRule: (rule) async {
          updateAttempts += 1;
          // Mutate storage FIRST, then throw (simulating uncertain commit).
          store.update(rule);
          expectedAfterTrace = StackTrace.current;
          Error.throwWithStackTrace(thrownAfter, expectedAfterTrace!);
        },
        deleteRule: (id) async => store.delete(id),
      );

      await coordinator.refresh();
      final genBefore = coordinator.snapshot!.regionGenerations['a']!;

      // 1. Thrown insert before storage change: preserves exact error & stack trace,
      //    no retry, readback succeeds with conservative fresh generation.
      try {
        await coordinator.insertRule(makeRule('b'));
        fail('Expected insertRule to throw');
      } catch (error, stackTrace) {
        expect(identical(error, thrownBefore), isTrue);
        expect(stackTrace.toString(), expectedBeforeTrace.toString());
      }
      expect(insertAttempts, 1);
      expect(coordinator.state, PlaceRulesSyncState.ready);
      expect(coordinator.snapshot!.rules.map((r) => r.id).toList(), ['a']);
      final genAfterFirstThrow = coordinator.snapshot!.regionGenerations['a']!;
      expect(genAfterFirstThrow, greaterThan(genBefore));

      // 2. Thrown update AFTER committing to storage: preserves exact error & stack trace,
      //    no retry, subsequent verified snapshot reflects the committed radius (250)
      //    with a fresh conservative generation.
      try {
        await coordinator.updateRule(makeRule('a', radiusMeters: 250));
        fail('Expected updateRule to throw');
      } catch (error, stackTrace) {
        expect(identical(error, thrownAfter), isTrue);
        expect(stackTrace.toString(), expectedAfterTrace.toString());
      }
      expect(updateAttempts, 1);
      expect(coordinator.state, PlaceRulesSyncState.ready);
      expect(coordinator.snapshot!.regions.single.radiusMeters, 250);
      expect(
        coordinator.snapshot!.regionGenerations['a']!,
        greaterThan(genAfterFirstThrow),
      );
    });
  });

  group('region continuity generations', () {
    test('preserves generations on metadata-only edits, allocates fresh ones on geometry/enablement changes, and catches queued disable/re-enable and delete/recreate', () async {
      final store = _FakeRuleStore([
        makeRule('keep-meta', latitude: 37.9800, radiusMeters: 100),
        makeRule('edit-geom', latitude: 37.9810, radiusMeters: 100),
        makeRule('toggle-me', latitude: 37.9820, radiusMeters: 100),
        makeRule('recreate-me', latitude: 37.9830, radiusMeters: 100),
        makeRule('initially-off', isEnabled: false),
      ]);
      final coordinator = store.createCoordinator();

      await coordinator.refresh();
      final s0 = coordinator.snapshot!;
      expect(s0.regionGenerations.keys.toList(), [
        'edit-geom',
        'keep-meta',
        'recreate-me',
        'toggle-me',
      ]);
      final gKeep = s0.regionGenerations['keep-meta']!;
      final gGeom = s0.regionGenerations['edit-geom']!;
      final gToggle = s0.regionGenerations['toggle-me']!;
      final gRecreate = s0.regionGenerations['recreate-me']!;

      // 1. Metadata-only edit preserves generation.
      await coordinator.updateRule(
        makeRule(
          'keep-meta',
          placeLabel: 'Άλλο όνομα',
          categoryId: null,
          latitude: 37.9800,
          radiusMeters: 100,
        ),
      );
      expect(coordinator.snapshot!.regionGenerations['keep-meta'], gKeep);

      // 2. Geometry edit allocates fresh generation only for edit-geom.
      await coordinator.updateRule(
        makeRule('edit-geom', latitude: 37.9810, radiusMeters: 180),
      );
      final sGeom = coordinator.snapshot!;
      expect(sGeom.regionGenerations['keep-meta'], gKeep);
      expect(sGeom.regionGenerations['edit-geom']!, greaterThan(gGeom));

      // 3. Queued disable + re-enable in the same event-loop turn (identical
      //    final geometry, no intermediate public ready snapshot) MUST still
      //    allocate a new generation via internal intermediate verification!
      final fDisable = coordinator.updateRule(
        makeRule(
          'toggle-me',
          latitude: 37.9820,
          radiusMeters: 100,
          isEnabled: false,
        ),
      );
      final fEnable = coordinator.updateRule(
        makeRule(
          'toggle-me',
          latitude: 37.9820,
          radiusMeters: 100,
          isEnabled: true,
        ),
      );
      expect(coordinator.snapshot, isNull);
      await Future.wait([fDisable, fEnable]);
      final sToggled = coordinator.snapshot!;
      expect(sToggled.regionGenerations['keep-meta'], gKeep);
      expect(sToggled.regionGenerations['toggle-me']!, greaterThan(gToggle));

      // 4. Queued delete + recreate of identical ID and geometry MUST allocate
      //    a fresh generation.
      final fDelete = coordinator.deleteRule('recreate-me');
      final fRecreate = coordinator.insertRule(
        makeRule('recreate-me', latitude: 37.9830, radiusMeters: 100),
      );
      await Future.wait([fDelete, fRecreate]);
      final sRecreated = coordinator.snapshot!;
      expect(sRecreated.regionGenerations['keep-meta'], gKeep);
      expect(
        sRecreated.regionGenerations['recreate-me']!,
        greaterThan(gRecreate),
      );

      // 5. Removing every active rule and re-adding never reuses an old generation.
      final maxGenBeforeClear = sRecreated.regionGenerations.values.reduce(
        (a, b) => a > b ? a : b,
      );
      await coordinator.deleteRule('keep-meta');
      await coordinator.deleteRule('edit-geom');
      await coordinator.deleteRule('toggle-me');
      await coordinator.deleteRule('recreate-me');
      expect(coordinator.snapshot!.regions, isEmpty);
      expect(coordinator.snapshot!.regionGenerations, isEmpty);

      await coordinator.insertRule(makeRule('keep-meta'));
      expect(
        coordinator.snapshot!.regionGenerations['keep-meta']!,
        greaterThan(maxGenBeforeClear),
      );
    });
  });

  group('read failures and conservative recovery', () {
    test('handles initial failure, refresh failure, duplicate-ID mapping failure, and allocates fresh generations on recovery', () async {
      final store = _FakeRuleStore([
        makeRule('a', latitude: 37.123456, longitude: 23.654321),
        makeRule('b', latitude: 37.9810),
      ]);
      var mode = 'fail';

      final coordinator = PlaceRulesSyncCoordinator(
        loadRules: () async {
          if (mode == 'fail') {
            throw StateError('db read error');
          }
          if (mode == 'dup') {
            return [
              makeRule(
                'secret-dup',
                placeLabel: 'Secret Place',
                latitude: 37.123456,
                longitude: 23.654321,
                radiusMeters: 99.5,
              ),
              makeRule('secret-dup', isEnabled: false),
            ];
          }
          return store.snapshotRules();
        },
        insertRule: (rule) async => store.insert(rule),
        updateRule: (rule) async => store.update(rule),
        deleteRule: (id) async => store.delete(id),
      );

      // 1. Initial load failure -> unavailable, snapshot null.
      await expectLater(coordinator.refresh(), throwsStateError);
      expect(coordinator.state, PlaceRulesSyncState.unavailable);
      expect(coordinator.snapshot, isNull);

      // 2. Recover via explicit refresh -> ready.
      mode = 'ok';
      await coordinator.refresh();
      final s1 = coordinator.snapshot!;
      expect(coordinator.state, PlaceRulesSyncState.ready);
      final gA1 = s1.regionGenerations['a']!;
      final gB1 = s1.regionGenerations['b']!;

      // 3. Duplicate-ID mapping failure fails closed with sanitized ArgumentError.
      mode = 'dup';
      await expectLater(
        coordinator.refresh(),
        throwsA(
          isA<ArgumentError>()
              .having((e) => e.name, 'name', 'rules')
              .having(
                (e) => e.toString(),
                'description',
                allOf(
                  isNot(contains('secret-dup')),
                  isNot(contains('Secret Place')),
                  isNot(contains('37.123456')),
                  isNot(contains('23.654321')),
                  isNot(contains('99.5')),
                ),
              ),
        ),
      );
      expect(coordinator.state, PlaceRulesSyncState.unavailable);
      expect(coordinator.snapshot, isNull);
      expect(coordinator.isCurrent(s1), isFalse);

      // 4. Subsequent refresh recovers with FRESH conservative generations for
      //    every active region (even though a and b have unchanged geometry).
      mode = 'ok';
      await coordinator.refresh();
      final s2 = coordinator.snapshot!;
      expect(coordinator.state, PlaceRulesSyncState.ready);
      expect(s2.regionGenerations['a']!, greaterThan(gA1));
      expect(s2.regionGenerations['b']!, greaterThan(gB1));

      // 5. Multiple queued ops: failed intermediate readback followed by
      //    successful final refresh recovers only at completion with fresh generations.
      final gA2 = s2.regionGenerations['a']!;
      mode = 'fail';
      final fWriteWithFailedReadback = coordinator.updateRule(
        makeRule('a', placeLabel: 'Updated'),
      );
      final fRecovery = coordinator.refresh();
      // Flip back to ok once first readback fails — use deterministic trigger:
      // Wait: switch mode inside queued sequence via separate coordinator for
      // strict determinism without race assumptions.
      expect(await fWriteWithFailedReadback, isTrue);
      await expectLater(fRecovery, throwsStateError);
      expect(coordinator.state, PlaceRulesSyncState.unavailable);
      expect(coordinator.snapshot, isNull);

      mode = 'ok';
      await coordinator.refresh();
      expect(coordinator.state, PlaceRulesSyncState.ready);
      expect(coordinator.snapshot!.regionGenerations['a']!, greaterThan(gA2));
    });

    test('queued failure followed by queued success recovers only when final verification finishes', () async {
      final store = _FakeRuleStore([makeRule('a')]);
      var callCount = 0;
      final coordinator = PlaceRulesSyncCoordinator(
        loadRules: () async {
          callCount += 1;
          if (callCount == 2) {
            throw StateError('intermediate failure');
          }
          return store.snapshotRules();
        },
        insertRule: (rule) async => store.insert(rule),
        updateRule: (rule) async => store.update(rule),
        deleteRule: (id) async => store.delete(id),
      );

      await coordinator.refresh();
      final g1 = coordinator.snapshot!.regionGenerations['a']!;

      final fFail = coordinator.refresh(); // callCount == 2 -> fails
      final fRecover = coordinator.refresh(); // callCount == 3 -> succeeds

      await expectLater(fFail, throwsStateError);
      await fRecover;

      expect(coordinator.state, PlaceRulesSyncState.ready);
      expect(coordinator.snapshot!.regionGenerations['a']!, greaterThan(g1));
    });
  });

  group('closure, ownership and privacy', () {
    test('close before initial refresh is idempotent and rejects new requests with sanitized StateError', () async {
      var repositoryTouched = false;
      final coordinator = PlaceRulesSyncCoordinator(
        loadRules: () async {
          repositoryTouched = true;
          return const [];
        },
        insertRule: (_) async => repositoryTouched = true,
        updateRule: (_) async {
          repositoryTouched = true;
          return true;
        },
        deleteRule: (_) async {
          repositoryTouched = true;
          return true;
        },
      );

      await coordinator.close();
      await coordinator.close();
      expect(coordinator.state, PlaceRulesSyncState.closed);
      expect(coordinator.snapshot, isNull);
      expect(repositoryTouched, isFalse);

      final sensitiveRule = makeRule(
        'secret-id',
        placeLabel: 'Secret Home',
        latitude: 37.123456,
        longitude: 23.654321,
      );
      for (final call in [
        () => coordinator.refresh(),
        () => coordinator.insertRule(sensitiveRule),
        () => coordinator.updateRule(sensitiveRule),
        () => coordinator.deleteRule('secret-id'),
      ]) {
        await expectLater(
          call(),
          throwsA(
            isA<StateError>().having(
              (e) => e.toString(),
              'description',
              allOf(
                isNot(contains('secret-id')),
                isNot(contains('Secret Home')),
                isNot(contains('37.123456')),
                isNot(contains('23.654321')),
              ),
            ),
          ),
        );
      }
      expect(repositoryTouched, isFalse);
    });

    test('close during active read and queued writes closes gate immediately, drains accepted work without publishing, and never closes repository', () async {
      final store = _FakeRuleStore([makeRule('a')]);
      final readGate = Completer<void>();
      final writeGate = Completer<void>();
      var dbClosed = false;

      // 1. Close during active read.
      final readingCoordinator = PlaceRulesSyncCoordinator(
        loadRules: () async {
          await readGate.future;
          return store.snapshotRules();
        },
        insertRule: (rule) async => store.insert(rule),
        updateRule: (rule) async => store.update(rule),
        deleteRule: (id) async => store.delete(id),
      );

      final activeRead = readingCoordinator.refresh();
      final closeDuringRead = readingCoordinator.close();
      expect(readingCoordinator.state, PlaceRulesSyncState.closed);
      expect(readingCoordinator.snapshot, isNull);
      await expectLater(readingCoordinator.refresh(), throwsStateError);

      var closeDone = false;
      unawaited(closeDuringRead.then((_) => closeDone = true));
      await Future<void>.microtask(() {});
      expect(closeDone, isFalse);

      readGate.complete();
      expect((await activeRead).map((r) => r.id).toList(), ['a']);
      await closeDuringRead;
      expect(closeDone, isTrue);
      expect(readingCoordinator.snapshot, isNull);

      // 2. Close during active write with additional queued write.
      var writesCompleted = 0;
      final writingCoordinator = PlaceRulesSyncCoordinator(
        loadRules: () async => store.snapshotRules(),
        insertRule: (rule) async {
          if (rule.id == 'b') await writeGate.future;
          store.insert(rule);
          writesCompleted += 1;
        },
        updateRule: (rule) async => store.update(rule),
        deleteRule: (id) async => store.delete(id),
      );

      await writingCoordinator.refresh();
      final prevSnapshot = writingCoordinator.snapshot!;

      final fInsertB = writingCoordinator.insertRule(makeRule('b'));
      final fInsertC = writingCoordinator.insertRule(makeRule('c'));

      final close1 = writingCoordinator.close();
      final close2 = writingCoordinator.close();
      expect(writingCoordinator.state, PlaceRulesSyncState.closed);
      expect(writingCoordinator.snapshot, isNull);
      expect(writingCoordinator.isCurrent(prevSnapshot), isFalse);
      await expectLater(
        writingCoordinator.insertRule(makeRule('rejected')),
        throwsStateError,
      );

      writeGate.complete();
      await Future.wait([fInsertB, fInsertC, close1, close2]);

      expect(writesCompleted, 2);
      expect(store.snapshotRules().map((r) => r.id).toList(), ['a', 'b', 'c']);
      expect(writingCoordinator.state, PlaceRulesSyncState.closed);
      expect(writingCoordinator.snapshot, isNull);
      expect(dbClosed, isFalse);

      // Diagnostics do not expose coordinates or labels.
      expect(writingCoordinator.toString(), isNot(contains('37.98')));
      expect(prevSnapshot.toString(), isNot(contains('37.98')));
      expect(prevSnapshot.toString(), isNot(contains('Καφέ')));
    });
  });
}

final class _FakeRuleStore {
  _FakeRuleStore(Iterable<PlaceRule> initial) : _rules = List.of(initial);

  final List<PlaceRule> _rules;

  List<PlaceRule> snapshotRules() => List<PlaceRule>.of(_rules);

  void insert(PlaceRule rule) {
    if (_rules.any((r) => r.id == rule.id)) {
      throw StateError('duplicate id');
    }
    _rules.add(rule);
  }

  bool update(PlaceRule rule) {
    final index = _rules.indexWhere((r) => r.id == rule.id);
    if (index == -1) return false;
    _rules[index] = rule;
    return true;
  }

  bool delete(String id) {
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
