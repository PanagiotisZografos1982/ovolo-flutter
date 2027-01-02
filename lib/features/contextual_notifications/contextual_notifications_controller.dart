import 'dart:async';

import 'package:flutter/widgets.dart';

import 'integration/geofence_notification_bridge.dart';
import 'integration/notification_dispatch_ownership_guard.dart';
import 'policy/notification_eligibility_engine.dart';
import 'services/android_notification_gateway.dart';

/// Factory for scheduling periodic foreground capability refreshes.
typedef ScheduleNotificationRefresh = Timer Function(
  Duration interval,
  void Function(Timer timer) callback,
);

/// Application-facing state of contextual mindful-spending notifications.
enum ContextualNotificationsStatus {
  /// Explicitly OFF (cold startup default or user-disabled).
  disabled,

  /// Non-prompting initialization or capability refresh in progress.
  initializing,

  /// Explicit user-initiated permission flow in progress.
  requestingPermission,

  /// Consent enabled, app resumed, capability freshly verified, and ready.
  ready,

  /// Consent enabled, but app is not currently resumed in the foreground.
  suspended,

  /// Explicit permission request was denied by the user/OS.
  denied,

  /// OS notifications globally disabled, channel blocked, or channel missing.
  blocked,

  /// Unsupported platform, shared permission lease busy, expired/unknown
  /// capability, or unresolved native dispatch uncertainty.
  unavailable,

  /// Sanitized platform failure while inspecting or preparing notifications.
  error,

  /// Terminal disposed state after shutdown.
  disposed,
}

/// Application-facing controller coordinating explicit notification consent,
/// single-flight non-prompting capability refreshes, permission-dialog
/// lifecycle handling, Greek status messages, and safe shutdown.
///
/// Key invariants:
/// - **Cold startup OFF:** starts [ContextualNotificationsStatus.disabled] with
///   zero platform calls, zero timers, and zero permission prompts.
/// - **Separate consent:** independent from A6 location-monitoring consent.
/// - **Zero automatic prompts:** [didChangeAppLifecycleState] and periodic
///   refreshes only run non-prompting capability checks.
/// - **Permission-dialog lifecycle safety:** preserves explicit activation
///   intent across Android's `inactive` permission-dialog overlay and across
///   background pauses, verifying OS state non-promptingly on resume.
/// - **Bounded freshness & periodic refresh:** invalidates cached readiness on
///   lifecycle suspension and refreshes every [refreshInterval] (default 30s,
///   below the approved 60s freshness window) while eligible in the foreground.
/// - **Persistent rate-limit & dispatch ownership:** disabling/re-enabling or
///   detaching/reattaching bridges never resets [eligibilityEngine] cooldowns
///   or bypasses unresolved native dispatch ownership.
final class ContextualNotificationsController extends ChangeNotifier {
  /// Default periodic foreground capability refresh interval (strictly below
  /// the approved 60-second capability freshness window).
  static const Duration defaultRefreshInterval = Duration(seconds: 30);

  /// Creates a notification controller with no construction side effects.
  ContextualNotificationsController({
    required this._gateway,
    required this._eligibilityEngine,
    GeofenceNotificationBridge? bridge,
    this._ownershipGuard,
    this.refreshInterval = defaultRefreshInterval,
    ScheduleNotificationRefresh? scheduleRefresh,
    NotificationMonotonicClock? monotonicClock,
    bool initialLifecycleResumed = true,
  }) : _scheduleRefresh =
           scheduleRefresh ??
           ((interval, callback) => Timer.periodic(interval, callback)),
       _monotonicClock = monotonicClock ?? _gateway.readMonotonicNow,
       _isLifecycleResumed = initialLifecycleResumed,
       _isLifecyclePausedOrHidden = !initialLifecycleResumed {
    if (refreshInterval <= Duration.zero) {
      throw ArgumentError('Must be positive', 'refreshInterval');
    }
    if (bridge != null) {
      attachBridge(bridge);
    }
  }

