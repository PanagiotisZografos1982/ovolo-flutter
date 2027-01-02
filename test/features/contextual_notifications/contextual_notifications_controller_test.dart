import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ovolo/core/models/place_rule.dart';
import 'package:ovolo/features/contextual_notifications/contextual_notifications_controller.dart';
import 'package:ovolo/features/contextual_notifications/integration/geofence_notification_bridge.dart';
import 'package:ovolo/features/contextual_notifications/integration/notification_dispatch_ownership_guard.dart';
import 'package:ovolo/features/contextual_notifications/policy/notification_eligibility_engine.dart';
import 'package:ovolo/features/contextual_notifications/services/android_notification_gateway.dart';
import 'package:ovolo/features/contextual_notifications/services/android_notification_platform.dart';
import 'package:ovolo/features/contextual_notifications/services/notification_channel_config.dart';
import 'package:ovolo/features/geofencing/domain/geofence_event.dart';
import 'package:ovolo/features/geofencing/monitoring/location_monitoring_runtime.dart';
import 'package:ovolo/features/geofencing/monitoring/location_permission_lease.dart';
import 'package:ovolo/features/geofencing/synchronization/place_rules_sync_coordinator.dart';

final class _FakePlatform implements AndroidNotificationPlatform {
  bool? notificationsEnabled = true;
  bool? permissionRequestResult = true;
  bool? openSettingsResult = true;
  List<AndroidChannelInspection>? channels = const [
    AndroidChannelInspection(
      id: ContextualNotificationChannelConfig.defaultChannelId,
      isBlocked: false,
    ),
  ];

  int initCalls = 0;
  int areEnabledCalls = 0;
  int requestPermissionCalls = 0;
  int openSettingsCalls = 0;
  int showCalls = 0;

  Future<bool?> Function()? onRequestPermission;
  Future<bool?> Function()? onAreEnabled;
  Future<void> Function()? onShow;

  @override
  Future<bool?> initialize({required String defaultIconResourceName}) async {
    initCalls++;
    return true;
  }

  @override
  Future<void> createNotificationChannel(
    ContextualNotificationChannelConfig config,
  ) async {}

  @override
  Future<bool?> areNotificationsEnabled() {
    areEnabledCalls++;
    if (onAreEnabled != null) {
      return onAreEnabled!();
    }
    return Future<bool?>.value(notificationsEnabled);
  }

  @override
  Future<bool?> requestNotificationsPermission() {
    requestPermissionCalls++;
    if (onRequestPermission != null) {
      return onRequestPermission!();
    }
    return Future<bool?>.value(permissionRequestResult);
  }

  @override
  Future<List<AndroidChannelInspection>?> getNotificationChannels() async =>
      channels;

  @override
  Future<bool?> openAppNotificationSettings() async {
    openSettingsCalls++;
    return openSettingsResult;
  }

  @override
  Future<void> showNotification({
    required int id,
    required String title,
    required String body,
    required ContextualNotificationChannelConfig channelConfig,
  }) {
    showCalls++;
    if (onShow != null) {
      return onShow!();
    }
    return Future<void>.value();
  }
}

final class _FakeTimer implements Timer {
  _FakeTimer(this.callback);

  final void Function(Timer timer) callback;
  bool _active = true;
  int cancelCount = 0;

  void fire() {
    if (_active) {
      callback(this);
    }
  }

  @override
  void cancel() {
    _active = false;
    cancelCount += 1;
  }

  @override
  bool get isActive => _active;

  @override
  int get tick => 0;
}

