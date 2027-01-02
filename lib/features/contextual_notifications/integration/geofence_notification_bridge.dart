import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../geofencing/domain/geofence_event.dart';
import '../../geofencing/location_monitoring_controller.dart';
import '../../geofencing/monitoring/location_monitoring_runtime.dart';
import '../../geofencing/synchronization/place_rules_sync_coordinator.dart';
import '../domain/notification_dispatch_outcome.dart';
import '../domain/notification_eligibility.dart';
import '../domain/notification_message.dart';
import '../messaging/contextual_message_engine.dart';
import '../policy/notification_dispatch_contract.dart';
import '../policy/notification_eligibility_engine.dart';
import '../services/android_notification_gateway.dart';
import 'notification_dispatch_ownership_guard.dart';

/// Immutable synchronous snapshot of A6 [LocationMonitoringController] state
/// inspected during candidate handoff.
final class A6MonitoringState {
  /// Creates an explicit monitoring-state snapshot.
  const A6MonitoringState({
    required this.status,
    required this.isAuthorizationActive,
    required this.isAcquisitionRunning,
    required this.hasNativeOwnershipUncertainty,
    required this.sessionRevision,
  });

  /// Captures the current authoritative state from an A6
  /// [LocationMonitoringController] without modifying A6.
  factory A6MonitoringState.fromController(
    LocationMonitoringController controller,
  ) => A6MonitoringState(
    status: controller.state,
    isAuthorizationActive: controller.isAuthorizationActive,
    isAcquisitionRunning: controller.isAcquisitionRunning,
    hasNativeOwnershipUncertainty: controller.hasNativeOwnershipUncertainty,
    sessionRevision: controller.sessionRevision,
  );

  final LocationRuntimeStatus status;
  final bool isAuthorizationActive;
  final bool isAcquisitionRunning;
  final bool hasNativeOwnershipUncertainty;
  final int sessionRevision;

  /// Whether A6 is actively monitoring with verified authorization, active
  /// foreground acquisition, valid session revision, and no native ownership
  /// uncertainty.
  bool get isEligibleForNotificationDispatch =>
      status == LocationRuntimeStatus.monitoring &&
      isAuthorizationActive &&
      isAcquisitionRunning &&
      !hasNativeOwnershipUncertainty &&
      sessionRevision >= 1;
}

/// Bounded, privacy-safe diagnostic summary exposed by
/// [GeofenceNotificationBridge].
///
/// Retains O(1) counters and latest sanitized records only — never candidate
/// queues, raw event history, coordinates, place labels, or raw exceptions.
final class NotificationBridgeDiagnostics {
  const NotificationBridgeDiagnostics({
    this.receivedBatches = 0,
    this.receivedEvents = 0,
    this.eligibleCount = 0,
    this.suppressedCount = 0,
    this.dispatchAttemptCount = 0,
    this.completedDispatchCount = 0,
    this.failedDispatchCount = 0,
    this.uncertainDispatchCount = 0,
    this.abortedBeforeNativeCount = 0,
    this.lastSuppressionReason,
    this.lastDispatchRecord,
    this.hasUnresolvedNativeDispatch = false,
  });

  final int receivedBatches;
  final int receivedEvents;
  final int eligibleCount;
  final int suppressedCount;
  final int dispatchAttemptCount;
  final int completedDispatchCount;
  final int failedDispatchCount;
  final int uncertainDispatchCount;
  final int abortedBeforeNativeCount;
  final NotificationSuppressionReason? lastSuppressionReason;
  final NotificationDispatchRecord? lastDispatchRecord;
  final bool hasUnresolvedNativeDispatch;
}

