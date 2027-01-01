import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:geolocator/geolocator.dart';

import 'location_monitoring_gateway.dart';
import 'location_monitoring_preflight.dart';

enum LocationMonitoringState {
  off,
  checking,
  awaitingPermission,
  starting,
  monitoring,
  suspended,
  stopping,
  blocked,
  failure,
  disposed,
}

/// Immutable timing context established at the exact activation boundary of
/// one uninterrupted acquisition period.
final class AcquisitionTimingContext {
  const AcquisitionTimingContext({
    required this.acquisitionId,
    required this.monotonicOrigin,
    required this.startedAtUtc,
  });

  /// Strictly increasing in-memory identifier for this acquisition period.
  final int acquisitionId;

  /// Absolute monotonic clock reading captured when this acquisition started.
  final Duration monotonicOrigin;

  /// UTC wall-clock instant captured when this acquisition started.
  final DateTime startedAtUtc;

  /// Computes acquisition-relative monotonic elapsed time from an absolute
  /// monotonic reading on the same clock.
  Duration elapsedFor(Duration currentMonotonic) =>
      currentMonotonic - monotonicOrigin;
}

typedef LocationPositionListener = void Function(
  Position position,
  Duration receivedAt,
);

typedef AcquisitionStartedCallback = void Function(
  AcquisitionTimingContext context,
);

typedef AcquisitionStateCallback = void Function(
  LocationMonitoringState state,
  LocationPreflightOutcome? outcome,
);

final Stopwatch _acquisitionFallbackMonotonic = Stopwatch()..start();

Duration _defaultMonotonicClock() => _acquisitionFallbackMonotonic.elapsed;

DateTime _defaultWallClock() => DateTime.now().toUtc();

/// Owns at most one active Android foreground position subscription and its
/// per-acquisition monotonic timing origin.
///
/// Lifecycle input is delivered explicitly via [didChangeAppLifecycleState]
/// (or optionally via [attachLifecycleObserver]) so higher-level runtime
/// orchestration maintains a single authoritative lifecycle path without
/// duplicate observers.
final class LocationMonitoringAcquisition {
  LocationMonitoringAcquisition({
    required LocationMonitoringGateway gateway,
    LocationMonitoringPreflight? preflight,
    this.interval = const Duration(seconds: 5),
    bool Function()? isLifecycleResumed,
    this.onPosition,
    Duration Function()? monotonicClock,
    DateTime Function()? wallClock,
    bool observeWidgetsBinding = false,
    this._autoResumeOnLifecycleResumed = true,
    this._canOpenAcquisition,
  }) : _gateway = gateway,
       _preflight = preflight ?? LocationMonitoringPreflight(gateway: gateway),
       _explicitLifecycleResumed = isLifecycleResumed,
       _monotonicClock = monotonicClock ?? _defaultMonotonicClock,
       _wallClock = wallClock ?? _defaultWallClock {
    if (observeWidgetsBinding) {
      attachLifecycleObserver();
    }
  }

  final LocationMonitoringGateway _gateway;
  final LocationMonitoringPreflight _preflight;
  final Duration interval;
  final bool Function()? _explicitLifecycleResumed;
  final LocationPositionListener? onPosition;
  final bool _autoResumeOnLifecycleResumed;
  bool Function()? _canOpenAcquisition;
  Duration Function() _monotonicClock;
  DateTime Function() _wallClock;

  _AcquisitionLifecycleObserver? _lifecycleObserver;
  AppLifecycleState? _observedLifecycleState;

  LocationMonitoringState _state = LocationMonitoringState.off;
  LocationPreflightOutcome? _lastOutcome;
  bool _explicitIntent = false;
  bool _disposed = false;
  bool _nativeOwnershipUncertain = false;
  bool _startInProgress = false;
  bool _resumeInProgress = false;
  int _generation = 0;
  int _acquisitionGeneration = 0;
  AcquisitionTimingContext? _activeTimingContext;
  StreamSubscription<Position>? _subscription;
  final List<StreamSubscription<Position>> _pendingCancels =
      <StreamSubscription<Position>>[];
  Future<void>? _cancelTail;
  Future<LocationPreflightOutcome>? _explicitOperation;
  bool _cancellationInProgress = false;

