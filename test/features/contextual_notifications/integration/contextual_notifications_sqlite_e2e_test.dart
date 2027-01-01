import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:ovolo/core/database/ovolo_database.dart';
import 'package:ovolo/core/database/place_rule_repository.dart';
import 'package:ovolo/core/models/expense_category.dart';
import 'package:ovolo/core/models/place_rule.dart';
import 'package:ovolo/features/contextual_notifications/contextual_notifications_controller.dart';
import 'package:ovolo/features/contextual_notifications/domain/notification_eligibility.dart';
import 'package:ovolo/features/contextual_notifications/domain/notification_policy.dart';
import 'package:ovolo/features/contextual_notifications/integration/geofence_notification_bridge.dart';
import 'package:ovolo/features/contextual_notifications/integration/notification_dispatch_ownership_guard.dart';
import 'package:ovolo/features/contextual_notifications/policy/notification_eligibility_engine.dart';
import 'package:ovolo/features/contextual_notifications/services/android_notification_gateway.dart';
import 'package:ovolo/features/contextual_notifications/services/android_notification_platform.dart';
import 'package:ovolo/features/contextual_notifications/services/notification_channel_config.dart';
import 'package:ovolo/features/geofencing/domain/geofence_event.dart';
import 'package:ovolo/features/geofencing/domain/geofence_policy.dart';
import 'package:ovolo/features/geofencing/location_monitoring_controller.dart';
import 'package:ovolo/features/geofencing/monitoring/location_monitoring_gateway.dart';
import 'package:ovolo/features/geofencing/monitoring/location_monitoring_preflight.dart';
import 'package:ovolo/features/geofencing/monitoring/location_monitoring_runtime.dart';
import 'package:ovolo/features/geofencing/monitoring/location_permission_lease.dart';
import 'package:ovolo/features/geofencing/synchronization/place_rules_sync_coordinator.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

final class _E2eLocationGateway implements LocationMonitoringGateway {
  LocationPermission permission = LocationPermission.whileInUse;
  Completer<LocationPermission>? permissionCompleter;
  StreamController<Position>? streamController;
  int streamCount = 0;

  @override
  Future<bool> isLocationServiceEnabled() async => true;

  @override
  Future<LocationPermission> checkPermission() async => permission;

  @override
  Future<LocationPermission> requestPermission() {
    if (permissionCompleter != null) {
      return permissionCompleter!.future;
    }
    return Future<LocationPermission>.value(permission);
  }

  @override
  Future<LocationAccuracyStatus> getLocationAccuracy() async =>
      LocationAccuracyStatus.precise;

  @override
  Stream<Position> watchPositions({required Duration interval}) {
    streamCount += 1;
    streamController = StreamController<Position>.broadcast(sync: true);
    return streamController!.stream;
  }

  Future<void> close() async {
    await streamController?.close();
  }
}

final class _E2eNotificationPlatform implements AndroidNotificationPlatform {
  bool? enabled = true;
  bool? promptGranted = true;
  final List<({int id, String title, String body})> shown = [];

  @override
  Future<bool?> initialize({required String defaultIconResourceName}) async =>
      true;

  @override
  Future<void> createNotificationChannel(
    ContextualNotificationChannelConfig config,
  ) async {}

  @override
  Future<bool?> areNotificationsEnabled() async => enabled;

  @override
  Future<bool?> requestNotificationsPermission() async => promptGranted;

  @override
  Future<List<AndroidChannelInspection>?> getNotificationChannels() async =>
      const [
        AndroidChannelInspection(
          id: ContextualNotificationChannelConfig.defaultChannelId,
          isBlocked: false,
        ),
      ];

  @override
  Future<bool?> openAppNotificationSettings() async => true;

  @override
  Future<void> showNotification({
    required int id,
    required String title,
    required String body,
    required ContextualNotificationChannelConfig channelConfig,
  }) {
    shown.add((id: id, title: title, body: body));
    return Future<void>.value();
  }
}