  final AndroidNotificationGateway _gateway;
  final NotificationEligibilityEngine _eligibilityEngine;
  final NotificationDispatchOwnershipGuard? _ownershipGuard;

  /// Interval between periodic non-prompting foreground refreshes.
  final Duration refreshInterval;

  final ScheduleNotificationRefresh _scheduleRefresh;
  final NotificationMonotonicClock _monotonicClock;

  GeofenceNotificationBridge? _bridge;
  Timer? _refreshTimer;

  ContextualNotificationsStatus _status =
      ContextualNotificationsStatus.disabled;
  NotificationGatewayOperationStatus? _lastGatewayStatus;
  AndroidChannelInspectionState _lastChannelState =
      AndroidChannelInspectionState.unavailable;

  bool _consentEnabled = false;
  bool _isLifecycleResumed;
  bool _isLifecyclePausedOrHidden;
  bool _requestingPermission = false;
  bool _operationInFlight = false;
  bool _refreshPendingAfterOperation = false;
  bool _sawUnresolvedDispatch = false;
  bool _disposed = false;
  int _operationEpoch = 0;
  int? _activeOperationEpoch;
  Future<void>? _shutdownFuture;

  /// Underlying persistent eligibility engine (shared across consent toggles
  /// and monitoring sessions).
  NotificationEligibilityEngine get eligibilityEngine => _eligibilityEngine;

  /// Latest bounded, sanitized diagnostics from the attached bridge, if any.
  NotificationBridgeDiagnostics? get diagnostics => _bridge?.diagnostics;

  /// Latest gateway operation status for contextual Greek messaging.
  NotificationGatewayOperationStatus? get lastGatewayStatus =>
      _lastGatewayStatus;

  /// Latest inspected Android channel state.
  AndroidChannelInspectionState get lastChannelState => _lastChannelState;

  /// Whether explicit user consent for contextual notifications is enabled.
  bool get isConsentEnabled => _consentEnabled && !_disposed;

  /// Whether the app lifecycle is currently resumed in the foreground.
  bool get isLifecycleResumed => _isLifecycleResumed && !_disposed;

  /// Whether an unresolved native notification dispatch Future is outstanding.
  bool get hasUnresolvedNativeDispatch =>
      _gateway.hasUnresolvedDispatch ||
      (_ownershipGuard?.hasUnresolvedDispatch ?? false) ||
      (_bridge?.hasUnresolvedNativeDispatch ?? false);

  /// Whether a permission or refresh operation is currently in flight.
  bool get isOperationInFlight =>
      _operationInFlight || _gateway.isPermissionOperationInFlight;

  /// Whether cached platform capability is freshly `ready` right now.
  bool get isCapabilityFreshNow {
    if (_disposed) {
      return false;
    }
    try {
      final now = _monotonicClock();
      if (now.isNegative) {
        return false;
      }
      return _gateway.isReadyAt(now);
    } catch (_) {
      return false;
    }
  }

  /// Current effective controller status.
  ///
  /// Conservatively reports [ContextualNotificationsStatus.unavailable] if an
  /// unresolved native dispatch is outstanding or cached readiness has expired.
  ContextualNotificationsStatus get status {
    if (_disposed) {
      return ContextualNotificationsStatus.disposed;
    }
    if (hasUnresolvedNativeDispatch) {
      return ContextualNotificationsStatus.unavailable;
    }
    if (_status == ContextualNotificationsStatus.ready &&
        (!_consentEnabled || !_isLifecycleResumed || !isCapabilityFreshNow)) {
      if (!_consentEnabled) {
        return ContextualNotificationsStatus.disabled;
      }
      if (!_isLifecycleResumed) {
        return ContextualNotificationsStatus.suspended;
      }
      return ContextualNotificationsStatus.unavailable;
    }
    return _status;
  }

