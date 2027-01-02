import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:ovolo/features/geofencing/monitoring/location_monitoring_acquisition.dart';
import 'package:ovolo/features/geofencing/monitoring/location_monitoring_gateway.dart';
import 'package:ovolo/features/geofencing/monitoring/location_monitoring_preflight.dart';

final class _FakeGateway implements LocationMonitoringGateway {
  bool serviceEnabled = true;
  LocationPermission permission = LocationPermission.whileInUse;
  LocationAccuracyStatus accuracy = LocationAccuracyStatus.precise;
  int streamCalls = 0;
  int cancelCalls = 0;
  StreamController<Position>? controller;
  Future<LocationPermission>? permissionRequest;
  final Completer<void> permissionRequestSettled = Completer<void>();
  void Function()? onCancel;
  Future<void> Function()? onCancelFuture;
  Object? cancelError;
  bool throwOnCancel = false;

  @override
  Future<bool> isLocationServiceEnabled() async => serviceEnabled;

  @override
  Future<LocationPermission> checkPermission() async => permission;

  @override
  Future<LocationPermission> requestPermission() async {
    final request = permissionRequest;
    if (request == null) {
      return permission;
    }
    try {
      return await request;
    } finally {
      if (!permissionRequestSettled.isCompleted) {
        permissionRequestSettled.complete();
      }
    }
  }

  @override
  Future<LocationAccuracyStatus> getLocationAccuracy() async => accuracy;

  @override
  Stream<Position> watchPositions({required Duration interval}) {
    streamCalls += 1;
    if (throwOnCancel) {
      return _ThrowingCancelStream();
    }
    controller = StreamController<Position>.broadcast(sync: true);
    return _ControlledBroadcastAdapter(
      source: controller!.stream,
      onCancelAsync: () async {
        cancelCalls += 1;
        onCancel?.call();
        await onCancelFuture?.call();
        if (cancelError != null) {
          throw cancelError!;
        }
      },
    );
  }
}

