import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ovolo/core/app/app_dependencies.dart';
import 'package:ovolo/core/database/place_rule_mapper.dart';
import 'package:ovolo/core/database/place_rule_repository.dart';
import 'package:ovolo/core/models/place_rule.dart';
import 'package:ovolo/features/location/location_controller.dart';
import 'package:ovolo/features/location/services/location_service.dart';
import 'package:ovolo/features/place_rules/place_rule_location_mapper.dart';
import 'package:ovolo/features/place_rules/place_rules_controller.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Runs the place rule components against a real SQLite file.
///
/// Location readings are simulated, and tests that inject errors say so.
/// All coordinates and labels are invented.
void main() {
  sqfliteFfiInit();

  late String path;
  late DateTime now;

  setUp(() async {
    final directory = await Directory.systemTemp.createTemp(
      'ovolo_place_rules_integration_',
    );
    // Runs last (LIFO), after every connection opened by the test is closed.
    addTearDown(() async {
      if (directory.existsSync()) {
        await directory.delete(recursive: true);
      }
    });
    path = p.join(directory.path, 'ovolo.db');
    now = DateTime.utc(2026, 12, 31, 12);
  });

  Future<_Session> open([
    PlaceRulesController Function(PlaceRuleRepository repository) build =
        PlaceRulesController.fromRepository,
  ]) async {
    final dependencies = await AppDependencies.open(
      factory: databaseFactoryFfi,
      path: path,
    );
    // Register database close immediately so an error in `build` never leaks
    // an open connection; controller disposal registers afterward (runs first).
    addTearDown(dependencies.close);
    final session = _Session(dependencies, build(dependencies.placeRules));
    addTearDown(session.disposeController);
    return session;
  }

  PlaceRule makeRule(
    String id, {
    double radius = 100,
    String? categoryId = 'coffee',
    bool isEnabled = true,
  }) => PlaceRule(
    id: id,
    placeLabel: 'Place $id',
    latitude: 10.5,
    longitude: -40.5,
    radiusMeters: radius,
    categoryId: categoryId,
    isEnabled: isEnabled,
  );

  LocationFix makeFix({
    double accuracy = 25,
    LocationPrecision precision = LocationPrecision.precise,
  }) => LocationFix(
    latitude: 12.345678901234,
    longitude: -45.678901234567,
    accuracyMeters: accuracy,
    timestamp: now,
    precision: precision,
    isMocked: false,
  );

  /// Returns a real controller that has acquired each simulated reading.
  Future<LocationController> acquire(List<LocationFix> readings) async {
    final remaining = [...readings];
    final controller = LocationController(
      readLocation: () async => LocationReadSuccess(remaining.removeAt(0)),
      now: () => now,
    );
    addTearDown(controller.dispose);
    for (var i = 0; i < readings.length; i++) {
      await controller.requestLocation();
    }
    return controller;
  }

  PlaceRule mapped(PlaceRuleMappingResult result) =>
      (result as PlaceRuleMappingSuccess).rule;

  /// Every stored field, for comparing rules that have no value equality.
  List<Map<String, Object?>> fields(Iterable<PlaceRule> rules) =>
      rules.map(PlaceRuleMapper.toMap).toList();

  Future<void> expectStored(_Session session, List<PlaceRule> rules) async =>
      expect(fields(await session.repository.getAll()), fields(rules));

  /// Expects both the database and the controller to contain [rules].
  Future<void> expectSynchronized(
    _Session session,
    List<PlaceRule> rules,
  ) async {
    await expectStored(session, rules);
    expect(fields(session.controller.rules), fields(rules));
    expect(session.controller.state, PlaceRulesState.success);
    expect(session.controller.errorMessage, isNull);
  }

  test('loads an empty list from a new database', () async {
    final session = await open();
    expect(File(path).existsSync(), isTrue);
    expect(session.controller.state, PlaceRulesState.idle);

    await session.controller.load();

    await expectSynchronized(session, []);
  });

  test('saves a GPS selection only after an explicit create', () async {
    final session = await open();
    await session.controller.load();
    final fix = makeFix();
    final location = await acquire([fix]);

    final rule = mapped(
      createPlaceRuleFromLocation(
        locationController: location,
        selectedFix: fix,
        id: 'cafe',
        placeLabel: 'Καφέ Δοκιμής',
        radiusMeters: 75.5,
        categoryId: 'coffee',
        isEnabled: false,
      ),
    );
    await expectStored(session, []);

    expect(
      await session.controller.createRule(rule),
      PlaceRuleMutationResult.applied,
    );

    final saved = (await session.repository.getById('cafe'))!;
    expect(saved.id, 'cafe');
    expect(saved.placeLabel, 'Καφέ Δοκιμής');
    expect(saved.latitude, 12.345678901234);
    expect(saved.longitude, -45.678901234567);
    expect(saved.radiusMeters, 75.5);
    expect(saved.categoryId, 'coffee');
    expect(saved.isEnabled, isFalse);
    await expectSynchronized(session, [saved]);
  });

  test('stores a missing category as null', () async {
    final session = await open();
    await session.controller.load();
    final fix = makeFix();
    final location = await acquire([fix]);

    final result = await session.controller.createRule(
      mapped(
        createPlaceRuleFromLocation(
          locationController: location,
          selectedFix: fix,
          id: 'uncategorized',
          placeLabel: 'Test place',
          radiusMeters: 50,
          categoryId: null,
          isEnabled: true,
        ),
      ),
    );

    expect(result, PlaceRuleMutationResult.applied);
    final saved = (await session.repository.getById('uncategorized'))!;
    expect(saved.categoryId, isNull);
    expect(saved.isEnabled, isTrue);
    expect(session.controller.rules.single.categoryId, isNull);
  });

  test('keeps a created rule after reopening the database', () async {
    final rule = makeRule(
      'kept',
      isEnabled: false,
    ).copyWith(latitude: 12.345678901234, longitude: -45.678901234567);

    final first = await open();
    await first.controller.load();
    expect(
      await first.controller.createRule(rule),
      PlaceRuleMutationResult.applied,
    );
    await first.close();
    await expectLater(
      first.repository.getAll(),
      throwsA(isA<DatabaseException>()),
    );

    final second = await open();
    expect(second.controller.rules, isEmpty);
    await second.controller.load();

    await expectSynchronized(second, [rule]);
  });

  test('persists metadata edits without affecting another rule', () async {
    final session = await open();
    final original = makeRule('a');
    final other = makeRule('b');
    await session.repository.insert(original);
    await session.repository.insert(other);
    await session.controller.load();

    final edited = session.controller.rules.first.copyWith(
      placeLabel: 'Edited',
      radiusMeters: 250.25,
      categoryId: () => null,
    );
    expect(
      await session.controller.updateRule(edited),
      PlaceRuleMutationResult.applied,
    );

    final saved = (await session.repository.getById('a'))!;
    expect(saved.id, original.id);
    expect(saved.placeLabel, 'Edited');
    expect(saved.radiusMeters, 250.25);
    expect(saved.categoryId, isNull);
    expect(saved.latitude, original.latitude);
    expect(saved.longitude, original.longitude);
    expect(saved.isEnabled, original.isEnabled);
    // The repository orders by label, so the edited rule stays first.
    await expectSynchronized(session, [edited, other]);
  });

  test('persists disabling and enabling a rule', () async {
    final session = await open();
    final rule = makeRule('a');
    final disabled = rule.copyWith(isEnabled: false);
    await session.repository.insert(rule);
    await session.controller.load();

    expect(
      await session.controller.setRuleEnabled('a', false),
      PlaceRuleMutationResult.applied,
    );
    await expectSynchronized(session, [disabled]);
    expect(await session.repository.getEnabled(), isEmpty);

    expect(
      await session.controller.setRuleEnabled('a', false),
      PlaceRuleMutationResult.unchanged,
    );
    await expectSynchronized(session, [disabled]);

    expect(
      await session.controller.setRuleEnabled('a', true),
      PlaceRuleMutationResult.applied,
    );
    await expectSynchronized(session, [rule]);
    expect(fields(await session.repository.getEnabled()), fields([rule]));
  });

  test('persists a relocation only after an explicit update', () async {
    final session = await open();
    final original = makeRule('a', isEnabled: false);
    await session.repository.insert(original);
    await session.controller.load();
    final fix = makeFix();
    final location = await acquire([fix]);

    final moved = mapped(
      relocatePlaceRule(
        locationController: location,
        selectedFix: fix,
        existingRule: original,
      ),
    );
    await expectStored(session, [original]);

    expect(
      await session.controller.updateRule(moved),
      PlaceRuleMutationResult.applied,
    );

    final saved = (await session.repository.getById('a'))!;
    expect(saved.latitude, 12.345678901234);
    expect(saved.longitude, -45.678901234567);
    expect(saved.placeLabel, original.placeLabel);
    expect(saved.radiusMeters, original.radiusMeters);
    expect(saved.categoryId, original.categoryId);
    expect(saved.isEnabled, original.isEnabled);
    await expectSynchronized(session, [moved]);
    expect(original.latitude, 10.5);
    expect(original.longitude, -40.5);
  });

  group('leaves the database unchanged for', () {
    const unavailable = PlaceRuleMappingFailureReason.locationUnavailable;

    for (final (name, reason, readings, radius, delay)
        in <
          (
            String,
            PlaceRuleMappingFailureReason,
            List<LocationFix> Function(),
            double,
            Duration,
          )
        >[
          (
            'a stale fix',
            unavailable,
            () => [makeFix()],
            100,
            const Duration(seconds: 61),
          ),
          (
            'an approximate fix',
            unavailable,
            () => [makeFix(precision: LocationPrecision.approximate)],
            100,
            Duration.zero,
          ),
          (
            'an inaccurate fix',
            unavailable,
            () => [makeFix(accuracy: 50.1)],
            200,
            Duration.zero,
          ),
          (
            'a replaced selection',
            PlaceRuleMappingFailureReason.selectionChanged,
            () => [makeFix(), makeFix()],
            100,
            Duration.zero,
          ),
          (
            'a radius too small for the accuracy',
            PlaceRuleMappingFailureReason.radiusTooSmallForAccuracy,
            () => [makeFix()],
            49,
            Duration.zero,
          ),
        ]) {
      test(name, () async {
        final session = await open();
        final existing = makeRule('a', radius: radius);
        await session.repository.insert(existing);
        await session.controller.load();
        final fixes = readings();
        final location = await acquire(fixes);
        now = now.add(delay);

        for (final result in [
          createPlaceRuleFromLocation(
            locationController: location,
            selectedFix: fixes.first,
            id: 'new',
            placeLabel: 'New place',
            radiusMeters: radius,
            categoryId: null,
            isEnabled: true,
          ),
          relocatePlaceRule(
            locationController: location,
            selectedFix: fixes.first,
            existingRule: existing,
          ),
        ]) {
          expect(
            result,
            isA<PlaceRuleMappingFailure>().having(
              (failure) => failure.reason,
              'reason',
              reason,
            ),
          );
        }

        await expectSynchronized(session, [existing]);
      });
    }
  });

  test('rejects a duplicate of a loaded ID', () async {
    final session = await open();
    final existing = makeRule('a');
    await session.repository.insert(existing);
    await session.controller.load();

    expect(
      await session.controller.createRule(
        existing.copyWith(placeLabel: 'Duplicate'),
      ),
      PlaceRuleMutationResult.duplicateId,
    );

    await expectSynchronized(session, [existing]);
  });

  test('keeps the existing row after a late duplicate ID', () async {
    final session = await open();
    await session.controller.load();
    final existing = makeRule('a');
    final duplicate = existing.copyWith(placeLabel: 'Duplicate');
    await session.repository.insert(existing);

    expect(
      await session.controller.createRule(duplicate),
      PlaceRuleMutationResult.writeFailed,
    );
    await expectStored(session, [existing]);
    expect(session.controller.state, PlaceRulesState.failure);
    expect(session.controller.rules, isEmpty);

    // Confirms that the primary key is what rejects this insert.
    await expectLater(
      session.repository.insert(duplicate),
      throwsA(
        isA<DatabaseException>().having(
          (error) => error.isUniqueConstraintError(),
          'is a unique constraint error',
          isTrue,
        ),
      ),
    );

    expect(
      await session.controller.createRule(makeRule('b')),
      PlaceRuleMutationResult.notReady,
    );
    await session.controller.load();
    await expectSynchronized(session, [existing]);
    expect(
      await session.controller.createRule(duplicate),
      PlaceRuleMutationResult.duplicateId,
    );
  });

  for (final (name, mutate)
      in <
        (String, Future<PlaceRuleMutationResult> Function(PlaceRulesController))
      >[
        (
          'an update',
          (controller) => controller.updateRule(
            controller.rules.first.copyWith(placeLabel: 'Edited'),
          ),
        ),
        ('a delete', (controller) => controller.deleteRule('a')),
      ]) {
    test('requires a reload when $name targets a missing row', () async {
      final session = await open();
      final other = makeRule('b');
      await session.repository.insert(makeRule('a'));
      await session.repository.insert(other);
      await session.controller.load();
      expect(await session.repository.deleteById('a'), isTrue);

      expect(
        await mutate(session.controller),
        PlaceRuleMutationResult.notFound,
      );
      await expectStored(session, [other]);
      expect(session.controller.state, PlaceRulesState.failure);
      expect(session.controller.errorMessage, isNotNull);

      expect(
        await session.controller.deleteRule('b'),
        PlaceRuleMutationResult.notReady,
      );
      await expectStored(session, [other]);

      await session.controller.load();
      await expectSynchronized(session, [other]);
      expect(
        await session.controller.deleteRule('b'),
        PlaceRuleMutationResult.applied,
      );
      await expectSynchronized(session, []);
    });
  }

  test('recovers when an injected error fails the refresh', () async {
    var failRefresh = false;
    var insertCount = 0;
    final session = await open(
      (repository) => PlaceRulesController(
        loadRules: () => failRefresh
            ? throw StateError('Injected refresh error')
            : repository.getAll(),
        insertRule: (rule) {
          insertCount++;
          return repository.insert(rule);
        },
        updateRule: repository.update,
        deleteRule: repository.deleteById,
      ),
    );
    final existing = makeRule('a');
    final created = makeRule('b');
    await session.repository.insert(existing);
    await session.controller.load();
    failRefresh = true;

    expect(
      await session.controller.createRule(created),
      PlaceRuleMutationResult.appliedNotRefreshed,
    );
    await expectStored(session, [existing, created]);
    expect(fields(session.controller.rules), fields([existing]));
    expect(session.controller.state, PlaceRulesState.failure);
    expect(
      session.controller.errorMessage,
      startsWith('Η αλλαγή αποθηκεύτηκε'),
    );

    expect(
      await session.controller.deleteRule('a'),
      PlaceRuleMutationResult.notReady,
    );
    await expectStored(session, [existing, created]);

    failRefresh = false;
    await session.controller.load();
    await expectSynchronized(session, [existing, created]);
    expect(insertCount, 1);
  });

  test('reconciles a saved write that reports an injected error', () async {
    var updateCount = 0;
    final session = await open(
      (repository) => PlaceRulesController(
        loadRules: repository.getAll,
        insertRule: repository.insert,
        updateRule: (rule) async {
          updateCount++;
          await repository.update(rule);
          throw StateError('Injected error after the write');
        },
        deleteRule: repository.deleteById,
      ),
    );
    final original = makeRule('a');
    final edited = original.copyWith(placeLabel: 'Edited');
    await session.repository.insert(original);
    await session.controller.load();

    expect(
      await session.controller.updateRule(edited),
      PlaceRuleMutationResult.writeFailed,
    );
    await expectStored(session, [edited]);
    expect(fields(session.controller.rules), fields([original]));
    expect(session.controller.state, PlaceRulesState.failure);
    expect(
      session.controller.errorMessage,
      startsWith('Δεν ήταν δυνατό να επιβεβαιωθεί'),
    );

    await session.controller.load();
    await expectSynchronized(session, [edited]);
    expect(updateCount, 1);
  });

  test('keeps a deletion after reopening the database', () async {
    final kept = makeRule('b', categoryId: null);
    final first = await open();
    await first.controller.load();
    for (final rule in [makeRule('a'), kept]) {
      expect(
        await first.controller.createRule(rule),
        PlaceRuleMutationResult.applied,
      );
    }

    expect(
      await first.controller.deleteRule('a'),
      PlaceRuleMutationResult.applied,
    );
    await expectSynchronized(first, [kept]);
    await first.close();

    final second = await open();
    await second.controller.load();
    await expectSynchronized(second, [kept]);
    expect(await second.repository.getById('a'), isNull);
  });

  test('leaves the database open when the controller is disposed', () async {
    final session = await open();
    await session.controller.load();
    final rule = makeRule('a');
    await session.controller.createRule(rule);

    session.disposeController();

    await expectStored(session, [rule]);
    final added = makeRule('b');
    await session.repository.insert(added);
    await expectStored(session, [rule, added]);
  });
}

/// One open database and the controller under test.
///
/// The database belongs to [AppDependencies], as it does in the application.
final class _Session {
  _Session(this._dependencies, this.controller);

  final AppDependencies _dependencies;
  final PlaceRulesController controller;
  bool _controllerDisposed = false;

  PlaceRuleRepository get repository => _dependencies.placeRules;

  void disposeController() {
    if (_controllerDisposed) return;
    _controllerDisposed = true;
    controller.dispose();
  }

  Future<void> close() async {
    disposeController();
    await _dependencies.close();
  }
}
