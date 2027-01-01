import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:geolocator/geolocator.dart';

import '../domain/geofence_event.dart';
import '../domain/geofence_policy.dart';
import '../domain/location_observation.dart';
import '../domain/observation_validator.dart';
import '../synchronization/geofence_rule_binding.dart';
import '../synchronization/place_rules_sync_coordinator.dart';
import 'location_monitoring_acquisition.dart';
import 'location_monitoring_gateway.dart';
import 'location_monitoring_preflight.dart';
import 'location_observation_adapter.dart';

final Stopwatch _locationRuntimeMonotonic = Stopwatch()..start();

typedef WallClock = DateTime Function();
typedef MonotonicClock = Duration Function();
typedef ScheduleWatchdog = Timer Function(
  Duration interval,
  void Function(Timer timer) callback,
);

enum LocationRuntimeStatus {
  off,
  starting,
  monitoring,
  suspended,
  unavailable,
  blocked,
  failure,
  disposed,
}

/// Distinguishes a running GPS subscription from usable location evidence.
enum LocationEvidenceHealth {
  /// No active acquisition is running.
  inactive,

  /// Acquisition is running, awaiting the first usable observation.
  awaitingFix,

  /// Usable observations are arriving within the configured observation gap.
  healthy,

  /// Subscription is open, but usable observations are missing beyond
  /// [GeofencePolicy.maxObservationGap] or repeated unusable fixes arrived.
  degraded,
}

typedef GeofenceEventConsumer = void Function(List<GeofenceEvent> events);

/// Synchronous event-batch consumer receiving raw domain events alongside a
/// real-time authoritative validity check (no `await` permitted before
/// consumption).
typedef GeofenceBatchConsumer = void Function(
  List<GeofenceEvent> events,
  bool Function() isBatchValid,
);

/// Coordinates foreground geofencing acquisition, single-origin timing,
/// rule synchronization, single-flight watchdog/authorization verification,
/// and validated synchronous event delivery.
final class LocationMonitoringRuntime {
  static const Duration maxClockDriftTolerance = Duration(seconds: 5);

  factory LocationMonitoringRuntime({
    required LocationMonitoringGateway gateway,
    required PlaceRulesSyncCoordinator coordinator,
    LocationMonitoringPreflight? preflight,
    GeofencePolicy? policy,
    WallClock? wallClock,
    MonotonicClock? monotonicClock,
    ScheduleWatchdog? scheduleWatchdog,
    Duration watchdogInterval = const Duration(seconds: 5),
    bool Function()? isLifecycleResumed,
    bool observeWidgetsBinding = false,
    GeofenceEventConsumer? eventConsumer,
    GeofenceBatchConsumer? batchConsumer,
  }) {
    final sharedPreflight =
        preflight ?? LocationMonitoringPreflight(gateway: gateway);
    final resolvedPolicy = policy ?? GeofencePolicy();
    final resolvedWallClock = wallClock ?? () => DateTime.now().toUtc();
    final resolvedMonotonicClock =
        monotonicClock ?? (() => _locationRuntimeMonotonic.elapsed);
    final resolvedScheduler =
        scheduleWatchdog ??
        ((interval, callback) => Timer.periodic(interval, callback));
    final acquisition = LocationMonitoringAcquisition(
      gateway: gateway,
      preflight: sharedPreflight,
      interval: resolvedPolicy.updateInterval,
      isLifecycleResumed: isLifecycleResumed,
      monotonicClock: resolvedMonotonicClock,
      wallClock: resolvedWallClock,
      observeWidgetsBinding: observeWidgetsBinding,
      autoResumeOnLifecycleResumed: false,
    );
    return LocationMonitoringRuntime._(
      coordinator: coordinator,
      preflight: sharedPreflight,
      policy: resolvedPolicy,
      wallClock: resolvedWallClock,
      monotonicClock: resolvedMonotonicClock,
      scheduleWatchdog: resolvedScheduler,
      watchdogInterval: watchdogInterval,
      acquisition: acquisition,
      eventConsumer: eventConsumer,
      batchConsumer: batchConsumer,
    );
  }

  LocationMonitoringRuntime._({
    required this._coordinator,
    required this._preflight,
    required this._policy,
    required this._wallClock,
    required this._monotonicClock,
    required this._scheduleWatchdog,
    required this._watchdogInterval,
    required this._acquisition,
    this.eventConsumer,
    this.batchConsumer,
  }) {
    _acquisition
      ..setAcquisitionActivationGate(_canOpenAcquisitionNow)
      ..setPositionListener(_handlePosition)
      ..setLifecycleCallbacks(
        onAcquisitionStarted: _handleAcquisitionStarted,
        onAcquisitionEnded: _handleAcquisitionEnded,
        onStateChanged: _handleAcquisitionStateChanged,
        onDetached: _handleDetached,
      );
  }

  final PlaceRulesSyncCoordinator _coordinator;
  final LocationMonitoringPreflight _preflight;
  final GeofencePolicy _policy;
  final WallClock _wallClock;
  final MonotonicClock _monotonicClock;
  final ScheduleWatchdog _scheduleWatchdog;
  final Duration _watchdogInterval;
  final LocationMonitoringAcquisition _acquisition;

  GeofenceEventConsumer? eventConsumer;
  GeofenceBatchConsumer? batchConsumer;

  final List<VoidCallback> _statusListeners = <VoidCallback>[];