/// Feature-scoped synchronous bridge connecting A6's
/// `LocationMonitoringController(eventCandidateConsumer: ...)` to A7:
///
/// `LocationMonitoringController.eventCandidateConsumer`
/// -> authoritative [PlaceRulesSyncCoordinator] snapshot
/// -> [NotificationEligibilityEngine]
/// -> [ContextualMessageEngine]
/// -> [AndroidNotificationGateway] (via [ContextualNotificationDispatcher]).
///
/// Safety and ownership contracts:
/// - **Strictly synchronous handoff:** performs zero `await`, lazy
///   initialization, permission prompts, or SQLite reads before initiating the
///   native platform call.
/// - **No candidate retention or replay:** rejected or suppressed candidates
///   are never queued or replayed on resume, permission recovery, or cooldown
///   expiry.
/// - **Double-validated critical section:** revalidates all guards immediately
///   prior to native dispatch with zero external callbacks or listener
///   notifications between reservation and dispatch.
/// - **Conservative pre-initiation abort:** if revalidation fails after budget
///   reservation but before native initiation, settles the reservation as
///   `uncertain` so the single-flight lock does not leak while keeping budget
///   conservatively consumed (no automatic retry).
/// - **Unresolved native dispatch protection:** while a native `show` Future
///   remains unsettled, neither timeouts, lifecycle suspension, consent
///   toggles, disposal, nor constructing a replacement bridge sharing the same
///   [NotificationDispatchOwnershipGuard] can release native dispatch
///   ownership.
/// - **External ownership:** does not close [PlaceRulesSyncCoordinator], does
///   not dispose [LocationMonitoringController], and does not dispose
///   [AndroidNotificationGateway]. Recommended teardown order for A7.8 owners:
///   `monitoringController.shutdown()` -> `bridge.dispose()` ->
///   `gateway.dispose()` -> `coordinator.close()`.
final class GeofenceNotificationBridge {
  /// Creates a synchronous A6-to-A7 integration bridge.
  ///
  /// [messageEngine] defaults to `const ContextualMessageEngine()` with
  /// `useCategoryVariation = false` (generic privacy-safe production default).
  GeofenceNotificationBridge({
    required this._coordinator,
    required this._eligibilityEngine,
    required this._gateway,
    required this._readMonitoringState,
    required this._readConsentEnabled,
    required this._readLifecycleResumed,
    this._messageEngine = const ContextualMessageEngine(),
    ContextualNotificationDispatcher? dispatcher,
    NotificationDispatchOwnershipGuard? ownershipGuard,
  }) : _dispatcher = dispatcher ?? _gateway,
       _ownershipGuard =
           ownershipGuard ?? NotificationDispatchOwnershipGuard();

  final PlaceRulesSyncCoordinator _coordinator;
  final NotificationEligibilityEngine _eligibilityEngine;
  final AndroidNotificationGateway _gateway;
  final ContextualNotificationDispatcher _dispatcher;
  final ContextualMessageEngine _messageEngine;
  final A6MonitoringState Function() _readMonitoringState;
  final bool Function() _readConsentEnabled;
  final bool Function() _readLifecycleResumed;
  final NotificationDispatchOwnershipGuard _ownershipGuard;

  final List<VoidCallback> _listeners = <VoidCallback>[];

  bool _disposed = false;
  bool _isHandlingBatch = false;
  int _stateEpoch = 0;
  int _dispatchSeq = 0;
  int? _activeDispatchToken;

  int _receivedBatches = 0;
  int _receivedEvents = 0;
  int _eligibleCount = 0;
  int _suppressedCount = 0;
  int _dispatchAttemptCount = 0;
  int _completedDispatchCount = 0;
  int _failedDispatchCount = 0;
  int _uncertainDispatchCount = 0;
  int _abortedBeforeNativeCount = 0;
  NotificationSuppressionReason? _lastSuppressionReason;
  NotificationDispatchRecord? _lastDispatchRecord;

  /// Whether this bridge has been disposed.
  bool get isDisposed => _disposed;

  /// Whether a native notification dispatch Future remains unresolved either on
  /// this bridge, on the gateway, or on the shared ownership guard.
  bool get hasUnresolvedNativeDispatch =>
      _activeDispatchToken != null ||
      _gateway.hasUnresolvedDispatch ||
      _ownershipGuard.hasUnresolvedDispatch;

  /// Current bounded, privacy-safe diagnostics snapshot.
  NotificationBridgeDiagnostics get diagnostics =>
      NotificationBridgeDiagnostics(
        receivedBatches: _receivedBatches,
        receivedEvents: _receivedEvents,
        eligibleCount: _eligibleCount,
        suppressedCount: _suppressedCount,
        dispatchAttemptCount: _dispatchAttemptCount,
        completedDispatchCount: _completedDispatchCount,
        failedDispatchCount: _failedDispatchCount,
        uncertainDispatchCount: _uncertainDispatchCount,
        abortedBeforeNativeCount: _abortedBeforeNativeCount,
        lastSuppressionReason: _lastSuppressionReason,
        lastDispatchRecord: _lastDispatchRecord,
        hasUnresolvedNativeDispatch: hasUnresolvedNativeDispatch,
      );