Position _position() => Position(
  latitude: 37.98,
  longitude: 23.73,
  timestamp: DateTime.utc(2027),
  accuracy: 10,
  altitude: 0,
  altitudeAccuracy: 0,
  heading: 0,
  headingAccuracy: 0,
  speed: 0,
  speedAccuracy: 0,
  isMocked: false,
  hasAccuracy: true,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'construction is idle and explicit start creates one subscription',
    () async {
      final gateway = _FakeGateway();
      var resumed = true;
      final owner = LocationMonitoringAcquisition(
        gateway: gateway,
        isLifecycleResumed: () => resumed,
      );

      expect(owner.state, LocationMonitoringState.off);
      expect(owner.hasExplicitIntent, isFalse);
      expect(gateway.streamCalls, 0);

      expect(await owner.start(), LocationPreflightOutcome.ready);
      expect(owner.state, LocationMonitoringState.monitoring);
      expect(owner.hasExplicitIntent, isTrue);
      expect(gateway.streamCalls, 1);

      await owner.stop();
      expect(owner.state, LocationMonitoringState.off);
      expect(owner.hasExplicitIntent, isFalse);
    },
  );

  test('inactive suspends immediately and resume performs only a non-prompting check', () async {
    final gateway = _FakeGateway();
    var resumed = true;
    final preflight = LocationMonitoringPreflight(
      gateway: gateway,
      tryAcquirePermissionRequest: () {
        return () {};
      },
    );
    final owner = LocationMonitoringAcquisition(
      gateway: gateway,
      preflight: preflight,
      isLifecycleResumed: () => resumed,
    );

    await owner.start();
    resumed = false;
    owner.didChangeAppLifecycleState(AppLifecycleState.paused);
    await Future<void>.delayed(Duration.zero);
    expect(owner.state, LocationMonitoringState.suspended);

    resumed = true;
    owner.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await Future<void>.delayed(Duration.zero);
    expect(owner.state, LocationMonitoringState.monitoring);
  });

  test('stop revokes obsolete intent and dispose is idempotent', () async {
    final gateway = _FakeGateway();
    var resumed = true;
    final owner = LocationMonitoringAcquisition(
      gateway: gateway,
      isLifecycleResumed: () => resumed,
    );

    await owner.start();
    await owner.stop();
    await owner.stop();
    await owner.dispose();
    await owner.dispose();

    expect(owner.state, LocationMonitoringState.disposed);
    expect(owner.hasExplicitIntent, isFalse);
    expect(await owner.start(), LocationPreflightOutcome.failure);
  });

  test('detached ends intent and stream event is ignored after stop', () async {
    final gateway = _FakeGateway();
    var resumed = true;
    var positionCalls = 0;
    final owner = LocationMonitoringAcquisition(
      gateway: gateway,
      isLifecycleResumed: () => resumed,
      onPosition: (_, _) => positionCalls += 1,
    );

    await owner.start();
    owner.didChangeAppLifecycleState(AppLifecycleState.detached);
    await Future<void>.delayed(Duration.zero);

    gateway.controller?.add(_position());
    await Future<void>.delayed(Duration.zero);
    expect(owner.hasExplicitIntent, isFalse);
    expect(owner.state, LocationMonitoringState.off);
    expect(positionCalls, 0);
  });

  test('stream construction failure closes fail closed', () async {
    final gateway = _ThrowingStreamGateway();
    var resumed = true;
    final owner = LocationMonitoringAcquisition(
      gateway: gateway,
      isLifecycleResumed: () => resumed,
    );

    expect(await owner.start(), LocationPreflightOutcome.failure);
    expect(owner.state, LocationMonitoringState.failure);
  });

  test('denied explicit start remains blocked and creates no stream', () async {
    final gateway = _FakeGateway()..permission = LocationPermission.denied;
    var resumed = true;
    final owner = LocationMonitoringAcquisition(
      gateway: gateway,
      preflight: LocationMonitoringPreflight(
        gateway: gateway,
        tryAcquirePermissionRequest: () => () {},
      ),
      isLifecycleResumed: () => resumed,
    );

    expect(await owner.start(), LocationPreflightOutcome.permissionDenied);
    expect(owner.state, LocationMonitoringState.blocked);
    expect(owner.hasExplicitIntent, isTrue);
    expect(gateway.streamCalls, 0);
  });

  test(
    'explicit stop while preflight is pending revokes obsolete ready result',
    () async {
      final gateway = _FakeGateway();
      gateway.permission = LocationPermission.denied;
      var resumed = true;
      final permissionCheck = Completer<LocationPermission>();
      gateway.permissionRequest = permissionCheck.future;
      final owner = LocationMonitoringAcquisition(
        gateway: gateway,
        preflight: LocationMonitoringPreflight(
          gateway: gateway,
          tryAcquirePermissionRequest: () => () {},
        ),
        isLifecycleResumed: () => resumed,
      );

      final start = owner.start();
      await Future<void>.delayed(Duration.zero);
      await owner.stop();
      permissionCheck.complete(LocationPermission.denied);

      expect(await start, LocationPreflightOutcome.interrupted);
      expect(owner.state, LocationMonitoringState.off);
      expect(gateway.streamCalls, 0);
    },
  );

  test(
    'rapid stop and restart waits for cancellation before replacement',
    () async {
      final gateway = _FakeGateway();
      var resumed = true;
      final firstCancel = Completer<void>();
      gateway.onCancelFuture = () => firstCancel.future;
      final owner = LocationMonitoringAcquisition(
        gateway: gateway,
        isLifecycleResumed: () => resumed,
      );

      await owner.start();
      final stop = owner.stop();
      await Future<void>.delayed(Duration.zero);
      expect(gateway.streamCalls, 1);

      firstCancel.complete();
      await stop;
      final restart = owner.start();
      expect(await restart, LocationPreflightOutcome.ready);
      expect(gateway.streamCalls, 2);
    },
  );

  test('stream error and done fail closed and ignore late positions', () async {
    for (final terminal in [false, true]) {
      final gateway = _FakeGateway();
      var resumed = true;
      var positionCalls = 0;
      final owner = LocationMonitoringAcquisition(
        gateway: gateway,
        isLifecycleResumed: () => resumed,
        onPosition: (_, _) => positionCalls += 1,
      );

      await owner.start();
      if (terminal) {
        gateway.controller!.close();
      } else {
        gateway.controller!.addError(StateError('provider failure'));
      }
      await Future<void>.delayed(Duration.zero);
      if (!terminal) {
        gateway.controller?.add(_position());
        await Future<void>.delayed(Duration.zero);
      }

      expect(owner.state, LocationMonitoringState.failure);
      expect(positionCalls, 0);
    }
  });

  test(
    'receipt timestamps use an acquisition-relative monotonic clock',
    () async {
      final gateway = _FakeGateway();
      var elapsed = Duration(seconds: 100);
      Duration received = Duration.zero;
      final owner = LocationMonitoringAcquisition(
        gateway: gateway,
        isLifecycleResumed: () => true,
        monotonicClock: () => elapsed,
        onPosition: (_, value) => received = value,
      );

      await owner.start();
      elapsed = Duration(seconds: 105);
      gateway.controller!.add(_position());
      await Future<void>.delayed(Duration.zero);

      expect(received, const Duration(seconds: 5));
    },
  );

  test(
    'cancellation failure establishes diagnostic failure and blocks restart',
    () async {
      final gateway = _FakeGateway();
      var resumed = true;
      gateway.throwOnCancel = true;
      final owner = LocationMonitoringAcquisition(
        gateway: gateway,
        isLifecycleResumed: () => resumed,
      );

      await owner.start();
      await owner.stop();

      expect(owner.state, LocationMonitoringState.failure);
      expect(await owner.start(), LocationPreflightOutcome.failure);
    },
  );

  test('repeated start while monitoring preserves active callbacks and never opens a second stream', () async {
    final gateway = _FakeGateway();
    var receivedCount = 0;
    final owner = LocationMonitoringAcquisition(
      gateway: gateway,
      isLifecycleResumed: () => true,
      onPosition: (_, _) => receivedCount += 1,
    );

    expect(await owner.start(), LocationPreflightOutcome.ready);
    expect(gateway.streamCalls, 1);

    // Repeated start must NOT increment generation or break active subscription callbacks.
    expect(await owner.start(), LocationPreflightOutcome.ready);
    expect(gateway.streamCalls, 1);

    gateway.controller!.add(_position());
    expect(receivedCount, 1);
    await owner.dispose();
  });

  test('unknown null lifecycle is ineligible and unrelated lifecycle transitions while off keep state off', () async {
    final gateway = _FakeGateway();
    // Do not inject isLifecycleResumed and do not deliver resumed: lifecycle is unknown.
    final owner = LocationMonitoringAcquisition(gateway: gateway);

    owner.didChangeAppLifecycleState(AppLifecycleState.paused);
    expect(owner.state, LocationMonitoringState.off);
    owner.didChangeAppLifecycleState(AppLifecycleState.inactive);
    expect(owner.state, LocationMonitoringState.off);
    owner.didChangeAppLifecycleState(AppLifecycleState.hidden);
    expect(owner.state, LocationMonitoringState.off);
    owner.didChangeAppLifecycleState(AppLifecycleState.detached);
    expect(owner.state, LocationMonitoringState.off);

    // Starting while lifecycle is not resumed fails closed to suspended.
    final freshOwner = LocationMonitoringAcquisition(gateway: gateway);
    expect(await freshOwner.start(), LocationPreflightOutcome.interrupted);
    expect(freshOwner.state, LocationMonitoringState.suspended);
    expect(gateway.streamCalls, 0);

    // Once resumed is explicitly delivered, non-prompting resume activates monitoring.
    freshOwner.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await Future<void>.microtask(() {});
    await Future<void>.microtask(() {});
    await Future<void>.microtask(() {});
    expect(freshOwner.state, LocationMonitoringState.monitoring);
    expect(gateway.streamCalls, 1);

    await owner.dispose();
    await freshOwner.dispose();
  });

  test('enableAfterRuleUpdate never creates explicit intent after stop or detached', () async {
    final gateway = _FakeGateway();
    final owner = LocationMonitoringAcquisition(
      gateway: gateway,
      isLifecycleResumed: () => true,
    );

    // Before start.
    await owner.enableAfterRuleUpdate();
    expect(owner.hasExplicitIntent, isFalse);
    expect(owner.state, LocationMonitoringState.off);
    expect(gateway.streamCalls, 0);

    // After explicit stop.
    expect(await owner.start(), LocationPreflightOutcome.ready);
    await owner.stop();
    await owner.enableAfterRuleUpdate();
    expect(owner.hasExplicitIntent, isFalse);
    expect(owner.state, LocationMonitoringState.off);
    expect(gateway.streamCalls, 1);

    // After detached.
    expect(await owner.start(), LocationPreflightOutcome.ready);
    owner.didChangeAppLifecycleState(AppLifecycleState.detached);
    await Future<void>.microtask(() {});
    await owner.enableAfterRuleUpdate();
    expect(owner.hasExplicitIntent, isFalse);
    expect(gateway.streamCalls, 2);
    await owner.dispose();
  });

  test('resume while permission dialog or cancellation is pending waits for settlement before starting', () async {
    final gateway = _FakeGateway()..permission = LocationPermission.denied;
    final permDialog = Completer<LocationPermission>();
    gateway.permissionRequest = permDialog.future;

    var resumed = true;
    final owner = LocationMonitoringAcquisition(
      gateway: gateway,
      preflight: LocationMonitoringPreflight(
        gateway: gateway,
        isAndroidSupported: () => true,
        tryAcquirePermissionRequest: () => () {},
      ),
      isLifecycleResumed: () => resumed,
    );

    final startFuture = owner.start();
    await Future<void>.microtask(() {});
    await Future<void>.microtask(() {});

    // Permission dialog moves app to inactive, then resumed BEFORE permission Future settles.
    resumed = false;
    owner.didChangeAppLifecycleState(AppLifecycleState.inactive);
    resumed = true;
    final resumeFuture = owner.resumeAfterSuspension();
    await Future<void>.microtask(() {});
    expect(gateway.streamCalls, 0);

    // Now grant permission and settle the pending Future.
    gateway.permission = LocationPermission.whileInUse;
    permDialog.complete(LocationPermission.whileInUse);
    expect(await startFuture, LocationPreflightOutcome.interrupted);
    await resumeFuture;
    expect(owner.state, LocationMonitoringState.monitoring);
    expect(gateway.streamCalls, 1);

    // Pause with gated cancellation, then resume BEFORE cancellation settles.
    final cancelGate = Completer<void>();
    gateway.onCancelFuture = () => cancelGate.future;
    resumed = false;
    owner.didChangeAppLifecycleState(AppLifecycleState.paused);
    await Future<void>.microtask(() {});
    expect(owner.isCancellationInProgress, isTrue);

    resumed = true;
    final resumeDuringCancel = owner.resumeAfterSuspension();
    await Future<void>.microtask(() {});
    expect(gateway.streamCalls, 1); // Must NOT open competing stream!

    cancelGate.complete();
    await resumeDuringCancel;
    expect(owner.state, LocationMonitoringState.monitoring);
    expect(gateway.streamCalls, 2);

    await owner.dispose();
  });

  test('stop and dispose during synchronous stream.listen startup cancel the subsequently returned subscription', () async {
    late LocationMonitoringAcquisition owner;
    final cancelGate1 = Completer<void>();
    var cancelCalls1 = 0;
    final sub1 = _ControlledSubscription(
      onCancelAsync: () async {
        cancelCalls1 += 1;
        await cancelGate1.future;
      },
    );

    final gateway1 = _SyncListenGateway(
      onListen: () {
        // Trigger stop synchronously BEFORE stream.listen() returns sub1!
        unawaited(owner.stop());
      },
      subscription: sub1,
    );
    owner = LocationMonitoringAcquisition(
      gateway: gateway1,
      isLifecycleResumed: () => true,
    );

    final startFuture = owner.start();
    await Future<void>.microtask(() {});
    await Future<void>.microtask(() {});
    await Future<void>.microtask(() {});
    expect(cancelCalls1, 1);
    expect(owner.isCancellationInProgress, isTrue);
    cancelGate1.complete();
    expect(await startFuture, LocationPreflightOutcome.interrupted);
    expect(owner.isCancellationInProgress, isFalse);
    expect(owner.state, LocationMonitoringState.off);
    await owner.dispose();

    // Repeat for dispose() during synchronous stream.listen() startup.
    late LocationMonitoringAcquisition owner2;
    final cancelGate2 = Completer<void>();
    var cancelCalls2 = 0;
    final sub2 = _ControlledSubscription(
      onCancelAsync: () async {
        cancelCalls2 += 1;
        await cancelGate2.future;
      },
    );
    final gateway2 = _SyncListenGateway(
      onListen: () {
        unawaited(owner2.dispose());
      },
      subscription: sub2,
    );
    owner2 = LocationMonitoringAcquisition(
      gateway: gateway2,
      isLifecycleResumed: () => true,
    );

    final startFuture2 = owner2.start();
    await Future<void>.microtask(() {});
    await Future<void>.microtask(() {});
    await Future<void>.microtask(() {});
    expect(cancelCalls2, 1);
    expect(owner2.isCancellationInProgress, isTrue);
    cancelGate2.complete();
    expect(await startFuture2, LocationPreflightOutcome.interrupted);
    expect(owner2.state, LocationMonitoringState.disposed);
  });
}

