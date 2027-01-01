import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:ovolo/core/app/app_dependencies.dart';
import 'package:ovolo/core/models/place_rule.dart';
import 'package:ovolo/features/geofencing/domain/geofence_event.dart';
import 'package:ovolo/features/geofencing/monitoring/location_monitoring_gateway.dart';
import 'package:ovolo/features/geofencing/monitoring/location_monitoring_preflight.dart';
import 'package:ovolo/features/geofencing/monitoring/location_monitoring_runtime.dart';
import 'package:ovolo/features/geofencing/synchronization/place_rules_sync_coordinator.dart';
import 'package:ovolo/features/place_rules/place_rules_controller.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

final class _Gateway implements LocationMonitoringGateway {
  bool service = true;
  LocationPermission permission = LocationPermission.whileInUse;
  LocationAccuracyStatus accuracy = LocationAccuracyStatus.precise;
  StreamController<Position>? controller;
  final List<StreamController<Position>> controllers = [];
  int streamCalls = 0;
  int checkPermissionCalls = 0;
  int requestPermissionCalls = 0;
  Completer<LocationPermission>? permissionRequestGate;
  Completer<LocationPermission>? checkPermissionGate;
  Completer<void>? cancelGate;

  @override
  Future<bool> isLocationServiceEnabled() async => service;

  @override
  Future<LocationPermission> checkPermission() async {
    checkPermissionCalls += 1;
    if (checkPermissionGate != null && !checkPermissionGate!.isCompleted) {
      return checkPermissionGate!.future;
    }
    return permission;
  }

  @override
  Future<LocationPermission> requestPermission() async {
    requestPermissionCalls += 1;
    if (permissionRequestGate != null) {
      return permissionRequestGate!.future;
    }
    return permission;
  }

  @override
  Future<LocationAccuracyStatus> getLocationAccuracy() async => accuracy;

  @override
  Stream<Position> watchPositions({required Duration interval}) {
    streamCalls += 1;
    final next = StreamController<Position>.broadcast(sync: true);
    next.onCancel = () async {
      if (cancelGate != null && !cancelGate!.isCompleted) {
        await cancelGate!.future;
      }
    };
    controller = next;
    controllers.add(next);
    return next.stream;
  }
}

final class _FakeTimer implements Timer {
  _FakeTimer(this.callback);

  final void Function(Timer timer) callback;
  bool _active = true;
  int _tick = 0;

  void fire() {
    if (!_active) return;
    _tick += 1;
    callback(this);
  }

  @override
  void cancel() {
    _active = false;
  }

  @override
  bool get isActive => _active;

  @override
  int get tick => _tick;
}

PlaceRulesSyncCoordinator _coordinator(
  List<PlaceRule> rules, {
  void Function()? onLoad,
}) => PlaceRulesSyncCoordinator(
  loadRules: () async {
    onLoad?.call();
    return List<PlaceRule>.of(rules);
  },
  insertRule: (rule) async => rules.add(rule),
  updateRule: (rule) async {
    final idx = rules.indexWhere((r) => r.id == rule.id);
    if (idx == -1) return false;
    rules[idx] = rule;
    return true;
  },
  deleteRule: (id) async {
    final before = rules.length;
    rules.removeWhere((r) => r.id == id);
    return rules.length != before;
  },
);

PlaceRule _rule({
  String id = 'rule-1',
  String label = 'Home',
  double latitude = 37.98,
  double longitude = 23.73,
  double radiusMeters = 100,
  bool enabled = true,
}) => PlaceRule(
  id: id,
  placeLabel: label,
  latitude: latitude,
  longitude: longitude,
  radiusMeters: radiusMeters,
  isEnabled: enabled,
);

