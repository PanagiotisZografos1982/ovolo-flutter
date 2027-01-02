import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:ovolo/core/models/expense_category.dart';
import 'package:ovolo/core/models/place_rule.dart';
import 'package:ovolo/features/contextual_notifications/domain/notification_dispatch_outcome.dart';
import 'package:ovolo/features/contextual_notifications/domain/notification_eligibility.dart';
import 'package:ovolo/features/contextual_notifications/domain/notification_policy.dart';
import 'package:ovolo/features/contextual_notifications/integration/geofence_notification_bridge.dart';
import 'package:ovolo/features/contextual_notifications/integration/notification_dispatch_ownership_guard.dart';
import 'package:ovolo/features/contextual_notifications/messaging/contextual_message_engine.dart';
import 'package:ovolo/features/contextual_notifications/policy/notification_dispatch_contract.dart';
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

final class _FakeLocationGateway implements LocationMonitoringGateway {
  int watchPositionsCalls = 0;
  StreamController<Position>? currentController;

  @override
  Future<bool> isLocationServiceEnabled() async => true;

  @override
  Future<LocationPermission> checkPermission() async =>
      LocationPermission.whileInUse;

  @override
  Future<LocationPermission> requestPermission() async =>
      LocationPermission.whileInUse;

  @override
  Future<LocationAccuracyStatus> getLocationAccuracy() async =>
      LocationAccuracyStatus.precise;

  @override
  Stream<Position> watchPositions({required Duration interval}) {
    watchPositionsCalls += 1;
    currentController = StreamController<Position>.broadcast(sync: true);
    return currentController!.stream;
  }

  Future<void> close() async {
    await currentController?.close();
  }
}

final class _FakeNotificationPlatform implements AndroidNotificationPlatform {
  bool? notificationsEnabled = true;
  bool? permissionRequestResult = true;
  List<AndroidChannelInspection>? channels = const [
    AndroidChannelInspection(
      id: ContextualNotificationChannelConfig.defaultChannelId,
      isBlocked: false,
    ),
  ];

  final List<({int id, String title, String body})> shown = [];
  Future<void> Function({
    required int id,
    required String title,
    required String body,
    required ContextualNotificationChannelConfig channelConfig,
  })?
  onShow;

  @override
  Future<bool?> initialize({required String defaultIconResourceName}) async =>
      true;

  @override
  Future<void> createNotificationChannel(
    ContextualNotificationChannelConfig config,
  ) async {}

  @override
  Future<bool?> areNotificationsEnabled() async => notificationsEnabled;

  @override
  Future<bool?> requestNotificationsPermission() async =>
      permissionRequestResult;

  @override
  Future<List<AndroidChannelInspection>?> getNotificationChannels() async =>
      channels;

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
    if (onShow != null) {
      return onShow!(
        id: id,
        title: title,
        body: body,
        channelConfig: channelConfig,
      );
    }
    return Future<void>.value();
  }
}

final class _CustomDispatcher implements ContextualNotificationDispatcher {
  _CustomDispatcher(this._onStart);

  final NotificationDispatchHandle Function(NotificationDispatchRequest request)
  _onStart;

  @override
  NotificationDispatchHandle startImmediateDispatch(
    NotificationDispatchRequest request,
  ) => _onStart(request);
}

final class _InMemoryRuleStore {
  _InMemoryRuleStore(Iterable<PlaceRule> initial)
    : rules = List<PlaceRule>.of(initial);

  final List<PlaceRule> rules;

  Future<List<PlaceRule>> loadAll() async => List<PlaceRule>.of(rules);

  Future<void> insert(PlaceRule rule) async => rules.add(rule);

  Future<bool> update(PlaceRule rule) async {
    final idx = rules.indexWhere((r) => r.id == rule.id);
    if (idx < 0) return false;
    rules[idx] = rule;
    return true;
  }

  Future<bool> delete(String id) async {
    final before = rules.length;
    rules.removeWhere((r) => r.id == id);
    return rules.length < before;
  }
}

