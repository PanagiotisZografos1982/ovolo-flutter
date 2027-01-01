import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:ovolo/features/contextual_notifications/domain/notification_capability.dart';
import 'package:ovolo/features/contextual_notifications/domain/notification_candidate.dart';
import 'package:ovolo/features/contextual_notifications/domain/notification_message.dart';
import 'package:ovolo/features/contextual_notifications/policy/notification_dispatch_contract.dart';
import 'package:ovolo/features/contextual_notifications/services/android_notification_gateway.dart';
import 'package:ovolo/features/contextual_notifications/services/android_notification_platform.dart';
import 'package:ovolo/features/contextual_notifications/services/notification_channel_config.dart';
import 'package:ovolo/features/geofencing/monitoring/location_permission_lease.dart';

final class _FakeAndroidNotificationPlatform
    implements AndroidNotificationPlatform {
  Future<bool?> Function(String icon)? onInitialize;
  Future<void> Function(ContextualNotificationChannelConfig config)?
  onCreateChannel;
  Future<bool?> Function()? onAreEnabled;
  Future<bool?> Function()? onRequestPermission;
  Future<List<AndroidChannelInspection>?> Function()? onGetChannels;
  Future<bool?> Function()? onOpenSettings;
  Future<void> Function({
    required int id,
    required String title,
    required String body,
    required ContextualNotificationChannelConfig channelConfig,
  })?
  onShow;

  int initializeCalls = 0;
  int createChannelCalls = 0;
  int areEnabledCalls = 0;
  int requestPermissionCalls = 0;
  int getChannelsCalls = 0;
  int openSettingsCalls = 0;
  int showCalls = 0;

  bool? initializedResult = true;
  bool? notificationsEnabled = true;
  bool? permissionRequestResult = true;
  bool? openSettingsResult = true;
  List<AndroidChannelInspection>? channels = const [
    AndroidChannelInspection(
      id: ContextualNotificationChannelConfig.defaultChannelId,
      isBlocked: false,
    ),
  ];

  @override
  Future<bool?> initialize({required String defaultIconResourceName}) {
    initializeCalls++;
    if (onInitialize != null) {
      return onInitialize!(defaultIconResourceName);
    }
    return Future<bool?>.value(initializedResult);
  }

  @override
  Future<void> createNotificationChannel(
    ContextualNotificationChannelConfig config,
  ) {
    createChannelCalls++;
    if (onCreateChannel != null) {
      return onCreateChannel!(config);
    }
    return Future<void>.value();
  }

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
  Future<List<AndroidChannelInspection>?> getNotificationChannels() {
    getChannelsCalls++;
    if (onGetChannels != null) {
      return onGetChannels!();
    }
    return Future<List<AndroidChannelInspection>?>.value(channels);
  }

  @override
  Future<bool?> openAppNotificationSettings() {
    openSettingsCalls++;
    if (onOpenSettings != null) {
      return onOpenSettings!();
    }
    return Future<bool?>.value(openSettingsResult);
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

void main() {
  NotificationDispatchRequest makeRequest({int id = 77000}) {
    final candidate = NotificationCandidate(
      ruleId: 'rule-1',
      trigger: ContextualNotificationTrigger.entered,
      occurredAt: DateTime.utc(2027, 1, 1, 12),
    );
    final message = NotificationMessage(
      title: 'Μια στιγμή πριν από την αγορά',
      body: 'Σκέψου αν η επόμενη αγορά σου ταιριάζει στους οικονομικούς σου στόχους.',
      trigger: ContextualNotificationTrigger.entered,
    );
    return NotificationDispatchRequest(
      notificationId: id,
      candidate: candidate,
      message: message,
    );
  }

  group('Construction and non-prompting initialization / channel inspection', () {
    test('constructor has zero platform side effects and starts unknown', () {
      final platform = _FakeAndroidNotificationPlatform();
      final gateway = AndroidNotificationGateway(
        platform: platform,
        isAndroidSupported: () => true,
      );

      expect(platform.initializeCalls, 0);
      expect(platform.createChannelCalls, 0);
      expect(platform.areEnabledCalls, 0);
      expect(platform.requestPermissionCalls, 0);
      expect(gateway.isInitialized, isFalse);
      expect(
        gateway.cachedCapability,
        const NotificationCapabilitySnapshot.unknown(),
      );
      expect(gateway.isReadyAt(Duration.zero), isFalse);
    });

    test('rejects non-positive capabilityFreshness', () {
      final platform = _FakeAndroidNotificationPlatform();
      expect(
        () => AndroidNotificationGateway(
          platform: platform,
          capabilityFreshness: Duration.zero,
        ),
        throwsA(
          isA<ArgumentError>()
              .having((e) => e.name, 'name', 'capabilityFreshness'),
        ),
      );
    });

    test('initializeAndInspect prepares channel once, never prompts, and reports ready', () async {
      var now = const Duration(seconds: 10);
      final platform = _FakeAndroidNotificationPlatform();
      final gateway = AndroidNotificationGateway(
        platform: platform,
        monotonicClock: () => now,
        isAndroidSupported: () => true,
      );

      final r1 = await gateway.initializeAndInspect(canContinue: () => true);
      expect(r1.status, NotificationGatewayOperationStatus.ready);
      expect(r1.capability.status, NotificationCapabilityStatus.ready);
      expect(r1.capability.checkedAt, const Duration(seconds: 10));
      expect(r1.channelState, AndroidChannelInspectionState.available);
      expect(platform.initializeCalls, 1);
      expect(platform.createChannelCalls, 1);
      expect(platform.requestPermissionCalls, 0);
      expect(gateway.isReadyAt(const Duration(seconds: 70)), isTrue);
      expect(
        gateway.isReadyAt(const Duration(seconds: 70, microseconds: 1)),
        isFalse,
      );

      // Refresh does not re-initialize or recreate channel
      now = const Duration(seconds: 80);
      final r2 = await gateway.refreshCapability(canContinue: () => true);
      expect(r2.status, NotificationGatewayOperationStatus.ready);
      expect(platform.initializeCalls, 1);
      expect(platform.createChannelCalls, 1);
      expect(platform.requestPermissionCalls, 0);
      expect(gateway.isReadyAt(const Duration(seconds: 140)), isTrue);
    });

    test('distinguishes blocked, missing, unavailable, and pre-Oreo (API 24-25) channel states', () async {
      var now = const Duration(seconds: 1);
      final platform = _FakeAndroidNotificationPlatform();
      final gateway = AndroidNotificationGateway(
        platform: platform,
        monotonicClock: () => now,
        isAndroidSupported: () => true,
      );

      // 1. Blocked channel (Importance.none)
      platform.channels = const [
        AndroidChannelInspection(
          id: ContextualNotificationChannelConfig.defaultChannelId,
          isBlocked: true,
        ),
      ];
      final blocked = await gateway.initializeAndInspect(
        canContinue: () => true,
      );
      expect(blocked.status, NotificationGatewayOperationStatus.channelBlocked);
      expect(
        blocked.capability.status,
        NotificationCapabilityStatus.channelBlocked,
      );
      expect(blocked.channelState, AndroidChannelInspectionState.blocked);
      expect(gateway.isReadyAt(now), isFalse);

      // 2. Missing channel on OS that previously reported channels
      now = const Duration(seconds: 2);
      platform.channels = const <AndroidChannelInspection>[];
      final missing = await gateway.refreshCapability(canContinue: () => true);
      expect(missing.status, NotificationGatewayOperationStatus.channelMissing);
      expect(
        missing.capability.status,
        NotificationCapabilityStatus.uninitialized,
      );
      expect(missing.channelState, AndroidChannelInspectionState.missing);
      expect(gateway.isReadyAt(now), isFalse);

      // 3. Unavailable channel inspection (null or throwing)
      now = const Duration(seconds: 3);
      platform.channels = null;
      final unavailable = await gateway.refreshCapability(
        canContinue: () => true,
      );
      expect(
        unavailable.status,
        NotificationGatewayOperationStatus.unavailable,
      );
      expect(
        unavailable.capability.status,
        NotificationCapabilityStatus.unavailable,
      );
      expect(
        unavailable.channelState,
        AndroidChannelInspectionState.unavailable,
      );

      // 4. Pre-Oreo Android (API 24-25): empty list immediately after channel creation
      final preOreoPlatform = _FakeAndroidNotificationPlatform()
        ..channels = const <AndroidChannelInspection>[];
      final preOreoGateway = AndroidNotificationGateway(
        platform: preOreoPlatform,
        monotonicClock: () => now,
        isAndroidSupported: () => true,
      );
      final preOreoResult = await preOreoGateway.initializeAndInspect(
        canContinue: () => true,
      );
      expect(preOreoResult.status, NotificationGatewayOperationStatus.ready);
      expect(
        preOreoResult.channelState,
        AndroidChannelInspectionState.notApplicablePreOreo,
      );
      expect(preOreoGateway.isReadyAt(now), isTrue);
    });

    test('rejects unsupported platforms without invoking plugin', () async {
      final platform = _FakeAndroidNotificationPlatform();
      final gateway = AndroidNotificationGateway(
        platform: platform,
        isAndroidSupported: () => false,
      );

      final res = await gateway.initializeAndInspect(canContinue: () => true);
      expect(res.status, NotificationGatewayOperationStatus.unsupportedPlatform);
      expect(
        res.capability.status,
        NotificationCapabilityStatus.unsupportedPlatform,
      );
      expect(platform.initializeCalls, 0);
      expect(
        await gateway.openNotificationSettings(canContinue: () => true),
        isFalse,
      );
    });
  });

  group('Permission safety, LocationPermissionLease, lifecycle invalidation', () {
    test('explicit permission request coordinates through shared LocationPermissionLease', () async {
      var now = const Duration(seconds: 5);
      final lease = LocationPermissionLease();
      final platform = _FakeAndroidNotificationPlatform()
        ..notificationsEnabled = false;
      final promptCompleter = Completer<bool?>();
      var leaseHeldDuringPrompt = false;

      platform.onRequestPermission = () {
        leaseHeldDuringPrompt = lease.isHeld;
        return promptCompleter.future;
      };

      final gateway = AndroidNotificationGateway(
        platform: platform,
        monotonicClock: () => now,
        isAndroidSupported: () => true,
        permissionLease: lease,
      );

      final future = gateway.requestPermissionAndPrepare(
        canContinue: () => true,
      );

      // Wait one microtask turn so the prompt is reached
      await Future<void>.delayed(Duration.zero);
      expect(leaseHeldDuringPrompt, isTrue);
      expect(lease.isHeld, isTrue);
      expect(gateway.isPermissionOperationInFlight, isTrue);

      // Overlapping request must fail closed as busy without prompting twice
      final overlapping = await gateway.requestPermissionAndPrepare(
        canContinue: () => true,
      );
      expect(overlapping.status, NotificationGatewayOperationStatus.busy);
      expect(platform.requestPermissionCalls, 1);

      // Grant permission -> re-verify enabled + channel non-promptingly
      platform.notificationsEnabled = true;
      promptCompleter.complete(true);
      final result = await future;

      expect(result.status, NotificationGatewayOperationStatus.ready);
      expect(lease.isHeld, isFalse);
      expect(platform.areEnabledCalls, 2); // before prompt + post-grant recheck
      expect(gateway.isReadyAt(now), isTrue);
    });

    test('blocks permission prompt when LocationPermissionLease is absent or held by A6', () async {
      final platform = _FakeAndroidNotificationPlatform()
        ..notificationsEnabled = false;

      // No lease configured
      final noLeaseGateway = AndroidNotificationGateway(
        platform: platform,
        isAndroidSupported: () => true,
      );
      final r1 = await noLeaseGateway.requestPermissionAndPrepare(
        canContinue: () => true,
      );
      expect(
        r1.status,
        NotificationGatewayOperationStatus.permissionRequestBlocked,
      );
      expect(platform.requestPermissionCalls, 0);

      // Shared lease held by A6
      final lease = LocationPermissionLease();
      final a6Owner = Object();
      final releaseA6 = lease.tryAcquire(a6Owner)!;

      final sharedLeaseGateway = AndroidNotificationGateway(
        platform: platform,
        isAndroidSupported: () => true,
        permissionLease: lease,
      );
      final r2 = await sharedLeaseGateway.requestPermissionAndPrepare(
        canContinue: () => true,
      );
      expect(
        r2.status,
        NotificationGatewayOperationStatus.permissionRequestBlocked,
      );
      expect(platform.requestPermissionCalls, 0);

      releaseA6();
    });

    test('handles denial and API 24-32 non-dialog disabled state without re-prompting', () async {
      final now = const Duration(seconds: 20);
      final lease = LocationPermissionLease();
      final platform = _FakeAndroidNotificationPlatform()
        ..notificationsEnabled = false
        ..permissionRequestResult = false;
      final gateway = AndroidNotificationGateway(
        platform: platform,
        monotonicClock: () => now,
        isAndroidSupported: () => true,
        permissionLease: lease,
      );

      final denied = await gateway.requestPermissionAndPrepare(
        canContinue: () => true,
      );
      expect(denied.status, NotificationGatewayOperationStatus.permissionDenied);
      expect(
        denied.capability.status,
        NotificationCapabilityStatus.permissionDenied,
      );
      expect(platform.requestPermissionCalls, 1);
      expect(lease.isHeld, isFalse);
      expect(gateway.isReadyAt(now), isFalse);
    });

    test('invalidateCapability discards stale in-flight refresh and permission completions', () async {
      var now = const Duration(seconds: 10);
      final lease = LocationPermissionLease();
      final channelsCompleter = Completer<List<AndroidChannelInspection>?>();
      final platform = _FakeAndroidNotificationPlatform()
        ..onGetChannels = () => channelsCompleter.future;

      final gateway = AndroidNotificationGateway(
        platform: platform,
        monotonicClock: () => now,
        isAndroidSupported: () => true,
        permissionLease: lease,
      );

      final refreshFuture = gateway.initializeAndInspect(
        canContinue: () => true,
      );
      await Future<void>.delayed(Duration.zero);

      // Lifecycle suspension invalidates capability while refresh is in flight
      gateway.invalidateCapability();
      expect(
        gateway.cachedCapability,
        const NotificationCapabilitySnapshot.unknown(),
      );

      // Stale completion arrives later -> MUST be discarded!
      channelsCompleter.complete(const [
        AndroidChannelInspection(
          id: ContextualNotificationChannelConfig.defaultChannelId,
          isBlocked: false,
        ),
      ]);
      final result = await refreshFuture;
      expect(result.status, NotificationGatewayOperationStatus.interrupted);
      expect(
        gateway.cachedCapability,
        const NotificationCapabilitySnapshot.unknown(),
      );
      expect(gateway.isReadyAt(now), isFalse);
    });

    test('openNotificationSettings requires explicit call and sanitizes errors', () async {
      final platform = _FakeAndroidNotificationPlatform();
      final gateway = AndroidNotificationGateway(
        platform: platform,
        isAndroidSupported: () => true,
      );

      expect(
        await gateway.openNotificationSettings(canContinue: () => false),
        isFalse,
      );
      expect(platform.openSettingsCalls, 0);

      expect(
        await gateway.openNotificationSettings(canContinue: () => true),
        isTrue,
      );
      expect(platform.openSettingsCalls, 1);

      platform.onOpenSettings = () => Future<bool?>.error(Exception('boom'));
      expect(
        await gateway.openNotificationSettings(canContinue: () => true),
        isFalse,
      );
    });
  });

  group('Critical synchronous dispatch safety and unresolved Futures', () {
    test('startImmediateDispatch invokes platform show synchronously when ready', () async {
      var now = const Duration(seconds: 5);
      final showCompleter = Completer<void>();
      var showCalledSynchronously = false;
      final platform = _FakeAndroidNotificationPlatform()
        ..onShow = ({
          required id,
          required title,
          required body,
          required channelConfig,
        }) {
          showCalledSynchronously = true;
          return showCompleter.future;
        };

      final gateway = AndroidNotificationGateway(
        platform: platform,
        monotonicClock: () => now,
        isAndroidSupported: () => true,
      );

      await gateway.initializeAndInspect(canContinue: () => true);

      final handle = gateway.startImmediateDispatch(makeRequest(id: 77000));
      expect(showCalledSynchronously, isTrue);
      expect(gateway.isDispatchInFlight, isTrue);
      expect(gateway.hasUnresolvedDispatch, isTrue);
      expect(gateway.isReadyAt(now), isFalse);

      // Overlapping dispatch is rejected synchronously without calling platform
      final overlapping = gateway.startImmediateDispatch(
        makeRequest(id: 77001),
      );
      expect(platform.showCalls, 1);
      expect(
        await overlapping.completion,
        NotificationPlatformDispatchOutcome.failed,
      );

      // Complete native call -> ownership released cleanly
      showCompleter.complete();
      expect(
        await handle.completion,
        NotificationPlatformDispatchOutcome.completed,
      );
      expect(gateway.isDispatchInFlight, isFalse);
      expect(gateway.hasUnresolvedDispatch, isFalse);
      expect(gateway.isReadyAt(now), isTrue);
    });

    test('never-completing native Future permanently retains ownership without retry or unlock', () async {
      var now = const Duration(seconds: 10);
      final neverCompletes = Completer<void>();
      final platform = _FakeAndroidNotificationPlatform()
        ..onShow = ({
          required id,
          required title,
          required body,
          required channelConfig,
        }) => neverCompletes.future;

      final gateway = AndroidNotificationGateway(
        platform: platform,
        monotonicClock: () => now,
        isAndroidSupported: () => true,
      );
      await gateway.initializeAndInspect(canContinue: () => true);

      final firstHandle = gateway.startImmediateDispatch(
        makeRequest(id: 77000),
      );
      expect(gateway.hasUnresolvedDispatch, isTrue);
      expect(platform.showCalls, 1);

      // Even after advancing time and refreshing capability, unresolved native
      // ownership is NEVER released!
      now = const Duration(hours: 2);
      await gateway.refreshCapability(canContinue: () => true);
      expect(gateway.hasUnresolvedDispatch, isTrue);
      expect(gateway.isReadyAt(now), isFalse);

      final secondHandle = gateway.startImmediateDispatch(
        makeRequest(id: 77001),
      );
      expect(platform.showCalls, 1); // No second native call!
      expect(
        await secondHandle.completion,
        NotificationPlatformDispatchOutcome.failed,
      );
      expect(firstHandle.notificationId, 77000);
    });

    test('handles synchronous exceptions, async errors, and stale capability safely', () async {
      var now = const Duration(seconds: 10);
      final platform = _FakeAndroidNotificationPlatform();
      final gateway = AndroidNotificationGateway(
        platform: platform,
        monotonicClock: () => now,
        isAndroidSupported: () => true,
      );

      // Uninitialized -> fails synchronously without calling show
      final beforeInit = gateway.startImmediateDispatch(makeRequest());
      expect(platform.showCalls, 0);
      expect(
        await beforeInit.completion,
        NotificationPlatformDispatchOutcome.failed,
      );

      await gateway.initializeAndInspect(canContinue: () => true);

      // Stale capability (> 60s) -> fails synchronously without calling show
      now = const Duration(seconds: 71);
      final stale = gateway.startImmediateDispatch(makeRequest());
      expect(platform.showCalls, 0);
      expect(await stale.completion, NotificationPlatformDispatchOutcome.failed);

      await gateway.refreshCapability(canContinue: () => true);

      // Synchronous throw inside showNotification -> clears ownership and fails safely
      platform.onShow = ({
        required id,
        required title,
        required body,
        required channelConfig,
      }) => throw StateError('sync error');
      final syncErr = gateway.startImmediateDispatch(makeRequest(id: 77001));
      expect(
        await syncErr.completion,
        NotificationPlatformDispatchOutcome.failed,
      );
      expect(gateway.hasUnresolvedDispatch, isFalse);

      // Async error inside showNotification -> clears ownership and fails safely
      final errCompleter = Completer<void>();
      platform.onShow = ({
        required id,
        required title,
        required body,
        required channelConfig,
      }) => errCompleter.future;
      final asyncErr = gateway.startImmediateDispatch(makeRequest(id: 77002));
      expect(gateway.hasUnresolvedDispatch, isTrue);
      errCompleter.completeError(Exception('native crash'));
      expect(
        await asyncErr.completion,
        NotificationPlatformDispatchOutcome.failed,
      );
      expect(gateway.hasUnresolvedDispatch, isFalse);
    });

    test('disposal while dispatch is in flight resolves completion as uncertain and blocks future ops', () async {
      final now = const Duration(seconds: 10);
      final showCompleter = Completer<void>();
      final platform = _FakeAndroidNotificationPlatform()
        ..onShow = ({
          required id,
          required title,
          required body,
          required channelConfig,
        }) => showCompleter.future;

      final gateway = AndroidNotificationGateway(
        platform: platform,
        monotonicClock: () => now,
        isAndroidSupported: () => true,
      );
      await gateway.initializeAndInspect(canContinue: () => true);

      final handle = gateway.startImmediateDispatch(makeRequest(id: 77005));
      gateway.dispose();

      expect(gateway.isDisposed, isTrue);
      expect(gateway.hasUnresolvedDispatch, isTrue);
      expect(gateway.isReadyAt(now), isFalse);

      showCompleter.complete();
      expect(
        await handle.completion,
        NotificationPlatformDispatchOutcome.uncertain,
      );
      expect(gateway.hasUnresolvedDispatch, isFalse);

      final afterDispose = await gateway.refreshCapability(
        canContinue: () => true,
      );
      expect(afterDispose.status, NotificationGatewayOperationStatus.interrupted);
    });

    test('delayed inspection completion does not treat an older observation as fresh', () async {
      var now = const Duration(seconds: 10);
      final channelsCompleter = Completer<List<AndroidChannelInspection>?>();
      final platform = _FakeAndroidNotificationPlatform()
        ..onGetChannels = () => channelsCompleter.future;

      final gateway = AndroidNotificationGateway(
        platform: platform,
        monotonicClock: () => now,
        isAndroidSupported: () => true,
        capabilityFreshness: const Duration(seconds: 60),
      );

      final future = gateway.initializeAndInspect(canContinue: () => true);
      await Future<void>.delayed(Duration.zero);

      // Inspection stalls for 61s before returning -> older areNotificationsEnabled is stale!
      now = const Duration(seconds: 71);
      channelsCompleter.complete(const [
        AndroidChannelInspection(
          id: ContextualNotificationChannelConfig.defaultChannelId,
          isBlocked: false,
        ),
      ]);

      final result = await future;
      expect(result.status, NotificationGatewayOperationStatus.unavailable);
      expect(
        result.capability,
        const NotificationCapabilitySnapshot.unknown(),
      );
      expect(gateway.isReadyAt(now), isFalse);
    });
  });
}
