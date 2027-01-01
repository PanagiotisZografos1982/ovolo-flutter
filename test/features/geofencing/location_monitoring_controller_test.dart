import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ovolo/core/models/place_rule.dart';
import 'package:ovolo/features/geofencing/domain/geofence_event.dart';
import 'package:ovolo/features/geofencing/location_monitoring_controller.dart';
import 'package:ovolo/features/geofencing/monitoring/location_monitoring_gateway.dart';
import 'package:ovolo/features/geofencing/monitoring/location_monitoring_preflight.dart';
import 'package:ovolo/features/geofencing/monitoring/location_monitoring_runtime.dart';
import 'package:ovolo/features/geofencing/synchronization/place_rules_sync_coordinator.dart';
import 'package:ovolo/features/geofencing/widgets/location_monitoring_control.dart';

final class _Gateway implements LocationMonitoringGateway {
  bool service = true;
  LocationPermission permission = LocationPermission.whileInUse;
  LocationAccuracyStatus accuracy = LocationAccuracyStatus.precise;
  StreamController<Position>? controller;
  int streamCalls = 0;

  @override
  Future<bool> isLocationServiceEnabled() async => service;

  @override
  Future<LocationPermission> checkPermission() async => permission;

  @override
  Future<LocationPermission> requestPermission() async => permission;

  @override
  Future<LocationAccuracyStatus> getLocationAccuracy() async => accuracy;

  @override
  Stream<Position> watchPositions({required Duration interval}) {
    streamCalls += 1;
    controller = StreamController<Position>.broadcast(sync: true);
    return controller!.stream;
  }
}

PlaceRule _rule({String id = 'r1', bool enabled = true}) => PlaceRule(
  id: id,
  placeLabel: 'Καφέ',
  latitude: 37.98,
  longitude: 23.73,
  radiusMeters: 100,
  isEnabled: enabled,
);