  LocationRuntimeStatus _status = LocationRuntimeStatus.off;
  LocationEvidenceHealth _evidenceHealth = LocationEvidenceHealth.inactive;
  LocationPreflightOutcome? _lastPreflightOutcome;
  bool _disposed = false;
  bool _explicitSession = false;
  bool _startInProgress = false;
  bool _watchdogInFlight = false;
  bool _resumePendingAfterWatchdog = false;
  bool _authorizationValid = false;
  bool _authorizationCheckInProgress = false;
  bool _skippedDuringAuthorizationCheck = false;
  int _sessionGeneration = 0;
  int _lifecycleEpoch = 0;

  Timer? _watchdog;
  GeofenceRuleBinding? _binding;
  AcquisitionTimingContext? _activeTimingContext;
  PlaceRulesSnapshot? _lastSyncedSnapshot;
  Duration _lastElapsed = Duration.zero;
  DateTime _lastWall = DateTime.utc(1);
  DateTime? _maxAcceptedSourceTimestampUtc;
  DateTime? _bindingSessionStartedAtUtc;
  Duration? _lastUsableObservationElapsed;
  int _consecutiveUnusableObservations = 0;

  LocationRuntimeStatus get status => _status;
  LocationEvidenceHealth get evidenceHealth => _evidenceHealth;
  LocationPreflightOutcome? get lastPreflightOutcome => _lastPreflightOutcome;
  bool get isExplicitSessionActive => _explicitSession;
  bool get isAcquisitionRunning => _acquisition.isMonitoring;
  bool get hasNativeOwnershipUncertainty =>
      _acquisition.hasNativeOwnershipUncertainty;
  LocationMonitoringAcquisition get acquisition => _acquisition;
  bool get isWatchdogInFlight => _watchdogInFlight;

  void addStatusListener(VoidCallback listener) {
    if (!_disposed && !_statusListeners.contains(listener)) {
      _statusListeners.add(listener);
    }
  }

  void removeStatusListener(VoidCallback listener) {
    _statusListeners.remove(listener);
  }

  void setEventConsumer(GeofenceEventConsumer? consumer) {
    eventConsumer = consumer;
  }

  void setBatchConsumer(GeofenceBatchConsumer? consumer) {
    batchConsumer = consumer;
  }