Position _makePosition({
  required double lat,
  required double lon,
  required DateTime timestamp,
  double accuracy = 10,
}) => Position(
  latitude: lat,
  longitude: lon,
  timestamp: timestamp,
  accuracy: accuracy,
  altitude: 0,
  altitudeAccuracy: 0,
  heading: 0,
  headingAccuracy: 0,
  speed: 0,
  speedAccuracy: 0,
  isMocked: false,
  hasAccuracy: true,
);

/// Helper bundling real A6 components + real A7 bridge with controlled clocks.
final class _IntegrationHarness {
  _IntegrationHarness({
    required List<PlaceRule> initialRules,
    ContextualNotificationPolicy? notificationPolicy,
    ContextualMessageEngine messageEngine = const ContextualMessageEngine(),
    ContextualNotificationDispatcher? dispatcherOverride,
    NotificationDispatchOwnershipGuard? ownershipGuard,
    GeofencePolicy? geofencePolicy,
  }) : store = _InMemoryRuleStore(initialRules),
       locationGateway = _FakeLocationGateway(),
       notificationPlatform = _FakeNotificationPlatform(),
       permissionLease = LocationPermissionLease(),
       ownershipGuard =
           ownershipGuard ?? NotificationDispatchOwnershipGuard() {
    coordinator = PlaceRulesSyncCoordinator(
      loadRules: store.loadAll,
      insertRule: store.insert,
      updateRule: store.update,
      deleteRule: store.delete,
    );
    final preflight = LocationMonitoringPreflight(
      gateway: locationGateway,
      isAndroidSupported: () => true,
      tryAcquirePermissionRequest: () =>
          permissionLease.tryAcquire(locationGateway),
    );
    runtime = LocationMonitoringRuntime(
      gateway: locationGateway,
      coordinator: coordinator,
      preflight: preflight,
      policy: geofencePolicy ?? GeofencePolicy(),
      wallClock: () => wallNow,
      monotonicClock: () => monoNow,
      scheduleWatchdog: (interval, cb) =>
          Timer(const Duration(days: 365), () {}),
      isLifecycleResumed: () => isResumed,
    );
    notificationGateway = AndroidNotificationGateway(
      platform: notificationPlatform,
      monotonicClock: () => monoNow,
      isAndroidSupported: () => true,
      permissionLease: permissionLease,
      capabilityFreshness:
          (notificationPolicy ?? ContextualNotificationPolicy())
              .capabilityFreshness,
    );
    eligibilityEngine = NotificationEligibilityEngine(
      policy: notificationPolicy,
      monotonicClock: () => monoNow,
    );
    bridge = GeofenceNotificationBridge(
      coordinator: coordinator,
      eligibilityEngine: eligibilityEngine,
      gateway: notificationGateway,
      messageEngine: messageEngine,
      dispatcher: dispatcherOverride,
      ownershipGuard: this.ownershipGuard,
      readMonitoringState: () =>
          A6MonitoringState.fromController(monitoringController),
      readConsentEnabled: () => isConsentEnabled,
      readLifecycleResumed: () => isResumed,
    );
    monitoringController = LocationMonitoringController(
      runtime,
      eventCandidateConsumer: bridge.handleCandidateBatch,
    );
  }

  final _InMemoryRuleStore store;
  final _FakeLocationGateway locationGateway;
  final _FakeNotificationPlatform notificationPlatform;
  final LocationPermissionLease permissionLease;
  final NotificationDispatchOwnershipGuard ownershipGuard;

  late final PlaceRulesSyncCoordinator coordinator;
  late final LocationMonitoringRuntime runtime;
  late final LocationMonitoringController monitoringController;
  late final AndroidNotificationGateway notificationGateway;
  late final NotificationEligibilityEngine eligibilityEngine;
  late final GeofenceNotificationBridge bridge;

  DateTime wallNow = DateTime.utc(2027, 1, 1, 12, 0, 0);
  Duration monoNow = const Duration(seconds: 10);
  bool isResumed = true;
  bool isConsentEnabled = true;

  void advance(Duration delta) {
    wallNow = wallNow.add(delta);
    monoNow = monoNow + delta;
  }

  Future<void> startAllReady() async {
    await coordinator.refresh();
    await notificationGateway.initializeAndInspect(canContinue: () => isResumed);
    final outcome = await monitoringController.start();
    expect(outcome, LocationPreflightOutcome.ready);
  }