final class _ControlledBroadcastAdapter extends Stream<Position> {
  _ControlledBroadcastAdapter({
    required this.source,
    required this.onCancelAsync,
  });

  final Stream<Position> source;
  final Future<void> Function() onCancelAsync;

  @override
  StreamSubscription<Position> listen(
    void Function(Position event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) {
    final inner = source.listen(
      onData,
      onError: onError,
      onDone: onDone,
      cancelOnError: cancelOnError,
    );
    return _GatedSubscription(inner: inner, onCancelAsync: onCancelAsync);
  }
}

final class _GatedSubscription implements StreamSubscription<Position> {
  _GatedSubscription({required this.inner, required this.onCancelAsync});

  final StreamSubscription<Position> inner;
  final Future<void> Function() onCancelAsync;

  @override
  Future<void> cancel() async {
    await inner.cancel();
    await onCancelAsync();
  }

  @override
  Future<E> asFuture<E>([E? futureValue]) => inner.asFuture<E>(futureValue);

  @override
  bool get isPaused => inner.isPaused;

  @override
  void onData(void Function(Position data)? handleData) =>
      inner.onData(handleData);

  @override
  void onError(Function? handleError) => inner.onError(handleError);

  @override
  void onDone(void Function()? handleDone) => inner.onDone(handleDone);