  /// Single authoritative lifecycle entry point forwarding to the owned
  /// acquisition while synchronizing runtime state, watchdog, and session
  /// semantics.
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_disposed) {
      return;
    }
    switch (state) {
      case AppLifecycleState.inactive:
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
        _lifecycleEpoch += 1;
        _resumePendingAfterWatchdog = false;
        if (_explicitSession) {
          _authorizationValid = false;
          _cancelWatchdog();
          _setEvidenceHealth(LocationEvidenceHealth.inactive);
          if (!_acquisition.isMonitoring) {
            _setStatus(
              LocationRuntimeStatus.suspended,
              LocationPreflightOutcome.interrupted,
            );
          }
        }
        _acquisition.didChangeAppLifecycleState(state);
      case AppLifecycleState.detached:
        _lifecycleEpoch += 1;
        _resumePendingAfterWatchdog = false;
        _acquisition.didChangeAppLifecycleState(state);
      case AppLifecycleState.resumed:
        _acquisition.didChangeAppLifecycleState(state);
        if (_explicitSession &&
            !_disposed &&
            !_acquisition.hasNativeOwnershipUncertainty) {
          if (_watchdogInFlight) {
            _resumePendingAfterWatchdog = true;
          } else {
            unawaited(
              _resumeSessionForLifecycle(_sessionGeneration, _lifecycleEpoch),
            );
          }
        }
    }
  }

  /// Starts an explicit foreground monitoring session.
  ///
  /// Guards against duplicate concurrent starts and obsolete asynchronous
  /// completions after Stop, detach, or disposal.
  Future<LocationPreflightOutcome> start() async {
    if (_disposed) {
      return LocationPreflightOutcome.failure;
    }
    if (_startInProgress) {
      return LocationPreflightOutcome.busy;
    }
    if (_explicitSession &&
        _status == LocationRuntimeStatus.monitoring &&
        _acquisition.isMonitoring) {
      return LocationPreflightOutcome.ready;
    }

    _startInProgress = true;
    _explicitSession = true;
    final sessionGen = ++_sessionGeneration;
    _lifecycleEpoch += 1;
    _resumePendingAfterWatchdog = false;
    _authorizationValid = false;
    _setStatus(LocationRuntimeStatus.starting, null);

    try {
      // Ensure verified rule authority exists without discarding an already
      // current snapshot unless the coordinator has not yet been refreshed.
      if (_coordinator.state == PlaceRulesSyncState.idle ||
          _coordinator.state == PlaceRulesSyncState.unavailable) {
        try {
          await _coordinator.refresh();
        } catch (_) {
          if (_isSessionObsolete(sessionGen)) {
            return LocationPreflightOutcome.interrupted;
          }
          _acquisition.markExplicitSessionActive();
          _setStatus(
            LocationRuntimeStatus.unavailable,
            LocationPreflightOutcome.failure,
          );
          _startWatchdog();
          return LocationPreflightOutcome.failure;
        }
      }

      if (_isSessionObsolete(sessionGen)) {
        return LocationPreflightOutcome.interrupted;
      }

      final snapshot = _coordinator.snapshot;
      if (snapshot == null || !_coordinator.isCurrent(snapshot)) {
        _acquisition.markExplicitSessionActive();
        _setStatus(
          LocationRuntimeStatus.unavailable,
          LocationPreflightOutcome.failure,
        );
        _startWatchdog();
        return LocationPreflightOutcome.failure;
      }

      // Verified empty rules: do not start unnecessary GPS acquisition, retain
      // explicit user session intent, and run single-flight watchdog so a
      // later enabled rule can activate acquisition non-promptingly.
      if (snapshot.regions.isEmpty) {
        _lastSyncedSnapshot = snapshot;
        _acquisition.markExplicitSessionActive();
        _setStatus(LocationRuntimeStatus.off, LocationPreflightOutcome.ready);
        _startWatchdog();
        return LocationPreflightOutcome.ready;
      }

      final outcome = await _acquisition.start();
      if (_isSessionObsolete(sessionGen)) {
        return LocationPreflightOutcome.interrupted;
      }

      if (outcome != LocationPreflightOutcome.ready) {
        if (outcome == LocationPreflightOutcome.interrupted &&
            _acquisition.isLifecycleCurrentlyResumed) {
          final latest = _coordinator.snapshot;
          if (_coordinator.state == PlaceRulesSyncState.ready &&
              latest != null &&
              _coordinator.isCurrent(latest) &&
              latest.regions.isEmpty) {
            _lastSyncedSnapshot = latest;
            _acquisition.markExplicitSessionActive();
            _setStatus(
              LocationRuntimeStatus.off,
              LocationPreflightOutcome.ready,
            );
            _startWatchdog();
            return LocationPreflightOutcome.ready;
          }
          if (_coordinator.state == PlaceRulesSyncState.busy ||
              _coordinator.state == PlaceRulesSyncState.unavailable) {
            _setStatus(LocationRuntimeStatus.unavailable, null);
            _startWatchdog();
            return LocationPreflightOutcome.interrupted;
          }
        }
        _applyOutcomeStatus(outcome);
        return outcome;
      }

      if (_binding == null || _binding!.requiresNewAcquisitionPeriod) {
        await _acquisition.failAcquisition();
        if (!_isSessionObsolete(sessionGen)) {
          _setStatus(
            LocationRuntimeStatus.failure,
            LocationPreflightOutcome.failure,
          );
        }
        return LocationPreflightOutcome.failure;
      }

      _authorizationValid = true;
      _setStatus(
        LocationRuntimeStatus.monitoring,
        LocationPreflightOutcome.ready,
      );
      _startWatchdog();
      return LocationPreflightOutcome.ready;
    } finally {
      _startInProgress = false;
    }
  }

  /// Explicitly stops monitoring, revoking user session intent synchronously.
  Future<void> stop() async {
    _explicitSession = false;
    _sessionGeneration += 1;
    _lifecycleEpoch += 1;
    _resumePendingAfterWatchdog = false;
    _authorizationValid = false;
    _authorizationCheckInProgress = false;
    _skippedDuringAuthorizationCheck = false;
    _cancelWatchdog();
    _invalidateBinding();
    _resetEvidenceTracking();
    await _acquisition.stop();
    if (!_disposed) {
      _setStatus(
        _acquisition.hasNativeOwnershipUncertainty
            ? LocationRuntimeStatus.failure
            : LocationRuntimeStatus.off,
        _acquisition.hasNativeOwnershipUncertainty
            ? LocationPreflightOutcome.failure
            : null,
      );
    }
  }

  /// Idempotent terminal teardown. Does not close the external coordinator.
  Future<void> dispose() async {
    if (_disposed) {
      await _acquisition.dispose();
      return;
    }
    _disposed = true;
    _explicitSession = false;
    _sessionGeneration += 1;
    _lifecycleEpoch += 1;
    _resumePendingAfterWatchdog = false;
    _authorizationValid = false;
    _authorizationCheckInProgress = false;
    _skippedDuringAuthorizationCheck = false;
    _cancelWatchdog();
    _invalidateBinding();
    _resetEvidenceTracking();
    eventConsumer = null;
    batchConsumer = null;
    _statusListeners.clear();
    await _acquisition.dispose();
    _status = LocationRuntimeStatus.disposed;
    _lastPreflightOutcome = null;
  }

  /// Single-flight watchdog tick performing non-prompting authorization
  /// verification, silence evidence expiration, clock-discontinuity checks,
  /// and snapshot-identity-based rule reconciliation without redundant SQLite
  /// reloads.
  Future<LocationPreflightOutcome> watchdogCheck() async {
    if (_disposed ||
        !_explicitSession ||
        !_acquisition.isLifecycleCurrentlyResumed ||
        _acquisition.hasNativeOwnershipUncertainty) {
      return LocationPreflightOutcome.interrupted;
    }
    if (_watchdogInFlight) {
      return LocationPreflightOutcome.busy;
    }

    _watchdogInFlight = true;
    final sessionGen = _sessionGeneration;
    final lifecycleEpoch = _lifecycleEpoch;
    final expectedAcquisitionId = _activeTimingContext?.acquisitionId;
    _authorizationCheckInProgress = true;
    _skippedDuringAuthorizationCheck = false;

    try {
      final outcome = await _preflight.check(
        canContinue: () => _isWatchdogEpochCurrent(
          sessionGen: sessionGen,
          lifecycleEpoch: lifecycleEpoch,
          expectedAcquisitionId: expectedAcquisitionId,
        ),
      );
      _authorizationCheckInProgress = false;

      if (!_isWatchdogEpochCurrent(
        sessionGen: sessionGen,
        lifecycleEpoch: lifecycleEpoch,
        expectedAcquisitionId: expectedAcquisitionId,
      )) {
        return LocationPreflightOutcome.interrupted;
      }

      // Busy from an existing preflight operation (e.g. resume/start) must NOT
      // become a fatal stop path.
      if (outcome == LocationPreflightOutcome.busy) {
        return LocationPreflightOutcome.busy;
      }

      if (outcome != LocationPreflightOutcome.ready) {
        _authorizationValid = false;
        if (outcome == LocationPreflightOutcome.interrupted) {
          await _acquisition.pauseAcquisitionForNoActiveRules();
          if (_isWatchdogEpochCurrent(
            sessionGen: sessionGen,
            lifecycleEpoch: lifecycleEpoch,
            expectedAcquisitionId: null,
          )) {
            _setStatus(LocationRuntimeStatus.suspended, outcome);
          }
        } else {
          await _acquisition.blockAcquisition(outcome);
          if (_isWatchdogEpochCurrent(
            sessionGen: sessionGen,
            lifecycleEpoch: lifecycleEpoch,
            expectedAcquisitionId: null,
          )) {
            _setStatus(LocationRuntimeStatus.blocked, outcome);
          }
        }
        return outcome;
      }

      _authorizationValid = true;

      // If an observation arrived during authorization verification, reset the
      // binding conservatively while preserving the acquisition-scoped
      // accepted source-timestamp watermark.
      if (_skippedDuringAuthorizationCheck && _activeTimingContext != null) {
        _skippedDuringAuthorizationCheck = false;
        _resetBindingForCurrentAcquisition();
      }

      await _reconcileAndExpire(
        sessionGen: sessionGen,
        lifecycleEpoch: lifecycleEpoch,
        expectedAcquisitionId: expectedAcquisitionId,
      );
      if (!_isWatchdogEpochCurrent(
        sessionGen: sessionGen,
        lifecycleEpoch: lifecycleEpoch,
        expectedAcquisitionId: null,
      )) {
        return LocationPreflightOutcome.interrupted;
      }
      return LocationPreflightOutcome.ready;
    } finally {
      _authorizationCheckInProgress = false;
      _watchdogInFlight = false;
      if (_resumePendingAfterWatchdog) {
        _resumePendingAfterWatchdog = false;
        if (_explicitSession &&
            !_disposed &&
            _acquisition.isLifecycleCurrentlyResumed &&
            !_acquisition.hasNativeOwnershipUncertainty) {
          unawaited(
            _resumeSessionForLifecycle(_sessionGeneration, _lifecycleEpoch),
          );
        }
      }
    }
  }

  Future<void> _resumeSessionForLifecycle(
    int sessionGen,
    int lifecycleEpoch,
  ) async {
    bool isStillCurrent() =>
        !_isSessionObsolete(sessionGen) &&
        _lifecycleEpoch == lifecycleEpoch &&
        _acquisition.isLifecycleCurrentlyResumed &&
        !_acquisition.hasNativeOwnershipUncertainty;

    if (!isStillCurrent()) {
      return;
    }

    if (_coordinator.state == PlaceRulesSyncState.idle ||
        _coordinator.state == PlaceRulesSyncState.unavailable) {
      try {
        await _coordinator.refresh();
      } catch (_) {
        if (isStillCurrent()) {
          _setStatus(
            LocationRuntimeStatus.unavailable,
            LocationPreflightOutcome.failure,
          );
          _startWatchdog();
        }
        return;
      }
    }

    if (!isStillCurrent()) {
      return;
    }

    if (_coordinator.state == PlaceRulesSyncState.closed ||
        _coordinator.state == PlaceRulesSyncState.busy) {
      _setStatus(LocationRuntimeStatus.unavailable, null);
      _startWatchdog();
      return;
    }

    final snapshot = _coordinator.snapshot;
    if (snapshot == null || !_coordinator.isCurrent(snapshot)) {
      _setStatus(LocationRuntimeStatus.unavailable, null);
      _startWatchdog();
      return;
    }

    if (snapshot.regions.isEmpty) {
      _lastSyncedSnapshot = snapshot;
      _acquisition.markExplicitSessionActive();
      _setStatus(LocationRuntimeStatus.off, LocationPreflightOutcome.ready);
      _startWatchdog();
      return;
    }

    await _acquisition.resumeAfterSuspension();
    if (!isStillCurrent()) {
      return;
    }

    if (_acquisition.isMonitoring &&
        _binding != null &&
        !_binding!.requiresNewAcquisitionPeriod) {
      _authorizationValid = true;
      _setStatus(
        LocationRuntimeStatus.monitoring,
        LocationPreflightOutcome.ready,
      );
      _startWatchdog();
      return;
    }

    final latest = _coordinator.snapshot;
    if (_coordinator.state == PlaceRulesSyncState.ready &&
        latest != null &&
        _coordinator.isCurrent(latest) &&
        latest.regions.isEmpty) {
      _lastSyncedSnapshot = latest;
      _setStatus(LocationRuntimeStatus.off, LocationPreflightOutcome.ready);
      _startWatchdog();
    } else if (_coordinator.state == PlaceRulesSyncState.busy ||
        _coordinator.state == PlaceRulesSyncState.unavailable) {
      _setStatus(LocationRuntimeStatus.unavailable, null);
      _startWatchdog();
    } else if (_acquisition.state == LocationMonitoringState.blocked) {
      _setStatus(LocationRuntimeStatus.blocked, _acquisition.lastOutcome);
    }
  }

  void _startWatchdog() {
    _cancelWatchdog();
    if (_disposed || !_explicitSession) {
      return;
    }
    _watchdog = _scheduleWatchdog(_watchdogInterval, (_) {
      if (_disposed || !_explicitSession || _watchdogInFlight) {
        return;
      }
      unawaited(watchdogCheck());
    });
  }

  void _cancelWatchdog() {
    _watchdog?.cancel();
    _watchdog = null;
  }

  Future<void> _reconcileAndExpire({
    required int sessionGen,
    required int lifecycleEpoch,
    required int? expectedAcquisitionId,
  }) async {
    bool isStillCurrent({bool checkAcquisition = true}) =>
        _isWatchdogEpochCurrent(
          sessionGen: sessionGen,
          lifecycleEpoch: lifecycleEpoch,
          expectedAcquisitionId: checkAcquisition
              ? expectedAcquisitionId
              : null,
        );

    if (!isStillCurrent()) {
      return;
    }

    // Only query SQLite when coordinator authority is missing/unavailable;
    // never reload SQLite redundantly when a ready snapshot is already published.
    if (_coordinator.state == PlaceRulesSyncState.idle ||
        _coordinator.state == PlaceRulesSyncState.unavailable) {
      try {
        await _coordinator.refresh();
      } catch (_) {
        if (isStillCurrent()) {
          _invalidateBinding();
          await _acquisition.pauseAcquisitionForNoActiveRules();
          if (isStillCurrent(checkAcquisition: false)) {
            _setStatus(
              LocationRuntimeStatus.unavailable,
              LocationPreflightOutcome.failure,
            );
          }
        }
        return;
      }
    }

    if (!isStillCurrent()) {
      return;
    }

    if (_coordinator.state == PlaceRulesSyncState.closed) {
      _invalidateBinding();
      await _acquisition.pauseAcquisitionForNoActiveRules();
      if (isStillCurrent(checkAcquisition: false)) {
        _setStatus(
          LocationRuntimeStatus.unavailable,
          LocationPreflightOutcome.failure,
        );
      }
      return;
    }

    if (_coordinator.state == PlaceRulesSyncState.busy) {
      // Do not process against busy authority; advance silence expiration on
      // the active binding if one exists.
      _expireActiveBindingSilence(sessionGen, lifecycleEpoch);
      return;
    }

    final snapshot = _coordinator.snapshot;
    if (snapshot == null || !_coordinator.isCurrent(snapshot)) {
      _setStatus(
        LocationRuntimeStatus.unavailable,
        LocationPreflightOutcome.failure,
      );
      return;
    }

    // Verified empty rules: stop unnecessary GPS acquisition while retaining
    // explicit user session intent and keeping the watchdog alive.
    if (snapshot.regions.isEmpty) {
      _lastSyncedSnapshot = snapshot;
      if (_acquisition.isMonitoring) {
        await _acquisition.pauseAcquisitionForNoActiveRules();
      } else {
        _invalidateBinding();
      }
      if (isStillCurrent(checkAcquisition: false)) {
        _setStatus(LocationRuntimeStatus.off, LocationPreflightOutcome.ready);
      }
      return;
    }

    // Active rules exist: if acquisition is not running yet (e.g. first enabled
    // rule added after starting with empty rules), activate non-promptingly.
    if (!_acquisition.isMonitoring) {
      await _acquisition.enableAfterRuleUpdate();
      if (!isStillCurrent(checkAcquisition: false)) {
        return;
      }
      if (_acquisition.isMonitoring &&
          _binding != null &&
          !_binding!.requiresNewAcquisitionPeriod) {
        _authorizationValid = true;
        _setStatus(
          LocationRuntimeStatus.monitoring,
          LocationPreflightOutcome.ready,
        );
      }
      return;
    }

    // Acquisition IS running: check clock continuity, reconcile only if
    // snapshot identity changed, and advance monotonic evidence expiration.
    final ctx = _activeTimingContext;
    final binding = _binding;
    if (ctx == null || binding == null) {
      return;
    }

    final now = _wallClock().toUtc();
    final elapsed = ctx.elapsedFor(_monotonicClock());
    if (_hasClockDiscontinuity(now: now, elapsed: elapsed, ctx: ctx)) {
      await _handleClockDiscontinuity(sessionGen, lifecycleEpoch);
      return;
    }
    _lastWall = now;
    _lastElapsed = elapsed;

    if (!identical(snapshot, _lastSyncedSnapshot)) {
      final sync = binding.synchronize(now: now, elapsed: elapsed);
      if (sync == GeofenceBindingSyncResult.ready) {
        _lastSyncedSnapshot = snapshot;
        _setStatus(
          LocationRuntimeStatus.monitoring,
          LocationPreflightOutcome.ready,
        );
      } else if (sync == GeofenceBindingSyncResult.invalidated) {
        await _handleBindingInvalidated(sessionGen, lifecycleEpoch);
        return;
      } else {
        _setStatus(LocationRuntimeStatus.unavailable, null);
      }
    } else {
      try {
        binding.expireEvidence(elapsed: elapsed);
      } catch (_) {
        await _handleBindingInvalidated(sessionGen, lifecycleEpoch);
        return;
      }
    }
    _updateSilenceHealth(elapsed);
  }

  void _expireActiveBindingSilence(int sessionGen, int lifecycleEpoch) {
    final ctx = _activeTimingContext;
    final binding = _binding;
    if (ctx == null ||
        binding == null ||
        binding.requiresNewAcquisitionPeriod) {
      return;
    }
    final now = _wallClock().toUtc();
    final elapsed = ctx.elapsedFor(_monotonicClock());
    if (_hasClockDiscontinuity(now: now, elapsed: elapsed, ctx: ctx)) {
      unawaited(_handleClockDiscontinuity(sessionGen, lifecycleEpoch));
      return;
    }
    _lastWall = now;
    _lastElapsed = elapsed;
    try {
      binding.expireEvidence(elapsed: elapsed);
    } catch (_) {
      unawaited(_handleBindingInvalidated(sessionGen, lifecycleEpoch));
      return;
    }
    _updateSilenceHealth(elapsed);
  }

  void _handleAcquisitionStarted(AcquisitionTimingContext context) {
    if (_disposed || !_explicitSession) {
      return;
    }
    _invalidateBinding();
    _activeTimingContext = context;
    _lastWall = context.startedAtUtc;
    _lastElapsed = Duration.zero;
    _bindingSessionStartedAtUtc = context.startedAtUtc;
    _maxAcceptedSourceTimestampUtc = null;
    _lastUsableObservationElapsed = null;
    _consecutiveUnusableObservations = 0;
    _skippedDuringAuthorizationCheck = false;

    final binding = GeofenceRuleBinding(
      coordinator: _coordinator,
      sessionStartedAt: context.startedAtUtc,
      policy: _policy,
    );
    final sync = binding.synchronize(
      now: context.startedAtUtc,
      elapsed: Duration.zero,
    );
    if (sync == GeofenceBindingSyncResult.ready) {
      _binding = binding;
      _lastSyncedSnapshot = _coordinator.snapshot;
      _setEvidenceHealth(LocationEvidenceHealth.awaitingFix);
    } else {
      binding.invalidateAcquisitionPeriod();
      _binding = binding;
      _lastSyncedSnapshot = null;
      _setEvidenceHealth(LocationEvidenceHealth.inactive);
    }
  }

  void _resetBindingForCurrentAcquisition() {
    final ctx = _activeTimingContext;
    if (ctx == null || _disposed || !_explicitSession) {
      return;
    }
    final now = _wallClock().toUtc();
    final elapsed = ctx.elapsedFor(_monotonicClock());
    if (elapsed.isNegative || now.isBefore(_lastWall)) {
      unawaited(_handleClockDiscontinuity(_sessionGeneration, _lifecycleEpoch));
      return;
    }
    // Preserve _maxAcceptedSourceTimestampUtc across conservative binding
    // resets within the same acquisition period so repeated/reordered source
    // timestamps (including previously accepted future-dated ones) are never
    // accepted again.
    _binding?.invalidateAcquisitionPeriod();
    _bindingSessionStartedAtUtc = now;
    final fresh = GeofenceRuleBinding(
      coordinator: _coordinator,
      sessionStartedAt: now,
      policy: _policy,
    );
    final sync = fresh.synchronize(now: now, elapsed: elapsed);
    _lastWall = now;
    _lastElapsed = elapsed;
    if (sync == GeofenceBindingSyncResult.ready) {
      _binding = fresh;
      _lastSyncedSnapshot = _coordinator.snapshot;
    } else {
      fresh.invalidateAcquisitionPeriod();
      _binding = fresh;
      _lastSyncedSnapshot = null;
    }
  }

  void _handleAcquisitionEnded() {
    _authorizationValid = false;
    _invalidateBinding();
    _resetEvidenceTracking();
  }

  void _handleAcquisitionStateChanged(
    LocationMonitoringState state,
    LocationPreflightOutcome? outcome,
  ) {
    if (_disposed) {
      return;
    }
    switch (state) {
      case LocationMonitoringState.off:
        if (!_explicitSession) {
          _cancelWatchdog();
          _setStatus(LocationRuntimeStatus.off, outcome);
        }
      case LocationMonitoringState.checking:
      case LocationMonitoringState.awaitingPermission:
      case LocationMonitoringState.starting:
        if (_explicitSession) {
          _setStatus(LocationRuntimeStatus.starting, outcome);
        }
      case LocationMonitoringState.monitoring:
        if (_explicitSession &&
            _binding != null &&
            !_binding!.requiresNewAcquisitionPeriod) {
          _authorizationValid = true;
          _setStatus(
            LocationRuntimeStatus.monitoring,
            LocationPreflightOutcome.ready,
          );
          _startWatchdog();
        }
      case LocationMonitoringState.suspended:
        _authorizationValid = false;
        _cancelWatchdog();
        if (_explicitSession) {
          _setStatus(LocationRuntimeStatus.suspended, outcome);
        }
      case LocationMonitoringState.stopping:
        _authorizationValid = false;
        _cancelWatchdog();
      case LocationMonitoringState.blocked:
        _authorizationValid = false;
        _cancelWatchdog();
        if (_explicitSession) {
          _setStatus(LocationRuntimeStatus.blocked, outcome);
        }
      case LocationMonitoringState.failure:
        _authorizationValid = false;
        _cancelWatchdog();
        if (_explicitSession) {
          _setStatus(
            LocationRuntimeStatus.failure,
            outcome ?? LocationPreflightOutcome.failure,
          );
        }
      case LocationMonitoringState.disposed:
        _authorizationValid = false;
        _cancelWatchdog();
    }
  }

  void _handleDetached() {
    _explicitSession = false;
    _sessionGeneration += 1;
    _lifecycleEpoch += 1;
    _resumePendingAfterWatchdog = false;
    _authorizationValid = false;
    _authorizationCheckInProgress = false;
    _skippedDuringAuthorizationCheck = false;
    _cancelWatchdog();
    _invalidateBinding();
    _resetEvidenceTracking();
    if (!_disposed) {
      _setStatus(LocationRuntimeStatus.off, null);
    }
  }

  void _handlePosition(Position position, Duration receivedAt) {
    final sessionGen = _sessionGeneration;
    final lifecycleEpoch = _lifecycleEpoch;
    final ctx = _activeTimingContext;
    final binding = _binding;
    if (_disposed ||
        !_explicitSession ||
        _acquisition.state != LocationMonitoringState.monitoring ||
        ctx == null ||
        binding == null) {
      return;
    }

    final now = _wallClock().toUtc();
    if (_hasClockDiscontinuity(now: now, elapsed: receivedAt, ctx: ctx)) {
      unawaited(_handleClockDiscontinuity(sessionGen, lifecycleEpoch));
      return;
    }
    _lastWall = now;
    _lastElapsed = receivedAt;

    // Suppress event acceptance while authorization is uncertain or unverified.
    if (!_authorizationValid || _authorizationCheckInProgress) {
      _skippedDuringAuthorizationCheck = true;
      try {
        binding.expireEvidence(elapsed: receivedAt);
      } catch (_) {
        unawaited(_handleBindingInvalidated(sessionGen, lifecycleEpoch));
        return;
      }
      _updateSilenceHealth(receivedAt);
      return;
    }

    // Reconcile verified changed coordinator snapshot synchronously without
    // triggering any SQLite reload.
    final currentSnapshot = _coordinator.snapshot;
    if (currentSnapshot != null &&
        _coordinator.isCurrent(currentSnapshot) &&
        !identical(currentSnapshot, _lastSyncedSnapshot)) {
      if (currentSnapshot.regions.isEmpty) {
        _lastSyncedSnapshot = currentSnapshot;
        unawaited(_acquisition.pauseAcquisitionForNoActiveRules());
        _setStatus(LocationRuntimeStatus.off, LocationPreflightOutcome.ready);
        return;
      }
      final sync = binding.synchronize(now: now, elapsed: receivedAt);
      if (sync == GeofenceBindingSyncResult.ready) {
        _lastSyncedSnapshot = currentSnapshot;
      } else if (sync == GeofenceBindingSyncResult.invalidated) {
        unawaited(_handleBindingInvalidated(sessionGen, lifecycleEpoch));
        return;
      }
    }

    final LocationObservation observation;
    try {
      observation = toLocationObservation(
        position,
        receivedAt: receivedAt,
        precision: AuthorizationPrecision.precise,
      );
    } catch (_) {
      unawaited(_handleBindingInvalidated(sessionGen, lifecycleEpoch));
      return;
    }

    // Enforce acquisition-scoped accepted source-timestamp watermark across
    // conservative binding resets (rejects repeated or reordered source
    // timestamps including previously accepted future-dated fixes).
    final timestampUtc = observation.timestamp.toUtc();
    if (_maxAcceptedSourceTimestampUtc != null &&
        !timestampUtc.isAfter(_maxAcceptedSourceTimestampUtc!)) {
      try {
        binding.expireEvidence(elapsed: receivedAt);
      } catch (_) {
        unawaited(_handleBindingInvalidated(sessionGen, lifecycleEpoch));
        return;
      }
      _consecutiveUnusableObservations += 1;
      _updateEvidenceHealthOnUnusableOrSilence(receivedAt);
      return;
    }

    final rejection = validateObservation(
      observation: observation,
      policy: _policy,
      sessionStartedAt: _bindingSessionStartedAtUtc ?? ctx.startedAtUtc,
      now: now,
    );
    if (rejection == null) {
      _maxAcceptedSourceTimestampUtc = timestampUtc;
      _lastUsableObservationElapsed = receivedAt;
      _consecutiveUnusableObservations = 0;
      _setEvidenceHealth(LocationEvidenceHealth.healthy);
    } else {
      _consecutiveUnusableObservations += 1;
      _updateEvidenceHealthOnUnusableOrSilence(receivedAt);
    }

    final batch = binding.processObservation(
      observation: observation,
      now: now,
    );
    if (batch == null) {
      if (binding.requiresNewAcquisitionPeriod) {
        unawaited(_handleBindingInvalidated(sessionGen, lifecycleEpoch));
      }
      return;
    }

    bool isBatchStillValid() =>
        !_disposed &&
        _explicitSession &&
        _sessionGeneration == sessionGen &&
        _lifecycleEpoch == lifecycleEpoch &&
        _authorizationValid &&
        !_authorizationCheckInProgress &&
        _acquisition.state == LocationMonitoringState.monitoring &&
        identical(_binding, binding) &&
        identical(_activeTimingContext, ctx) &&
        binding.isCurrentBatch(batch);

    if (!isBatchStillValid()) {
      return;
    }

    final rawEvents = List<GeofenceEvent>.unmodifiable(batch.events);
    eventConsumer?.call(rawEvents);

    if (batchConsumer != null && isBatchStillValid()) {
      batchConsumer!(rawEvents, isBatchStillValid);
    }
  }

  bool _canOpenAcquisitionNow() {
    if (_disposed ||
        !_explicitSession ||
        _acquisition.hasNativeOwnershipUncertainty ||
        !_acquisition.isLifecycleCurrentlyResumed) {
      return false;
    }
    if (_coordinator.state != PlaceRulesSyncState.ready) {
      return false;
    }
    final snapshot = _coordinator.snapshot;
    return snapshot != null &&
        _coordinator.isCurrent(snapshot) &&
        snapshot.regions.isNotEmpty;
  }

  bool _isWatchdogEpochCurrent({
    required int sessionGen,
    required int lifecycleEpoch,
    required int? expectedAcquisitionId,
  }) {
    if (_isSessionObsolete(sessionGen) ||
        _lifecycleEpoch != lifecycleEpoch ||
        !_acquisition.isLifecycleCurrentlyResumed) {
      return false;
    }
    if (expectedAcquisitionId != null &&
        _activeTimingContext?.acquisitionId != expectedAcquisitionId) {
      return false;
    }
    return true;
  }

  void _updateSilenceHealth(Duration elapsed) {
    if (!_acquisition.isMonitoring || _activeTimingContext == null) {
      return;
    }
    final referenceElapsed = _lastUsableObservationElapsed ?? Duration.zero;
    if (elapsed - referenceElapsed > _policy.maxObservationGap) {
      _setEvidenceHealth(LocationEvidenceHealth.degraded);
    }
  }

  void _updateEvidenceHealthOnUnusableOrSilence(Duration elapsed) {
    if (!_acquisition.isMonitoring || _activeTimingContext == null) {
      return;
    }
    final referenceElapsed = _lastUsableObservationElapsed ?? Duration.zero;
    if (_consecutiveUnusableObservations >= _policy.requiredConfirmations ||
        elapsed - referenceElapsed > _policy.maxObservationGap) {
      _setEvidenceHealth(LocationEvidenceHealth.degraded);
    }
  }

  void _resetEvidenceTracking() {
    _maxAcceptedSourceTimestampUtc = null;
    _bindingSessionStartedAtUtc = null;
    _lastUsableObservationElapsed = null;
    _consecutiveUnusableObservations = 0;
    _setEvidenceHealth(LocationEvidenceHealth.inactive);
  }

  void _setEvidenceHealth(LocationEvidenceHealth next) {
    if (_evidenceHealth == next) {
      return;
    }
    _evidenceHealth = next;
    if (!_disposed) {
      final listeners = List<VoidCallback>.of(_statusListeners);
      for (final listener in listeners) {
        listener();
      }
    }
  }

  bool _hasClockDiscontinuity({
    required DateTime now,
    required Duration elapsed,
    required AcquisitionTimingContext ctx,
  }) {
    if (elapsed.isNegative ||
        elapsed < _lastElapsed ||
        now.isBefore(ctx.startedAtUtc) ||
        now.isBefore(_lastWall)) {
      return true;
    }
    final wallDelta = now.difference(_lastWall);
    final monotonicDelta = elapsed - _lastElapsed;
    return (wallDelta - monotonicDelta).abs() > maxClockDriftTolerance;
  }

  Future<void> _handleClockDiscontinuity(
    int sessionGen,
    int lifecycleEpoch,
  ) async {
    if (_isSessionObsolete(sessionGen) || _lifecycleEpoch != lifecycleEpoch) {
      return;
    }
    _invalidateBinding();
    _resetEvidenceTracking();
    await _acquisition.failAcquisition();
    if (!_isSessionObsolete(sessionGen) && _lifecycleEpoch == lifecycleEpoch) {
      _setStatus(
        LocationRuntimeStatus.failure,
        LocationPreflightOutcome.failure,
      );
    }
  }

  Future<void> _handleBindingInvalidated(
    int sessionGen,
    int lifecycleEpoch,
  ) async {
    if (_isSessionObsolete(sessionGen) || _lifecycleEpoch != lifecycleEpoch) {
      return;
    }
    _invalidateBinding();
    _resetEvidenceTracking();
    await _acquisition.failAcquisition();
    if (!_isSessionObsolete(sessionGen) && _lifecycleEpoch == lifecycleEpoch) {
      _setStatus(
        LocationRuntimeStatus.failure,
        LocationPreflightOutcome.failure,
      );
    }
  }

  void _invalidateBinding() {
    _binding?.invalidateAcquisitionPeriod();
    _binding = null;
    _activeTimingContext = null;
    _lastSyncedSnapshot = null;
  }

  bool _isSessionObsolete(int sessionGen) =>
      _disposed || !_explicitSession || _sessionGeneration != sessionGen;

  void _applyOutcomeStatus(LocationPreflightOutcome outcome) {
    final nextStatus = switch (outcome) {
      LocationPreflightOutcome.interrupted => LocationRuntimeStatus.suspended,
      LocationPreflightOutcome.serviceDisabled ||
      LocationPreflightOutcome.permissionDenied ||
      LocationPreflightOutcome.permissionDeniedForever ||
      LocationPreflightOutcome.permissionUnavailable ||
      LocationPreflightOutcome.approximatePrecision ||
      LocationPreflightOutcome.unknownPrecision ||
      LocationPreflightOutcome.unsupportedPlatform ||
      LocationPreflightOutcome.permissionRequestBlocked =>
        LocationRuntimeStatus.blocked,
      _ => LocationRuntimeStatus.failure,
    };
    _setStatus(nextStatus, outcome);
  }

  void _setStatus(
    LocationRuntimeStatus next,
    LocationPreflightOutcome? outcome,
  ) {
    final changed = _status != next || _lastPreflightOutcome != outcome;
    _status = next;
    _lastPreflightOutcome = outcome;
    if (changed && !_disposed) {
      final listeners = List<VoidCallback>.of(_statusListeners);
      for (final listener in listeners) {
        listener();
      }
    }
  }
}
