import 'dart:async';

import 'package:flutter_test/flutter_test.dart';

import 'package:ovolo/features/location/location_controller.dart';
import 'package:ovolo/features/location/services/location_service.dart';

void main() {
  late DateTime now;
  late LocationController controller;
  late Future<LocationReadResult> Function() read;
  late int readCount;

  LocationFix makeFix({
    DateTime? timestamp,
    double? accuracy = 12,
    LocationPrecision precision = LocationPrecision.precise,
    bool mocked = false,
  }) {
    return LocationFix(
      latitude: 35.17,
      longitude: 33.36,
      accuracyMeters: accuracy,
      timestamp: timestamp ?? now,
      precision: precision,
      isMocked: mocked,
    );
  }

  setUp(() {
    now = DateTime.utc(2026, 12, 31, 12);
    readCount = 0;

    read = () async => LocationReadSuccess(makeFix());

    controller = LocationController(
      readLocation: () {
        readCount++;
        return read();
      },
      now: () => now,
    );
  });

  test('starts idle without requesting location', () {
    addTearDown(controller.dispose);

    expect(controller.state, LocationState.idle);
    expect(controller.fix, isNull);
    expect(controller.failureReason, isNull);
    expect(controller.errorMessage, isNull);
    expect(controller.qualityIssues, isEmpty);
    expect(controller.canRequestLocation, isTrue);
    expect(controller.canUseFix, isFalse);
    expect(readCount, 0);
  });

  test('notifies loading and success in order', () async {
    addTearDown(controller.dispose);

    final states = <LocationState>[];

    controller.addListener(() => states.add(controller.state));

    final pending = Completer<LocationReadResult>();

    read = () => pending.future;

    final request = controller.requestLocation();

    expect(controller.state, LocationState.loading);
    expect(controller.isLoading, isTrue);
    expect(controller.canRequestLocation, isFalse);
    expect(controller.canUseFix, isFalse);

    final fix = makeFix();

    pending.complete(LocationReadSuccess(fix));

    await request;

    expect(states, [LocationState.loading, LocationState.success]);

    expect(controller.fix, same(fix));
    expect(controller.usableFix, same(fix));
    expect(controller.canUseFix, isTrue);
    expect(controller.errorMessage, isNull);
    expect(controller.qualityIssues, isEmpty);
  });

  test('ignores overlapping requests', () async {
    addTearDown(controller.dispose);

    final pending = Completer<LocationReadResult>();

    read = () => pending.future;

    final first = controller.requestLocation();

    await controller.requestLocation();
    await controller.requestLocation();

    expect(readCount, 1);

    pending.complete(LocationReadSuccess(makeFix()));

    await first;

    expect(controller.state, LocationState.success);
  });

  test('handles every service failure with a message', () async {
    addTearDown(controller.dispose);

    for (final reason in LocationFailureReason.values) {
      read = () async => LocationReadFailure(reason);

      await controller.requestLocation();

      expect(controller.state, LocationState.failure);
      expect(controller.failureReason, reason);
      expect(controller.errorMessage, isNotEmpty);
      expect(controller.fix, isNull);
      expect(controller.canUseFix, isFalse);
      expect(controller.canRequestLocation, isTrue);
    }
  });

  test('clears failure after successful retry', () async {
    addTearDown(controller.dispose);

    read = () async =>
        const LocationReadFailure(LocationFailureReason.permissionDenied);

    await controller.requestLocation();

    expect(controller.state, LocationState.failure);

    read = () async => LocationReadSuccess(makeFix());

    await controller.requestLocation();

    expect(controller.state, LocationState.success);
    expect(controller.failureReason, isNull);
    expect(controller.errorMessage, isNull);
    expect(controller.canUseFix, isTrue);
  });

  test('handles unexpected read exceptions safely', () async {
    addTearDown(controller.dispose);

    read = () async {
      throw StateError('internal test exception');
    };

    await controller.requestLocation();

    expect(controller.state, LocationState.failure);

    expect(controller.failureReason, LocationFailureReason.failure);

    expect(controller.errorMessage, isNot(contains('internal test exception')));
  });

  test('clears a completed location selection', () async {
    addTearDown(controller.dispose);

    await controller.requestLocation();

    var notifications = 0;

    controller.addListener(() => notifications++);

    controller.clear();

    expect(controller.state, LocationState.idle);
    expect(controller.fix, isNull);
    expect(controller.qualityIssues, isEmpty);
    expect(controller.canUseFix, isFalse);
    expect(notifications, 1);

    controller.clear();

    expect(notifications, 1);
  });

  test('does not pretend to cancel a pending read', () async {
    addTearDown(controller.dispose);

    final pending = Completer<LocationReadResult>();

    read = () => pending.future;

    final request = controller.requestLocation();

    controller.clear();

    expect(controller.state, LocationState.loading);
    expect(controller.canRequestLocation, isFalse);

    pending.complete(LocationReadSuccess(makeFix()));

    await request;

    expect(controller.state, LocationState.success);
  });

  test('rechecks freshness as time passes', () async {
    addTearDown(controller.dispose);

    await controller.requestLocation();

    expect(controller.canUseFix, isTrue);

    now = now.add(const Duration(seconds: 60));

    expect(controller.canUseFix, isTrue);

    now = now.add(const Duration(seconds: 1));

    expect(controller.state, LocationState.success);

    expect(controller.qualityIssues, contains(LocationQualityIssue.stale));

    expect(controller.fix, isNotNull);
    expect(controller.usableFix, isNull);
  });

  test('rejects excessive future timestamps', () async {
    addTearDown(controller.dispose);

    read = () async => LocationReadSuccess(
      makeFix(timestamp: now.add(const Duration(seconds: 5))),
    );

    await controller.requestLocation();

    expect(controller.canUseFix, isTrue);

    read = () async => LocationReadSuccess(
      makeFix(timestamp: now.add(const Duration(seconds: 6))),
    );

    await controller.requestLocation();

    expect(
      controller.qualityIssues,
      contains(LocationQualityIssue.futureTimestamp),
    );

    expect(controller.canUseFix, isFalse);
  });

  test('evaluates horizontal accuracy conservatively', () async {
    addTearDown(controller.dispose);

    for (final accuracy in <double?>[null, 0, 51, 1500]) {
      read = () async => LocationReadSuccess(makeFix(accuracy: accuracy));

      await controller.requestLocation();

      final expected = accuracy == null || accuracy == 0
          ? LocationQualityIssue.unknownAccuracy
          : LocationQualityIssue.lowAccuracy;

      expect(controller.qualityIssues, [expected]);
      expect(controller.canUseFix, isFalse);
      expect(controller.fix, isNotNull);
    }

    read = () async => LocationReadSuccess(makeFix(accuracy: 50));

    await controller.requestLocation();

    expect(controller.canUseFix, isTrue);
  });

  test('does not treat approximate authorization as precise', () async {
    addTearDown(controller.dispose);

    for (final precision in [
      LocationPrecision.approximate,
      LocationPrecision.unknown,
    ]) {
      read = () async => LocationReadSuccess(makeFix(precision: precision));

      await controller.requestLocation();

      expect(controller.canUseFix, isFalse);
      expect(controller.qualityMessages, isNotEmpty);

      final expected = precision == LocationPrecision.approximate
          ? LocationQualityIssue.approximate
          : LocationQualityIssue.unknownPrecision;

      expect(controller.qualityIssues, [expected]);
    }
  });

  test('discloses mocked locations for emulator testing', () async {
    addTearDown(controller.dispose);

    read = () async => LocationReadSuccess(makeFix(mocked: true));

    await controller.requestLocation();

    expect(controller.qualityIssues, [LocationQualityIssue.mocked]);

    expect(controller.qualityMessages, isNotEmpty);
    expect(controller.canUseFix, isTrue);

    expect(() => controller.qualityIssues.clear(), throwsUnsupportedError);

    expect(() => controller.qualityMessages.clear(), throwsUnsupportedError);
  });

  test('does not notify after disposal during a read', () async {
    final pending = Completer<LocationReadResult>();

    read = () => pending.future;

    var notifications = 0;

    controller.addListener(() => notifications++);

    final request = controller.requestLocation();

    expect(notifications, 1);

    controller.dispose();

    pending.complete(LocationReadSuccess(makeFix()));

    await request;

    expect(notifications, 1);
    expect(controller.fix, isNull);
    expect(controller.canUseFix, isFalse);
  });

  test('does not start requests after disposal', () async {
    controller.dispose();

    await controller.requestLocation();

    controller.clear();

    expect(readCount, 0);
    expect(controller.canRequestLocation, isFalse);
    expect(controller.canUseFix, isFalse);
  });

  test('removes previous coordinates before retrying', () async {
    addTearDown(controller.dispose);

    await controller.requestLocation();

    expect(controller.fix, isNotNull);
    expect(controller.canUseFix, isTrue);

    final pending = Completer<LocationReadResult>();

    read = () => pending.future;

    final request = controller.requestLocation();

    expect(controller.state, LocationState.loading);
    expect(controller.fix, isNull);
    expect(controller.canUseFix, isFalse);

    pending.complete(const LocationReadFailure(LocationFailureReason.timeout));

    await request;

    expect(controller.state, LocationState.failure);
    expect(controller.fix, isNull);
    expect(controller.canUseFix, isFalse);
  });
}