Position _pos(double lat, DateTime timestamp) => Position(
  latitude: lat,
  longitude: 23.73,
  timestamp: timestamp,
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

  test('notifies listeners on runtime-driven transitions, keeps deduplication across pause/resume, and guards disposal', () async {
    final gateway = _Gateway();
    final rules = <PlaceRule>[_rule()];
    final coordinator = PlaceRulesSyncCoordinator(
      loadRules: () async => List<PlaceRule>.of(rules),
      insertRule: (r) async => rules.add(r),
      updateRule: (r) async {
        final i = rules.indexWhere((x) => x.id == r.id);
        if (i == -1) return false;
        rules[i] = r;
        return true;
      },
      deleteRule: (id) async {
        rules.removeWhere((x) => x.id == id);
        return true;
      },
    );

    var wall = DateTime.utc(2027, 1, 1, 12, 0, 0);
    var mono = const Duration(seconds: 30);
    var resumed = true;
    final candidateLog = <String>[];
    var emptyBatchDeliveries = 0;

    final runtime = LocationMonitoringRuntime(
      gateway: gateway,
      coordinator: coordinator,
      preflight: LocationMonitoringPreflight(
        gateway: gateway,
        isAndroidSupported: () => true,
      ),
      isLifecycleResumed: () => resumed,
      wallClock: () => wall,
      monotonicClock: () => mono,
    );

    final controller = LocationMonitoringController(
      runtime,
      eventCandidateConsumer: (events) {
        if (events.isEmpty) {
          emptyBatchDeliveries += 1;
        }
        for (final e in events) {
          candidateLog.add('${e.ruleId}:${e.type.name}');
        }
      },
    );

    final observedStates = <LocationRuntimeStatus>[];
    controller.addListener(() => observedStates.add(controller.state));

    // Explicit start notifies starting -> monitoring.
    expect(await controller.start(), LocationPreflightOutcome.ready);
    expect(observedStates, contains(LocationRuntimeStatus.starting));
    expect(observedStates, contains(LocationRuntimeStatus.monitoring));
    expect(controller.canStart, isFalse);
    expect(controller.canStop, isTrue);

    // Establish outside -> entered (1st arrival candidate delivered).
    for (final (sec, lat) in [(5, 38.05), (5, 38.05), (5, 37.98), (5, 37.98)]) {
      wall = wall.add(Duration(seconds: sec));
      mono += Duration(seconds: sec);
      gateway.controller!.add(
        _pos(lat, wall.subtract(const Duration(seconds: 1))),
      );
    }
    expect(candidateLog, ['r1:entered']);
    expect(emptyBatchDeliveries, 0);

    // Lifecycle pause notifies suspended WITHOUT button action; Stop remains available.
    resumed = false;
    controller.didChangeAppLifecycleState(AppLifecycleState.paused);
    await pumpEventQueue();
    expect(controller.state, LocationRuntimeStatus.suspended);
    expect(observedStates.last, LocationRuntimeStatus.suspended);
    expect(controller.canStop, isTrue);
    expect(controller.canStart, isFalse);

    // Lifecycle resume notifies monitoring WITHOUT resetting session deduplication!
    final revBeforeResume = controller.sessionRevision;
    wall = wall.add(const Duration(seconds: 30));
    mono += const Duration(seconds: 30);
    resumed = true;
    controller.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await pumpEventQueue();
    expect(controller.state, LocationRuntimeStatus.monitoring);
    expect(controller.sessionRevision, revBeforeResume);

    // Re-entering r1 after resume is deduplicated (same explicit session).
    for (final (sec, lat) in [(5, 38.05), (5, 38.05), (5, 37.98), (5, 37.98)]) {
      wall = wall.add(Duration(seconds: sec));
      mono += Duration(seconds: sec);
      gateway.controller!.add(
        _pos(lat, wall.subtract(const Duration(seconds: 1))),
      );
    }
    expect(candidateLog, ['r1:entered']);
    expect(emptyBatchDeliveries, 0);

    // Watchdog serviceDisabled notifies blocked without button action.
    gateway.service = false;
    expect(
      await runtime.watchdogCheck(),
      LocationPreflightOutcome.serviceDisabled,
    );
    expect(controller.state, LocationRuntimeStatus.blocked);
    expect(
      controller.greekStatus,
      'Οι υπηρεσίες τοποθεσίας είναι απενεργοποιημένες.',
    );
    expect(controller.canStop, isTrue);
    expect(controller.canStart, isTrue);

    // Shutdown is idempotent and prevents any post-disposal notifications.
    var notificationsAfterShutdown = 0;
    controller.addListener(() => notificationsAfterShutdown += 1);
    await controller.shutdown();
    await controller.shutdown();
    controller.didChangeAppLifecycleState(AppLifecycleState.resumed);
    expect(notificationsAfterShutdown, 0);
    expect(controller.canStart, isFalse);
    expect(controller.canStop, isFalse);
    await coordinator.close();
  });

  test('consumer callback stopping monitoring invalidates subsequent batches immediately', () async {
    final gateway = _Gateway();
    final coordinator = PlaceRulesSyncCoordinator(
      loadRules: () async => [_rule()],
      insertRule: (_) async {},
      updateRule: (_) async => true,
      deleteRule: (_) async => true,
    );
    var wall = DateTime.utc(2027, 1, 1, 12, 0, 0);
    var mono = Duration.zero;
    final delivered = <GeofenceEvent>[];

    final runtime = LocationMonitoringRuntime(
      gateway: gateway,
      coordinator: coordinator,
      preflight: LocationMonitoringPreflight(
        gateway: gateway,
        isAndroidSupported: () => true,
      ),
      isLifecycleResumed: () => true,
      wallClock: () => wall,
      monotonicClock: () => mono,
    );

    late final LocationMonitoringController controller;
    controller = LocationMonitoringController(
      runtime,
      eventCandidateConsumer: (events) {
        delivered.addAll(events);
        // Consumer synchronously triggers stop on first candidate!
        unawaited(controller.stop());
      },
    );

    await controller.start();
    for (final (sec, lat) in [(5, 38.05), (5, 38.05), (5, 37.98), (5, 37.98)]) {
      wall = wall.add(Duration(seconds: sec));
      mono += Duration(seconds: sec);
      gateway.controller!.add(
        _pos(lat, wall.subtract(const Duration(seconds: 1))),
      );
    }
    await pumpEventQueue();
    expect(delivered.map((e) => e.type).toList(), [GeofenceEventType.entered]);
    expect(controller.state, LocationRuntimeStatus.off);
    expect(controller.isAuthorizationActive, isFalse);
    await controller.shutdown();
    await coordinator.close();
  });

  testWidgets(
    'Greek control renders status, action availability, semantics, narrow width, and large text without overflow',
    (tester) async {
      final gateway = _Gateway();
      final coordinator = PlaceRulesSyncCoordinator(
        loadRules: () async => [_rule()],
        insertRule: (_) async {},
        updateRule: (_) async => true,
        deleteRule: (_) async => true,
      );
      final runtime = LocationMonitoringRuntime(
        gateway: gateway,
        coordinator: coordinator,
        preflight: LocationMonitoringPreflight(
          gateway: gateway,
          isAndroidSupported: () => true,
        ),
        isLifecycleResumed: () => true,
        wallClock: () => DateTime.utc(2027),
        monotonicClock: () => Duration.zero,
        scheduleWatchdog: (_, _) => _NoOpTimer(),
      );
      final controller = LocationMonitoringController(runtime);

      final semantics = tester.ensureSemantics();

      await tester.pumpWidget(
        MaterialApp(
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(280, 640),
              textScaler: TextScaler.linear(2.5),
            ),
            child: Scaffold(
              body: SizedBox(
                width: 280,
                child: SingleChildScrollView(
                  child: LocationMonitoringControl(controller: controller),
                ),
              ),
            ),
          ),
        ),
      );

      expect(
        find.text('Η παρακολούθηση είναι απενεργοποιημένη.'),
        findsOneWidget,
      );
      expect(find.text('Ενεργοποίηση παρακολούθησης'), findsOneWidget);
      expect(find.text('Διακοπή παρακολούθησης'), findsNothing);
      expect(
        find.textContaining('Δεν συνεχίζει στο παρασκήνιο'),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);

      // Tap Start -> transitions live to active monitoring with Stop button.
      await tester.ensureVisible(find.text('Ενεργοποίηση παρακολούθησης'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ενεργοποίηση παρακολούθησης'));
      await tester.pumpAndSettle();
      expect(find.text('Η παρακολούθηση είναι ενεργή.'), findsOneWidget);
      expect(find.text('Διακοπή παρακολούθησης'), findsOneWidget);
      expect(find.text('Ενεργοποίηση παρακολούθησης'), findsNothing);
      expect(tester.takeException(), isNull);

      // Tap Stop -> returns cleanly to off state.
      await tester.ensureVisible(find.text('Διακοπή παρακολούθησης'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Διακοπή παρακολούθησης'));
      await tester.runAsync(pumpEventQueue);
      await tester.pumpAndSettle();
      expect(controller.state, LocationRuntimeStatus.off);
      await tester.ensureVisible(
        find.text('Η παρακολούθηση είναι απενεργοποιημένη.'),
      );
      await tester.pumpAndSettle();
      expect(
        find.text('Η παρακολούθηση είναι απενεργοποιημένη.'),
        findsOneWidget,
      );
      expect(find.text('Ενεργοποίηση παρακολούθησης'), findsOneWidget);
      expect(
        tester.getSemantics(
          find.text('Η παρακολούθηση είναι απενεργοποιημένη.'),
        ),
        matchesSemantics(
          label: 'Η παρακολούθηση είναι απενεργοποιημένη.',
          isLiveRegion: true,
        ),
      );
      expect(tester.takeException(), isNull);

      semantics.dispose();
      await controller.shutdown();
      await coordinator.close();
    },
  );

  test('shutdown communicates native cancellation uncertainty and locks restart with Greek diagnostic', () async {
    final gateway = _ThrowingCancelGateway();
    final coordinator = PlaceRulesSyncCoordinator(
      loadRules: () async => [_rule()],
      insertRule: (_) async {},
      updateRule: (_) async => true,
      deleteRule: (_) async => true,
    );
    final runtime = LocationMonitoringRuntime(
      gateway: gateway,
      coordinator: coordinator,
      preflight: LocationMonitoringPreflight(
        gateway: gateway,
        isAndroidSupported: () => true,
      ),
      isLifecycleResumed: () => true,
      wallClock: () => DateTime.utc(2027),
      monotonicClock: () => Duration.zero,
    );
    final controller = LocationMonitoringController(runtime);

    expect(await controller.start(), LocationPreflightOutcome.ready);
    expect(controller.evidenceHealth, LocationEvidenceHealth.awaitingFix);
    expect(controller.greekEvidenceStatus, 'Αναμονή έγκυρου σήματος GPS…');

    await controller.stop();
    expect(controller.hasNativeOwnershipUncertainty, isTrue);
    expect(controller.canStart, isFalse);
    expect(controller.greekStatus, contains('επανεκκίνηση'));

    await controller.shutdown();
    expect(controller.hasNativeOwnershipUncertainty, isTrue);
    await coordinator.close();
  });
}

final class _ThrowingCancelGateway extends _Gateway {
  @override
  Stream<Position> watchPositions({required Duration interval}) {
    streamCalls += 1;
    return _ThrowingCancelStream();
  }
}

final class _ThrowingCancelStream extends Stream<Position> {
  @override
  StreamSubscription<Position> listen(
    void Function(Position event)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => _ThrowingCancelSub();
}

final class _ThrowingCancelSub implements StreamSubscription<Position> {
  @override
  Future<void> cancel() =>
      Future<void>.error(StateError('native cancel failed'));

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

final class _NoOpTimer implements Timer {
  bool _active = true;

  @override
  void cancel() {
    _active = false;
  }

  @override
  bool get isActive => _active;

  @override
  int get tick => 0;
}