  /// Whether the user can explicitly activate or retry notification consent.
  bool get canEnable {
    if (_disposed || hasUnresolvedNativeDispatch || _operationInFlight) {
      return false;
    }
    final current = status;
    return current == ContextualNotificationsStatus.disabled ||
        current == ContextualNotificationsStatus.denied ||
        current == ContextualNotificationsStatus.blocked ||
        current == ContextualNotificationsStatus.unavailable ||
        current == ContextualNotificationsStatus.error;
  }

  /// Whether the user can explicitly disable notification consent.
  bool get canDisable => !_disposed && _consentEnabled;

  /// Whether the explicit "Άνοιγμα ρυθμίσεων" action should be presented.
  bool get shouldShowOpenSettings {
    if (_disposed || hasUnresolvedNativeDispatch) {
      return false;
    }
    final current = status;
    return current == ContextualNotificationsStatus.denied ||
        current == ContextualNotificationsStatus.blocked;
  }

  /// Clear, privacy-safe Greek status message for the UI and TalkBack.
  String get greekStatus {
    if (_disposed) {
      return 'Οι ειδοποιήσεις έχουν κλείσει.';
    }
    if (hasUnresolvedNativeDispatch) {
      return 'Εκκρεμεί προηγούμενη εγγενής αποστολή ειδοποίησης. '
          'Απαιτείται επανεκκίνηση της εφαρμογής.';
    }
    return switch (status) {
      ContextualNotificationsStatus.disabled =>
        'Οι ειδοποιήσεις συνειδητών αγορών είναι απενεργοποιημένες.',
      ContextualNotificationsStatus.initializing =>
        'Έλεγχος διαθεσιμότητας ειδοποιήσεων…',
      ContextualNotificationsStatus.requestingPermission =>
        'Αίτημα άδειας ειδοποιήσεων…',
      ContextualNotificationsStatus.ready => 'Οι ειδοποιήσεις είναι ενεργές.',
      ContextualNotificationsStatus.suspended =>
        'Οι ειδοποιήσεις είναι σε παύση όσο η εφαρμογή δεν είναι στο προσκήνιο.',
      ContextualNotificationsStatus.denied =>
        'Δεν έχει δοθεί άδεια ειδοποιήσεων.',
      ContextualNotificationsStatus.blocked => switch (_lastGatewayStatus) {
        NotificationGatewayOperationStatus.channelBlocked =>
          'Το κανάλι ειδοποιήσεων του Ovolo είναι απενεργοποιημένο στις ρυθμίσεις Android.',
        NotificationGatewayOperationStatus.channelMissing =>
          'Το κανάλι ειδοποιήσεων δεν βρέθηκε. Δοκίμασε ξανά ή έλεγξε τις ρυθμίσεις.',
        _ =>
          'Οι ειδοποιήσεις για το Ovolo είναι απενεργοποιημένες στις ρυθμίσεις συστήματος.',
      },
      ContextualNotificationsStatus.unavailable => switch (_lastGatewayStatus) {
        NotificationGatewayOperationStatus.unsupportedPlatform =>
          'Οι τοπικές ειδοποιήσεις υποστηρίζονται μόνο σε Android.',
        NotificationGatewayOperationStatus.permissionRequestBlocked =>
          'Εκτελείται ήδη άλλο αίτημα άδειας. Δοκίμασε ξανά σε λίγο.',
        _ => 'Η ετοιμότητα ειδοποιήσεων χρειάζεται νέο έλεγχο.',
      },
      ContextualNotificationsStatus.error =>
        'Δεν ήταν δυνατός ο έλεγχος των ειδοποιήσεων. Δοκίμασε ξανά.',
      ContextualNotificationsStatus.disposed =>
        'Οι ειδοποιήσεις έχουν κλείσει.',
    };
  }

