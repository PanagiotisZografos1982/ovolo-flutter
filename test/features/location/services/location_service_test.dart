import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';

import 'package:ovolo/features/location/services/location_service.dart';

final _timestamp = DateTime.utc(2026, 12, 31, 12);

Position _position({
  double latitude = 35.17,
  double longitude = 33.36,
  double accuracy = 12,
  bool hasAccuracy = true,
  bool isMocked = false,
}) {
  return Position(
    latitude: latitude,
    longitude: longitude,
    timestamp: _timestamp,
    accuracy: accuracy,
    hasAccuracy: hasAccuracy,
    altitude: 0,
    altitudeAccuracy: 0,
    heading: 0,
    headingAccuracy: 0,
    speed: 0,
    speedAccuracy: 0,
    isMocked: isMocked,
  );
}

final class _FakeGateway implements LocationGateway {
  bool enabled = true;

  LocationPermission permission = LocationPermission.whileInUse;

  LocationPermission requestedPermission = LocationPermission.whileInUse;

  LocationAccuracyStatus accuracyStatus = LocationAccuracyStatus.precise;

  Position position = _position();

  Object? positionError;
  Future<Position>? pendingPosition;
  Duration? receivedTimeout;

  final calls = <String>[];

  @override
  Future<bool> isServiceEnabled() async {
    calls.add('service');
    return enabled;
  }

  @override
  Future<LocationPermission> checkPermission() async {
    calls.add('checkPermission');
    return permission;
  }

  @override
  Future<LocationPermission> requestPermission() async {
    calls.add('requestPermission');
    return requestedPermission;
  }

  @override
  Future<LocationAccuracyStatus> getLocationAccuracy() async {
    calls.add('accuracy');
    return accuracyStatus;
  }

  @override
  Future<Position> getCurrentPosition({required Duration timeLimit}) async {
    calls.add('position');
    receivedTimeout = timeLimit;

    final error = positionError;

    if (error != null) {
      throw error;
    }

    final pending = pendingPosition;

    if (pending != null) {
      return await pending;
    }

    return position;
  }
}