  /// Registers a diagnostic change listener (never invoked between reservation
  /// and synchronous native dispatch).
  void addListener(VoidCallback listener) {
    if (!_disposed && !_listeners.contains(listener)) {
      _listeners.add(listener);
    }
  }

  /// Removes a previously registered diagnostic listener.
  void removeListener(VoidCallback listener) {
    _listeners.remove(listener);
  }

  /// Invalidates the current session/UI epoch so any already-in-flight native
  /// completion becomes stale for current UI/session state.
  ///
  /// Does NOT reset cooldowns/rate limits and does NOT release unresolved
  /// native dispatch ownership.
  void invalidateActiveEpoch() {
    _stateEpoch += 1;
  }

  /// Handles lifecycle suspension (`inactive`, `hidden`, `paused`, `detached`)
  /// synchronously by invalidating both the bridge epoch and the gateway's
  /// cached readiness.
  ///
  /// Does NOT reset cooldowns and does NOT release unresolved native dispatch
  /// ownership.
  void handleLifecycleSuspended() {
    invalidateActiveEpoch();
    _gateway.invalidateCapability();
  }

  /// Handles explicit consent disablement without resetting cooldowns or
  /// releasing unresolved native dispatch ownership.
  void handleConsentDisabled() {
    invalidateActiveEpoch();
  }

  /// Handles A6 monitoring stop or session replacement without resetting
  /// cooldowns or releasing unresolved native dispatch ownership.
  void handleMonitoringSessionChanged() {
    invalidateActiveEpoch();
  }