  /// Attaches an active [GeofenceNotificationBridge] so lifecycle/consent
  /// invalidations and diagnostic updates stay synchronized.
  void attachBridge(GeofenceNotificationBridge bridge) {
    if (_disposed) {
      throw StateError('Cannot attach bridge to disposed controller.');
    }
    if (identical(_bridge, bridge)) {
      return;
    }
    _bridge?.removeListener(_handleBridgeChanged);
    _bridge = bridge;
    bridge.addListener(_handleBridgeChanged);
    _notifySafely();
  }

  /// Detaches [bridge] safely during controlled mode transitions without
  /// resetting cooldowns or releasing unresolved native dispatch ownership.
  void detachBridge(GeofenceNotificationBridge bridge) {
    if (!identical(_bridge, bridge)) {
      return;
    }
    bridge.removeListener(_handleBridgeChanged);
    _bridge = null;
    _notifySafely();
  }

  /// Explicitly enables contextual notifications and requests Android
  /// permission if needed. Must be called ONLY from direct user action.
  Future<ContextualNotificationsStatus> enable() async {
    if (_disposed) {
      return ContextualNotificationsStatus.disposed;
    }
    if (hasUnresolvedNativeDispatch) {
      _notifySafely();
      return ContextualNotificationsStatus.unavailable;
    }
    if (_operationInFlight) {
      return status;
    }

    _consentEnabled = true;
    _requestingPermission = true;
    _operationInFlight = true;
    _refreshPendingAfterOperation = false;
    final opEpoch = ++_operationEpoch;
    _activeOperationEpoch = opEpoch;
    _status = ContextualNotificationsStatus.requestingPermission;
    _notifySafely();

    NotificationGatewayOperationResult result;
    try {
      result = await _gateway.requestPermissionAndPrepare(
        canContinue: () =>
            !_disposed &&
            _consentEnabled &&
            _operationEpoch == opEpoch &&
            !_isLifecyclePausedOrHidden,
      );
    } catch (_) {
      result = const NotificationGatewayOperationResult(
        status: NotificationGatewayOperationStatus.unavailable,
        capability: .unknown(),
        channelState: AndroidChannelInspectionState.unavailable,
      );
    } finally {
      _requestingPermission = false;
      _operationInFlight = false;
      if (_activeOperationEpoch == opEpoch) {
        _activeOperationEpoch = null;
      }
    }

    if (_disposed || !_consentEnabled || _operationEpoch != opEpoch) {
      _drainPendingRefreshIfEligible();
      _notifySafely();
      return status;
    }

    _applyGatewayResult(result);
    _syncRefreshTimer();
    _drainPendingRefreshIfEligible();
    _notifySafely();
    return status;
  }

  /// Explicitly disables contextual notifications synchronously without
  /// resetting cooldowns or releasing unresolved native dispatch ownership.
  void disable() {
    if (_disposed) {
      return;
    }
    _consentEnabled = false;
    _refreshPendingAfterOperation = false;
    _operationEpoch += 1;
    _cancelRefreshTimer();
    _bridge?.handleConsentDisabled();
    _status = ContextualNotificationsStatus.disabled;
    _notifySafely();
  }