Position _fix(double lat, double lon, DateTime timestamp) => Position(
  latitude: lat,
  longitude: lon,
  timestamp: timestamp,
  accuracy: 8.0,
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
  setUpAll(() {
    sqfliteFfiInit();
  });

  test('end-to-end SQLite FFI A5+A6+A7 flow: no extra DB tables, live rule updates, cooldown preservation across preview policy switch, clean teardown', () async {
    final db = await OvoloDatabase.open(
      factory: databaseFactoryFfi,
      path: inMemoryDatabasePath,
    );
    final repo = PlaceRuleRepository(db.database);
    final coordinator = PlaceRulesSyncCoordinator.fromRepository(repo);

    final rule = PlaceRule(
      id: 'sqlite-rule-1',
      placeLabel: 'Ιδιωτικό Σημείο Συνάντησης',
      latitude: 37.9838,
      longitude: 23.7275,
      radiusMeters: 100,
      categoryId: ExpenseCategoryCatalog.coffee.id,
      isEnabled: true,
    );
    await coordinator.insertRule(rule);

    // Verify no notification-history or location-history tables exist in SQLite!
    final tables = await db.database.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%' ORDER BY name",
    );
    expect(
      tables.map((row) => row['name']).toList(),
      ['budgets', 'expenses', 'place_rules'],
    );

    var wallNow = DateTime.utc(2027, 1, 1, 12, 0, 0);
    var monoNow = const Duration(seconds: 10);
    final lease = LocationPermissionLease();
    final guard = NotificationDispatchOwnershipGuard();
    final locationGateway = _E2eLocationGateway();
    final notificationPlatform = _E2eNotificationPlatform();

    final prodEngine = NotificationEligibilityEngine(
      monotonicClock: () => monoNow,
    );
    final shortenedPreviewEngine = NotificationEligibilityEngine(
      policy: ContextualNotificationPolicy(
        globalCooldown: const Duration(seconds: 10),
        ruleCooldown: const Duration(seconds: 20),
        rollingWindow: const Duration(seconds: 60),
        maxAttemptsPerWindow: 3,
      ),
      monotonicClock: () => monoNow,
    );

    final notificationGateway = AndroidNotificationGateway(
      platform: notificationPlatform,
      monotonicClock: () => monoNow,
      isAndroidSupported: () => true,
      permissionLease: lease,
    );
    final notificationsController = ContextualNotificationsController(
      gateway: notificationGateway,
      eligibilityEngine: prodEngine,
      ownershipGuard: guard,
      scheduleRefresh: (_, cb) => Timer(const Duration(days: 365), () {}),
    );

    final preflight = LocationMonitoringPreflight(
      gateway: locationGateway,
      isAndroidSupported: () => true,
      tryAcquirePermissionRequest: () => lease.tryAcquire(locationGateway),
    );
    final runtime = LocationMonitoringRuntime(
      gateway: locationGateway,
      coordinator: coordinator,
      preflight: preflight,
      policy: GeofencePolicy(),
      wallClock: () => wallNow,
      monotonicClock: () => monoNow,
      scheduleWatchdog: (_, cb) => Timer(const Duration(days: 365), () {}),
      isLifecycleResumed: () => notificationsController.isLifecycleResumed,
    );

    late final LocationMonitoringController monitoringController;
    final bridge = GeofenceNotificationBridge(
      coordinator: coordinator,
      eligibilityEngine: prodEngine,
      gateway: notificationGateway,
      ownershipGuard: guard,
      readMonitoringState: () =>
          A6MonitoringState.fromController(monitoringController),
      readConsentEnabled: () => notificationsController.isConsentEnabled,
      readLifecycleResumed: () => notificationsController.isLifecycleResumed,
    );
    monitoringController = LocationMonitoringController(
      runtime,
      eventCandidateConsumer: bridge.handleCandidateBatch,
    );
    notificationsController.attachBridge(bridge);

    // Cold startup: notifications OFF
    expect(
      notificationsController.status,
      ContextualNotificationsStatus.disabled,
    );

    // Explicit enable A7 + start A6
    expect(
      await notificationsController.enable(),
      ContextualNotificationsStatus.ready,
    );
    expect(await monitoringController.start(), LocationPreflightOutcome.ready);
    expect(locationGateway.streamCount, 1);

    // Outside baseline -> inside arrival -> 1 privacy-safe Greek notification
    for (final (lat, lon) in [
      (37.9950, 23.7450),
      (37.9950, 23.7450),
      (37.9838, 23.7275),
      (37.9838, 23.7275),
    ]) {
      wallNow = wallNow.add(const Duration(seconds: 5));
      monoNow = monoNow + const Duration(seconds: 5);
      locationGateway.streamController!.add(_fix(lat, lon, wallNow));
      await Future<void>.delayed(Duration.zero);
    }

    expect(notificationPlatform.shown, hasLength(1));
    expect(
      notificationPlatform.shown.single.title,
      'Μια στιγμή πριν από την αγορά',
    );
    expect(
      notificationPlatform.shown.single.title,
      isNot(contains('Συνάντησης')),
    );
    expect(
      notificationPlatform.shown.single.body,
      isNot(contains('37.9838')),
    );

    // Disable rule in real SQLite -> candidate suppressed with ruleAuthorityUnavailable
    await coordinator.updateRule(rule.copyWith(isEnabled: false));
    monoNow = monoNow + const Duration(minutes: 31);
    wallNow = wallNow.add(const Duration(minutes: 31));
    await notificationsController.refreshNow();

    bridge.handleCandidateBatch([
      GeofenceEvent(
        ruleId: rule.id,
        type: GeofenceEventType.entered,
        occurredAt: wallNow,
      ),
    ]);
    expect(notificationPlatform.shown, hasLength(1));
    expect(
      bridge.diagnostics.lastSuppressionReason,
      NotificationSuppressionReason.ruleAuthorityUnavailable,
    );

    // Re-enable rule in SQLite, fire once more on prodEngine, then switch to
    // shortenedPreviewEngine and back -> prodEngine cooldowns NEVER reset!
    await coordinator.updateRule(rule.copyWith(isEnabled: true));
    bridge.handleCandidateBatch([
      GeofenceEvent(
        ruleId: rule.id,
        type: GeofenceEventType.entered,
        occurredAt: wallNow,
      ),
    ]);
    await Future<void>.delayed(Duration.zero);
    expect(notificationPlatform.shown, hasLength(2));

    // Switch to preview shortened bridge at +15s: fires on shortened engine
    monoNow = monoNow + const Duration(seconds: 15);
    wallNow = wallNow.add(const Duration(seconds: 15));
    final previewShortBridge = GeofenceNotificationBridge(
      coordinator: coordinator,
      eligibilityEngine: shortenedPreviewEngine,
      gateway: notificationGateway,
      ownershipGuard: guard,
      readMonitoringState: () =>
          A6MonitoringState.fromController(monitoringController),
      readConsentEnabled: () => notificationsController.isConsentEnabled,
      readLifecycleResumed: () => notificationsController.isLifecycleResumed,
    );
    previewShortBridge.handleCandidateBatch([
      GeofenceEvent(
        ruleId: rule.id,
        type: GeofenceEventType.entered,
        occurredAt: wallNow,
      ),
    ]);
    await Future<void>.delayed(Duration.zero);
    expect(notificationPlatform.shown, hasLength(3));
    previewShortBridge.dispose();

    // Return to production bridge at +20s -> prodEngine STILL enforces 5m global cooldown!
    monoNow = monoNow + const Duration(seconds: 5);
    wallNow = wallNow.add(const Duration(seconds: 5));
    bridge.handleCandidateBatch([
      GeofenceEvent(
        ruleId: rule.id,
        type: GeofenceEventType.entered,
        occurredAt: wallNow,
      ),
    ]);
    expect(notificationPlatform.shown, hasLength(3));
    expect(
      bridge.diagnostics.lastSuppressionReason,
      NotificationSuppressionReason.globalCooldownActive,
    );

    // Documented teardown order + verify bridge ignores post-disposal batches
    await monitoringController.shutdown();
    await notificationsController.shutdown();
    notificationsController.dispose();
    bridge.dispose();
    final batchesAtDispose = bridge.diagnostics.receivedBatches;
    bridge.handleCandidateBatch([
      GeofenceEvent(
        ruleId: rule.id,
        type: GeofenceEventType.entered,
        occurredAt: wallNow,
      ),
    ]);
    expect(bridge.diagnostics.receivedBatches, batchesAtDispose);

    notificationGateway.dispose();
    await coordinator.close();
    await locationGateway.close();
    await db.close();
    expect(db.database.isOpen, isFalse);
  });

  test('shared LocationPermissionLease blocks overlapping A7 notification prompt while A6 location prompt is active', () async {
    final lease = LocationPermissionLease();
    final locationGateway = _E2eLocationGateway()
      ..permission = LocationPermission.denied
      ..permissionCompleter = Completer<LocationPermission>();
    final notificationPlatform = _E2eNotificationPlatform()..enabled = false;

    final a6Preflight = LocationMonitoringPreflight(
      gateway: locationGateway,
      isAndroidSupported: () => true,
      tryAcquirePermissionRequest: () => lease.tryAcquire(locationGateway),
    );
    final a7Gateway = AndroidNotificationGateway(
      platform: notificationPlatform,
      isAndroidSupported: () => true,
      permissionLease: lease,
    );
    final a7Controller = ContextualNotificationsController(
      gateway: a7Gateway,
      eligibilityEngine: NotificationEligibilityEngine(),
      scheduleRefresh: (_, cb) => Timer(const Duration(days: 365), () {}),
    );
    addTearDown(() async {
      await a7Controller.shutdown();
      a7Controller.dispose();
      a7Gateway.dispose();
    });

    // Start A6 location permission prompt -> holds shared lease
    final a6Future = a6Preflight.requestForExplicitStart(
      canContinue: () => true,
    );
    await Future<void>.delayed(Duration.zero);
    expect(lease.isHeld, isTrue);

    // Simultaneous A7 enable() must NOT overlap -> blocked cleanly as unavailable
    final a7Status = await a7Controller.enable();
    expect(a7Status, ContextualNotificationsStatus.unavailable);
    expect(
      a7Controller.lastGatewayStatus,
      NotificationGatewayOperationStatus.permissionRequestBlocked,
    );

    // Complete A6 prompt -> lease released cleanly
    locationGateway.permission = LocationPermission.whileInUse;
    locationGateway.permissionCompleter!.complete(LocationPermission.whileInUse);
    expect(await a6Future, LocationPreflightOutcome.ready);
    expect(lease.isHeld, isFalse);

    // Now A7 enable() acquires the shared lease cleanly
    notificationPlatform.enabled = true;
    expect(await a7Controller.enable(), ContextualNotificationsStatus.ready);
    expect(lease.isHeld, isFalse);
  });
}
