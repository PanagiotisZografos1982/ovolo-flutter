import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:ovolo/core/models/place_rule.dart';
import 'package:ovolo/features/location/location_controller.dart';
import 'package:ovolo/features/location/services/location_service.dart';
import 'package:ovolo/features/place_rules/place_rule_location_mapper.dart';

void main() {
  late DateTime now;
  late LocationController controller;
  late Future<LocationReadResult> Function() read;
  late int readCount;

  LocationFix makeFix({
    double latitude = 35.123456789012,
    double longitude = 33.987654321098,
    double? accuracy = 25,
    Duration age = Duration.zero,
    LocationPrecision precision = LocationPrecision.precise,
    bool mocked = false,
  }) => LocationFix(
    latitude: latitude,
    longitude: longitude,
    accuracyMeters: accuracy,
    timestamp: now.subtract(age),
    precision: precision,
    isMocked: mocked,
  );

  PlaceRule makeRule({double radius = 100}) => PlaceRule(
    id: 'existing',
    placeLabel: 'Old place',
    latitude: 34.5,
    longitude: 32.5,
    radiusMeters: radius,
    categoryId: 'coffee',
    isEnabled: false,
  );

  Future<LocationFix> acquire(LocationFix fix) async {
    read = () async => LocationReadSuccess(fix);
    await controller.requestLocation();
    return fix;
  }

  PlaceRuleMappingResult create(
    LocationFix fix, {
    String id = 'new',
    String label = 'Cafe',
    double radius = 100,
    String? categoryId = 'coffee',
    bool isEnabled = true,
  }) => createPlaceRuleFromLocation(
    locationController: controller,
    selectedFix: fix,
    id: id,
    placeLabel: label,
    radiusMeters: radius,
    categoryId: categoryId,
    isEnabled: isEnabled,
  );

  PlaceRuleMappingResult relocate(LocationFix fix, [PlaceRule? rule]) =>
      relocatePlaceRule(
        locationController: controller,
        selectedFix: fix,
        existingRule: rule ?? makeRule(),
      );

  PlaceRule ruleOf(PlaceRuleMappingResult result) =>
      (result as PlaceRuleMappingSuccess).rule;

  Matcher failsWith(PlaceRuleMappingFailureReason reason) =>
      isA<PlaceRuleMappingFailure>().having(
        (failure) => failure.reason,
        'reason',
        reason,
      );

  void expectBothFail(LocationFix fix, PlaceRuleMappingFailureReason reason) {
    expect(create(fix), failsWith(reason));
    expect(relocate(fix), failsWith(reason));
  }

  setUp(() {
    now = DateTime.utc(2026, 12, 31, 12);
    readCount = 0;
    controller = LocationController(
      readLocation: () {
        readCount++;
        return read();
      },
      now: () => now,
    );
  });

  group('creation', () {
    test('maps every property without rounding coordinates', () async {
      addTearDown(controller.dispose);
      final fix = await acquire(makeFix());

      final rule = ruleOf(create(fix, radius: 75.5, isEnabled: false));

      expect(rule.id, 'new');
      expect(rule.placeLabel, 'Cafe');
      expect(rule.latitude, 35.123456789012);
      expect(rule.longitude, 33.987654321098);
      expect(rule.radiusMeters, 75.5);
      expect(rule.categoryId, 'coffee');
      expect(rule.isEnabled, isFalse);
    });

    test('accepts a missing category', () async {
      addTearDown(controller.dispose);
      final fix = await acquire(makeFix());

      final rule = ruleOf(create(fix, categoryId: null));

      expect(rule.categoryId, isNull);
      expect(rule.isEnabled, isTrue);
    });

    test('accepts zero coordinates', () async {
      addTearDown(controller.dispose);
      final fix = await acquire(makeFix(latitude: 0, longitude: 0));

      final rule = ruleOf(create(fix));

      expect(rule.latitude, 0);
      expect(rule.longitude, 0);
    });

    test('accepts a mocked but otherwise usable fix', () async {
      addTearDown(controller.dispose);
      final fix = await acquire(makeFix(mocked: true));

      expect(create(fix), isA<PlaceRuleMappingSuccess>());
      expect(controller.qualityIssues, [LocationQualityIssue.mocked]);
    });
  });

  test('relocation replaces only the coordinates', () async {
    addTearDown(controller.dispose);
    final fix = await acquire(makeFix());
    final original = makeRule();

    final moved = ruleOf(relocate(fix, original));

    expect(moved.latitude, fix.latitude);
    expect(moved.longitude, fix.longitude);
    expect(moved.id, original.id);
    expect(moved.placeLabel, original.placeLabel);
    expect(moved.radiusMeters, original.radiusMeters);
    expect(moved.categoryId, original.categoryId);
    expect(moved.isEnabled, original.isEnabled);

    expect(moved, isNot(same(original)));
    expect(original.latitude, 34.5);
    expect(original.longitude, 32.5);
  });

  group('location selection', () {
    const unavailable = PlaceRuleMappingFailureReason.locationUnavailable;
    const changed = PlaceRuleMappingFailureReason.selectionChanged;

    test('rejects an idle controller', () {
      addTearDown(controller.dispose);

      expectBothFail(makeFix(), unavailable);
    });

    test('rejects a pending acquisition', () async {
      addTearDown(controller.dispose);
      final fix = await acquire(makeFix());
      final pending = Completer<LocationReadResult>();
      read = () => pending.future;

      final request = controller.requestLocation();

      expectBothFail(fix, unavailable);

      pending.complete(LocationReadSuccess(fix));
      await request;
    });

    test('rejects a failed acquisition', () async {
      addTearDown(controller.dispose);
      final fix = await acquire(makeFix());
      read = () async =>
          const LocationReadFailure(LocationFailureReason.timeout);
      await controller.requestLocation();

      expectBothFail(fix, unavailable);
    });

    test('rejects a cleared selection', () async {
      addTearDown(controller.dispose);
      final fix = await acquire(makeFix());
      controller.clear();

      expectBothFail(fix, unavailable);
    });

    test('rejects a disposed controller', () async {
      final fix = await acquire(makeFix());
      controller.dispose();

      expectBothFail(fix, unavailable);
    });

    test('rejects a fix that became stale after selection', () async {
      addTearDown(controller.dispose);
      final fix = await acquire(makeFix());
      expect(create(fix), isA<PlaceRuleMappingSuccess>());

      now = now.add(const Duration(seconds: 61));

      expectBothFail(fix, unavailable);
    });

    final unusableFixes = <String, LocationFix Function()>{
      'an excessively future timestamp': () =>
          makeFix(age: const Duration(seconds: -6)),
      'approximate precision': () =>
          makeFix(precision: LocationPrecision.approximate),
      'unknown precision': () => makeFix(precision: LocationPrecision.unknown),
      'missing accuracy': () => makeFix(accuracy: null),
      'zero accuracy': () => makeFix(accuracy: 0),
      'accuracy above 50 meters': () => makeFix(accuracy: 50.1),
    };

    for (final MapEntry(key: name, value: build) in unusableFixes.entries) {
      test('rejects a fix with $name', () async {
        addTearDown(controller.dispose);
        final fix = await acquire(build());

        expect(controller.state, LocationState.success);
        expect(create(fix, radius: 1000), failsWith(unavailable));
        expect(relocate(fix, makeRule(radius: 1000)), failsWith(unavailable));
      });
    }

    test('rejects a selection replaced by another valid fix', () async {
      addTearDown(controller.dispose);
      final selected = await acquire(makeFix());
      final newer = await acquire(makeFix());

      expectBothFail(selected, changed);
      expect(create(newer), isA<PlaceRuleMappingSuccess>());
    });
  });

  group('radius', () {
    for (final (accuracy, radius, isAccepted) in [
      (25.0, 50.0, true),
      (25.0, 49.0, false),
      (25.0, 49.999, false),
      (40.0, 100.0, true),
      (50.0, 100.0, true),
      (50.0, 99.0, false),
    ]) {
      final verb = isAccepted ? 'accepts' : 'rejects';

      test('$verb $radius m for $accuracy m accuracy', () async {
        addTearDown(controller.dispose);
        final fix = await acquire(makeFix(accuracy: accuracy));

        for (final result in [
          create(fix, radius: radius),
          relocate(fix, makeRule(radius: radius)),
        ]) {
          if (isAccepted) {
            expect(ruleOf(result).radiusMeters, radius);
          } else {
            expect(
              result,
              failsWith(
                PlaceRuleMappingFailureReason.radiusTooSmallForAccuracy,
              ),
            );
          }
        }
      });
    }

    for (final radius in [
      0.0,
      -1.0,
      double.nan,
      double.infinity,
      double.negativeInfinity,
    ]) {
      test('rejects a radius of $radius as invalid', () async {
        addTearDown(controller.dispose);
        final fix = await acquire(makeFix());

        expect(
          create(fix, radius: radius),
          failsWith(PlaceRuleMappingFailureReason.invalidRule),
        );
      });
    }
  });

  group('model validation', () {
    final invalidInputs =
        <String, PlaceRuleMappingResult Function(LocationFix)>{
          'a blank ID': (fix) => create(fix, id: ' '),
          'a blank label': (fix) => create(fix, label: ' '),
          'an unknown category': (fix) => create(fix, categoryId: 'unknown'),
        };

    for (final MapEntry(key: name, value: map) in invalidInputs.entries) {
      test('rejects $name', () async {
        addTearDown(controller.dispose);
        final fix = await acquire(makeFix());

        expect(map(fix), failsWith(PlaceRuleMappingFailureReason.invalidRule));
      });
    }
  });

  test('reports the first applicable failure', () async {
    addTearDown(controller.dispose);
    final selected = makeFix();

    // Every input is unsuitable; each step fixes the reported problem.
    expect(
      create(selected, id: '', radius: 1),
      failsWith(PlaceRuleMappingFailureReason.locationUnavailable),
    );

    final current = await acquire(makeFix());
    expect(
      create(selected, id: '', radius: 1),
      failsWith(PlaceRuleMappingFailureReason.selectionChanged),
    );
    expect(
      create(current, id: '', radius: 1),
      failsWith(PlaceRuleMappingFailureReason.invalidRule),
    );
    expect(
      create(current, radius: 1),
      failsWith(PlaceRuleMappingFailureReason.radiusTooSmallForAccuracy),
    );
  });

  test('provides a distinct Greek message without values', () {
    final messages = {
      for (final reason in PlaceRuleMappingFailureReason.values)
        PlaceRuleMappingFailure(reason).message,
    };

    expect(messages, hasLength(PlaceRuleMappingFailureReason.values.length));
    for (final message in messages) {
      expect(message, matches(RegExp(r'^[Α-Ωα-ωΆ-ώ .,]+$')));
    }
  });

  test('has no effect on the controller or the fix', () async {
    addTearDown(controller.dispose);
    final fix = await acquire(makeFix());
    var notifications = 0;
    controller.addListener(() => notifications++);

    create(fix);
    create(fix, id: '');
    create(fix, radius: 1);
    create(makeFix());
    relocate(fix);

    expect(readCount, 1);
    expect(notifications, 0);
    expect(controller.state, LocationState.success);
    expect(controller.fix, same(fix));
    expect(controller.usableFix, same(fix));
    expect(fix.latitude, 35.123456789012);
    expect(fix.longitude, 33.987654321098);
    expect(fix.accuracyMeters, 25);
  });
}
