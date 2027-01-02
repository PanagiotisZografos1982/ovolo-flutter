import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../geofencing/monitoring/location_permission_lease.dart';
import '../domain/notification_capability.dart';
import '../policy/notification_dispatch_contract.dart';
import '../policy/notification_eligibility_engine.dart';
import 'android_notification_platform.dart';
import 'notification_channel_config.dart';

/// Detailed inspection state for the feature Android notification channel.
///
/// Explicitly distinguishes available, user-blocked (`Importance.none`),
/// missing (Android 8.0+ where the channel is absent), pre-Oreo Android
/// (API 24–25 where channels do not exist), and unavailable inspection results.
enum AndroidChannelInspectionState {
  /// Feature channel exists and is not disabled (`importance != none`).
  available,

  /// Feature channel exists and is disabled by the user (`Importance.none`).
  blocked,

  /// OS supports notification channels, but the feature channel is missing.
  missing,

  /// Android API 24–25 (pre-channel OS): notification channels are not used;
  /// `Priority.low` governs presentation instead.
  notApplicablePreOreo,

  /// Channel inspection has not completed, returned `null`, or failed.
  unavailable,
}

/// Deterministic outcome of an [AndroidNotificationGateway] initialization,
/// non-prompting capability refresh, or explicit permission-request operation.
enum NotificationGatewayOperationStatus {
  /// Gateway is initialized, OS notifications are enabled, channel is
  /// available (or pre-Oreo), and the inspected capability is fresh.
  ready,

  /// Current runtime platform is unsupported (Android-only feature).
  unsupportedPlatform,

  /// Explicit notification permission request was denied by the user/OS.
  permissionDenied,

  /// App-level notifications are disabled in Android system settings (or
  /// Android 13+ permission has not been granted yet during non-prompting
  /// inspection).
  globallyDisabled,

  /// Feature notification channel is disabled (`Importance.none`).
  channelBlocked,

  /// Feature notification channel is missing on a channel-capable Android OS.
  channelMissing,

  /// Explicit permission prompt was blocked because no shared
  /// [LocationPermissionLease] was provided or the lease is currently held.
  permissionRequestBlocked,

  /// Another inspection or permission operation is already in flight on this
  /// gateway.
  busy,

  /// Caller eligibility became `false`, lifecycle suspended (invalidating
  /// cached capability), or the gateway was disposed across an awaited step.
  interrupted,

  /// Platform check returned an inconclusive (`null`) result, clock regressed,
  /// or an unexpected sanitized platform failure occurred.
  unavailable,
}

/// Immutable result combining operation status, cached capability snapshot,
/// and inspected channel state.
final class NotificationGatewayOperationResult {
  const NotificationGatewayOperationResult({
    required this.status,
    required this.capability,
    required this.channelState,
  });

  final NotificationGatewayOperationStatus status;
  final NotificationCapabilitySnapshot capability;
  final AndroidChannelInspectionState channelState;
}