Position _position({
  double latitude = 37.98,
  double longitude = 23.73,
  required DateTime timestamp,
  double accuracy = 10,
  bool isMocked = false,
  bool hasAccuracy = true,
}) => Position(
  latitude: latitude,
  longitude: longitude,
  timestamp: timestamp,
  accuracy: accuracy,
  altitude: 0,
  altitudeAccuracy: 0,
  heading: 0,
  headingAccuracy: 0,
  speed: 0,
  speedAccuracy: 0,
  isMocked: isMocked,
  hasAccuracy: hasAccuracy,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  sqfliteFfiInit();

  test(
    'construction is inactive and start with empty rules creates no stream',
    () async {
      final gateway = _Gateway();
      final runtime = LocationMonitoringRuntime(
        gateway: gateway,
        coordinator: _coordinator(<PlaceRule>[]),
        preflight: LocationMonitoringPreflight(
          gateway: gateway,
          isAndroidSupported: () => true,
        ),
        isLifecycleResumed: () => true,
        wallClock: () => DateTime.utc(2027),
        monotonicClock: () => Duration.zero,
      );

      expect(runtime.status, LocationRuntimeStatus.off);
      expect(runtime.isExplicitSessionActive, isFalse);
      expect(await runtime.start(), LocationPreflightOutcome.ready);
      expect(gateway.streamCalls, 0);
      expect(runtime.status, LocationRuntimeStatus.off);
      expect(runtime.isExplicitSessionActive, isTrue);
      await runtime.dispose();
    },
  );

  test('active rules bind and process valid observations with unified nonzero monotonic clock', () async {
    final gateway = _Gateway();
    var wall = DateTime.utc(2027, 1, 1, 12, 0, 0);
    var mono = const Duration(seconds: 100);
    final received = <String>[];

    final runtime = LocationMonitoringRuntime(
      gateway: gateway,
      coordinator: _coordinator([_rule()]),
      preflight: LocationMonitoringPreflight(
        gateway: gateway,
        isAndroidSupported: () => true,
      ),
      isLifecycleResumed: () => true,
      wallClock: () => wall,
      monotonicClock: () => mono,
      eventConsumer: (events) {
        for (final e in events) {
          received.add('${e.ruleId}:${e.type.name}');
        }
      },
    );

    expect(await runtime.start(), LocationPreflightOutcome.ready);
    expect(runtime.status, LocationRuntimeStatus.monitoring);
    expect(gateway.streamCalls, 1);

    // Outside -> outside -> inside -> inside => entered.
    for (final (deltaSec, lat) in [
      (5, 38.05),
      (5, 38.05),
      (5, 37.98),
      (5, 37.98),
    ]) {
      wall = wall.add(Duration(seconds: deltaSec));
      mono += Duration(seconds: deltaSec);
      gateway.controller!.add(
        _position(
          latitude: lat,
          timestamp: wall.subtract(const Duration(seconds: 1)),
        ),
      );
    }

    expect(received, ['rule-1:entered']);
    await runtime.dispose();
  });

  test('delayed permission grant anchors binding at actual acquisition activation and rejects pre-activation timestamps', () async {
    final gateway = _Gateway()..permission = LocationPermission.denied;
    final permGate = Completer<LocationPermission>();
    gateway.permissionRequestGate = permGate;

    var wall = DateTime.utc(2027, 1, 1, 12, 0, 0);
    var mono = const Duration(seconds: 50);
    final events = <GeofenceEvent>[];

    final runtime = LocationMonitoringRuntime(
      gateway: gateway,
      coordinator: _coordinator([_rule()]),
      preflight: LocationMonitoringPreflight(
        gateway: gateway,
        isAndroidSupported: () => true,
        tryAcquirePermissionRequest: () => () {},
      ),
      isLifecycleResumed: () => true,
      wallClock: () => wall,
      monotonicClock: () => mono,
      eventConsumer: events.addAll,
    );

    final startFuture = runtime.start();
    await Future<void>.microtask(() {});
    await Future<void>.microtask(() {});

    // User spends 25 seconds in permission dialog.
    wall = wall.add(const Duration(seconds: 25));
    mono += const Duration(seconds: 25);
    gateway.permission = LocationPermission.whileInUse;
    permGate.complete(LocationPermission.whileInUse);

    expect(await startFuture, LocationPreflightOutcome.ready);
    expect(runtime.status, LocationRuntimeStatus.monitoring);

    // An old source fix timestamped during the dialog (T+20s < activation T+25s) is rejected.
    wall = wall.add(const Duration(seconds: 5));
    mono += const Duration(seconds: 5);
    gateway.controller!.add(
      _position(timestamp: DateTime.utc(2027, 1, 1, 12, 0, 20)),
    );
    expect(events, isEmpty);

    // Two fresh post-activation fixes confirm presentAtStart.
    for (var i = 0; i < 2; i++) {
      wall = wall.add(const Duration(seconds: 5));
      mono += const Duration(seconds: 5);
      gateway.controller!.add(
        _position(timestamp: wall.subtract(const Duration(seconds: 1))),
      );
    }
    expect(events.map((e) => e.type).toList(), [
      GeofenceEventType.presentAtStart,
    ]);
    await runtime.dispose();
  });

  test('stop and dispose during pending coordinator.refresh prevent obsolete start, and start/stop/start succeeds', () async {
    final gateway = _Gateway();
    final loadGate = Completer<List<PlaceRule>>();
    final coordinator = PlaceRulesSyncCoordinator(
      loadRules: () => loadGate.future,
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

    final obsoleteStart = runtime.start();
    // Duplicate concurrent start returns busy without overwriting session.
    expect(await runtime.start(), LocationPreflightOutcome.busy);

    await runtime.stop();
    loadGate.complete([_rule()]);

    expect(await obsoleteStart, LocationPreflightOutcome.interrupted);
    expect(runtime.status, LocationRuntimeStatus.off);
    expect(runtime.isExplicitSessionActive, isFalse);
    expect(runtime.isAcquisitionRunning, isFalse);
    expect(gateway.streamCalls, 0);

    // Fresh start -> stop -> start works cleanly.
    expect(await runtime.start(), LocationPreflightOutcome.ready);
    expect(runtime.status, LocationRuntimeStatus.monitoring);
    await runtime.stop();
    expect(runtime.status, LocationRuntimeStatus.off);
    expect(await runtime.start(), LocationPreflightOutcome.ready);
    expect(runtime.status, LocationRuntimeStatus.monitoring);
    expect(gateway.streamCalls, 2);

    // Dispose during pending refresh stays disposed.
    final loadGate2 = Completer<List<PlaceRule>>();
    final runtime2 = LocationMonitoringRuntime(
      gateway: gateway,
      coordinator: PlaceRulesSyncCoordinator(
        loadRules: () => loadGate2.future,
        insertRule: (_) async {},
        updateRule: (_) async => true,
        deleteRule: (_) async => true,
      ),
      preflight: LocationMonitoringPreflight(
        gateway: gateway,
        isAndroidSupported: () => true,
      ),
      isLifecycleResumed: () => true,
      wallClock: () => DateTime.utc(2027),
      monotonicClock: () => Duration.zero,
    );
    final pending2 = runtime2.start();
    await runtime2.dispose();
    loadGate2.complete([_rule()]);
    expect(await pending2, LocationPreflightOutcome.interrupted);
    expect(runtime2.status, LocationRuntimeStatus.disposed);
    await runtime.dispose();
  });

  test('lifecycle pause suspends watchdog & binding while resume creates fresh timing context, and detach ends runtime session', () async {
    final gateway = _Gateway();
    var wall = DateTime.utc(2027, 1, 1, 12, 0, 0);
    var mono = const Duration(seconds: 20);
    var resumed = true;
    final timers = <_FakeTimer>[];
    final events = <GeofenceEvent>[];

    final runtime = LocationMonitoringRuntime(
      gateway: gateway,
      coordinator: _coordinator([_rule()]),
      preflight: LocationMonitoringPreflight(
        gateway: gateway,
        isAndroidSupported: () => true,
      ),
      isLifecycleResumed: () => resumed,
      wallClock: () => wall,
      monotonicClock: () => mono,
      scheduleWatchdog: (_, cb) {
        final timer = _FakeTimer(cb);
        timers.add(timer);
        return timer;
      },
      eventConsumer: events.addAll,
    );

    expect(await runtime.start(), LocationPreflightOutcome.ready);
    final firstStream = gateway.controller!;
    final firstOrigin =
        runtime.acquisition.activeTimingContext!.monotonicOrigin;
    expect(timers.last.isActive, isTrue);

    // Pause suspends runtime, cancels watchdog, invalidates binding, preserves session intent.
    resumed = false;
    runtime.didChangeAppLifecycleState(AppLifecycleState.paused);
    await Future<void>.microtask(() {});
    expect(runtime.status, LocationRuntimeStatus.suspended);
    expect(runtime.isExplicitSessionActive, isTrue);
    expect(timers.last.isActive, isFalse);

    // Late event on obsolete stream is ignored.
    wall = wall.add(const Duration(seconds: 5));
    mono += const Duration(seconds: 5);
    firstStream.add(
      _position(timestamp: wall.subtract(const Duration(seconds: 1))),
    );
    expect(events, isEmpty);

    // Resume after 40s creates replacement acquisition with a brand-new monotonic origin.
    wall = wall.add(const Duration(seconds: 40));
    mono += const Duration(seconds: 40);
    resumed = true;
    runtime.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await pumpEventQueue();
    expect(runtime.status, LocationRuntimeStatus.monitoring);
    expect(
      runtime.acquisition.activeTimingContext!.monotonicOrigin,
      greaterThan(firstOrigin),
    );

    // Two fresh observations under the new acquisition confirm presentAtStart.
    for (var i = 0; i < 2; i++) {
      wall = wall.add(const Duration(seconds: 5));
      mono += const Duration(seconds: 5);
      gateway.controller!.add(
        _position(timestamp: wall.subtract(const Duration(seconds: 1))),
      );
    }
    expect(events.map((e) => e.type).toList(), [
      GeofenceEventType.presentAtStart,
    ]);

    // Detached ends runtime session completely; subsequent resumed does NOT restart!
    resumed = false;
    runtime.didChangeAppLifecycleState(AppLifecycleState.detached);
    await Future<void>.microtask(() {});
    expect(runtime.isExplicitSessionActive, isFalse);
    expect(runtime.status, LocationRuntimeStatus.off);
    expect(timers.last.isActive, isFalse);

    resumed = true;
    runtime.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await Future<void>.microtask(() {});
    expect(runtime.isExplicitSessionActive, isFalse);
    expect(runtime.status, LocationRuntimeStatus.off);
    await runtime.dispose();
  });

  test('single-flight watchdog handles overlap, authorization uncertainty, revocation, silence expiration, and clock drift', () async {
    final gateway = _Gateway();
    var wall = DateTime.utc(2027, 1, 1, 12, 0, 0);
    var mono = const Duration(seconds: 10);
    final timers = <_FakeTimer>[];
    final events = <GeofenceEvent>[];
    var loadCalls = 0;

    final runtime = LocationMonitoringRuntime(
      gateway: gateway,
      coordinator: _coordinator([_rule()], onLoad: () => loadCalls += 1),
      preflight: LocationMonitoringPreflight(
        gateway: gateway,
        isAndroidSupported: () => true,
      ),
      isLifecycleResumed: () => true,
      wallClock: () => wall,
      monotonicClock: () => mono,
      scheduleWatchdog: (_, cb) {
        final t = _FakeTimer(cb);
        timers.add(t);
        return t;
      },
      eventConsumer: events.addAll,
    );

    expect(await runtime.start(), LocationPreflightOutcome.ready);
    expect(loadCalls, 1);

    // 1. Overlapping watchdog tick while check is in flight returns busy and does NOT stop acquisition!
    final checkGate = Completer<LocationPermission>();
    gateway.checkPermissionGate = checkGate;
    final firstTick = runtime.watchdogCheck();
    await Future<void>.microtask(() {});
    expect(runtime.isWatchdogInFlight, isTrue);

    // Overlapping timer fire and direct watchdogCheck both drop cleanly.
    timers.last.fire();
    expect(await runtime.watchdogCheck(), LocationPreflightOutcome.busy);
    expect(runtime.isAcquisitionRunning, isTrue);

    // An observation arriving during authorization uncertainty is suppressed and resets binding conservatively.
    wall = wall.add(const Duration(seconds: 5));
    mono += const Duration(seconds: 5);
    gateway.controller!.add(
      _position(timestamp: wall.subtract(const Duration(seconds: 1))),
    );
    expect(events, isEmpty);

    checkGate.complete(LocationPermission.whileInUse);
    expect(await firstTick, LocationPreflightOutcome.ready);
    expect(runtime.status, LocationRuntimeStatus.monitoring);
    // Watchdog MUST NOT reload SQLite when coordinator snapshot is already ready!
    expect(loadCalls, 1);

    // 2. Ongoing silence advances evidence expiration without fabricating events.
    for (var i = 0; i < 4; i++) {
      wall = wall.add(const Duration(seconds: 10));
      mono += const Duration(seconds: 10);
      gateway.checkPermissionGate = null;
      expect(await runtime.watchdogCheck(), LocationPreflightOutcome.ready);
    }
    expect(events, isEmpty);
    expect(loadCalls, 1);

    // 3. Service disabled during watchdog fails closed to blocked without prompting.
    gateway.service = false;
    expect(
      await runtime.watchdogCheck(),
      LocationPreflightOutcome.serviceDisabled,
    );
    expect(runtime.status, LocationRuntimeStatus.blocked);
    expect(
      runtime.lastPreflightOutcome,
      LocationPreflightOutcome.serviceDisabled,
    );
    expect(runtime.isAcquisitionRunning, isFalse);
    expect(gateway.requestPermissionCalls, 0);

    // 4. Restart and verify significant forward wall-clock drift (> 5s) fails closed.
    gateway.service = true;
    expect(await runtime.start(), LocationPreflightOutcome.ready);
    wall = wall.add(const Duration(seconds: 20)); // +20s wall
    mono += const Duration(seconds: 5); // +5s monotonic => 15s drift
    expect(await runtime.watchdogCheck(), LocationPreflightOutcome.ready);
    expect(runtime.status, LocationRuntimeStatus.failure);
    expect(runtime.isAcquisitionRunning, isFalse);

    await runtime.dispose();
  });

  test('empty rules -> add enabled rule -> remove all -> re-add -> stop prevents rule-triggered restart', () async {
    final gateway = _Gateway();
    final rules = <PlaceRule>[];
    var loadCalls = 0;
    final coordinator = _coordinator(rules, onLoad: () => loadCalls += 1);
    var wall = DateTime.utc(2027, 1, 1, 12, 0, 0);
    var mono = const Duration(seconds: 50);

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

    // Start with verified empty rules: active session, no GPS stream.
    expect(await runtime.start(), LocationPreflightOutcome.ready);
    expect(runtime.isExplicitSessionActive, isTrue);
    expect(runtime.isAcquisitionRunning, isFalse);
    expect(gateway.streamCalls, 0);

    // Add enabled rule -> watchdog activates monitoring without extra SQLite reload.
    await coordinator.insertRule(_rule());
    final loadsBeforeTick = loadCalls;
    wall = wall.add(const Duration(seconds: 5));
    mono += const Duration(seconds: 5);
    expect(await runtime.watchdogCheck(), LocationPreflightOutcome.ready);
    expect(loadCalls, loadsBeforeTick);
    expect(runtime.status, LocationRuntimeStatus.monitoring);
    expect(runtime.isAcquisitionRunning, isTrue);
    expect(gateway.streamCalls, 1);

    // Remove all rules -> watchdog stops unnecessary GPS while keeping explicit session.
    await coordinator.deleteRule('rule-1');
    wall = wall.add(const Duration(seconds: 5));
    mono += const Duration(seconds: 5);
    expect(await runtime.watchdogCheck(), LocationPreflightOutcome.ready);
    expect(runtime.isAcquisitionRunning, isFalse);
    expect(runtime.isExplicitSessionActive, isTrue);
    expect(runtime.status, LocationRuntimeStatus.off);

    // Re-add rule -> activates again non-promptingly.
    await coordinator.insertRule(_rule(id: 'rule-2'));
    wall = wall.add(const Duration(seconds: 5));
    mono += const Duration(seconds: 5);
    expect(await runtime.watchdogCheck(), LocationPreflightOutcome.ready);
    expect(runtime.status, LocationRuntimeStatus.monitoring);
    expect(gateway.streamCalls, 2);

    // Explicit stop: subsequent rule additions MUST NEVER reactivate monitoring.
    await runtime.stop();
    await coordinator.insertRule(_rule(id: 'rule-3'));
    expect(await runtime.watchdogCheck(), LocationPreflightOutcome.interrupted);
    expect(runtime.isExplicitSessionActive, isFalse);
    expect(runtime.isAcquisitionRunning, isFalse);
    expect(gateway.streamCalls, 2);

    await runtime.dispose();
  });

  test('real temporary SQLite integration with PlaceRulesController, PlaceRulesSyncCoordinator, and LocationMonitoringRuntime', () async {
    final tempDir = await Directory.systemTemp.createTemp(
      'ovolo_runtime_sqlite_test_',
    );
    addTearDown(() async {
      if (tempDir.existsSync()) {
        await tempDir.delete(recursive: true);
      }
    });

    final dbPath = p.join(tempDir.path, 'ovolo_runtime.db');
    final deps = await AppDependencies.open(
      factory: databaseFactoryFfi,
      path: dbPath,
    );
    addTearDown(deps.close);

    final coordinator = PlaceRulesSyncCoordinator.fromRepository(
      deps.placeRules,
    );
    addTearDown(coordinator.close);

    final rulesController = PlaceRulesController(
      loadRules: coordinator.refresh,
      insertRule: coordinator.insertRule,
      updateRule: coordinator.updateRule,
      deleteRule: coordinator.deleteRule,
    );
    addTearDown(rulesController.dispose);

    final gateway = _Gateway();
    var wall = DateTime.utc(2027, 1, 1, 12, 0, 0);
    var mono = const Duration(seconds: 250);
    final emitted = <String>[];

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
      batchConsumer: (events, isBatchValid) {
        expect(isBatchValid(), isTrue);
        for (final e in events) {
          emitted.add('${e.ruleId}:${e.type.name}');
        }
      },
    );
    addTearDown(runtime.dispose);

    await rulesController.load();
    expect(await runtime.start(), LocationPreflightOutcome.ready);
    expect(runtime.isAcquisitionRunning, isFalse);

    // Persist an enabled rule through the real A5 controller + SQLite.
    expect(
      await rulesController.createRule(_rule(id: 'sql-cafe', label: 'Καφέ')),
      PlaceRuleMutationResult.applied,
    );
    wall = wall.add(const Duration(seconds: 5));
    mono += const Duration(seconds: 5);
    expect(await runtime.watchdogCheck(), LocationPreflightOutcome.ready);
    expect(runtime.status, LocationRuntimeStatus.monitoring);

    // Two fresh inside observations emit presentAtStart.
    for (var i = 0; i < 2; i++) {
      wall = wall.add(const Duration(seconds: 5));
      mono += const Duration(seconds: 5);
      gateway.controller!.add(
        _position(timestamp: wall.subtract(const Duration(seconds: 1))),
      );
    }
    expect(emitted, ['sql-cafe:presentAtStart']);

    // Queued disable + re-enable in real SQLite resets machine despite identical geometry!
    await Future.wait([
      coordinator.updateRule(
        _rule(id: 'sql-cafe', label: 'Καφέ', enabled: false),
      ),
      coordinator.updateRule(
        _rule(id: 'sql-cafe', label: 'Καφέ', enabled: true),
      ),
    ]);
    wall = wall.add(const Duration(seconds: 5));
    mono += const Duration(seconds: 5);
    expect(await runtime.watchdogCheck(), LocationPreflightOutcome.ready);

    // Fresh observations confirm presentAtStart again (fresh generation reset!).
    for (var i = 0; i < 2; i++) {
      wall = wall.add(const Duration(seconds: 5));
      mono += const Duration(seconds: 5);
      gateway.controller!.add(
        _position(timestamp: wall.subtract(const Duration(seconds: 1))),
      );
    }
    expect(emitted, ['sql-cafe:presentAtStart', 'sql-cafe:presentAtStart']);
  });

  test('dispose is idempotent and keeps coordinator open', () async {
    final gateway = _Gateway();
    final coordinator = _coordinator([_rule()]);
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

    await runtime.start();
    await runtime.dispose();
    await runtime.dispose();
    expect(runtime.status, LocationRuntimeStatus.disposed);
    expect(coordinator.state, isNot(PlaceRulesSyncState.closed));
  });

  test('in-flight watchdog during lifecycle pause/resume never mutates suspended or replacement acquisition', () async {
    final gateway = _Gateway();
    final coordinator = _coordinator([_rule()]);
    var resumed = true;
    var wall = DateTime.utc(2027, 1, 1, 12, 0, 0);
    var mono = const Duration(seconds: 20);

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

    expect(await runtime.start(), LocationPreflightOutcome.ready);
    expect(gateway.streamCalls, 1);

    // 1. Watchdog pending when app pauses -> completing while suspended must be interrupted!
    final gate1 = Completer<LocationPermission>();
    gateway.checkPermissionGate = gate1;
    final pendingWatchdog = runtime.watchdogCheck();
    await Future<void>.microtask(() {});

    resumed = false;
    runtime.didChangeAppLifecycleState(AppLifecycleState.paused);
    await pumpEventQueue();
    expect(runtime.status, LocationRuntimeStatus.suspended);

    gate1.complete(LocationPermission.whileInUse);
    expect(await pendingWatchdog, LocationPreflightOutcome.interrupted);
    expect(runtime.status, LocationRuntimeStatus.suspended);
    expect(runtime.isAcquisitionRunning, isFalse);
    expect(gateway.streamCalls, 1);

    // 2. Resume cleanly into acquisition #2.
    gateway.checkPermissionGate = null;
    wall = wall.add(const Duration(seconds: 10));
    mono += const Duration(seconds: 10);
    resumed = true;
    runtime.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await pumpEventQueue();
    expect(runtime.status, LocationRuntimeStatus.monitoring);
    expect(gateway.streamCalls, 2);

    // 3. Watchdog pending on acquisition #2 -> pause -> resume while old watchdog still pending!
    final gate2 = Completer<LocationPermission>();
    gateway.checkPermissionGate = gate2;
    final obsoleteWatchdog = runtime.watchdogCheck();
    await Future<void>.microtask(() {});

    resumed = false;
    runtime.didChangeAppLifecycleState(AppLifecycleState.paused);
    await pumpEventQueue();
    expect(runtime.status, LocationRuntimeStatus.suspended);

    // Resume before old watchdog completes.
    wall = wall.add(const Duration(seconds: 10));
    mono += const Duration(seconds: 10);
    resumed = true;
    runtime.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await pumpEventQueue();

    // Old watchdog settles with denied permission AFTER resume; must be ignored as obsolete,
    // and the resumed session must recover cleanly when gateway is healthy.
    gateway.checkPermissionGate = null;
    gate2.complete(LocationPermission.denied);
    expect(await obsoleteWatchdog, LocationPreflightOutcome.interrupted);
    await pumpEventQueue();
    expect(runtime.status, LocationRuntimeStatus.monitoring);
    expect(runtime.isAcquisitionRunning, isTrue);
    expect(gateway.streamCalls, 3);

    await runtime.dispose();
  });

  test('resume respects empty rules, unavailable/busy coordinator, and rule changes before subscription', () async {
    final gateway = _Gateway();
    final rules = <PlaceRule>[];
    final coordinator = _coordinator(rules);
    var resumed = true;
    var wall = DateTime.utc(2027, 1, 1, 12, 0, 0);
    var mono = const Duration(seconds: 10);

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

    // 1. Start with verified empty rules -> pause -> resume: NEVER open GPS!
    expect(await runtime.start(), LocationPreflightOutcome.ready);
    expect(gateway.streamCalls, 0);
    resumed = false;
    runtime.didChangeAppLifecycleState(AppLifecycleState.paused);
    await pumpEventQueue();
    resumed = true;
    runtime.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await pumpEventQueue();
    expect(gateway.streamCalls, 0);
    expect(runtime.isExplicitSessionActive, isTrue);
    expect(runtime.isAcquisitionRunning, isFalse);

    // 2. First enabled rule added after resume -> watchdog activates non-promptingly.
    await coordinator.insertRule(_rule());
    wall = wall.add(const Duration(seconds: 5));
    mono += const Duration(seconds: 5);
    expect(await runtime.watchdogCheck(), LocationPreflightOutcome.ready);
    expect(runtime.status, LocationRuntimeStatus.monitoring);
    expect(gateway.streamCalls, 1);
    expect(gateway.requestPermissionCalls, 0);

    // 3. Remove all rules while suspended -> resume: NEVER open GPS!
    resumed = false;
    runtime.didChangeAppLifecycleState(AppLifecycleState.paused);
    await pumpEventQueue();
    await coordinator.deleteRule('rule-1');
    resumed = true;
    runtime.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await pumpEventQueue();
    expect(gateway.streamCalls, 1);
    expect(runtime.isAcquisitionRunning, isFalse);
    expect(runtime.isExplicitSessionActive, isTrue);

    // 4. Rule removed BETWEEN successful preflight and subscription -> NEVER open GPS!
    await coordinator.insertRule(_rule());
    wall = wall.add(const Duration(seconds: 5));
    mono += const Duration(seconds: 5);
    expect(await runtime.watchdogCheck(), LocationPreflightOutcome.ready);
    expect(gateway.streamCalls, 2);

    resumed = false;
    runtime.didChangeAppLifecycleState(AppLifecycleState.paused);
    await pumpEventQueue();

    final preflightGate = Completer<LocationPermission>();
    gateway.checkPermissionGate = preflightGate;
    resumed = true;
    runtime.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await Future<void>.microtask(() {});

    // Delete the only rule before preflight finishes!
    await coordinator.deleteRule('rule-1');
    preflightGate.complete(LocationPermission.whileInUse);
    gateway.checkPermissionGate = null;
    await pumpEventQueue();
    expect(gateway.streamCalls, 2);
    expect(runtime.isAcquisitionRunning, isFalse);

    // 5. Coordinator busy or unavailable at resume: NEVER open GPS; recover non-promptingly when ready.
    final busyLoadGate = Completer<List<PlaceRule>>();
    var failLoad = false;
    final busyCoordinator = PlaceRulesSyncCoordinator(
      loadRules: () {
        if (failLoad) {
          return Future<List<PlaceRule>>.error(StateError('db unavailable'));
        }
        return busyLoadGate.future;
      },
      insertRule: (_) async {},
      updateRule: (_) async => true,
      deleteRule: (_) async => true,
    );
    final gateway2 = _Gateway();
    var resumed2 = true;
    final runtime2 = LocationMonitoringRuntime(
      gateway: gateway2,
      coordinator: busyCoordinator,
      preflight: LocationMonitoringPreflight(
        gateway: gateway2,
        isAndroidSupported: () => true,
      ),
      isLifecycleResumed: () => resumed2,
      wallClock: () => wall,
      monotonicClock: () => mono,
    );

    // First make coordinator unavailable on failed start refresh, then pause/resume while unavailable.
    failLoad = true;
    expect(await runtime2.start(), LocationPreflightOutcome.failure);
    expect(runtime2.status, LocationRuntimeStatus.unavailable);
    expect(gateway2.streamCalls, 0);

    // Pause, start a pending refresh (busy coordinator), then resume while busy.
    resumed2 = false;
    runtime2.didChangeAppLifecycleState(AppLifecycleState.paused);
    await pumpEventQueue();
    failLoad = false;
    final pendingRefresh = busyCoordinator.refresh();
    expect(busyCoordinator.state, PlaceRulesSyncState.busy);
    resumed2 = true;
    runtime2.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await pumpEventQueue();
    expect(gateway2.streamCalls, 0);
    expect(runtime2.status, LocationRuntimeStatus.unavailable);

    // Complete refresh with an enabled rule -> watchdog recovers non-promptingly!
    busyLoadGate.complete([_rule()]);
    await pendingRefresh;
    expect(await runtime2.watchdogCheck(), LocationPreflightOutcome.ready);
    expect(runtime2.status, LocationRuntimeStatus.monitoring);
    expect(gateway2.streamCalls, 1);
    expect(gateway2.requestPermissionCalls, 0);

    await runtime2.dispose();
    await busyCoordinator.close();
    await runtime.dispose();
  });

  test('signal health tracks awaitingFix, prolonged silence, repeated unusable fixes, and preserves dwell across interleaved watchdog ticks', () async {
    final gateway = _Gateway();
    final coordinator = _coordinator([_rule()]);
    var wall = DateTime.utc(2027, 1, 1, 12, 0, 0);
    var mono = const Duration(seconds: 100);
    final events = <GeofenceEvent>[];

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
      eventConsumer: events.addAll,
    );

    // 1. Start with no initial usable fix -> awaitingFix, then >20s silence -> degraded.
    expect(await runtime.start(), LocationPreflightOutcome.ready);
    expect(runtime.status, LocationRuntimeStatus.monitoring);
    expect(runtime.evidenceHealth, LocationEvidenceHealth.awaitingFix);

    for (var i = 0; i < 5; i++) {
      wall = wall.add(const Duration(seconds: 5));
      mono += const Duration(seconds: 5);
      expect(await runtime.watchdogCheck(), LocationPreflightOutcome.ready);
    }
    expect(runtime.status, LocationRuntimeStatus.monitoring);
    expect(runtime.evidenceHealth, LocationEvidenceHealth.degraded);
    expect(events, isEmpty);

    // 2. Repeated unusable observations (high inaccuracy > 35m and mocked) keep health degraded.
    for (final (acc, mocked) in [(80.0, false), (10.0, true)]) {
      wall = wall.add(const Duration(seconds: 5));
      mono += const Duration(seconds: 5);
      gateway.controller!.add(
        _position(
          timestamp: wall.subtract(const Duration(seconds: 1)),
          accuracy: acc,
          isMocked: mocked,
        ),
      );
    }
    expect(runtime.evidenceHealth, LocationEvidenceHealth.degraded);
    expect(events, isEmpty);

    // 3. Complete outside -> entered -> continuing inside -> dwelled (120s) -> exited
    //    with interleaved periodic watchdog ticks every step!
    Future<void> advanceAndEmit(
      int seconds,
      double lat, {
      bool runWatchdog = true,
    }) async {
      wall = wall.add(Duration(seconds: seconds));
      mono += Duration(seconds: seconds);
      gateway.controller!.add(
        _position(
          latitude: lat,
          timestamp: wall.subtract(const Duration(seconds: 1)),
        ),
      );
      if (runWatchdog) {
        expect(await runtime.watchdogCheck(), LocationPreflightOutcome.ready);
      }
    }

    // Two outside observations establish outside + healthy evidence.
    await advanceAndEmit(5, 38.05);
    expect(runtime.evidenceHealth, LocationEvidenceHealth.healthy);
    await advanceAndEmit(5, 38.05);
    expect(events, isEmpty);

    // Two inside observations emit entered.
    await advanceAndEmit(5, 37.98);
    await advanceAndEmit(5, 37.98);
    expect(events.map((e) => e.type).toList(), [GeofenceEventType.entered]);

    // Continue inside for 125 seconds (every 10s) with interleaved watchdog ticks -> dwelled!
    for (var elapsed = 0; elapsed < 130; elapsed += 10) {
      await advanceAndEmit(10, 37.98);
    }
    expect(events.map((e) => e.type).toList(), [
      GeofenceEventType.entered,
      GeofenceEventType.dwelled,
    ]);

    // Two outside observations emit exited.
    await advanceAndEmit(5, 38.05);
    await advanceAndEmit(5, 38.05);
    expect(events.map((e) => e.type).toList(), [
      GeofenceEventType.entered,
      GeofenceEventType.dwelled,
      GeofenceEventType.exited,
    ]);

    // 4. Prolonged silence after valid observations transitions healthy -> degraded.
    expect(runtime.evidenceHealth, LocationEvidenceHealth.healthy);
    for (var i = 0; i < 5; i++) {
      wall = wall.add(const Duration(seconds: 5));
      mono += const Duration(seconds: 5);
      expect(await runtime.watchdogCheck(), LocationPreflightOutcome.ready);
    }
    expect(runtime.evidenceHealth, LocationEvidenceHealth.degraded);

    await runtime.dispose();
  });

  test('binding reset after skipped observation preserves accepted source-timestamp watermark including future-dated fixes', () async {
    final gateway = _Gateway();
    final coordinator = _coordinator([_rule()]);
    var wall = DateTime.utc(2027, 1, 1, 12, 0, 0);
    var mono = const Duration(seconds: 10);
    final events = <GeofenceEvent>[];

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
      eventConsumer: events.addAll,
    );

    expect(await runtime.start(), LocationPreflightOutcome.ready);

    // Accept one valid inside observation at t=10s carrying a future-dated timestamp t+4s (within 5s tolerance).
    wall = wall.add(const Duration(seconds: 10));
    mono += const Duration(seconds: 10);
    final acceptedFutureTs = wall.add(const Duration(seconds: 4)); // 12:00:14Z
    gateway.controller!.add(_position(timestamp: acceptedFutureTs));
    expect(events, isEmpty); // only 1 confirmation so far

    // Watchdog authorization check starts at t=12s; an observation arrives during the check -> skipped -> binding reset.
    wall = wall.add(const Duration(seconds: 2)); // 12:00:12Z
    mono += const Duration(seconds: 2);
    final gate = Completer<LocationPermission>();
    gateway.checkPermissionGate = gate;
    final checkFuture = runtime.watchdogCheck();
    await Future<void>.microtask(() {});

    gateway.controller!.add(_position(timestamp: wall));
    gate.complete(LocationPermission.whileInUse);
    gateway.checkPermissionGate = null;
    expect(await checkFuture, LocationPreflightOutcome.ready);

    // After binding reset, emit a reordered timestamp (12:00:13Z < 12:00:14Z) and a repeated timestamp (12:00:14Z == 12:00:14Z).
    // Both MUST be rejected by the preserved acquisition watermark!
    wall = wall.add(const Duration(seconds: 1)); // 12:00:13Z
    mono += const Duration(seconds: 1);
    gateway.controller!.add(
      _position(timestamp: wall),
    ); // 12:00:13Z (reordered!)

    wall = wall.add(const Duration(seconds: 1)); // 12:00:14Z
    mono += const Duration(seconds: 1);
    gateway.controller!.add(
      _position(timestamp: acceptedFutureTs),
    ); // 12:00:14Z (repeated!)

    expect(events, isEmpty);

    await runtime.dispose();
  });
}