  /// Performs a single-flight, strictly non-prompting capability refresh.
  ///
  /// Never invokes Android permission prompts and never alters cooldown state.
  Future<ContextualNotificationsStatus> refreshNow() async {
    if (_disposed) {
      return ContextualNotificationsStatus.disposed;
    }
    if (!_consentEnabled) {
      return ContextualNotificationsStatus.disabled;
    }
    if (hasUnresolvedNativeDispatch) {
      _cancelRefreshTimer();
      _notifySafely();
      return ContextualNotificationsStatus.unavailable;
    }
    if (!_isLifecycleResumed) {
      _cancelRefreshTimer();
      _status = ContextualNotificationsStatus.suspended;
      _notifySafely();
      return ContextualNotificationsStatus.suspended;
    }
    if (_operationInFlight) {
      return status;
    }

    _operationInFlight = true;
    _refreshPendingAfterOperation = false;
    final opEpoch = ++_operationEpoch;
    _activeOperationEpoch = opEpoch;
    if (_status != ContextualNotificationsStatus.ready) {
      _status = ContextualNotificationsStatus.initializing;
      _notifySafely();
    }

    NotificationGatewayOperationResult result;
    try {
      result = await _gateway.refreshCapability(
        canContinue: () =>
            !_disposed &&
            _consentEnabled &&
            _isLifecycleResumed &&
            _operationEpoch == opEpoch,
      );
    } catch (_) {
      result = const NotificationGatewayOperationResult(
        status: NotificationGatewayOperationStatus.unavailable,
        capability: .unknown(),
        channelState: AndroidChannelInspectionState.unavailable,
      );
    } finally {
      _operationInFlight = false;
      if (_activeOperationEpoch == opEpoch) {
        _activeOperationEpoch = null;
      }
    }

    if (_disposed ||
        !_consentEnabled ||
        !_isLifecycleResumed ||
        _operationEpoch != opEpoch) {
      _drainPendingRefreshIfEligible();
      _notifySafely();
      return status;
    }

    _applyGatewayResult(result);
    _syncRefreshTimer();
    _drainPendingRefreshIfEligible();
    _notifySafely();
    return status;
  }

  /// Explicitly opens Android's app notification settings screen.
  ///
  /// Must be called ONLY from direct user tap.
  Future<bool> openSettings() async {
    if (_disposed || hasUnresolvedNativeDispatch) {
      return false;
    }
    return _gateway.openNotificationSettings(
      canContinue: () => !_disposed && _isLifecycleResumed,
    );
  }