/// Injectable Android notification gateway managing non-prompting
/// initialization, bounded capability inspection, shared-lease explicit
/// permission prompts, channel preparation, settings navigation, and
/// synchronous immediate platform-call dispatch.
///
/// Key safety invariants:
/// - **No construction side effects:** no platform calls in constructor.
/// - **Separate readiness preparation from dispatch:** [startImmediateDispatch]
///   never awaits initialization, channel creation, or permissions; it checks
///   cached freshness synchronously and initiates the platform `show` call
///   before returning [NotificationDispatchHandle].
/// - **Bounded freshness & lifecycle invalidation:** cached readiness expires
///   after [capabilityFreshness] (default 60s) and is synchronously cleared by
///   [invalidateCapability] on lifecycle suspension. Freshness is a maximum
///   cached-readiness age, not a guaranteed permission-revocation detection
///   interval.
/// - **Shared permission-dialog coordination:** reuses A6's
///   [LocationPermissionLease] without modifying A6. Global coordination exists
///   only when A6 and A7 share the same lease instance.
/// - **Strict unresolved-dispatch ownership:** an unresolved native `show`
///   Future keeps [hasUnresolvedDispatch] `true`, preventing overlapping
///   dispatches, retries, or replays. No timeout releases ownership of an
///   unresolved native operation.
final class AndroidNotificationGateway
    implements ContextualNotificationDispatcher {
  /// Creates an Android notification gateway with no construction side effects.
  AndroidNotificationGateway({
    required this._platform,
    ContextualNotificationChannelConfig? channelConfig,
    NotificationIdAllocator? idAllocator,
    this.capabilityFreshness = const Duration(seconds: 60),
    NotificationMonotonicClock? monotonicClock,
    bool Function()? isAndroidSupported,
    this._permissionLease,
    bool? supportsNotificationChannels,
  }) : channelConfig = channelConfig ?? ContextualNotificationChannelConfig(),
       _idAllocator =
           idAllocator ??
           NotificationIdAllocator.fromConfig(
             channelConfig ?? ContextualNotificationChannelConfig(),
           ),
       _monotonicClock =
           monotonicClock ?? defaultContextualNotificationMonotonicClock,
       _isAndroidSupported = isAndroidSupported ?? _defaultIsAndroidSupported,
       _supportsNotificationChannelsOverride = supportsNotificationChannels {
    if (capabilityFreshness <= Duration.zero) {
      throw ArgumentError('Must be positive', 'capabilityFreshness');
    }
  }

  final AndroidNotificationPlatform _platform;

  /// Approved channel, icon, and notification-ID configuration.
  final ContextualNotificationChannelConfig channelConfig;

  final NotificationIdAllocator _idAllocator;

  /// Maximum monotonic age for cached readiness before a fresh non-prompting
  /// recheck is required.
  final Duration capabilityFreshness;

  final NotificationMonotonicClock _monotonicClock;
  final bool Function() _isAndroidSupported;
  final LocationPermissionLease? _permissionLease;
  final bool? _supportsNotificationChannelsOverride;

  NotificationCapabilitySnapshot _cachedCapability =
      const NotificationCapabilitySnapshot.unknown();
  AndroidChannelInspectionState _lastChannelState =
      AndroidChannelInspectionState.unavailable;

  bool _initialized = false;
  bool _channelPrepared = false;
  bool _osObservedChannels = false;
  bool _disposed = false;
  bool _operationInFlight = false;
  int _capabilityEpoch = 0;
  Duration? _lastObservedMonotonic;

  int _dispatchTokenSeq = 0;
  int? _activeDispatchToken;

  static bool _defaultIsAndroidSupported() =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Latest cached capability snapshot (starts [NotificationCapabilityStatus.unknown]).
  NotificationCapabilitySnapshot get cachedCapability => _cachedCapability;

  /// Latest inspected Android channel state.
  AndroidChannelInspectionState get lastChannelState => _lastChannelState;

  /// Whether non-prompting plugin initialization has succeeded.
  bool get isInitialized => _initialized;

  /// Whether this gateway has been disposed.
  bool get isDisposed => _disposed;

  /// Whether a permission or capability inspection operation is in flight.
  bool get isPermissionOperationInFlight => _operationInFlight;

  /// Whether a native dispatch call has been initiated and its Future has not
  /// yet settled.
  bool get isDispatchInFlight => _activeDispatchToken != null;

  /// Distinguishes a native Future that remains unresolved (`true`) from a
  /// settled outcome (including a settled `uncertain` outcome).
  bool get hasUnresolvedDispatch => _activeDispatchToken != null;

  /// Allocates the next positive notification ID within the approved channel
  /// configuration range (`77000..77999` by default).
  int allocateNotificationId() => _idAllocator.nextId();

  /// Reads the current monotonic timestamp from this gateway's configured clock.
  Duration readMonotonicNow() => _monotonicClock();

  /// Synchronously verifies whether this gateway is initialized, undisposed,
  /// free of unresolved dispatches, and holds a fresh `ready` capability
  /// snapshot at monotonic instant [now].
  bool isReadyAt(Duration now) =>
      !_disposed &&
      _initialized &&
      _activeDispatchToken == null &&
      _cachedCapability.isReadyAt(now: now, maxAge: capabilityFreshness);

  /// Synchronously invalidates cached readiness and bumps the capability epoch
  /// so any in-flight inspection or permission completion cannot restore stale
  /// readiness.
  ///
  /// Must be called on lifecycle suspension (`inactive`, `hidden`, `paused`,
  /// `detached`). Does NOT release ownership of an unresolved native dispatch
  /// Future and does NOT claim atomic cancellation of an already-submitted OS
  /// notification.
  void invalidateCapability() {
    _capabilityEpoch += 1;
    _cachedCapability = const NotificationCapabilitySnapshot.unknown();
    _lastChannelState = AndroidChannelInspectionState.unavailable;
  }

  /// Strictly non-prompting initialization, channel preparation, and capability
  /// inspection. Never invokes `requestNotificationsPermission()` and never
  /// acquires [LocationPermissionLease].
  Future<NotificationGatewayOperationResult> initializeAndInspect({
    required bool Function() canContinue,
  }) => _runExclusiveOperation(
    canContinue: canContinue,
    operation: (epoch) => _prepareAndInspectNonPrompting(
      epoch: epoch,
      canContinue: canContinue,
    ),
  );

  /// Strictly non-prompting capability recheck (for example on lifecycle resume
  /// or after [capabilityFreshness] expires). Initializes and prepares the
  /// channel first if not yet prepared, without ever prompting for permissions.
  Future<NotificationGatewayOperationResult> refreshCapability({
    required bool Function() canContinue,
  }) => initializeAndInspect(canContinue: canContinue);

  /// Explicit user-initiated permission request and readiness preparation.
  ///
  /// Must be invoked ONLY in response to an explicit user opt-in action.
  /// Coordinates with A6 through the shared [LocationPermissionLease] when
  /// prompting is needed, performs at most one prompt per call, and re-verifies
  /// notifications + channel readiness non-promptingly after grant.
  Future<NotificationGatewayOperationResult> requestPermissionAndPrepare({
    required bool Function() canContinue,
  }) => _runExclusiveOperation(
    canContinue: canContinue,
    operation: (epoch) async {
      final prepared = await _ensureInitializedAndChannelPrepared(
        epoch: epoch,
        canContinue: canContinue,
      );
      if (prepared != null) {
        return prepared;
      }

      final initialStartedAt = _readValidatedMonotonicNow();
      if (initialStartedAt == null) {
        return _unavailableResult();
      }

      final enabledCheck = await _checkNotificationsEnabled(
        epoch: epoch,
        canContinue: canContinue,
      );
      if (enabledCheck.earlyResult != null) {
        return enabledCheck.earlyResult!;
      }

      if (enabledCheck.enabled == true) {
        return _inspectChannelAndFinalize(
          epoch: epoch,
          canContinue: canContinue,
          inspectionStartedAt: initialStartedAt,
        );
      }

      // Notifications are currently disabled or Android 13+ permission is not
      // granted. Acquire shared permission lease before prompting.
      final lease = _permissionLease;
      if (lease == null) {
        return _commitNonReady(
          epoch: epoch,
          status: NotificationGatewayOperationStatus.permissionRequestBlocked,
          capabilityStatus: NotificationCapabilityStatus.unknown,
          channelState: AndroidChannelInspectionState.unavailable,
        );
      }

      final void Function()? release;
      try {
        release = lease.tryAcquire(this);
      } catch (_) {
        return _commitNonReady(
          epoch: epoch,
          status: NotificationGatewayOperationStatus.unavailable,
          capabilityStatus: NotificationCapabilityStatus.unavailable,
          channelState: AndroidChannelInspectionState.unavailable,
        );
      }
      if (release == null) {
        return _commitNonReady(
          epoch: epoch,
          status: NotificationGatewayOperationStatus.permissionRequestBlocked,
          capabilityStatus: NotificationCapabilityStatus.unknown,
          channelState: AndroidChannelInspectionState.unavailable,
        );
      }

      final activeRelease = release;
      var released = false;
      bool releaseSafely() {
        if (released) {
          return true;
        }
        released = true;
        try {
          activeRelease();
          return true;
        } catch (_) {
          return false;
        }
      }

      // Recheck eligibility immediately prior to showing the OS prompt.
      final prePromptState = _checkStillEligible(
        epoch: epoch,
        canContinue: canContinue,
      );
      if (prePromptState != null) {
        final releaseOk = releaseSafely();
        if (!releaseOk) {
          return _unavailableResult();
        }
        return prePromptState;
      }

      bool? promptGranted;
      var promptThrew = false;
      var releaseOk = true;
      try {
        promptGranted = await _platform.requestNotificationsPermission();
      } catch (_) {
        promptThrew = true;
      } finally {
        releaseOk = releaseSafely();
      }

      if (!releaseOk) {
        return _unavailableResult();
      }

      final postPromptState = _checkStillEligible(
        epoch: epoch,
        canContinue: canContinue,
      );
      if (postPromptState != null) {
        return postPromptState;
      }

      if (promptThrew || promptGranted == null) {
        return _commitNonReady(
          epoch: epoch,
          status: NotificationGatewayOperationStatus.unavailable,
          capabilityStatus: NotificationCapabilityStatus.unavailable,
          channelState: AndroidChannelInspectionState.unavailable,
        );
      }

      if (!promptGranted) {
        final now = _readValidatedMonotonicNow();
        if (now == null) {
          return _unavailableResult();
        }
        return _commitNonReady(
          epoch: epoch,
          status: NotificationGatewayOperationStatus.permissionDenied,
          capabilityStatus: NotificationCapabilityStatus.permissionDenied,
          channelState: AndroidChannelInspectionState.unavailable,
          checkedAt: now,
        );
      }

      // Permission granted: perform a fresh non-prompting verification of both
      // global notification enablement and channel state before declaring ready.
      final postGrantStartedAt = _readValidatedMonotonicNow();
      if (postGrantStartedAt == null) {
        return _unavailableResult();
      }
      final postGrantEnabled = await _checkNotificationsEnabled(
        epoch: epoch,
        canContinue: canContinue,
      );
      if (postGrantEnabled.earlyResult != null) {
        return postGrantEnabled.earlyResult!;
      }
      if (postGrantEnabled.enabled != true) {
        final completedAt = _readValidatedMonotonicNow();
        if (completedAt == null) {
          return _unavailableResult();
        }
        return _commitNonReady(
          epoch: epoch,
          status: NotificationGatewayOperationStatus.globallyDisabled,
          capabilityStatus: NotificationCapabilityStatus.globallyDisabled,
          channelState: AndroidChannelInspectionState.unavailable,
          checkedAt: postGrantStartedAt,
        );
      }

      return _inspectChannelAndFinalize(
        epoch: epoch,
        canContinue: canContinue,
        inspectionStartedAt: postGrantStartedAt,
      );
    },
  );

  /// Explicitly opens Android's app notification settings screen.
  ///
  /// Must be called ONLY on direct user tap. Returns `false` if unsupported,
  /// disposed, interrupted, or if settings cannot be launched.
  Future<bool> openNotificationSettings({
    required bool Function() canContinue,
  }) async {
    if (_disposed) {
      return false;
    }
    if (!_safeIsAndroidSupported()) {
      return false;
    }
    if (_safeCanContinue(canContinue) != true) {
      return false;
    }
    try {
      final opened = await _platform.openAppNotificationSettings();
      if (_disposed) {
        return false;
      }
      return opened == true;
    } catch (_) {
      return false;
    }
  }

  @override
  NotificationDispatchHandle startImmediateDispatch(
    NotificationDispatchRequest request,
  ) {
    // Strictly synchronous preflight: zero `await`, zero lazy initialization,
    // zero permission prompting, zero overlapping native dispatches.
    if (_disposed ||
        !_initialized ||
        _activeDispatchToken != null ||
        !_safeIsAndroidSupported()) {
      return NotificationDispatchHandle(
        notificationId: request.notificationId,
        completion: Future<NotificationPlatformDispatchOutcome>.value(
          NotificationPlatformDispatchOutcome.failed,
        ),
      );
    }

    final now = _readValidatedMonotonicNow();
    if (now == null ||
        !_cachedCapability.isReadyAt(now: now, maxAge: capabilityFreshness)) {
      return NotificationDispatchHandle(
        notificationId: request.notificationId,
        completion: Future<NotificationPlatformDispatchOutcome>.value(
          NotificationPlatformDispatchOutcome.failed,
        ),
      );
    }

    final dispatchToken = ++_dispatchTokenSeq;
    _activeDispatchToken = dispatchToken;

    final Future<void> platformFuture;
    try {
      // Initiates the underlying MethodChannel `'show'` call synchronously
      // inside the accepted A6 handoff before returning.
      platformFuture = _platform.showNotification(
        id: request.notificationId,
        title: request.message.title,
        body: request.message.body,
        channelConfig: channelConfig,
      );
    } catch (_) {
      if (_activeDispatchToken == dispatchToken) {
        _activeDispatchToken = null;
      }
      return NotificationDispatchHandle(
        notificationId: request.notificationId,
        completion: Future<NotificationPlatformDispatchOutcome>.value(
          NotificationPlatformDispatchOutcome.failed,
        ),
      );
    }

    final completer = Completer<NotificationPlatformDispatchOutcome>();
    platformFuture.then(
      (_) {
        if (_activeDispatchToken == dispatchToken) {
          _activeDispatchToken = null;
        }
        if (!completer.isCompleted) {
          completer.complete(
            _disposed
                ? NotificationPlatformDispatchOutcome.uncertain
                : NotificationPlatformDispatchOutcome.completed,
          );
        }
      },
      onError: (Object _, StackTrace _) {
        if (_activeDispatchToken == dispatchToken) {
          _activeDispatchToken = null;
        }
        if (!completer.isCompleted) {
          completer.complete(NotificationPlatformDispatchOutcome.failed);
        }
      },
    );

    return NotificationDispatchHandle(
      notificationId: request.notificationId,
      completion: completer.future,
    );
  }

  /// Idempotent disposal invalidating cached readiness and blocking future
  /// operations or state mutations.
  ///
  /// Does not release ownership of an unresolved native dispatch Future and
  /// does not claim atomic cancellation of any already-submitted OS
  /// notification.
  void dispose() {
    if (_disposed) {
      return;
    }
    _disposed = true;
    invalidateCapability();
  }

  Future<NotificationGatewayOperationResult> _runExclusiveOperation({
    required bool Function() canContinue,
    required Future<NotificationGatewayOperationResult> Function(int epoch)
    operation,
  }) async {
    if (_disposed) {
      return _interruptedResult();
    }
    if (_operationInFlight) {
      return NotificationGatewayOperationResult(
        status: NotificationGatewayOperationStatus.busy,
        capability: _cachedCapability,
        channelState: _lastChannelState,
      );
    }

    final supported = _safeIsAndroidSupported();
    if (!supported) {
      _cachedCapability = NotificationCapabilitySnapshot(
        status: NotificationCapabilityStatus.unsupportedPlatform,
      );
      _lastChannelState = AndroidChannelInspectionState.unavailable;
      return NotificationGatewayOperationResult(
        status: NotificationGatewayOperationStatus.unsupportedPlatform,
        capability: _cachedCapability,
        channelState: _lastChannelState,
      );
    }

    final eligible = _safeCanContinue(canContinue);
    if (eligible == false) {
      return _interruptedResult();
    }
    if (eligible == null) {
      return _unavailableResult();
    }

    _operationInFlight = true;
    final epoch = _capabilityEpoch;
    try {
      return await operation(epoch);
    } catch (_) {
      if (_disposed || _capabilityEpoch != epoch) {
        return _interruptedResult();
      }
      return _commitNonReady(
        epoch: epoch,
        status: NotificationGatewayOperationStatus.unavailable,
        capabilityStatus: NotificationCapabilityStatus.unavailable,
        channelState: AndroidChannelInspectionState.unavailable,
      );
    } finally {
      _operationInFlight = false;
    }
  }

  Future<NotificationGatewayOperationResult> _prepareAndInspectNonPrompting({
    required int epoch,
    required bool Function() canContinue,
  }) async {
    final prepared = await _ensureInitializedAndChannelPrepared(
      epoch: epoch,
      canContinue: canContinue,
    );
    if (prepared != null) {
      return prepared;
    }

    final inspectionStartedAt = _readValidatedMonotonicNow();
    if (inspectionStartedAt == null) {
      return _unavailableResult();
    }

    final enabledCheck = await _checkNotificationsEnabled(
      epoch: epoch,
      canContinue: canContinue,
    );
    if (enabledCheck.earlyResult != null) {
      return enabledCheck.earlyResult!;
    }

    if (enabledCheck.enabled != true) {
      final completedAt = _readValidatedMonotonicNow();
      if (completedAt == null) {
        return _unavailableResult();
      }
      return _commitNonReady(
        epoch: epoch,
        status: NotificationGatewayOperationStatus.globallyDisabled,
        capabilityStatus: NotificationCapabilityStatus.globallyDisabled,
        channelState: AndroidChannelInspectionState.unavailable,
        checkedAt: inspectionStartedAt,
      );
    }

    return _inspectChannelAndFinalize(
      epoch: epoch,
      canContinue: canContinue,
      inspectionStartedAt: inspectionStartedAt,
    );
  }

  Future<NotificationGatewayOperationResult?>
  _ensureInitializedAndChannelPrepared({
    required int epoch,
    required bool Function() canContinue,
  }) async {
    if (!_initialized) {
      bool? initOk;
      try {
        initOk = await _platform.initialize(
          defaultIconResourceName: channelConfig.smallIconResourceName,
        );
      } catch (_) {
        initOk = null;
      }

      final postInit = _checkStillEligible(
        epoch: epoch,
        canContinue: canContinue,
      );
      if (postInit != null) {
        return postInit;
      }
      if (initOk != true) {
        return _commitNonReady(
          epoch: epoch,
          status: NotificationGatewayOperationStatus.unavailable,
          capabilityStatus: NotificationCapabilityStatus.uninitialized,
          channelState: AndroidChannelInspectionState.unavailable,
        );
      }
      _initialized = true;
    }

    if (!_channelPrepared) {
      var channelCreated = false;
      try {
        await _platform.createNotificationChannel(channelConfig);
        channelCreated = true;
      } catch (_) {
        channelCreated = false;
      }

      final postChannel = _checkStillEligible(
        epoch: epoch,
        canContinue: canContinue,
      );
      if (postChannel != null) {
        return postChannel;
      }
      if (!channelCreated) {
        return _commitNonReady(
          epoch: epoch,
          status: NotificationGatewayOperationStatus.unavailable,
          capabilityStatus: NotificationCapabilityStatus.unavailable,
          channelState: AndroidChannelInspectionState.unavailable,
        );
      }
      _channelPrepared = true;
    }

    return null;
  }

  Future<({bool? enabled, NotificationGatewayOperationResult? earlyResult})>
  _checkNotificationsEnabled({
    required int epoch,
    required bool Function() canContinue,
  }) async {
    bool? enabled;
    var threw = false;
    try {
      enabled = await _platform.areNotificationsEnabled();
    } catch (_) {
      threw = true;
    }

    final postCheck = _checkStillEligible(
      epoch: epoch,
      canContinue: canContinue,
    );
    if (postCheck != null) {
      return (enabled: null, earlyResult: postCheck);
    }
    if (threw || enabled == null) {
      return (
        enabled: null,
        earlyResult: _commitNonReady(
          epoch: epoch,
          status: NotificationGatewayOperationStatus.unavailable,
          capabilityStatus: NotificationCapabilityStatus.unavailable,
          channelState: AndroidChannelInspectionState.unavailable,
        ),
      );
    }
    return (enabled: enabled, earlyResult: null);
  }

  Future<NotificationGatewayOperationResult> _inspectChannelAndFinalize({
    required int epoch,
    required bool Function() canContinue,
    required Duration inspectionStartedAt,
  }) async {
    List<AndroidChannelInspection>? channels;
    var threw = false;
    try {
      channels = await _platform.getNotificationChannels();
    } catch (_) {
      threw = true;
    }

    final postCheck = _checkStillEligible(
      epoch: epoch,
      canContinue: canContinue,
    );
    if (postCheck != null) {
      return postCheck;
    }

    if (threw || channels == null) {
      return _commitNonReady(
        epoch: epoch,
        status: NotificationGatewayOperationStatus.unavailable,
        capabilityStatus: NotificationCapabilityStatus.unavailable,
        channelState: AndroidChannelInspectionState.unavailable,
      );
    }

    final completedAt = _readValidatedMonotonicNow();
    if (completedAt == null) {
      return _unavailableResult();
    }

    // Do not treat a delayed inspection completion as proof that an older
    // capability observation is still fresh.
    final inspectionElapsed = completedAt - inspectionStartedAt;
    if (inspectionElapsed.isNegative ||
        inspectionElapsed > capabilityFreshness) {
      return _commitNonReady(
        epoch: epoch,
        status: NotificationGatewayOperationStatus.unavailable,
        capabilityStatus: NotificationCapabilityStatus.unknown,
        channelState: AndroidChannelInspectionState.unavailable,
      );
    }

    AndroidChannelInspection? match;
    for (final channel in channels) {
      if (channel.id == channelConfig.channelId) {
        match = channel;
        break;
      }
    }

    if (match != null) {
      _osObservedChannels = true;
      if (match.isBlocked) {
        return _commitNonReady(
          epoch: epoch,
          status: NotificationGatewayOperationStatus.channelBlocked,
          capabilityStatus: NotificationCapabilityStatus.channelBlocked,
          channelState: AndroidChannelInspectionState.blocked,
          checkedAt: inspectionStartedAt,
        );
      }
      final readySnapshot = NotificationCapabilitySnapshot(
        status: NotificationCapabilityStatus.ready,
        checkedAt: inspectionStartedAt,
      );
      _cachedCapability = readySnapshot;
      _lastChannelState = AndroidChannelInspectionState.available;
      return NotificationGatewayOperationResult(
        status: NotificationGatewayOperationStatus.ready,
        capability: readySnapshot,
        channelState: AndroidChannelInspectionState.available,
      );
    }

    // Channel ID was not found in the returned list.
    final channelsExpected =
        channels.isNotEmpty ||
        _supportsNotificationChannelsOverride == true ||
        _osObservedChannels;
    if (channelsExpected) {
      _osObservedChannels = true;
      return _commitNonReady(
        epoch: epoch,
        status: NotificationGatewayOperationStatus.channelMissing,
        capabilityStatus: NotificationCapabilityStatus.uninitialized,
        channelState: AndroidChannelInspectionState.missing,
        checkedAt: inspectionStartedAt,
      );
    }

    // Empty channel list immediately after createNotificationChannel succeeded
    // without prior channel support indicates pre-channel Android (API 24–25).
    final readyPreOreo = NotificationCapabilitySnapshot(
      status: NotificationCapabilityStatus.ready,
      checkedAt: inspectionStartedAt,
    );
    _cachedCapability = readyPreOreo;
    _lastChannelState = AndroidChannelInspectionState.notApplicablePreOreo;
    return NotificationGatewayOperationResult(
      status: NotificationGatewayOperationStatus.ready,
      capability: readyPreOreo,
      channelState: AndroidChannelInspectionState.notApplicablePreOreo,
    );
  }

  NotificationGatewayOperationResult? _checkStillEligible({
    required int epoch,
    required bool Function() canContinue,
  }) {
    if (_disposed || _capabilityEpoch != epoch) {
      return _interruptedResult();
    }
    final eligible = _safeCanContinue(canContinue);
    if (eligible == false) {
      return _interruptedResult();
    }
    if (eligible == null) {
      return _unavailableResult();
    }
    return null;
  }

  NotificationGatewayOperationResult _commitNonReady({
    required int epoch,
    required NotificationGatewayOperationStatus status,
    required NotificationCapabilityStatus capabilityStatus,
    required AndroidChannelInspectionState channelState,
    Duration? checkedAt,
  }) {
    if (_disposed || _capabilityEpoch != epoch) {
      return _interruptedResult();
    }
    final snapshot = NotificationCapabilitySnapshot(
      status: capabilityStatus,
      checkedAt: checkedAt,
    );
    _cachedCapability = snapshot;
    _lastChannelState = channelState;
    return NotificationGatewayOperationResult(
      status: status,
      capability: snapshot,
      channelState: channelState,
    );
  }

  NotificationGatewayOperationResult _interruptedResult() =>
      const NotificationGatewayOperationResult(
        status: NotificationGatewayOperationStatus.interrupted,
        capability: NotificationCapabilitySnapshot.unknown(),
        channelState: AndroidChannelInspectionState.unavailable,
      );

  NotificationGatewayOperationResult _unavailableResult() =>
      const NotificationGatewayOperationResult(
        status: NotificationGatewayOperationStatus.unavailable,
        capability: NotificationCapabilitySnapshot.unknown(),
        channelState: AndroidChannelInspectionState.unavailable,
      );

  Duration? _readValidatedMonotonicNow() {
    final Duration reading;
    try {
      reading = _monotonicClock();
    } catch (_) {
      return null;
    }
    if (reading.isNegative) {
      return null;
    }
    if (_lastObservedMonotonic != null && reading < _lastObservedMonotonic!) {
      return null;
    }
    _lastObservedMonotonic = reading;
    return reading;
  }

  bool _safeIsAndroidSupported() {
    try {
      return _isAndroidSupported();
    } catch (_) {
      return false;
    }
  }

  bool? _safeCanContinue(bool Function() canContinue) {
    try {
      return canContinue();
    } catch (_) {
      return null;
    }
  }
}