  Future<void> emitFix({required double lat, required double lon}) async {
    locationGateway.currentController!.add(
      _makePosition(lat: lat, lon: lon, timestamp: wallNow),
    );
    await Future<void>.delayed(Duration.zero);
  }

  Future<void> teardown() async {
    await monitoringController.shutdown();
    bridge.dispose();
    notificationGateway.dispose();
    await coordinator.close();
    await locationGateway.close();
  }
}

void main() {
  final cafeRule = PlaceRule(
    id: 'rule-cafe',
    placeLabel: 'My Secret Neighborhood Cafe',
    latitude: 37.9838,
    longitude: 23.7275,
    radiusMeters: 100,
    categoryId: ExpenseCategoryCatalog.coffee.id,
    isEnabled: true,
  );
  final marketRule = PlaceRule(
    id: 'rule-market',
    placeLabel: 'Private Corner Market',
    latitude: 37.9838,
    longitude: 23.7275,
    radiusMeters: 100,
    categoryId: ExpenseCategoryCatalog.supermarket.id,
    isEnabled: true,
  );
  const insideLat = 37.9838;
  const insideLon = 23.7275;
  const outsideLat = 37.9950;
  const outsideLon = 23.7400;

  group('Real A6 end-to-end candidate delivery and deduplication', () {
    test('delivers entered then dwelled (after cooldown), suppresses exit and re-entry, uses single A6 location stream', () async {
      final h = _IntegrationHarness(
        initialRules: [cafeRule],
        // Shortened rule/global cooldown here only to observe dwell after
        // confirmed arrival within the same explicit A6 session.
        notificationPolicy: ContextualNotificationPolicy(
          globalCooldown: const Duration(seconds: 10),
          ruleCooldown: const Duration(seconds: 10),
          rollingWindow: const Duration(minutes: 60),
          maxAttemptsPerWindow: 3,
          capabilityFreshness: const Duration(minutes: 5),
        ),
      );
      addTearDown(h.teardown);

      await h.startAllReady();
      // Only ONE location subscription opened by A6 — zero extra streams from A7!
      expect(h.locationGateway.watchPositionsCalls, 1);

      // 2 outside confirmations -> outside baseline, zero notifications
      h.advance(const Duration(seconds: 5));
      await h.emitFix(lat: outsideLat, lon: outsideLon);
      h.advance(const Duration(seconds: 5));
      await h.emitFix(lat: outsideLat, lon: outsideLon);
      expect(h.notificationPlatform.shown, isEmpty);

      // 2 inside confirmations -> confirmed ENTERED -> privacy-safe generic notification!
      h.advance(const Duration(seconds: 5));
      await h.emitFix(lat: insideLat, lon: insideLon);
      expect(h.notificationPlatform.shown, isEmpty);
      h.advance(const Duration(seconds: 5));
      await h.emitFix(lat: insideLat, lon: insideLon);

      expect(h.notificationPlatform.shown, hasLength(1));
      expect(
        h.notificationPlatform.shown.single.title,
        'Μια στιγμή πριν από την αγορά',
      );
      expect(h.notificationPlatform.shown.single.title, isNot(contains('Secret')));
      expect(h.notificationPlatform.shown.single.body, isNot(contains('37.9838')));
      expect(h.bridge.diagnostics.dispatchAttemptCount, 1);
      expect(h.bridge.diagnostics.completedDispatchCount, 1);

      // Stay inside >= 30s -> confirmed DWELLED (in 5s steps so A6 maxObservationGap=15s stays healthy)
      for (var step = 0; step < 6; step++) {
        h.advance(const Duration(seconds: 5));
        await h.emitFix(lat: insideLat, lon: insideLon);
      }

      expect(h.notificationPlatform.shown, hasLength(2));
      expect(
        h.notificationPlatform.shown[1].title,
        'Μικρή παύση συνειδητής επιλογής',
      );
      expect(h.bridge.diagnostics.dispatchAttemptCount, 2);

      // Exit (2 outside confirmations) -> NO notification
      h.advance(const Duration(seconds: 5));
      await h.emitFix(lat: outsideLat, lon: outsideLon);
      h.advance(const Duration(seconds: 5));
      await h.emitFix(lat: outsideLat, lon: outsideLon);
      expect(h.notificationPlatform.shown, hasLength(2));

      // Re-enter in SAME explicit A6 session -> A6 session deduplicator suppresses re-entry!
      h.advance(const Duration(seconds: 15));
      await h.emitFix(lat: insideLat, lon: insideLon);
      h.advance(const Duration(seconds: 5));
      await h.emitFix(lat: insideLat, lon: insideLon);
      expect(h.notificationPlatform.shown, hasLength(2));
      expect(h.locationGateway.watchPositionsCalls, 1);
    });

    test('initial inside presence produces zero arrival notifications', () async {
      final h = _IntegrationHarness(initialRules: [cafeRule]);
      addTearDown(h.teardown);

      await h.startAllReady();

      // First two confirmed fixes are ALREADY inside -> presentAtStart -> NO notification
      h.advance(const Duration(seconds: 5));
      await h.emitFix(lat: insideLat, lon: insideLon);
      h.advance(const Duration(seconds: 5));
      await h.emitFix(lat: insideLat, lon: insideLon);

      expect(h.notificationPlatform.shown, isEmpty);
      expect(h.bridge.diagnostics.dispatchAttemptCount, 0);
    });

    test('multiple overlapping rules in one A6 batch dispatch at most one in deterministic order', () async {
      final h = _IntegrationHarness(
        initialRules: [marketRule, cafeRule],
        messageEngine: const ContextualMessageEngine(useCategoryVariation: true),
      );
      addTearDown(h.teardown);

      await h.startAllReady();

      // Outside baseline
      h.advance(const Duration(seconds: 5));
      await h.emitFix(lat: outsideLat, lon: outsideLon);
      h.advance(const Duration(seconds: 5));
      await h.emitFix(lat: outsideLat, lon: outsideLon);

      // Simultaneous arrival into both rule-cafe and rule-market -> rule-cafe wins alphabetically!
      h.advance(const Duration(seconds: 5));
      await h.emitFix(lat: insideLat, lon: insideLon);
      h.advance(const Duration(seconds: 5));
      await h.emitFix(lat: insideLat, lon: insideLon);

      expect(h.notificationPlatform.shown, hasLength(1));
      expect(h.notificationPlatform.shown.single.id, 77000);
      expect(
        h.bridge.diagnostics.lastDispatchRecord!.candidate!.ruleId,
        'rule-cafe',
      );
      expect(h.bridge.diagnostics.suppressedCount, 1);
      expect(
        h.bridge.diagnostics.lastSuppressionReason,
        NotificationSuppressionReason.batchLimitReached,
      );
    });
  });

  group('Consent, capability freshness, blocked channels, and rule authority', () {
    test('suppresses when notifications are disabled, channel is blocked, or capability is stale', () async {
      final h = _IntegrationHarness(initialRules: [cafeRule]);
      addTearDown(h.teardown);

      await h.startAllReady();
      // Establish outside baseline first
      h.advance(const Duration(seconds: 5));
      await h.emitFix(lat: outsideLat, lon: outsideLon);
      h.advance(const Duration(seconds: 5));
      await h.emitFix(lat: outsideLat, lon: outsideLon);

      // 1. Notifications consent OFF -> suppressed without dispatch
      h.isConsentEnabled = false;
      h.advance(const Duration(seconds: 5));
      await h.emitFix(lat: insideLat, lon: insideLon);
      h.advance(const Duration(seconds: 5));
      await h.emitFix(lat: insideLat, lon: insideLon);
      expect(h.notificationPlatform.shown, isEmpty);
      expect(
        h.bridge.diagnostics.lastSuppressionReason,
        NotificationSuppressionReason.consentDisabled,
      );

      // 2. Re-enable consent + block channel -> restart explicit A6 session to get fresh entry
      h.isConsentEnabled = true;
      h.notificationPlatform.channels = const [
        AndroidChannelInspection(
          id: ContextualNotificationChannelConfig.defaultChannelId,
          isBlocked: true,
        ),
      ];
      await h.notificationGateway.refreshCapability(canContinue: () => true);

      await h.monitoringController.stop();
      h.bridge.handleMonitoringSessionChanged();
      await h.monitoringController.start();

      h.advance(const Duration(seconds: 5));
      await h.emitFix(lat: outsideLat, lon: outsideLon);
      h.advance(const Duration(seconds: 5));
      await h.emitFix(lat: outsideLat, lon: outsideLon);
      h.advance(const Duration(seconds: 5));
      await h.emitFix(lat: insideLat, lon: insideLon);
      h.advance(const Duration(seconds: 5));
      await h.emitFix(lat: insideLat, lon: insideLon);

      expect(h.notificationPlatform.shown, isEmpty);
      expect(
        h.bridge.diagnostics.lastSuppressionReason,
        NotificationSuppressionReason.capabilityUnavailable,
      );

      // 3. Unblock channel, refresh capability, then let 60s capability freshness expire -> suppressed!
      h.notificationPlatform.channels = const [
        AndroidChannelInspection(
          id: ContextualNotificationChannelConfig.defaultChannelId,
          isBlocked: false,
        ),
      ];
      await h.notificationGateway.refreshCapability(canContinue: () => true);
      expect(h.notificationPlatform.shown, isEmpty); // No replay on recovery!

      h.advance(const Duration(seconds: 61));
      h.bridge.handleCandidateBatch([
        GeofenceEvent(
          ruleId: cafeRule.id,
          type: GeofenceEventType.entered,
          occurredAt: h.wallNow,
        ),
      ]);
      expect(h.notificationPlatform.shown, isEmpty);
      expect(
        h.bridge.diagnostics.lastSuppressionReason,
        NotificationSuppressionReason.capabilityUnavailable,
      );
    });

    test('suppresses disabled, removed, replaced, and stale-authority rules without parallel cache leaks', () async {
      final h = _IntegrationHarness(initialRules: [cafeRule, marketRule]);
      addTearDown(h.teardown);

      await h.startAllReady();

      // Disable cafeRule via authoritative coordinator
      await h.coordinator.updateRule(cafeRule.copyWith(isEnabled: false));
      h.bridge.handleCandidateBatch([
        GeofenceEvent(
          ruleId: cafeRule.id,
          type: GeofenceEventType.entered,
          occurredAt: h.wallNow,
        ),
      ]);
      expect(h.notificationPlatform.shown, isEmpty);
      expect(
        h.bridge.diagnostics.lastSuppressionReason,
        NotificationSuppressionReason.ruleAuthorityUnavailable,
      );

      // Delete marketRule via authoritative coordinator
      await h.coordinator.deleteRule(marketRule.id);
      h.bridge.handleCandidateBatch([
        GeofenceEvent(
          ruleId: marketRule.id,
          type: GeofenceEventType.entered,
          occurredAt: h.wallNow,
        ),
      ]);
      expect(h.notificationPlatform.shown, isEmpty);
      expect(
        h.bridge.diagnostics.lastSuppressionReason,
        NotificationSuppressionReason.ruleAuthorityUnavailable,
      );

      // Replace with a new rule while coordinator is BUSY (in-flight refresh) -> stale authority suppressed!
      final loadGate = Completer<List<PlaceRule>>();
      final busyCoordinator = PlaceRulesSyncCoordinator(
        loadRules: () => loadGate.future,
        insertRule: (_) async {},
        updateRule: (_) async => true,
        deleteRule: (_) async => true,
      );
      unawaited(busyCoordinator.refresh());
      expect(busyCoordinator.state, PlaceRulesSyncState.busy);

      final busyBridge = GeofenceNotificationBridge(
        coordinator: busyCoordinator,
        eligibilityEngine: h.eligibilityEngine,
        gateway: h.notificationGateway,
        readMonitoringState: () => const A6MonitoringState(
          status: LocationRuntimeStatus.monitoring,
          isAuthorizationActive: true,
          isAcquisitionRunning: true,
          hasNativeOwnershipUncertainty: false,
          sessionRevision: 1,
        ),
        readConsentEnabled: () => true,
        readLifecycleResumed: () => true,
      );
      busyBridge.handleCandidateBatch([
        GeofenceEvent(
          ruleId: 'rule-new',
          type: GeofenceEventType.entered,
          occurredAt: h.wallNow,
        ),
      ]);
      expect(h.notificationPlatform.shown, isEmpty);
      expect(
        busyBridge.diagnostics.lastSuppressionReason,
        NotificationSuppressionReason.ruleAuthorityUnavailable,
      );

      loadGate.complete(const <PlaceRule>[]);
      await busyCoordinator.close();
      busyBridge.dispose();
    });
  });

  group('Adversarial safety: lifecycle, revalidation, reentrancy, failures, unresolved Futures', () {
    test('lifecycle suspension invalidates cached readiness and resume does not replay suppressed candidates', () async {
      final h = _IntegrationHarness(initialRules: [cafeRule]);
      addTearDown(h.teardown);

      await h.startAllReady();

      // Suspend lifecycle -> invalidates bridge epoch + gateway cached readiness
      h.isResumed = false;
      h.bridge.handleLifecycleSuspended();
      h.monitoringController.didChangeAppLifecycleState(
        AppLifecycleState.paused,
      );

      expect(h.notificationGateway.isReadyAt(h.monoNow), isFalse);

      // Candidate arriving while suspended is suppressed
      h.bridge.handleCandidateBatch([
        GeofenceEvent(
          ruleId: cafeRule.id,
          type: GeofenceEventType.entered,
          occurredAt: h.wallNow,
        ),
      ]);
      expect(h.notificationPlatform.shown, isEmpty);
      expect(
        h.bridge.diagnostics.lastSuppressionReason,
        NotificationSuppressionReason.appNotInForeground,
      );

      // Resume lifecycle + refresh capability -> zero replay of dropped candidate
      h.isResumed = true;
      h.monitoringController.didChangeAppLifecycleState(
        AppLifecycleState.resumed,
      );
      await h.notificationGateway.refreshCapability(canContinue: () => true);
      expect(h.notificationPlatform.shown, isEmpty);
    });

    test('aborts safely before native initiation when state invalidates between reservation and dispatch', () async {
      var monoNow = const Duration(seconds: 10);
      final wallNow = DateTime.utc(2027, 1, 1, 12);
      final platform = _FakeNotificationPlatform();
      final coordinator = PlaceRulesSyncCoordinator(
        loadRules: () async => [cafeRule],
        insertRule: (_) async {},
        updateRule: (_) async => true,
        deleteRule: (_) async => true,
      );
      await coordinator.refresh();

      final gateway = AndroidNotificationGateway(
        platform: platform,
        monotonicClock: () => monoNow,
        isAndroidSupported: () => true,
      );
      await gateway.initializeAndInspect(canContinue: () => true);

      final engine = NotificationEligibilityEngine(
        monotonicClock: () => monoNow,
      );

      // Consent returns true during Step 1, then flips to false on Step 4 final revalidation!
      var consentReads = 0;
      final bridge = GeofenceNotificationBridge(
        coordinator: coordinator,
        eligibilityEngine: engine,
        gateway: gateway,
        readMonitoringState: () => const A6MonitoringState(
          status: LocationRuntimeStatus.monitoring,
          isAuthorizationActive: true,
          isAcquisitionRunning: true,
          hasNativeOwnershipUncertainty: false,
          sessionRevision: 1,
        ),
        readConsentEnabled: () {
          consentReads += 1;
          return consentReads == 1;
        },
        readLifecycleResumed: () => true,
      );

      bridge.handleCandidateBatch([
        GeofenceEvent(
          ruleId: cafeRule.id,
          type: GeofenceEventType.entered,
          occurredAt: wallNow,
        ),
      ]);

      // Native platform show was NEVER invoked!
      expect(platform.shown, isEmpty);
      expect(bridge.diagnostics.abortedBeforeNativeCount, 1);
      expect(bridge.diagnostics.dispatchAttemptCount, 0);
      expect(bridge.diagnostics.uncertainDispatchCount, 1);
      // Single-flight reservation lock was safely released (no leak!)
      expect(engine.hasActiveReservation, isFalse);
      expect(bridge.hasUnresolvedNativeDispatch, isFalse);
      // Conservative budget semantics: budget remains consumed (no retry!)
      expect(engine.trackedRollingAttemptCount, 1);
      expect(engine.lastAttemptAt, const Duration(seconds: 10));

      bridge.dispose();
      gateway.dispose();
      await coordinator.close();
    });

    test('blocks reentrant handleCandidateBatch calls without duplicate dispatch', () async {
      final h = _IntegrationHarness(initialRules: [cafeRule, marketRule]);
      addTearDown(h.teardown);

      await h.startAllReady();

      var reentered = false;
      h.notificationPlatform.onShow = ({
        required id,
        required title,
        required body,
        required channelConfig,
      }) {
        if (!reentered) {
          reentered = true;
          // Attempt reentrant candidate delivery inside synchronous show!
          h.bridge.handleCandidateBatch([
            GeofenceEvent(
              ruleId: marketRule.id,
              type: GeofenceEventType.entered,
              occurredAt: h.wallNow,
            ),
          ]);
        }
        return Future<void>.value();
      };

      h.bridge.handleCandidateBatch([
        GeofenceEvent(
          ruleId: cafeRule.id,
          type: GeofenceEventType.entered,
          occurredAt: h.wallNow,
        ),
      ]);
      await Future<void>.delayed(Duration.zero);

      expect(reentered, isTrue);
      expect(h.notificationPlatform.shown, hasLength(1));
      expect(h.bridge.diagnostics.dispatchAttemptCount, 1);
      expect(
        h.bridge.diagnostics.lastSuppressionReason,
        NotificationSuppressionReason.dispatchInFlight,
      );
    });

    test('contains synchronous exceptions and async failures while keeping A6 operational', () async {
      var throwSync = true;
      final asyncErrCompleter = Completer<NotificationPlatformDispatchOutcome>();
      final throwingDispatcher = _CustomDispatcher((request) {
        if (throwSync) {
          throw StateError('synchronous plugin crash');
        }
        return NotificationDispatchHandle(
          notificationId: request.notificationId,
          completion: asyncErrCompleter.future,
        );
      });

      final h = _IntegrationHarness(
        initialRules: [cafeRule, marketRule],
        dispatcherOverride: throwingDispatcher,
        notificationPolicy: ContextualNotificationPolicy(
          globalCooldown: const Duration(seconds: 5),
          ruleCooldown: const Duration(seconds: 5),
          rollingWindow: const Duration(minutes: 60),
          maxAttemptsPerWindow: 3,
          capabilityFreshness: const Duration(minutes: 5),
        ),
      );
      addTearDown(h.teardown);

      await h.startAllReady();

      // Outside baseline -> real A6 entry triggers synchronous exception inside A7
      h.advance(const Duration(seconds: 5));
      await h.emitFix(lat: outsideLat, lon: outsideLon);
      h.advance(const Duration(seconds: 5));
      await h.emitFix(lat: outsideLat, lon: outsideLon);

      // Must NOT throw into A6!
      h.advance(const Duration(seconds: 5));
      await h.emitFix(lat: insideLat, lon: insideLon);
      h.advance(const Duration(seconds: 5));
      await h.emitFix(lat: insideLat, lon: insideLon);

      // A6 remains healthy and monitoring!
      expect(h.monitoringController.state, LocationRuntimeStatus.monitoring);
      expect(h.monitoringController.isAcquisitionRunning, isTrue);
      expect(h.bridge.diagnostics.failedDispatchCount, 1);
      expect(h.eligibilityEngine.hasActiveReservation, isFalse);
      expect(h.eligibilityEngine.trackedRollingAttemptCount, 1);

      // Now switch to async error and trigger dwell -> also contained!
      throwSync = false;
      for (var step = 0; step < 6; step++) {
        h.advance(const Duration(seconds: 5));
        await h.emitFix(lat: insideLat, lon: insideLon);
      }
      asyncErrCompleter.completeError(Exception('async native error'));
      await Future<void>.delayed(Duration.zero);

      expect(h.monitoringController.state, LocationRuntimeStatus.monitoring);
      expect(h.bridge.diagnostics.failedDispatchCount, 2);
      expect(h.eligibilityEngine.hasActiveReservation, isFalse);
      expect(h.eligibilityEngine.trackedRollingAttemptCount, 2);
    });

    test('unresolved native Future blocks replacement bridge/gateway across disablement and disposal', () async {
      final sharedGuard = NotificationDispatchOwnershipGuard();
      final neverCompletes = Completer<void>();

      final h1 = _IntegrationHarness(
        initialRules: [cafeRule, marketRule],
        ownershipGuard: sharedGuard,
      );
      addTearDown(h1.teardown);

      h1.notificationPlatform.onShow = ({
        required id,
        required title,
        required body,
        required channelConfig,
      }) => neverCompletes.future;

      await h1.startAllReady();

      h1.bridge.handleCandidateBatch([
        GeofenceEvent(
          ruleId: cafeRule.id,
          type: GeofenceEventType.entered,
          occurredAt: h1.wallNow,
        ),
      ]);

      expect(h1.bridge.hasUnresolvedNativeDispatch, isTrue);
      expect(sharedGuard.hasUnresolvedDispatch, isTrue);
      expect(h1.notificationPlatform.shown, hasLength(1));

      // Disable consent, suspend lifecycle, and dispose bridge 1 -> ownership stays held!
      h1.isConsentEnabled = false;
      h1.bridge.handleConsentDisabled();
      h1.bridge.handleLifecycleSuspended();
      h1.bridge.dispose();
      expect(sharedGuard.hasUnresolvedDispatch, isTrue);

      // Construct a BRAND NEW replacement harness sharing the same ownership guard!
      final h2 = _IntegrationHarness(
        initialRules: [marketRule],
        ownershipGuard: sharedGuard,
      );
      addTearDown(h2.teardown);
      await h2.startAllReady();

      h2.bridge.handleCandidateBatch([
        GeofenceEvent(
          ruleId: marketRule.id,
          type: GeofenceEventType.entered,
          occurredAt: h2.wallNow,
        ),
      ]);

      // Replacement bridge MUST NOT bypass unresolved dispatch protection!
      expect(h2.notificationPlatform.shown, isEmpty);
      expect(
        h2.bridge.diagnostics.lastSuppressionReason,
        NotificationSuppressionReason.dispatchInFlight,
      );
      expect(h2.bridge.hasUnresolvedNativeDispatch, isTrue);
    });

    test('stale completion settles reservation without overwriting newer epoch UI/session state and preserves cooldowns', () async {
      final showCompleter = Completer<void>();
      final h = _IntegrationHarness(initialRules: [cafeRule, marketRule]);
      addTearDown(h.teardown);

      h.notificationPlatform.onShow = ({
        required id,
        required title,
        required body,
        required channelConfig,
      }) => showCompleter.future;

      await h.startAllReady();

      // Dispatch 1 for cafeRule
      h.bridge.handleCandidateBatch([
        GeofenceEvent(
          ruleId: cafeRule.id,
          type: GeofenceEventType.entered,
          occurredAt: h.wallNow,
        ),
      ]);
      expect(h.bridge.diagnostics.dispatchAttemptCount, 1);
      expect(
        h.bridge.diagnostics.lastDispatchRecord!.status,
        NotificationDispatchStatus.initiated,
      );

      // Session changes & consent toggles BEFORE showCompleter resolves -> epoch advances!
      var listenerCalls = 0;
      h.bridge.addListener(() => listenerCalls += 1);
      h.bridge.handleConsentDisabled();
      h.bridge.handleMonitoringSessionChanged();

      // Old Future finally resolves -> reservation settles safely, UI state NOT overwritten!
      showCompleter.complete();
      await Future<void>.delayed(Duration.zero);

      expect(h.eligibilityEngine.hasActiveReservation, isFalse);
      expect(h.bridge.hasUnresolvedNativeDispatch, isFalse);
      expect(h.bridge.diagnostics.completedDispatchCount, 0);
      expect(h.bridge.diagnostics.uncertainDispatchCount, 0);
      expect(listenerCalls, 0);

      // Cooldowns are STILL preserved after consent toggle + A6 session restart!
      h.advance(const Duration(minutes: 2));
      await h.monitoringController.stop();
      await h.monitoringController.start();
      await h.notificationGateway.refreshCapability(canContinue: () => true);

      h.bridge.handleCandidateBatch([
        GeofenceEvent(
          ruleId: marketRule.id,
          type: GeofenceEventType.entered,
          occurredAt: h.wallNow,
        ),
      ]);
      expect(h.notificationPlatform.shown, hasLength(1));
      expect(
        h.bridge.diagnostics.lastSuppressionReason,
        NotificationSuppressionReason.globalCooldownActive,
      );
    });
  });
}
