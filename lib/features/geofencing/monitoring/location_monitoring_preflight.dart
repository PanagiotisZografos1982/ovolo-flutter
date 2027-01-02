import 'package:flutter/foundation.dart';
import 'package:geolocator/geolocator.dart';

import '../domain/location_observation.dart';
import 'location_monitoring_gateway.dart';
import 'location_observation_adapter.dart';

/// Deterministic outcome of a [LocationMonitoringPreflight] check or explicit
/// foreground permission request.
enum LocationPreflightOutcome {
  /// Location services are enabled, foreground permission is granted,
  /// authorization precision is precise, and the caller remained eligible
  /// through the final check. Does not start acquisition or guarantee that
  /// authorization will remain valid afterward.
  ready,

  /// Current runtime platform is unsupported (Android-only; web and non-Android
  /// platforms are rejected).
  unsupportedPlatform,

  /// Caller eligibility became `false` before or across an awaited operation.
  interrupted,

  /// Another preflight operation is already running on this instance.
  busy,

  /// Device location services are disabled.
  serviceDisabled,

  /// Foreground location permission is denied.
  permissionDenied,

  /// Foreground location permission is permanently denied.
  permissionDeniedForever,

  /// Foreground location permission status could not be determined.
  permissionUnavailable,

  /// Only approximate (reduced) location accuracy is authorized.
  approximatePrecision,

  /// Location accuracy authorization status is unknown.
  unknownPrecision,

  /// Prompting for permission is blocked because no shared permission-request
  /// lease provider is configured or the lease is currently held elsewhere.
  permissionRequestBlocked,

  /// An unexpected platform, gateway, or callback error prevented verification.
  failure,
}

/// Synchronous, non-throwing callback that releases an acquired permission
/// request lease.
typedef PermissionRequestRelease = void Function();

/// Synchronously attempts to acquire exclusive permission-request ownership,
/// returning a [PermissionRequestRelease] callback on success or `null` when
/// another coordinated request currently owns the lease.
typedef TryAcquirePermissionRequest = PermissionRequestRelease? Function();

/// Permission and authorization preflight service for Android foreground
/// geofencing monitoring.
///
/// Performs non-prompting service, permission, and precision verification via
/// [check], and provides a separate explicit-user-intent permission prompt path
/// via [requestForExplicitStart]. Never opens system settings, never starts a
/// position stream, never observes app lifecycle directly, and never stores
/// monitoring consent.
///
/// Platform gating defaults to `!kIsWeb && defaultTargetPlatform ==
/// TargetPlatform.android`, which is a runtime platform check rather than a
/// native hardware capability probe.
///
/// Limitations:
/// - The optional [TryAcquirePermissionRequest] callback is only a seam for a
///   future shared A5/A6 permission-request coordinator; concurrent A5/A6
///   requests are not coordinated until both paths share one application-owned
///   lease owner.
/// - If an underlying native `requestPermission()` Future never settles, both
///   the acquired lease and this instance's [isBusy] guard remain held until
///   it settles (no unsafe timeout-based unlocking).
/// - Exceptions thrown by injected platform, eligibility, or lease callbacks
///   fail closed with [LocationPreflightOutcome.failure] while ensuring
///   [isBusy] is cleared; if a release callback unexpectedly throws despite its
///   non-throwing contract, this service fails closed without claiming external
///   lease ownership was restored.
final class LocationMonitoringPreflight {
  /// Creates a preflight service with no construction side effects.
  LocationMonitoringPreflight({
    required this._gateway,
    bool Function()? isAndroidSupported,
    this._tryAcquirePermissionRequest,
  }) : _isAndroidSupported = isAndroidSupported ?? _defaultIsAndroidSupported;

  final LocationMonitoringGateway _gateway;
  final bool Function() _isAndroidSupported;
  final TryAcquirePermissionRequest? _tryAcquirePermissionRequest;

  bool _isBusy = false;

  /// Whether a preflight operation is currently active on this instance.
  bool get isBusy => _isBusy;

