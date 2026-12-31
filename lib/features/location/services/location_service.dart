import 'dart:async';

import 'package:geolocator/geolocator.dart';

/// Accuracy authorization is independent of measurement accuracy.
enum LocationPrecision { precise, approximate, unknown }

/// A single location measurement.
///
/// This value does not imply that the user has confirmed a saved place.
/// No location history is maintained by this model.
final class LocationFix {
  LocationFix({
    required this.latitude,
    required this.longitude,
    required this.accuracyMeters,
    required this.timestamp,
    required this.precision,
    required this.isMocked,
  }) {
    if (!latitude.isFinite || latitude.abs() > 90) {
      throw ArgumentError.value(latitude, 'latitude');
    }

    if (!longitude.isFinite || longitude.abs() > 180) {
      throw ArgumentError.value(longitude, 'longitude');
    }

    final accuracy = accuracyMeters;

    if (accuracy != null && (!accuracy.isFinite || accuracy < 0)) {
      throw ArgumentError.value(accuracy, 'accuracyMeters');
    }
  }

  final double latitude;
  final double longitude;

  /// Null means the provider did not report horizontal accuracy.
  final double? accuracyMeters;

  final DateTime timestamp;
  final LocationPrecision precision;
  final bool isMocked;
}

/// Expected unsuccessful outcomes of a location request.
enum LocationFailureReason {
  serviceDisabled,
  permissionDenied,
  permissionDeniedForever,
  permissionUnavailable,
  timeout,
  busy,
  invalidFix,
  failure,
}

sealed class LocationReadResult {
  const LocationReadResult();
}

final class LocationReadSuccess extends LocationReadResult {
  const LocationReadSuccess(this.fix);

  final LocationFix fix;
}

final class LocationReadFailure extends LocationReadResult {
  const LocationReadFailure(this.reason);

  final LocationFailureReason reason;
}

/// Narrow boundary around the location plugin.
///
/// Tests can supply a fake without accessing platform channels.
abstract interface class LocationGateway {
  Future<bool> isServiceEnabled();

  Future<LocationPermission> checkPermission();

  Future<LocationPermission> requestPermission();

  Future<LocationAccuracyStatus> getLocationAccuracy();

  Future<Position> getCurrentPosition({required Duration timeLimit});
}

/// Production implementation using the installed geolocator plugin.
final class GeolocatorGateway implements LocationGateway {
  const GeolocatorGateway();

  @override
  Future<bool> isServiceEnabled() {
    return Geolocator.isLocationServiceEnabled();
  }

  @override
  Future<LocationPermission> checkPermission() {
    return Geolocator.checkPermission();
  }

  @override
  Future<LocationPermission> requestPermission() {
    return Geolocator.requestPermission();
  }

  @override
  Future<LocationAccuracyStatus> getLocationAccuracy() {
    return Geolocator.getLocationAccuracy();
  }

  @override
  Future<Position> getCurrentPosition({required Duration timeLimit}) {
    return Geolocator.getCurrentPosition(
      locationSettings: LocationSettings(
        accuracy: LocationAccuracy.high,
        timeLimit: timeLimit,
      ),
    );
  }
}

/// Acquires one location fix after an explicit user action.
///
/// Does not subscribe to continuous updates, persist locations,
/// open settings automatically or request background access.
///
/// Use one shared instance for callers that must not issue
/// overlapping permission or position requests.
final class LocationService {
  LocationService({
    this._gateway = const GeolocatorGateway(),
    Duration positionTimeout = const Duration(seconds: 20),
  }) : _positionTimeout = positionTimeout {
    if (positionTimeout <= Duration.zero) {
      throw ArgumentError.value(
        positionTimeout,
        'positionTimeout',
        'Must be positive',
      );
    }
  }

  final LocationGateway _gateway;
  final Duration _positionTimeout;

  bool _isReading = false;

  /// Requests permission only if it is currently denied.
  ///
  /// The timeout applies to position acquisition, not to the
  /// time a user spends deciding on a permission dialog.
  Future<LocationReadResult> readCurrentLocation() async {
    if (_isReading) {
      return const LocationReadFailure(LocationFailureReason.busy);
    }

    _isReading = true;

    try {
      if (!await _gateway.isServiceEnabled()) {
        return const LocationReadFailure(LocationFailureReason.serviceDisabled);
      }

      var permission = await _gateway.checkPermission();

      if (permission == LocationPermission.denied) {
        permission = await _gateway.requestPermission();
      }

      switch (permission) {
        case LocationPermission.denied:
          return const LocationReadFailure(
            LocationFailureReason.permissionDenied,
          );

        case LocationPermission.deniedForever:
          return const LocationReadFailure(
            LocationFailureReason.permissionDeniedForever,
          );

        case LocationPermission.whileInUse:
        case LocationPermission.always:
          break;

        default:
          return const LocationReadFailure(
            LocationFailureReason.permissionUnavailable,
          );
      }

      final accuracyStatus = await _gateway.getLocationAccuracy();

      final precision = switch (accuracyStatus) {
        LocationAccuracyStatus.precise => LocationPrecision.precise,
        LocationAccuracyStatus.reduced => LocationPrecision.approximate,
        _ => LocationPrecision.unknown,
      };

      final position = await _gateway.getCurrentPosition(
        timeLimit: _positionTimeout,
      );

      try {
        return LocationReadSuccess(
          LocationFix(
            latitude: position.latitude,
            longitude: position.longitude,
            accuracyMeters: position.hasAccuracy ? position.accuracy : null,
            timestamp: position.timestamp,
            precision: precision,
            isMocked: position.isMocked,
          ),
        );
      } on ArgumentError {
        return const LocationReadFailure(LocationFailureReason.invalidFix);
      }
    } on LocationServiceDisabledException {
      return const LocationReadFailure(LocationFailureReason.serviceDisabled);
    } on PermissionDeniedException {
      return const LocationReadFailure(LocationFailureReason.permissionDenied);
    } on TimeoutException {
      return const LocationReadFailure(LocationFailureReason.timeout);
    } catch (_) {
      // Do not expose platform exception details or coordinates
      // through user-facing error messages.
      return const LocationReadFailure(LocationFailureReason.failure);
    } finally {
      _isReading = false;
    }
  }
}