  /// Forwards authoritative app lifecycle transitions to this controller,
  /// invalidating cached readiness on suspension and performing non-prompting
  /// refreshes on resume while preserving explicit activation intent across
  /// permission dialogs and background pauses.
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_disposed) {
      return;
    }
    switch (state) {
      case AppLifecycleState.resumed:
        _isLifecycleResumed = true;
        _isLifecyclePausedOrHidden = false;
        if (_consentEnabled && !hasUnresolvedNativeDispatch) {
          if (!_operationInFlight) {
            unawaited(refreshNow());
          } else {
            if (_activeOperationEpoch != _operationEpoch) {
              _refreshPendingAfterOperation = true;
            }
            _notifySafely();
          }
        } else {
          _notifySafely();
        }
      case AppLifecycleState.inactive:
        _isLifecycleResumed = false;
        _cancelRefreshTimer();
        if (_requestingPermission) {
          // Android overlays the system permission dialog with `inactive`.
          // Block candidate dispatch (`isLifecycleResumed == false`) and
          // invalidate the bridge epoch, while preserving the in-flight
          // permission dialog and explicit activation intent.
          _bridge?.invalidateActiveEpoch();
          _notifySafely();
        } else {
          _refreshPendingAfterOperation = false;
          _operationEpoch += 1;
          _invalidateReadiness();
          if (_consentEnabled) {
            _status = ContextualNotificationsStatus.suspended;
          }
          _notifySafely();
        }
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
        _isLifecycleResumed = false;
        _isLifecyclePausedOrHidden = true;
        _refreshPendingAfterOperation = false;
        _operationEpoch += 1;
        _cancelRefreshTimer();
        _invalidateReadiness();
        if (_consentEnabled) {
          _status = ContextualNotificationsStatus.suspended;
        }
        _notifySafely();
      case AppLifecycleState.detached:
        _isLifecycleResumed = false;
        _isLifecyclePausedOrHidden = true;
        _consentEnabled = false;
        _refreshPendingAfterOperation = false;
        _operationEpoch += 1;
        _cancelRefreshTimer();
        _invalidateReadiness();
        _status = ContextualNotificationsStatus.disabled;
        _notifySafely();
    }
  }

  /// Idempotent awaitable teardown cancelling timers, detaching listeners, and
  /// invalidating cached readiness.
  ///
  /// Does not dispose the externally owned [AndroidNotificationGateway] or
  /// [NotificationEligibilityEngine], and never releases unresolved native
  /// dispatch ownership.
  Future<void> shutdown() {
    return _shutdownFuture ??= _performShutdown();
  }

  Future<void> _performShutdown() async {
    _disposed = true;
    _consentEnabled = false;
    _requestingPermission = false;
    _refreshPendingAfterOperation = false;
    _operationEpoch += 1;
    _cancelRefreshTimer();
    _bridge?.removeListener(_handleBridgeChanged);
    _bridge = null;
    _gateway.invalidateCapability();
    _status = ContextualNotificationsStatus.disposed;
  }

  @override
  void dispose() {
    unawaited(shutdown());
    super.dispose();
  }

  void _drainPendingRefreshIfEligible() {
    if (!_refreshPendingAfterOperation) {
      return;
    }
    _refreshPendingAfterOperation = false;
    if (!_disposed &&
        _consentEnabled &&
        _isLifecycleResumed &&
        !_operationInFlight &&
        !hasUnresolvedNativeDispatch) {
      unawaited(refreshNow());
    }
  }

  void _applyGatewayResult(NotificationGatewayOperationResult result) {
    _lastGatewayStatus = result.status;
    _lastChannelState = result.channelState;
    switch (result.status) {
      case NotificationGatewayOperationStatus.ready:
        _status = _isLifecycleResumed
            ? ContextualNotificationsStatus.ready
            : ContextualNotificationsStatus.suspended;
      case NotificationGatewayOperationStatus.permissionDenied:
        _status = ContextualNotificationsStatus.denied;
      case NotificationGatewayOperationStatus.globallyDisabled:
      case NotificationGatewayOperationStatus.channelBlocked:
      case NotificationGatewayOperationStatus.channelMissing:
        _status = ContextualNotificationsStatus.blocked;
      case NotificationGatewayOperationStatus.unsupportedPlatform:
      case NotificationGatewayOperationStatus.permissionRequestBlocked:
        _status = ContextualNotificationsStatus.unavailable;
      case NotificationGatewayOperationStatus.busy:
        break;
      case NotificationGatewayOperationStatus.interrupted:
        _status = _isLifecycleResumed
            ? ContextualNotificationsStatus.unavailable
            : ContextualNotificationsStatus.suspended;
      case NotificationGatewayOperationStatus.unavailable:
        _status = ContextualNotificationsStatus.error;
    }
  }

  void _invalidateReadiness() {
    if (_bridge != null) {
      _bridge!.handleLifecycleSuspended();
    } else {
      _gateway.invalidateCapability();
    }
  }

  void _syncRefreshTimer() {
    _cancelRefreshTimer();
    if (_disposed ||
        !_consentEnabled ||
        !_isLifecycleResumed ||
        hasUnresolvedNativeDispatch ||
        _status != ContextualNotificationsStatus.ready) {
      return;
    }
    _refreshTimer = _scheduleRefresh(refreshInterval, (_) {
      if (_disposed ||
          !_consentEnabled ||
          !_isLifecycleResumed ||
          _operationInFlight ||
          hasUnresolvedNativeDispatch) {
        return;
      }
      unawaited(refreshNow());
    });
  }

  void _cancelRefreshTimer() {
    _refreshTimer?.cancel();
    _refreshTimer = null;
  }

  void _handleBridgeChanged() {
    if (hasUnresolvedNativeDispatch) {
      _sawUnresolvedDispatch = true;
    } else if (_sawUnresolvedDispatch) {
      _sawUnresolvedDispatch = false;
      if (!_disposed &&
          _consentEnabled &&
          _isLifecycleResumed &&
          _status == ContextualNotificationsStatus.ready) {
        if (_refreshTimer == null) {
          _syncRefreshTimer();
        }
        if (!isCapabilityFreshNow && !_operationInFlight) {
          unawaited(refreshNow());
        }
      }
    }
    _notifySafely();
  }

  void _notifySafely() {
    if (!_disposed) {
      notifyListeners();
    }
  }
}