  LocationPositionListener? _positionListener;
  AcquisitionStartedCallback? _onAcquisitionStarted;
  VoidCallback? _onAcquisitionEnded;
  AcquisitionStateCallback? _onStateChanged;
  VoidCallback? _onDetached;

  LocationMonitoringState get state => _state;
  LocationPreflightOutcome? get lastOutcome => _lastOutcome;
  bool get hasExplicitIntent => _explicitIntent;
  bool get isMonitoring => _state == LocationMonitoringState.monitoring;
  bool get isStartInProgress => _startInProgress;
  bool get isCancellationInProgress => _cancellationInProgress;
  bool get hasNativeOwnershipUncertainty => _nativeOwnershipUncertain;
  bool get isLifecycleCurrentlyResumed => _safeLifecycleResumed();
  AcquisitionTimingContext? get activeTimingContext => _activeTimingContext;

  void setAcquisitionActivationGate(bool Function()? gate) {
    _canOpenAcquisition = gate;
  }

  void setPositionListener(LocationPositionListener? listener) {
    _positionListener = listener;
  }

  void setMonotonicClock(Duration Function() clock) {
    _monotonicClock = clock;
  }

  void setWallClock(DateTime Function() clock) {
    _wallClock = clock;
  }

  void setLifecycleCallbacks({
    AcquisitionStartedCallback? onAcquisitionStarted,
    VoidCallback? onAcquisitionEnded,
    AcquisitionStateCallback? onStateChanged,
    VoidCallback? onDetached,
  }) {
    _onAcquisitionStarted = onAcquisitionStarted;
    _onAcquisitionEnded = onAcquisitionEnded;
    _onStateChanged = onStateChanged;
    _onDetached = onDetached;
  }

  /// Conservative default: unknown (`null`) lifecycle state is treated as
  /// ineligible until [AppLifecycleState.resumed] is explicitly established.
  bool _defaultIsLifecycleResumed() {
    if (_observedLifecycleState != null) {
      return _observedLifecycleState == AppLifecycleState.resumed;
    }
    try {
      return WidgetsBinding.instance.lifecycleState ==
          AppLifecycleState.resumed;
    } catch (_) {
      return false;
    }
  }

  void attachLifecycleObserver() {
    if (_disposed || _lifecycleObserver != null) {
      return;
    }
    try {
      final observer = _AcquisitionLifecycleObserver(
        didChangeAppLifecycleState,
      );
      WidgetsBinding.instance.addObserver(observer);
      _lifecycleObserver = observer;
    } catch (_) {
      // No Flutter binding available.
    }
  }

  Future<void> detachLifecycleObserver() async {
    final observer = _lifecycleObserver;
    if (observer == null) {
      return;
    }
    _lifecycleObserver = null;
    try {
      WidgetsBinding.instance.removeObserver(observer);
    } catch (_) {}
  }

  Future<void> resumeAfterSuspension() => _resume();

  /// Records explicit user session authorization when monitoring starts with
  /// verified empty rules (so no GPS subscription is started yet, while a
  /// later enabled rule can activate non-prompting acquisition).
  void markExplicitSessionActive() {
    if (_disposed || _nativeOwnershipUncertain) {
      return;
    }
    _explicitIntent = true;
  }

  /// Attempts a non-prompting start within an already-active explicit user
  /// session (for example when the first enabled place rule becomes available).
  ///
  /// Never creates explicit user monitoring authorization if the session is
  /// stopped, detached, or disposed.
  Future<void> enableAfterRuleUpdate() async {
    if (_disposed ||
        !_explicitIntent ||
        _nativeOwnershipUncertain ||
        isMonitoring) {
      return;
    }
    await _resume();
  }

  /// Stops the active GPS subscription and invalidates the current acquisition
  /// period while preserving explicit user session intent (e.g., when no
  /// enabled place rules remain).
  Future<void> pauseAcquisitionForNoActiveRules() async {
    if (_disposed) {
      return;
    }
    _generation += 1;
    _invalidateAcquisition();
    await _cancelOwnedSubscription();
    if (_disposed) {
      return;
    }
    if (_nativeOwnershipUncertain) {
      _setState(
        LocationMonitoringState.failure,
        LocationPreflightOutcome.failure,
      );
    } else {
      _setState(LocationMonitoringState.off, null);
    }
  }