  /// Synchronous A6 `eventCandidateConsumer` entrypoint.
  ///
  /// Designed to be passed directly to
  /// `LocationMonitoringController(runtime, eventCandidateConsumer: bridge.handleCandidateBatch)`.
  ///
  /// Never throws into A6; contains all errors with sanitized diagnostics.
  void handleCandidateBatch(List<GeofenceEvent> events) {
    if (_disposed) {
      return;
    }
    if (_isHandlingBatch) {
      _recordBatchSuppression(
        reason: NotificationSuppressionReason.dispatchInFlight,
        recordedAt: _eligibilityEngine.lastObservedAt ?? Duration.zero,
      );
      return;
    }

    _isHandlingBatch = true;
    var shouldNotify = false;
    try {
      _receivedBatches += 1;
      _receivedEvents += events.length;
      shouldNotify = true;

      if (events.isEmpty) {
        return;
      }

      final initialMonitoring = _safeReadMonitoringState();
      final initialConsent = _safeReadBool(_readConsentEnabled);
      final initialForeground = _safeReadBool(_readLifecycleResumed);
      final initialAuthority = _readCurrentAuthoritativeRules();

      final dispatchBlocked =
          hasUnresolvedNativeDispatch ||
          _gateway.isDispatchInFlight ||
          _eligibilityEngine.hasActiveReservation;

      final context = NotificationEvaluationContext(
        isOwnerDisposed: _disposed || _gateway.isDisposed,
        isConsentEnabled: initialConsent,
        isAppInForeground: initialForeground,
        isMonitoringSessionActive:
            initialMonitoring?.isEligibleForNotificationDispatch ?? false,
        monitoringSessionRevision: initialMonitoring?.sessionRevision,
        isRuleAuthorityAvailable: initialAuthority != null,
        authoritativeEnabledRuleIds: initialAuthority?.enabledCategories.keys,
        capability: _gateway.cachedCapability,
        isDispatchInFlight: dispatchBlocked,
      );

      final outcome = _eligibilityEngine.evaluateGeofenceEventsAndReserve(
        events: events,
        context: context,
        resolveCategoryId: initialAuthority == null
            ? null
            : (ruleId) => initialAuthority.enabledCategories[ruleId],
      );

      _recordDecisionSuppressions(outcome.decision);

      final reservation = outcome.reservation;
      if (reservation == null) {
        return;
      }

      _eligibleCount += 1;
      final candidate = reservation.candidate;

      // Build message synchronously with zero external callbacks.
      final NotificationMessage message;
      final int notificationId;
      try {
        message = _messageEngine.buildForCandidate(candidate);
        notificationId = _gateway.allocateNotificationId();
      } catch (_) {
        _abortReservedBeforeNative(
          reservation: reservation,
          notificationId: _fallbackAbortNotificationId(),
        );
        return;
      }

      // Final synchronous revalidation immediately prior to native initiation.
      // No external callbacks or listener notifications occur between
      // reservation and startImmediateDispatch.
      final revalidated = _revalidateBeforeNativeDispatch(
        initialMonitoring: initialMonitoring,
        initialSnapshot: initialAuthority?.snapshot,
        reservedAt: reservation.reservedAt,
      );
      if (!revalidated) {
        _abortReservedBeforeNative(
          reservation: reservation,
          notificationId: notificationId,
        );
        return;
      }

      final releaseOwnership = _ownershipGuard.tryAcquire();
      if (releaseOwnership == null) {
        _abortReservedBeforeNative(
          reservation: reservation,
          notificationId: notificationId,
        );
        return;
      }

      final request = NotificationDispatchRequest(
        notificationId: notificationId,
        candidate: candidate,
        message: message,
      );

      final dispatchToken = ++_dispatchSeq;
      _activeDispatchToken = dispatchToken;
      final expectedEpoch = _stateEpoch;

      final NotificationDispatchHandle handle;
      try {
        handle = _dispatcher.startImmediateDispatch(request);
      } catch (_) {
        // Synchronous throw before native async flight: release guard and
        // settle reservation as failed (budget remains consumed; no retry).
        if (_activeDispatchToken == dispatchToken) {
          _activeDispatchToken = null;
        }
        releaseOwnership();
        _settleAndRecord(
          reservation: reservation,
          outcome: NotificationPlatformDispatchOutcome.failed,
          notificationId: notificationId,
          expectedEpoch: expectedEpoch,
          notifyListeners: false,
        );
        return;
      }

      _dispatchAttemptCount += 1;
      _lastDispatchRecord = NotificationDispatchRecord.initiated(
        candidate: candidate,
        notificationId: handle.notificationId,
        recordedAt: reservation.reservedAt,
      );

      var settled = false;
      void handleCompletion(NotificationPlatformDispatchOutcome nativeOutcome) {
        if (settled) {
          return;
        }
        settled = true;
        if (_activeDispatchToken == dispatchToken) {
          _activeDispatchToken = null;
        }
        releaseOwnership();

        final isStale = _disposed || _stateEpoch != expectedEpoch;
        final settlementOutcome = isStale &&
                nativeOutcome == NotificationPlatformDispatchOutcome.completed
            ? NotificationPlatformDispatchOutcome.uncertain
            : nativeOutcome;

        // Always settle the policy reservation once the native Future has
        // genuinely resolved so future sessions are not wedged, while keeping
        // consumed budget intact. Ignore stale updates for current UI/session
        // state.
        final record = _eligibilityEngine.settleReservation(
          reservation: reservation,
          outcome: settlementOutcome,
          notificationId: handle.notificationId,
        );

        if (isStale || record == null) {
          return;
        }

        _applySettledRecord(record);
        _notifyListenersSafely();
      }

      unawaited(
        handle.completion.then(
          handleCompletion,
          onError: (Object _, StackTrace _) {
            handleCompletion(NotificationPlatformDispatchOutcome.failed);
          },
        ),
      );
    } catch (_) {
      // Never propagate unexpected errors into A6.
      _recordBatchSuppression(
        reason: NotificationSuppressionReason.capabilityUnavailable,
        recordedAt: _eligibilityEngine.lastObservedAt ?? Duration.zero,
      );
    } finally {
      _isHandlingBatch = false;
      if (shouldNotify) {
        _notifyListenersSafely();
      }
    }
  }

  /// Idempotent disposal preventing new dispatches and detaching listeners.
  ///
  /// Does not close [PlaceRulesSyncCoordinator], dispose A6 controllers,
  /// dispose [AndroidNotificationGateway], or release unresolved native
  /// dispatch ownership.
  void dispose() {
    if (_disposed) {
      return;
    }
    _disposed = true;
    invalidateActiveEpoch();
    _listeners.clear();
  }