void main() {
  late _FakeGateway gateway;
  late LocationService service;

  setUp(() {
    gateway = _FakeGateway();
    service = LocationService(gateway: gateway);
  });

  LocationFix expectSuccess(LocationReadResult result) {
    expect(result, isA<LocationReadSuccess>());
    return (result as LocationReadSuccess).fix;
  }

  void expectFailure(
    LocationReadResult result,
    LocationFailureReason expected,
  ) {
    expect(result, isA<LocationReadFailure>());

    expect((result as LocationReadFailure).reason, expected);
  }

  test('returns a precise authorized location fix', () async {
    final fix = expectSuccess(await service.readCurrentLocation());

    expect(fix.latitude, 35.17);
    expect(fix.longitude, 33.36);
    expect(fix.accuracyMeters, 12);
    expect(fix.timestamp, _timestamp);
    expect(fix.precision, LocationPrecision.precise);
    expect(fix.isMocked, isFalse);

    expect(gateway.calls, [
      'service',
      'checkPermission',
      'accuracy',
      'position',
    ]);

    expect(gateway.receivedTimeout, const Duration(seconds: 20));
  });

  test('preserves approximate authorization and accuracy', () async {
    gateway.accuracyStatus = LocationAccuracyStatus.reduced;
    gateway.position = _position(accuracy: 1500);

    final fix = expectSuccess(await service.readCurrentLocation());

    expect(fix.precision, LocationPrecision.approximate);
    expect(fix.accuracyMeters, 1500);
  });

  test('preserves unknown accuracy and mocked status', () async {
    gateway.accuracyStatus = LocationAccuracyStatus.unknown;

    gateway.position = _position(
      accuracy: 0,
      hasAccuracy: false,
      isMocked: true,
    );

    final fix = expectSuccess(await service.readCurrentLocation());

    expect(fix.precision, LocationPrecision.unknown);
    expect(fix.accuracyMeters, isNull);
    expect(fix.isMocked, isTrue);
  });

  test('stops when location services are disabled', () async {
    gateway.enabled = false;

    expectFailure(
      await service.readCurrentLocation(),
      LocationFailureReason.serviceDisabled,
    );

    expect(gateway.calls, ['service']);
  });

  test('requests permission once when initially denied', () async {
    gateway.permission = LocationPermission.denied;

    expectSuccess(await service.readCurrentLocation());

    expect(gateway.calls, [
      'service',
      'checkPermission',
      'requestPermission',
      'accuracy',
      'position',
    ]);
  });

  test('stops if the user denies permission', () async {
    gateway.permission = LocationPermission.denied;
    gateway.requestedPermission = LocationPermission.denied;

    expectFailure(
      await service.readCurrentLocation(),
      LocationFailureReason.permissionDenied,
    );

    expect(gateway.calls, ['service', 'checkPermission', 'requestPermission']);
  });

  test('does not request permanently denied permission', () async {
    gateway.permission = LocationPermission.deniedForever;

    expectFailure(
      await service.readCurrentLocation(),
      LocationFailureReason.permissionDeniedForever,
    );

    expect(gateway.calls, ['service', 'checkPermission']);
  });

  test('handles permanent denial after requesting', () async {
    gateway.permission = LocationPermission.denied;
    gateway.requestedPermission = LocationPermission.deniedForever;

    expectFailure(
      await service.readCurrentLocation(),
      LocationFailureReason.permissionDeniedForever,
    );

    expect(gateway.calls, ['service', 'checkPermission', 'requestPermission']);
  });

  test('does not read with an undetermined permission', () async {
    gateway.permission = LocationPermission.unableToDetermine;

    expectFailure(
      await service.readCurrentLocation(),
      LocationFailureReason.permissionUnavailable,
    );

    expect(gateway.calls, ['service', 'checkPermission']);
  });

  test('accepts existing always permission for one fix', () async {
    gateway.permission = LocationPermission.always;

    expectSuccess(await service.readCurrentLocation());

    expect(gateway.calls, [
      'service',
      'checkPermission',
      'accuracy',
      'position',
    ]);
  });

  test('handles position timeout and permits retry', () async {
    service = LocationService(
      gateway: gateway,
      positionTimeout: const Duration(seconds: 5),
    );

    gateway.positionError = TimeoutException('test timeout');

    expectFailure(
      await service.readCurrentLocation(),
      LocationFailureReason.timeout,
    );

    expect(gateway.receivedTimeout, const Duration(seconds: 5));

    gateway.positionError = null;

    expectSuccess(await service.readCurrentLocation());
  });

  test('handles services disabled during acquisition', () async {
    gateway.positionError = LocationServiceDisabledException();

    expectFailure(
      await service.readCurrentLocation(),
      LocationFailureReason.serviceDisabled,
    );
  });

  test('handles permission revoked during acquisition', () async {
    gateway.positionError = PermissionDeniedException('test denial');

    expectFailure(
      await service.readCurrentLocation(),
      LocationFailureReason.permissionDenied,
    );
  });

  test('rejects invalid coordinates and reported accuracy', () async {
    for (final invalid in [
      _position(latitude: 91),
      _position(latitude: double.nan),
      _position(longitude: 181),
      _position(longitude: double.infinity),
      _position(accuracy: -1),
      _position(accuracy: double.nan),
      _position(accuracy: double.infinity),
    ]) {
      gateway.position = invalid;

      expectFailure(
        await service.readCurrentLocation(),
        LocationFailureReason.invalidFix,
      );
    }

    gateway.position = _position();

    expectSuccess(await service.readCurrentLocation());
  });

  test('rejects overlapping requests on the same instance', () async {
    final pending = Completer<Position>();

    gateway.pendingPosition = pending.future;

    final first = service.readCurrentLocation();

    expectFailure(
      await service.readCurrentLocation(),
      LocationFailureReason.busy,
    );

    pending.complete(_position());

    expectSuccess(await first);

    expect(gateway.calls.where((call) => call == 'position').length, 1);

    gateway.pendingPosition = null;

    expectSuccess(await service.readCurrentLocation());
  });

  test('handles unexpected failures and allows retry', () async {
    gateway.positionError = StateError('test failure');

    expectFailure(
      await service.readCurrentLocation(),
      LocationFailureReason.failure,
    );

    gateway.positionError = null;

    expectSuccess(await service.readCurrentLocation());
  });

  test('rejects nonpositive position timeouts', () {
    for (final invalid in [Duration.zero, const Duration(seconds: -1)]) {
      expect(
        () => LocationService(gateway: gateway, positionTimeout: invalid),
        throwsArgumentError,
      );
    }
  });
}