  /// Fails closed from an external runtime error (such as clock discontinuity
  /// or malformed position) by closing the acquisition gate and cancelling the
  /// subscription while preserving explicit user session intent so the user can
  /// explicitly stop or retry.
  Future<void> failAcquisition() async {
    if (_disposed) {
      return;
    }
    _generation += 1;
    _invalidateAcquisition();
    await _cancelOwnedSubscription();
    if (!_disposed) {
      _setState(
        LocationMonitoringState.failure,
        LocationPreflightOutcome.failure,
      );
    }
  }

  /// Suspends the active acquisition due to blocked runtime authorization
  /// (e.g., service disabled or permission revoked during watchdog verification)
  /// without silently dropping explicit user session intent.
  Future<void> blockAcquisition(LocationPreflightOutcome outcome) async {
    if (_disposed) {
      return;
    }
    _generation += 1;
    _invalidateAcquisition();
    await _cancelOwnedSubscription();
    if (_disposed) {
      return;
    }
    if (_nativeOwnershipUncertain) {
      _setState(
        LocationMonitoringState.failure,
        LocationPreflightOutcome.failure,
      );
    } else {
      _setState(LocationMonitoringState.blocked, outcome);
    }
  }

  /// Explicit user-initiated start.
  ///
  /// Rejects duplicate concurrent starts with [LocationPreflightOutcome.busy]
  /// and returns [LocationPreflightOutcome.ready] without invalidating an
  /// already-healthy running subscription.
  Future<LocationPreflightOutcome> start() async {
    if (_disposed) {
      return LocationPreflightOutcome.failure;
    }
    if (_nativeOwnershipUncertain) {
      _setState(
        LocationMonitoringState.failure,
        LocationPreflightOutcome.failure,
      );
      return LocationPreflightOutcome.failure;
    }
    if (_startInProgress) {
      return LocationPreflightOutcome.busy;
    }
    if (_explicitIntent &&
        _state == LocationMonitoringState.monitoring &&
        _subscription != null &&
        !_cancellationInProgress) {
      return LocationPreflightOutcome.ready;
    }

    _startInProgress = true;
    _explicitIntent = true;
    _generation += 1;
    final generation = _generation;

    try {
      // Wait for any in-flight cancellation before checking or starting.
      if (_cancellationInProgress && _cancelTail != null) {
        await _cancelTail;
      }
      if (_disposed || !_explicitIntent || _generation != generation) {
        return LocationPreflightOutcome.interrupted;
      }
      if (_nativeOwnershipUncertain) {
        _setState(
          LocationMonitoringState.failure,
          LocationPreflightOutcome.failure,
        );
        return LocationPreflightOutcome.failure;
      }

      if (!_safeLifecycleResumed()) {
        _invalidateAcquisition();
        _setState(
          LocationMonitoringState.suspended,
          LocationPreflightOutcome.interrupted,
        );
        return LocationPreflightOutcome.interrupted;
      }

      _setState(LocationMonitoringState.checking, null);
      final operation = _preflight.requestForExplicitStart(
        canContinue: () =>
            !_disposed &&
            _explicitIntent &&
            _generation == generation &&
            _safeLifecycleResumed(),
      );
      _explicitOperation = operation;
      final outcome = await operation;
      if (identical(_explicitOperation, operation)) {
        _explicitOperation = null;
      }

      if (_disposed || !_explicitIntent || _generation != generation) {
        return LocationPreflightOutcome.interrupted;
      }
      if (!_safeLifecycleResumed()) {
        _setState(
          LocationMonitoringState.suspended,
          LocationPreflightOutcome.interrupted,
        );
        return LocationPreflightOutcome.interrupted;
      }

      if (outcome == LocationPreflightOutcome.ready) {
        if (!_isActivationAllowed()) {
          _invalidateAcquisition();
          _setState(LocationMonitoringState.off, null);
          return LocationPreflightOutcome.interrupted;
        }
        await _startAcquisition(generation);
        if (_disposed || !_explicitIntent || _generation != generation) {
          return LocationPreflightOutcome.interrupted;
        }
        return _state == LocationMonitoringState.monitoring
            ? LocationPreflightOutcome.ready
            : LocationPreflightOutcome.failure;
      }

      _applyNonReadyOutcome(outcome);
      return outcome;
    } finally {
      _startInProgress = false;
    }
  }