  bool _revalidateBeforeNativeDispatch({
    required A6MonitoringState? initialMonitoring,
    required PlaceRulesSnapshot? initialSnapshot,
    required Duration reservedAt,
  }) {
    if (_disposed || _gateway.isDisposed) {
      return false;
    }
    if (!_safeReadBool(_readConsentEnabled)) {
      return false;
    }
    if (!_safeReadBool(_readLifecycleResumed)) {
      return false;
    }
    if (initialMonitoring == null || initialSnapshot == null) {
      return false;
    }

    final currentMonitoring = _safeReadMonitoringState();
    if (currentMonitoring == null ||
        !currentMonitoring.isEligibleForNotificationDispatch ||
        currentMonitoring.sessionRevision !=
            initialMonitoring.sessionRevision) {
      return false;
    }

    if (_coordinator.state != PlaceRulesSyncState.ready) {
      return false;
    }
    final currentSnapshot = _coordinator.snapshot;
    if (currentSnapshot == null ||
        !identical(currentSnapshot, initialSnapshot) ||
        !_coordinator.isCurrent(currentSnapshot)) {
      return false;
    }

    if (!_gateway.isReadyAt(reservedAt) || hasUnresolvedNativeDispatch) {
      return false;
    }

    return true;
  }

  void _abortReservedBeforeNative({
    required NotificationDispatchReservation reservation,
    required int notificationId,
  }) {
    _abortedBeforeNativeCount += 1;
    _settleAndRecord(
      reservation: reservation,
      outcome: NotificationPlatformDispatchOutcome.uncertain,
      notificationId: notificationId,
      expectedEpoch: _stateEpoch,
      notifyListeners: false,
    );
  }

  void _settleAndRecord({
    required NotificationDispatchReservation reservation,
    required NotificationPlatformDispatchOutcome outcome,
    required int notificationId,
    required int expectedEpoch,
    required bool notifyListeners,
  }) {
    final record = _eligibilityEngine.settleReservation(
      reservation: reservation,
      outcome: outcome,
      notificationId: notificationId,
    );
    if (record == null || _disposed || _stateEpoch != expectedEpoch) {
      return;
    }
    _applySettledRecord(record);
    if (notifyListeners) {
      _notifyListenersSafely();
    }
  }

  void _applySettledRecord(NotificationDispatchRecord record) {
    _lastDispatchRecord = record;
    switch (record.status) {
      case NotificationDispatchStatus.platformCallCompleted:
        _completedDispatchCount += 1;
      case NotificationDispatchStatus.platformCallFailed:
        _failedDispatchCount += 1;
      case NotificationDispatchStatus.platformCallUncertain:
        _uncertainDispatchCount += 1;
      case NotificationDispatchStatus.suppressed:
      case NotificationDispatchStatus.initiated:
        break;
    }
  }

  void _recordDecisionSuppressions(NotificationBatchDecision decision) {
    if (decision.suppressions.isEmpty) {
      return;
    }
    _suppressedCount += decision.suppressions.length;
    final last = decision.suppressions.last;
    _lastSuppressionReason = last.reason;
    if (!decision.hasSelection) {
      _lastDispatchRecord = NotificationDispatchRecord.suppressed(
        reason: last.reason,
        recordedAt: last.evaluatedAt,
        candidate: last.candidate,
      );
    }
  }

  void _recordBatchSuppression({
    required NotificationSuppressionReason reason,
    required Duration recordedAt,
  }) {
    _suppressedCount += 1;
    _lastSuppressionReason = reason;
    _lastDispatchRecord = NotificationDispatchRecord.suppressed(
      reason: reason,
      recordedAt: recordedAt,
    );
  }

  ({PlaceRulesSnapshot snapshot, Map<String, String?> enabledCategories})?
  _readCurrentAuthoritativeRules() {
    try {
      if (_coordinator.state != PlaceRulesSyncState.ready) {
        return null;
      }
      final snapshot = _coordinator.snapshot;
      if (snapshot == null || !_coordinator.isCurrent(snapshot)) {
        return null;
      }
      final enabledCategories = <String, String?>{
        for (final rule in snapshot.rules)
          if (rule.isEnabled) rule.id: rule.categoryId,
      };
      return (snapshot: snapshot, enabledCategories: enabledCategories);
    } catch (_) {
      return null;
    }
  }

  A6MonitoringState? _safeReadMonitoringState() {
    try {
      return _readMonitoringState();
    } catch (_) {
      return null;
    }
  }

  bool _safeReadBool(bool Function() reader) {
    try {
      return reader();
    } catch (_) {
      return false;
    }
  }

  int _fallbackAbortNotificationId() =>
      _gateway.channelConfig.minNotificationId;

  void _notifyListenersSafely() {
    if (_disposed || _listeners.isEmpty) {
      return;
    }
    final snapshot = List<VoidCallback>.of(_listeners);
    for (final listener in snapshot) {
      try {
        listener();
      } catch (_) {
        // Never allow diagnostic listener exceptions to disrupt A6.
      }
    }
  }
}