  static bool _defaultIsAndroidSupported() =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Performs strictly non-prompting service, permission, and precision
  /// checks in order without requesting permissions or acquiring a lease.
  Future<LocationPreflightOutcome> check({
    required bool Function() canContinue,
  }) => _runExclusive(() async {
    final platformOutcome = _checkPlatformAndInitialEligibility(canContinue);
    if (platformOutcome != null) {
      return platformOutcome;
    }
    return _runNonPromptingChecks(canContinue: canContinue);
  });

  /// Verifies authorization for an explicit user-initiated start, requesting
  /// foreground location permission at most once if currently denied and a
  /// shared permission-request lease is acquired.
  ///
  /// Must be called only from an explicit user action, never automatically on
  /// lifecycle resume.
  Future<LocationPreflightOutcome> requestForExplicitStart({
    required bool Function() canContinue,
  }) => _runExclusive(() async {
    final platformOutcome = _checkPlatformAndInitialEligibility(canContinue);
    if (platformOutcome != null) {
      return platformOutcome;
    }

    final serviceOutcome = await _checkServiceEnabled(canContinue: canContinue);
    if (serviceOutcome != null) {
      return serviceOutcome;
    }

    final (initialPermission, permissionOutcome) = await _checkPermission(
      canContinue: canContinue,
    );
    if (permissionOutcome != null) {
      return permissionOutcome;
    }

    switch (initialPermission!) {
      case LocationPermission.whileInUse:
      case LocationPermission.always:
        return _checkPrecision(canContinue: canContinue);
      case LocationPermission.deniedForever:
        return LocationPreflightOutcome.permissionDeniedForever;
      case LocationPermission.unableToDetermine:
        return LocationPreflightOutcome.permissionUnavailable;
      case LocationPermission.denied:
        break;
    }

    final leaseFactory = _tryAcquirePermissionRequest;
    if (leaseFactory == null) {
      return LocationPreflightOutcome.permissionRequestBlocked;
    }

    final PermissionRequestRelease? release;
    try {
      release = leaseFactory();
    } catch (_) {
      return LocationPreflightOutcome.failure;
    }
    if (release == null) {
      return LocationPreflightOutcome.permissionRequestBlocked;
    }

    final activeRelease = release;
    var released = false;
    bool releaseLeaseSafely() {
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

    // Recheck eligibility immediately before invoking the native prompt.
    final eligibleBeforePrompt = _safeCanContinue(canContinue);
    if (eligibleBeforePrompt != true) {
      final releaseOk = releaseLeaseSafely();
      if (!releaseOk) {
        return LocationPreflightOutcome.failure;
      }
      return eligibleBeforePrompt == false
          ? LocationPreflightOutcome.interrupted
          : LocationPreflightOutcome.failure;
    }

    // Hold the lease across the entire requestPermission Future and release
    // exactly once after it settles.
    LocationPermission? requestedPermission;
    var releaseOk = true;
    try {
      requestedPermission = await _gateway.requestPermission();
    } catch (_) {
      requestedPermission = null;
    } finally {
      releaseOk = releaseLeaseSafely();
    }

    if (!releaseOk) {
      return LocationPreflightOutcome.failure;
    }

    final eligibleAfterPrompt = _safeCanContinue(canContinue);
    if (eligibleAfterPrompt == false) {
      return LocationPreflightOutcome.interrupted;
    }
    if (eligibleAfterPrompt == null || requestedPermission == null) {
      return LocationPreflightOutcome.failure;
    }

    switch (requestedPermission) {
      case LocationPermission.denied:
        return LocationPreflightOutcome.permissionDenied;
      case LocationPermission.deniedForever:
        return LocationPreflightOutcome.permissionDeniedForever;
      case LocationPermission.unableToDetermine:
        return LocationPreflightOutcome.permissionUnavailable;
      case LocationPermission.whileInUse:
      case LocationPermission.always:
        // Do not immediately return ready: perform a fresh non-prompting
        // service, permission, and precision verification sequence.
        return _runNonPromptingChecks(canContinue: canContinue);
    }
  });

  Future<LocationPreflightOutcome> _runExclusive(
    Future<LocationPreflightOutcome> Function() operation,
  ) async {
    if (_isBusy) {
      return LocationPreflightOutcome.busy;
    }
    _isBusy = true;
    try {
      return await operation();
    } catch (_) {
      return LocationPreflightOutcome.failure;
    } finally {
      _isBusy = false;
    }
  }

  LocationPreflightOutcome? _checkPlatformAndInitialEligibility(
    bool Function() canContinue,
  ) {
    final bool supported;
    try {
      supported = _isAndroidSupported();
    } catch (_) {
      return LocationPreflightOutcome.failure;
    }
    if (!supported) {
      return LocationPreflightOutcome.unsupportedPlatform;
    }

    final eligible = _safeCanContinue(canContinue);
    if (eligible == false) {
      return LocationPreflightOutcome.interrupted;
    }
    if (eligible == null) {
      return LocationPreflightOutcome.failure;
    }
    return null;
  }

  Future<LocationPreflightOutcome> _runNonPromptingChecks({
    required bool Function() canContinue,
  }) async {
    final serviceOutcome = await _checkServiceEnabled(canContinue: canContinue);
    if (serviceOutcome != null) {
      return serviceOutcome;
    }

    final (permission, permissionOutcome) = await _checkPermission(
      canContinue: canContinue,
    );
    if (permissionOutcome != null) {
      return permissionOutcome;
    }

    switch (permission!) {
      case LocationPermission.denied:
        return LocationPreflightOutcome.permissionDenied;
      case LocationPermission.deniedForever:
        return LocationPreflightOutcome.permissionDeniedForever;
      case LocationPermission.unableToDetermine:
        return LocationPreflightOutcome.permissionUnavailable;
      case LocationPermission.whileInUse:
      case LocationPermission.always:
        return _checkPrecision(canContinue: canContinue);
    }
  }

  Future<LocationPreflightOutcome?> _checkServiceEnabled({
    required bool Function() canContinue,
  }) async {
    bool? serviceEnabled;
    try {
      serviceEnabled = await _gateway.isLocationServiceEnabled();
    } catch (_) {
      serviceEnabled = null;
    }

    final eligible = _safeCanContinue(canContinue);
    if (eligible == false) {
      return LocationPreflightOutcome.interrupted;
    }
    if (eligible == null || serviceEnabled == null) {
      return LocationPreflightOutcome.failure;
    }
    if (!serviceEnabled) {
      return LocationPreflightOutcome.serviceDisabled;
    }
    return null;
  }

  Future<(LocationPermission?, LocationPreflightOutcome?)> _checkPermission({
    required bool Function() canContinue,
  }) async {
    LocationPermission? permission;
    try {
      permission = await _gateway.checkPermission();
    } catch (_) {
      permission = null;
    }

    final eligible = _safeCanContinue(canContinue);
    if (eligible == false) {
      return (null, LocationPreflightOutcome.interrupted);
    }
    if (eligible == null || permission == null) {
      return (null, LocationPreflightOutcome.failure);
    }
    return (permission, null);
  }

  Future<LocationPreflightOutcome> _checkPrecision({
    required bool Function() canContinue,
  }) async {
    LocationAccuracyStatus? accuracyStatus;
    try {
      accuracyStatus = await _gateway.getLocationAccuracy();
    } catch (_) {
      accuracyStatus = null;
    }

    final eligible = _safeCanContinue(canContinue);
    if (eligible == false) {
      return LocationPreflightOutcome.interrupted;
    }
    if (eligible == null || accuracyStatus == null) {
      return LocationPreflightOutcome.failure;
    }

    return switch (mapAuthorizationPrecision(accuracyStatus)) {
      AuthorizationPrecision.precise => LocationPreflightOutcome.ready,
      AuthorizationPrecision.approximate =>
        LocationPreflightOutcome.approximatePrecision,
      AuthorizationPrecision.unknown =>
        LocationPreflightOutcome.unknownPrecision,
    };
  }

  bool? _safeCanContinue(bool Function() canContinue) {
    try {
      return canContinue();
    } catch (_) {
      return null;
    }
  }
}