  /// Explicit user stop: revokes user intent synchronously, closes the event
  /// gate immediately, and awaits serialized subscription cancellation.
  Future<void> stop() async {
    if (_disposed) {
      return;
    }
    _explicitIntent = false;
    _generation += 1;
    _invalidateAcquisition();
    _setState(LocationMonitoringState.stopping, null);
    await _cancelOwnedSubscription();
    if (_disposed) {
      return;
    }
    if (_nativeOwnershipUncertain) {
      _setState(
        LocationMonitoringState.failure,
        LocationPreflightOutcome.failure,
      );
    } else {
      _setState(LocationMonitoringState.off, null);
    }
  }

  /// Idempotent terminal teardown.
  Future<void> dispose() async {
    if (_disposed) {
      if (_cancelTail != null) {
        await _cancelTail;
      }
      return;
    }
    _explicitIntent = false;
    _disposed = true;
    _generation += 1;
    _invalidateAcquisition();
    _state = LocationMonitoringState.disposed;
    _lastOutcome = null;
    await detachLifecycleObserver();
    await _cancelOwnedSubscription();
  }

  /// Authoritative lifecycle transition handler.
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_disposed) {
      return;
    }
    _observedLifecycleState = state;
    switch (state) {
      case AppLifecycleState.resumed:
        if (_autoResumeOnLifecycleResumed &&
            _explicitIntent &&
            !_nativeOwnershipUncertain) {
          unawaited(_resume());
        }
      case AppLifecycleState.inactive:
      case AppLifecycleState.hidden:
      case AppLifecycleState.paused:
        if (_explicitIntent) {
          unawaited(_suspend());
        }
      case AppLifecycleState.detached:
        unawaited(_stopFromDetached());
    }
  }

  Future<void> _resume() async {
    if (_disposed ||
        !_explicitIntent ||
        _nativeOwnershipUncertain ||
        _resumeInProgress) {
      return;
    }
    if (!_safeLifecycleResumed()) {
      return;
    }

    _resumeInProgress = true;
    try {
      // Wait for any outstanding explicit permission Future to settle first.
      final pendingExplicit = _explicitOperation;
      if (pendingExplicit != null) {
        await pendingExplicit;
      }
      // Wait for any in-flight subscription cancellation to complete.
      if (_cancellationInProgress && _cancelTail != null) {
        await _cancelTail;
      }
      if (_disposed ||
          !_explicitIntent ||
          !_safeLifecycleResumed() ||
          _nativeOwnershipUncertain ||
          _state == LocationMonitoringState.monitoring ||
          !_isActivationAllowed()) {
        return;
      }

      final generation = _generation;
      _setState(LocationMonitoringState.checking, null);
      final outcome = await _preflight.check(
        canContinue: () =>
            !_disposed &&
            _explicitIntent &&
            _generation == generation &&
            _safeLifecycleResumed() &&
            _isActivationAllowed(),
      );
      if (_disposed ||
          !_explicitIntent ||
          _generation != generation ||
          !_safeLifecycleResumed() ||
          _nativeOwnershipUncertain ||
          !_isActivationAllowed()) {
        return;
      }
      if (outcome == LocationPreflightOutcome.ready) {
        await _startAcquisition(generation);
      } else if (outcome != LocationPreflightOutcome.busy) {
        _invalidateAcquisition();
        _applyNonReadyOutcome(outcome);
      }
    } finally {
      _resumeInProgress = false;
    }
  }

  Future<void> _suspend() async {
    if (_disposed || !_explicitIntent) {
      return;
    }
    _generation += 1;
    _invalidateAcquisition();
    _setState(
      LocationMonitoringState.suspended,
      LocationPreflightOutcome.interrupted,
    );
    await _cancelOwnedSubscription();
  }

  Future<void> _stopFromDetached() async {
    final hadIntentOrActive =
        _explicitIntent || _state != LocationMonitoringState.off;
    _explicitIntent = false;
    _generation += 1;
    _invalidateAcquisition();
    _onDetached?.call();
    if (hadIntentOrActive) {
      _setState(LocationMonitoringState.stopping, null);
    }
    await _cancelOwnedSubscription();
    if (!_disposed && hadIntentOrActive) {
      _setState(
        _nativeOwnershipUncertain
            ? LocationMonitoringState.failure
            : LocationMonitoringState.off,
        _nativeOwnershipUncertain ? LocationPreflightOutcome.failure : null,
      );
    }
  }

  Future<void> _startAcquisition(int generation) async {
    if (_cancellationInProgress && _cancelTail != null) {
      await _cancelTail;
    }
    if (_disposed ||
        !_explicitIntent ||
        _generation != generation ||
        !_safeLifecycleResumed() ||
        !_isActivationAllowed() ||
        _subscription != null ||
        _cancellationInProgress ||
        _nativeOwnershipUncertain) {
      return;
    }

    _setState(LocationMonitoringState.starting, null);
    if (!_isActivationAllowed()) {
      return;
    }
    Stream<Position> stream;
    try {
      stream = _gateway.watchPositions(interval: interval);
    } catch (_) {
      _invalidateAcquisition();
      _setState(
        LocationMonitoringState.failure,
        LocationPreflightOutcome.failure,
      );
      return;
    }

    if (_disposed ||
        !_explicitIntent ||
        _generation != generation ||
        !_safeLifecycleResumed()) {
      return;
    }

    // Establish one immutable acquisition-relative timing context at the exact
    // eligible activation boundary BEFORE subscribing so both acquisition
    // callbacks and runtime binding share one consistent timeline.
    final acquisition = ++_acquisitionGeneration;
    final timingContext = AcquisitionTimingContext(
      acquisitionId: acquisition,
      monotonicOrigin: _monotonicClock(),
      startedAtUtc: _wallClock().toUtc(),
    );
    _activeTimingContext = timingContext;

    // Notify runtime to initialize & synchronize a fresh binding at elapsed=0
    // before any synchronous stream emission can occur.
    _onAcquisitionStarted?.call(timingContext);

    if (_disposed ||
        !_explicitIntent ||
        _generation != generation ||
        _acquisitionGeneration != acquisition ||
        !_safeLifecycleResumed()) {
      return;
    }

    StreamSubscription<Position>? subscription;
    var streamTerminalDuringStartup = false;
    try {
      subscription = stream.listen(
        (position) {
          // Capture monotonic receipt immediately at callback ingress using
          // this acquisition's exact origin.
          final receivedAt = timingContext.elapsedFor(_monotonicClock());
          if (_disposed ||
              !_explicitIntent ||
              _generation != generation ||
              _acquisitionGeneration != acquisition ||
              !_safeLifecycleResumed()) {
            return;
          }
          (_positionListener ?? onPosition)?.call(position, receivedAt);
        },
        onError: (_) {
          streamTerminalDuringStartup = true;
          if (_acquisitionGeneration == acquisition &&
              !_disposed &&
              _explicitIntent) {
            _invalidateAcquisition();
            _setState(
              LocationMonitoringState.failure,
              LocationPreflightOutcome.failure,
            );
            unawaited(_cancelOwnedSubscription());
          }
        },
        onDone: () {
          streamTerminalDuringStartup = true;
          if (_acquisitionGeneration == acquisition &&
              !_disposed &&
              _explicitIntent) {
            _invalidateAcquisition();
            _setState(
              LocationMonitoringState.failure,
              LocationPreflightOutcome.failure,
            );
            unawaited(_cancelOwnedSubscription());
          }
        },
      );
    } catch (_) {
      _invalidateAcquisition();
      _setState(
        LocationMonitoringState.failure,
        LocationPreflightOutcome.failure,
      );
      return;
    }

    _subscription = subscription;
    if (streamTerminalDuringStartup) {
      _invalidateAcquisition();
      await _cancelOwnedSubscription();
      if (!_disposed) {
        _setState(
          LocationMonitoringState.failure,
          LocationPreflightOutcome.failure,
        );
      }
      return;
    }
    if (_disposed ||
        !_explicitIntent ||
        _generation != generation ||
        _acquisitionGeneration != acquisition ||
        !_safeLifecycleResumed() ||
        !_isActivationAllowed()) {
      _invalidateAcquisition();
      await _cancelOwnedSubscription();
      return;
    }
    _setState(
      LocationMonitoringState.monitoring,
      LocationPreflightOutcome.ready,
    );
  }

  void _applyNonReadyOutcome(LocationPreflightOutcome outcome) {
    if (outcome == LocationPreflightOutcome.permissionDenied ||
        outcome == LocationPreflightOutcome.permissionDeniedForever ||
        outcome == LocationPreflightOutcome.permissionUnavailable ||
        outcome == LocationPreflightOutcome.approximatePrecision ||
        outcome == LocationPreflightOutcome.unknownPrecision ||
        outcome == LocationPreflightOutcome.serviceDisabled ||
        outcome == LocationPreflightOutcome.unsupportedPlatform ||
        outcome == LocationPreflightOutcome.permissionRequestBlocked) {
      _setState(LocationMonitoringState.blocked, outcome);
    } else if (outcome == LocationPreflightOutcome.interrupted) {
      _setState(LocationMonitoringState.suspended, outcome);
    } else {
      _setState(LocationMonitoringState.failure, outcome);
    }
  }

  void _invalidateAcquisition() {
    _acquisitionGeneration += 1;
    final hadContext = _activeTimingContext != null;
    _activeTimingContext = null;
    if (hadContext) {
      _onAcquisitionEnded?.call();
    }
  }

  Future<void> _cancelOwnedSubscription() {
    final activeSub = _subscription;
    if (activeSub != null) {
      _subscription = null;
      _pendingCancels.add(activeSub);
    }
    if (_cancellationInProgress && _cancelTail != null) {
      return _cancelTail!;
    }
    if (_pendingCancels.isEmpty) {
      return _cancelTail ?? Future<void>.value();
    }
    _cancellationInProgress = true;
    final previous = _cancelTail;

    Future<void> drainCancels() async {
      while (_pendingCancels.isNotEmpty) {
        final nextSub = _pendingCancels.removeAt(0);
        try {
          await nextSub.cancel();
        } catch (_) {
          _nativeOwnershipUncertain = true;
          if (!_disposed) {
            _setState(
              LocationMonitoringState.failure,
              LocationPreflightOutcome.failure,
            );
          }
        }
      }
    }

    final next =
        (previous == null
                ? drainCancels()
                : previous.then((_) => drainCancels()))
            .whenComplete(() {
              _cancellationInProgress = false;
              if (_pendingCancels.isNotEmpty) {
                unawaited(_cancelOwnedSubscription());
              }
            });
    _cancelTail = next;
    return next;
  }

  bool _isActivationAllowed() {
    final gate = _canOpenAcquisition;
    if (gate == null) {
      return true;
    }
    try {
      return gate();
    } catch (_) {
      return false;
    }
  }

  void _setState(
    LocationMonitoringState next,
    LocationPreflightOutcome? outcome,
  ) {
    final changed = _state != next || _lastOutcome != outcome;
    _state = next;
    _lastOutcome = outcome;
    if (changed && !_disposed) {
      _onStateChanged?.call(next, outcome);
    }
  }

  bool _safeLifecycleResumed() {
    try {
      final resumed = _explicitLifecycleResumed != null
          ? _explicitLifecycleResumed()
          : _defaultIsLifecycleResumed();
      return resumed && !_disposed;
    } catch (_) {
      return false;
    }
  }
}

final class _AcquisitionLifecycleObserver with WidgetsBindingObserver {
  _AcquisitionLifecycleObserver(this._onChange);

  final void Function(AppLifecycleState state) _onChange;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _onChange(state);
  }
}
