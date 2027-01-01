import 'package:geolocator/geolocator.dart';

/// Low-level Android-oriented boundary around the installed `geolocator`
/// monitoring APIs.
///
/// Delegates status checks, explicit permission requests, and Android Mode L
/// position-stream creation without performing permission orchestration,
/// lifecycle management, retries, settings navigation, or stream ownership.
/// Runtime orchestration must verify platform, service state, permission, and
/// precise authorization before listening to [watchPositions].
abstract interface class LocationMonitoringGateway {
  /// Non-prompting check for whether device location services are enabled.
  Future<bool> isLocationServiceEnabled();

  /// Non-prompting check for the current location permission status.
  Future<LocationPermission> checkPermission();

  /// Prompting request for foreground location permission.
  ///
  /// Must be called only in response to explicit user intent.
  Future<LocationPermission> requestPermission();

  /// Non-prompting check for the granted location accuracy authorization.
  ///
  /// On Android (`geolocator_android 5.3.1`), calling this method without a
  /// granted foreground location permission fails with a platform error;
  /// callers must confirm granted permission before querying accuracy status.
  Future<LocationAccuracyStatus> getLocationAccuracy();

  /// Creates an Android Mode L (`forceLocationManager: true`) position stream
  /// configured with `LocationAccuracy.high`, `distanceFilter: 0`,
  /// `intervalDuration: interval`, and no `timeLimit` or
  /// `foregroundNotificationConfig`.
  ///
  /// Does not subscribe to, buffer, or cache the returned stream. The caller
  /// owns subscription lifecycle and cancellation. The requested [interval] is
  /// a hint to Android's `LocationManager`, not a guaranteed delivery cadence,
  /// and completing Dart subscription cancellation does not prove native
  /// listener cleanup has completed.
  ///
  /// Throws a sanitized [ArgumentError] if [interval] is not a positive whole
  /// number of milliseconds representable as a signed 32-bit Android
  /// `LocationOptions.timeInterval`.
  Stream<Position> watchPositions({required Duration interval});
}

/// Production [LocationMonitoringGateway] delegating to the installed
/// `geolocator` static APIs with an optional test injection seam.
final class GeolocatorMonitoringGateway implements LocationMonitoringGateway {
  /// Maximum positive whole-millisecond interval representable as a signed
  /// 32-bit Java `Integer` in `geolocator_android`'s
  /// `LocationOptions.parseArguments`.
  static const int maxAndroidIntervalMilliseconds = 0x7fffffff;

  /// Creates a gateway with no construction side effects.
  ///
  /// Optional callbacks default to the static [Geolocator] operations so unit
  /// tests can inspect the constructed [AndroidSettings] and control stream
  /// delivery without invoking platform channels.
  const GeolocatorMonitoringGateway({
    Future<bool> Function()? isLocationServiceEnabled,
    Future<LocationPermission> Function()? checkPermission,
    Future<LocationPermission> Function()? requestPermission,
    Future<LocationAccuracyStatus> Function()? getLocationAccuracy,
    Stream<Position> Function({LocationSettings? locationSettings})?
    getPositionStream,
  }) : _isLocationServiceEnabled =
           isLocationServiceEnabled ?? Geolocator.isLocationServiceEnabled,
       _checkPermission = checkPermission ?? Geolocator.checkPermission,
       _requestPermission = requestPermission ?? Geolocator.requestPermission,
       _getLocationAccuracy =
           getLocationAccuracy ?? Geolocator.getLocationAccuracy,
       _getPositionStream = getPositionStream ?? Geolocator.getPositionStream;

  final Future<bool> Function() _isLocationServiceEnabled;
  final Future<LocationPermission> Function() _checkPermission;
  final Future<LocationPermission> Function() _requestPermission;
  final Future<LocationAccuracyStatus> Function() _getLocationAccuracy;
  final Stream<Position> Function({LocationSettings? locationSettings})
  _getPositionStream;

  @override
  Future<bool> isLocationServiceEnabled() => _isLocationServiceEnabled();

  @override
  Future<LocationPermission> checkPermission() => _checkPermission();

  @override
  Future<LocationPermission> requestPermission() => _requestPermission();

  @override
  Future<LocationAccuracyStatus> getLocationAccuracy() =>
      _getLocationAccuracy();

  @override
  Stream<Position> watchPositions({required Duration interval}) {
    _validateAndroidInterval(interval);
    final settings = AndroidSettings(
      accuracy: LocationAccuracy.high,
      distanceFilter: 0,
      forceLocationManager: true,
      intervalDuration: interval,
    );
    return _getPositionStream(locationSettings: settings);
  }

  static void _validateAndroidInterval(Duration interval) {
    if (interval <= Duration.zero) {
      throw ArgumentError('Must be positive', 'interval');
    }
    if (interval.inMicroseconds % Duration.microsecondsPerMillisecond != 0) {
      throw ArgumentError(
        'Must be an exact whole number of milliseconds',
        'interval',
      );
    }
    if (interval.inMilliseconds > maxAndroidIntervalMilliseconds) {
      throw ArgumentError(
        'Exceeds the maximum supported Android millisecond interval',
        'interval',
      );
    }
  }
}