void main() {
  group('ContextualNotificationsController — startup, consent, permission dialog & lifecycle', () {
    test('starts OFF at cold startup with zero prompts, platform calls, or timers', () {
      final platform = _FakePlatform();
      final lease = LocationPermissionLease();
      final scheduled = <_FakeTimer>[];
      final gateway = AndroidNotificationGateway(
        platform: platform,
        isAndroidSupported: () => true,
        permissionLease: lease,
      );
      final engine = NotificationEligibilityEngine();
      final controller = ContextualNotificationsController(
        gateway: gateway,
        eligibilityEngine: engine,
        scheduleRefresh: (_, cb) {
          final t = _FakeTimer(cb);
          scheduled.add(t);
          return t;
        },
      );
      addTearDown(controller.dispose);

      expect(controller.status, ContextualNotificationsStatus.disabled);
      expect(controller.isConsentEnabled, isFalse);
      expect(controller.canEnable, isTrue);
      expect(controller.canDisable, isFalse);
      expect(controller.shouldShowOpenSettings, isFalse);
      expect(platform.initCalls, 0);
      expect(platform.requestPermissionCalls, 0);
      expect(scheduled, isEmpty);

      // Lifecycle resume while disabled must NOT prompt or initialize
      controller.didChangeAppLifecycleState(AppLifecycleState.resumed);
      expect(platform.initCalls, 0);
      expect(platform.requestPermissionCalls, 0);
      expect(scheduled, isEmpty);
    });

    test('preserves explicit activation intent across Android inactive permission dialog and completes ready on resume', () async {
      var now = const Duration(seconds: 10);
      final platform = _FakePlatform()..notificationsEnabled = false;
      final promptCompleter = Completer<bool?>();
      platform.onRequestPermission = () => promptCompleter.future;

      final lease = LocationPermissionLease();
      final scheduled = <_FakeTimer>[];
      final gateway = AndroidNotificationGateway(
        platform: platform,
        monotonicClock: () => now,
        isAndroidSupported: () => true,
        permissionLease: lease,
      );
      final engine = NotificationEligibilityEngine(monotonicClock: () => now);
      final controller = ContextualNotificationsController(
        gateway: gateway,
        eligibilityEngine: engine,
        scheduleRefresh: (_, cb) {
          final t = _FakeTimer(cb);
          scheduled.add(t);
          return t;
        },
      );
      addTearDown(controller.dispose);

      final enableFuture = controller.enable();
      await Future<void>.delayed(Duration.zero);

      expect(
        controller.status,
        ContextualNotificationsStatus.requestingPermission,
      );
      expect(controller.isConsentEnabled, isTrue);

      // Android displays system permission dialog -> emits inactive!
      controller.didChangeAppLifecycleState(AppLifecycleState.inactive);
      expect(controller.isConsentEnabled, isTrue);
      expect(controller.isLifecycleResumed, isFalse);

      // User grants permission -> Android resumes app and resolves dialog
      platform.notificationsEnabled = true;
      controller.didChangeAppLifecycleState(AppLifecycleState.resumed);
      promptCompleter.complete(true);

      final finalStatus = await enableFuture;
      expect(finalStatus, ContextualNotificationsStatus.ready);
      expect(controller.status, ContextualNotificationsStatus.ready);
      expect(controller.greekStatus, 'Οι ειδοποιήσεις είναι ενεργές.');
      expect(scheduled, hasLength(1));
      expect(scheduled.single.isActive, isTrue);
    });

    test('background pause during permission dialog invalidates readiness, preserves intent, and refreshes non-promptingly on resume', () async {
      var now = const Duration(seconds: 10);
      final platform = _FakePlatform()..notificationsEnabled = false;
      final promptCompleter = Completer<bool?>();
      platform.onRequestPermission = () => promptCompleter.future;

      final lease = LocationPermissionLease();
      final gateway = AndroidNotificationGateway(
        platform: platform,
        monotonicClock: () => now,
        isAndroidSupported: () => true,
        permissionLease: lease,
      );
      final engine = NotificationEligibilityEngine(monotonicClock: () => now);
      final controller = ContextualNotificationsController(
        gateway: gateway,
        eligibilityEngine: engine,
        scheduleRefresh: (_, cb) => _FakeTimer(cb),
      );
      addTearDown(controller.dispose);

      final enableFuture = controller.enable();
      await Future<void>.delayed(Duration.zero);

      // User backgrounds the app while dialog is open
      controller.didChangeAppLifecycleState(AppLifecycleState.paused);
      expect(controller.isConsentEnabled, isTrue); // Activation intent preserved!
      expect(controller.status, ContextualNotificationsStatus.suspended);

      promptCompleter.complete(false);
      await enableFuture;

      // User enables notifications in Android Settings and returns to app
      platform.notificationsEnabled = true;
      now = const Duration(seconds: 25);
      controller.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await Future<void>.delayed(Duration.zero);

      // Non-prompting refresh recovers ready without any extra prompt!
      expect(controller.status, ContextualNotificationsStatus.ready);
      expect(platform.requestPermissionCalls, 1);
    });

    test('recovers ready non-promptingly when resume arrives before a paused/superseded enable Future settles', () async {
      var now = const Duration(seconds: 10);
      final platform = _FakePlatform()..notificationsEnabled = false;
      final promptCompleter = Completer<bool?>();
      platform.onRequestPermission = () => promptCompleter.future;

      final gateway = AndroidNotificationGateway(
        platform: platform,
        monotonicClock: () => now,
        isAndroidSupported: () => true,
        permissionLease: LocationPermissionLease(),
      );
      final controller = ContextualNotificationsController(
        gateway: gateway,
        eligibilityEngine: NotificationEligibilityEngine(
          monotonicClock: () => now,
        ),
        scheduleRefresh: (_, cb) => _FakeTimer(cb),
      );
      addTearDown(controller.dispose);

      final enableFuture = controller.enable();
      await Future<void>.delayed(Duration.zero);

      // Pause supersedes the in-flight enable() operation while prompt is still pending
      controller.didChangeAppLifecycleState(AppLifecycleState.paused);
      expect(controller.status, ContextualNotificationsStatus.suspended);

      // App resumes BEFORE the superseded prompt Future settles!
      platform.notificationsEnabled = true;
      now = const Duration(seconds: 20);
      controller.didChangeAppLifecycleState(AppLifecycleState.resumed);

      // Now the old superseded prompt Future settles
      promptCompleter.complete(true);
      await enableFuture;
      await Future<void>.delayed(Duration.zero);

      // Controller must NOT remain stuck in suspended: must run non-prompting refresh -> ready!
      expect(controller.status, ContextualNotificationsStatus.ready);
      expect(platform.requestPermissionCalls, 1);
    });

    test('periodic 30s refresh keeps readiness fresh and expiry past 60s reports unavailable', () async {
      var now = const Duration(seconds: 10);
      final platform = _FakePlatform();
      final scheduled = <_FakeTimer>[];
      final gateway = AndroidNotificationGateway(
        platform: platform,
        monotonicClock: () => now,
        isAndroidSupported: () => true,
        permissionLease: LocationPermissionLease(),
      );
      final engine = NotificationEligibilityEngine(monotonicClock: () => now);
      final controller = ContextualNotificationsController(
        gateway: gateway,
        eligibilityEngine: engine,
        scheduleRefresh: (interval, cb) {
          expect(interval, const Duration(seconds: 30));
          final t = _FakeTimer(cb);
          scheduled.add(t);
          return t;
        },
      );
      addTearDown(controller.dispose);

      expect(await controller.enable(), ContextualNotificationsStatus.ready);
      expect(scheduled, hasLength(1));

      // Advance 30s and fire periodic refresh -> readiness renewed cleanly
      now = const Duration(seconds: 40);
      scheduled.last.fire();
      await Future<void>.delayed(Duration.zero);
      expect(controller.status, ContextualNotificationsStatus.ready);
      expect(controller.isCapabilityFreshNow, isTrue);
      expect(platform.requestPermissionCalls, 0);

      // Advance 61s without firing refresh -> readiness expired -> status conservatively unavailable!
      now = const Duration(seconds: 101);
      expect(controller.isCapabilityFreshNow, isFalse);
      expect(controller.status, ContextualNotificationsStatus.unavailable);

      // Suspension cancels periodic timer and invalidates cached readiness
      controller.didChangeAppLifecycleState(AppLifecycleState.paused);
      expect(scheduled.last.isActive, isFalse);
      expect(controller.status, ContextualNotificationsStatus.suspended);

      // Detach revokes consent, cancels timers, and invalidates readiness
      controller.didChangeAppLifecycleState(AppLifecycleState.detached);
      expect(controller.isConsentEnabled, isFalse);
      expect(controller.status, ContextualNotificationsStatus.disabled);
      expect(controller.isCapabilityFreshNow, isFalse);
    });

    test('handles denial, blocked channel, refresh error, settings opening, and stale completions', () async {
      var now = const Duration(seconds: 5);
      final platform = _FakePlatform()
        ..notificationsEnabled = false
        ..permissionRequestResult = false;
      final gateway = AndroidNotificationGateway(
        platform: platform,
        monotonicClock: () => now,
        isAndroidSupported: () => true,
        permissionLease: LocationPermissionLease(),
      );
      final controller = ContextualNotificationsController(
        gateway: gateway,
        eligibilityEngine: NotificationEligibilityEngine(
          monotonicClock: () => now,
        ),
        scheduleRefresh: (_, cb) => _FakeTimer(cb),
      );
      addTearDown(controller.dispose);

      // 1. Permission denied -> shows settings button
      expect(await controller.enable(), ContextualNotificationsStatus.denied);
      expect(controller.shouldShowOpenSettings, isTrue);
      expect(await controller.openSettings(), isTrue);
      expect(platform.openSettingsCalls, 1);

      // 2. Blocked channel -> blocked state
      platform
        ..notificationsEnabled = true
        ..channels = const [
          AndroidChannelInspection(
            id: ContextualNotificationChannelConfig.defaultChannelId,
            isBlocked: true,
          ),
        ];
      now = const Duration(seconds: 10);
      expect(await controller.refreshNow(), ContextualNotificationsStatus.blocked);
      expect(controller.shouldShowOpenSettings, isTrue);
      expect(controller.greekStatus, contains('κανάλι'));

      // 3. Refresh failure -> error state
      platform.onAreEnabled = () => Future<bool?>.error(Exception('os err'));
      now = const Duration(seconds: 15);
      expect(await controller.refreshNow(), ContextualNotificationsStatus.error);

      // 4. Stale refresh completion discarded after disable()
      final slowCheck = Completer<bool?>();
      platform.onAreEnabled = () => slowCheck.future;
      final refreshFuture = controller.refreshNow();
      await Future<void>.delayed(Duration.zero);

      controller.disable();
      expect(controller.status, ContextualNotificationsStatus.disabled);

      slowCheck.complete(true);
      await refreshFuture;
      expect(controller.status, ContextualNotificationsStatus.disabled);
      expect(controller.isConsentEnabled, isFalse);
    });
  });

  group('Ownership, bridge replacement, cooldown preservation, unresolved dispatch & shutdown', () {
    test('preserves cooldowns across consent toggles and bridge detach/reattach, and blocks replacement on unresolved native Future', () async {
      var now = const Duration(seconds: 10);
      final wall = DateTime.utc(2027, 1, 1, 12);
      final lease = LocationPermissionLease();
      final guard = NotificationDispatchOwnershipGuard();
      final platform = _FakePlatform();
      final coordinator = PlaceRulesSyncCoordinator(
        loadRules: () async => [
          PlaceRule(
            id: 'r1',
            placeLabel: 'Test Place',
            latitude: 37.9838,
            longitude: 23.7275,
            radiusMeters: 100,
            isEnabled: true,
          ),
          PlaceRule(
            id: 'r2',
            placeLabel: 'Test Place 2',
            latitude: 37.9840,
            longitude: 23.7280,
            radiusMeters: 100,
            isEnabled: true,
          ),
        ],
        insertRule: (_) async {},
        updateRule: (_) async => true,
        deleteRule: (_) async => true,
      );
      await coordinator.refresh();

      final engine = NotificationEligibilityEngine(monotonicClock: () => now);
      final gateway = AndroidNotificationGateway(
        platform: platform,
        monotonicClock: () => now,
        isAndroidSupported: () => true,
        permissionLease: lease,
      );
      final controller = ContextualNotificationsController(
        gateway: gateway,
        eligibilityEngine: engine,
        ownershipGuard: guard,
        scheduleRefresh: (_, cb) => _FakeTimer(cb),
      );
      addTearDown(() async {
        await controller.shutdown();
        gateway.dispose();
        await coordinator.close();
      });

      final bridge1 = GeofenceNotificationBridge(
        coordinator: coordinator,
        eligibilityEngine: engine,
        gateway: gateway,
        ownershipGuard: guard,
        readMonitoringState: () => const A6MonitoringState(
          status: LocationRuntimeStatus.monitoring,
          isAuthorizationActive: true,
          isAcquisitionRunning: true,
          hasNativeOwnershipUncertainty: false,
          sessionRevision: 1,
        ),
        readConsentEnabled: () => controller.isConsentEnabled,
        readLifecycleResumed: () => controller.isLifecycleResumed,
      );
      controller.attachBridge(bridge1);

      await controller.enable();

      // Dispatch 1 succeeds for r1
      bridge1.handleCandidateBatch([
        GeofenceEvent(
          ruleId: 'r1',
          type: GeofenceEventType.entered,
          occurredAt: wall,
        ),
      ]);
      await Future<void>.delayed(Duration.zero);
      expect(platform.showCalls, 1);

      // Simulate preview mode transition: disable/re-enable + detach bridge1 + attach bridge2
      controller.disable();
      controller.detachBridge(bridge1);
      bridge1.dispose();

      final bridge2 = GeofenceNotificationBridge(
        coordinator: coordinator,
        eligibilityEngine: engine,
        gateway: gateway,
        ownershipGuard: guard,
        readMonitoringState: () => const A6MonitoringState(
          status: LocationRuntimeStatus.monitoring,
          isAuthorizationActive: true,
          isAcquisitionRunning: true,
          hasNativeOwnershipUncertainty: false,
          sessionRevision: 2,
        ),
        readConsentEnabled: () => controller.isConsentEnabled,
        readLifecycleResumed: () => controller.isLifecycleResumed,
      );
      controller.attachBridge(bridge2);
      await controller.enable();

      // Global cooldown (5m) STILL enforced after mode transition + consent toggle!
      now = const Duration(minutes: 2);
      bridge2.handleCandidateBatch([
        GeofenceEvent(
          ruleId: 'r2',
          type: GeofenceEventType.entered,
          occurredAt: wall,
        ),
      ]);
      expect(platform.showCalls, 1);

      // Now simulate unresolved native Future on r2 after 5m global cooldown
      final neverCompletes = Completer<void>();
      platform.onShow = () => neverCompletes.future;
      now = const Duration(minutes: 6);
      await controller.refreshNow();

      bridge2.handleCandidateBatch([
        GeofenceEvent(
          ruleId: 'r2',
          type: GeofenceEventType.entered,
          occurredAt: wall,
        ),
      ]);
      expect(platform.showCalls, 2);
      expect(controller.hasUnresolvedNativeDispatch, isTrue);
      expect(controller.status, ContextualNotificationsStatus.unavailable);
      expect(controller.canEnable, isFalse);
      expect(controller.greekStatus, contains('επανεκκίνηση'));

      bridge2.dispose();
    });

    test('shutdown cancels timers, detaches listeners, and prevents post-disposal notifications', () async {
      final platform = _FakePlatform();
      final timers = <_FakeTimer>[];
      final gateway = AndroidNotificationGateway(
        platform: platform,
        isAndroidSupported: () => true,
        permissionLease: LocationPermissionLease(),
      );
      final controller = ContextualNotificationsController(
        gateway: gateway,
        eligibilityEngine: NotificationEligibilityEngine(),
        scheduleRefresh: (_, cb) {
          final t = _FakeTimer(cb);
          timers.add(t);
          return t;
        },
      );

      var notificationsAfterShutdown = 0;
      var shutdownDone = false;
      controller.addListener(() {
        if (shutdownDone) {
          notificationsAfterShutdown += 1;
        }
      });

      await controller.enable();
      expect(timers.single.isActive, isTrue);

      shutdownDone = true;
      await controller.shutdown();
      expect(timers.single.isActive, isFalse);
      expect(controller.status, ContextualNotificationsStatus.disposed);

      controller.didChangeAppLifecycleState(AppLifecycleState.resumed);
      controller.disable();
      expect(await controller.enable(), ContextualNotificationsStatus.disposed);
      expect(notificationsAfterShutdown, 0);

      controller.dispose();
      gateway.dispose();
    });

    test('preserves periodic refresh timer without starvation across dispatches, skips ticks while unresolved, and refreshes if capability expired in flight', () async {
      var now = const Duration(seconds: 10);
      final wall = DateTime.utc(2027, 1, 1, 12);
      final timers = <_FakeTimer>[];
      final showCompleter1 = Completer<void>();
      final platform = _FakePlatform()
        ..onShow = () => showCompleter1.future;
      final guard = NotificationDispatchOwnershipGuard();
      final coordinator = PlaceRulesSyncCoordinator(
        loadRules: () async => [
          PlaceRule(
            id: 'r1',
            placeLabel: 'Test Place',
            latitude: 37.9838,
            longitude: 23.7275,
            radiusMeters: 100,
            isEnabled: true,
          ),
        ],
        insertRule: (_) async {},
        updateRule: (_) async => true,
        deleteRule: (_) async => true,
      );
      await coordinator.refresh();

      final engine = NotificationEligibilityEngine(monotonicClock: () => now);
      final gateway = AndroidNotificationGateway(
        platform: platform,
        monotonicClock: () => now,
        isAndroidSupported: () => true,
        permissionLease: LocationPermissionLease(),
      );
      final controller = ContextualNotificationsController(
        gateway: gateway,
        eligibilityEngine: engine,
        ownershipGuard: guard,
        scheduleRefresh: (_, cb) {
          final t = _FakeTimer(cb);
          timers.add(t);
          return t;
        },
      );
      final bridge = GeofenceNotificationBridge(
        coordinator: coordinator,
        eligibilityEngine: engine,
        gateway: gateway,
        ownershipGuard: guard,
        readMonitoringState: () => const A6MonitoringState(
          status: LocationRuntimeStatus.monitoring,
          isAuthorizationActive: true,
          isAcquisitionRunning: true,
          hasNativeOwnershipUncertainty: false,
          sessionRevision: 1,
        ),
        readConsentEnabled: () => controller.isConsentEnabled,
        readLifecycleResumed: () => controller.isLifecycleResumed,
      );
      controller.attachBridge(bridge);
      addTearDown(() async {
        await controller.shutdown();
        bridge.dispose();
        gateway.dispose();
        await coordinator.close();
      });

      expect(await controller.enable(), ContextualNotificationsStatus.ready);
      expect(timers, hasLength(1));
      final originalTimer = timers.single;
      expect(originalTimer.isActive, isTrue);

      // Initiate a normal native dispatch -> periodic timer stays intact (no starvation)
      // while ticks during unresolved dispatch are safely skipped with zero platform calls.
      bridge.handleCandidateBatch([
        GeofenceEvent(
          ruleId: 'r1',
          type: GeofenceEventType.entered,
          occurredAt: wall,
        ),
      ]);
      expect(controller.hasUnresolvedNativeDispatch, isTrue);
      expect(originalTimer.isActive, isTrue);
      final checksBeforeTick = platform.areEnabledCalls;
      originalTimer.fire();
      await Future<void>.delayed(Duration.zero);
      expect(platform.areEnabledCalls, checksBeforeTick);

      // Native show() completes normally -> same timer continues without reset/starvation!
      showCompleter1.complete();
      await Future<void>.delayed(Duration.zero);
      expect(controller.hasUnresolvedNativeDispatch, isFalse);
      expect(timers, hasLength(1));
      expect(originalTimer.isActive, isTrue);

      // Advance 30s and fire periodic timer -> readiness refreshes cleanly past 60s
      now = const Duration(seconds: 40);
      originalTimer.fire();
      await Future<void>.delayed(Duration.zero);
      now = const Duration(seconds: 80);
      expect(controller.isCapabilityFreshNow, isTrue);
      expect(controller.status, ContextualNotificationsStatus.ready);

      // Also verify slow completion past 60s triggers immediate non-prompting refresh!
      final showCompleter2 = Completer<void>();
      platform.onShow = () => showCompleter2.future;
      now = const Duration(minutes: 31);
      await controller.refreshNow();
      bridge.handleCandidateBatch([
        GeofenceEvent(
          ruleId: 'r1',
          type: GeofenceEventType.dwelled,
          occurredAt: wall.add(const Duration(minutes: 31)),
        ),
      ]);
      expect(controller.hasUnresolvedNativeDispatch, isTrue);

      // Capability expires while dispatch is still settling, then dispatch completes
      now = const Duration(minutes: 32, seconds: 5);
      showCompleter2.complete();
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(controller.hasUnresolvedNativeDispatch, isFalse);
      expect(controller.isCapabilityFreshNow, isTrue);
      expect(controller.status, ContextualNotificationsStatus.ready);
      expect(platform.requestPermissionCalls, 0);
    });
  });
}