  @override
  void pause([Future<void>? resumeSignal]) => inner.pause(resumeSignal);

  @override
  void resume() => inner.resume();
}

final class _SyncListenGateway extends _FakeGateway {
  _SyncListenGateway({required this.onListen, required this.subscription});

  final void Function() onListen;
  final StreamSubscription<Position> subscription;

  @override
  Stream<Position> watchPositions({required Duration interval}) {
    streamCalls += 1;
    return _SyncListenStream(onListen: onListen, subscription: subscription);
  }
}

final class _SyncListenStream extends Stream<Position> {
  _SyncListenStream({required this.onListen, required this.subscription});

  final void Function() onListen;
  final StreamSubscription<Position> subscription;

  @override
  StreamSubscription<Position> listen(
    void Function(Position event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) {
    onListen();
    return subscription;
  }
}

final class _ControlledSubscription implements StreamSubscription<Position> {
  _ControlledSubscription({required this.onCancelAsync});

  final Future<void> Function() onCancelAsync;

  @override
  Future<void> cancel() => onCancelAsync();

  @override
  Future<E> asFuture<E>([E? futureValue]) => Future<E>.value(futureValue);

  @override
  bool get isPaused => false;

  @override
  void onData(void Function(Position data)? handleData) {}

  @override
  void onError(Function? handleError) {}

  @override
  void onDone(void Function()? handleDone) {}

  @override
  void pause([Future<void>? resumeSignal]) {}

  @override
  void resume() {}
}

final class _ThrowingStreamGateway extends _FakeGateway {
  @override
  Stream<Position> watchPositions({required Duration interval}) {
    throw StateError('stream construction failed');
  }
}

final class _ThrowingCancelStream extends Stream<Position> {
  @override
  StreamSubscription<Position> listen(
    void Function(Position event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => _ThrowingCancelSubscription();
}

final class _ThrowingCancelSubscription
    implements StreamSubscription<Position> {
  @override
  Future<void> cancel() =>
      Future<void>.error(StateError('native teardown uncertain'));

  @override
  Future<E> asFuture<E>([E? futureValue]) => Future<E>.value(futureValue);

  @override
  bool get isPaused => false;

  @override
  void onData(void Function(Position data)? handleData) {}

  @override
  void onError(Function? handleError) {}

  @override
  void onDone(void Function()? handleDone) {}

  @override
  void pause([Future<void>? resumeSignal]) {}

  @override
  void resume() {}
}
