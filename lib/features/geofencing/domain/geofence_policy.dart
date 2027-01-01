/// The configurable limits for detecting presence at saved places.
///
/// The defaults are initial engineering choices. They were not validated on a
/// physical device. This type only holds the limits and does not apply them.
final class GeofencePolicy {
  /// Every value is validated on its own. In addition, [maxObservationGap]
  /// must not be shorter than [updateInterval], because observations arriving
  /// on schedule would then always count as interrupted.
  GeofencePolicy({
    this.updateInterval = const Duration(seconds: 5),
    this.requiredConfirmations = 2,
    this.maxObservationAge = const Duration(seconds: 10),
    this.futureTolerance = const Duration(seconds: 5),
    this.maxObservationGap = const Duration(seconds: 15),
    this.maxAccuracyMeters = 50,
    this.dwellDuration = const Duration(seconds: 30),
    this.acceptsMocked = false,
  }) {
    _requirePositive(updateInterval, 'updateInterval');
    if (requiredConfirmations < 2) {
      throw ArgumentError.value(
        requiredConfirmations,
        'requiredConfirmations',
        'Must be at least 2',
      );
    }
    _requirePositive(maxObservationAge, 'maxObservationAge');
    if (futureTolerance.isNegative) {
      throw ArgumentError.value(
        futureTolerance,
        'futureTolerance',
        'Must be nonnegative',
      );
    }
    _requirePositive(maxObservationGap, 'maxObservationGap');
    if (maxObservationGap < updateInterval) {
      throw ArgumentError.value(
        maxObservationGap,
        'maxObservationGap',
        'Must not be shorter than updateInterval',
      );
    }
    if (!maxAccuracyMeters.isFinite || maxAccuracyMeters <= 0) {
      throw ArgumentError.value(
        maxAccuracyMeters,
        'maxAccuracyMeters',
        'Must be finite and positive',
      );
    }
    _requirePositive(dwellDuration, 'dwellDuration');
  }

  /// The interval to request between location updates.
  ///
  /// The platform may deliver updates at other intervals.
  final Duration updateInterval;

  /// How many consecutive observations must agree to confirm a position
  /// inside or outside a region.
  final int requiredConfirmations;

  /// The greatest accepted age of an observation.
  final Duration maxObservationAge;

  /// How far an observation's timestamp may lie in the future.
  final Duration futureTolerance;

  /// The longest time between observations that still counts as uninterrupted.
  final Duration maxObservationGap;

  /// The greatest accepted value of reported horizontal accuracy.
  ///
  /// A larger value means a less accurate position.
  final double maxAccuracyMeters;

  /// How long confirmed presence must continue to count as a dwell.
  final Duration dwellDuration;

  /// Whether observations marked as mocked are accepted.
  ///
  /// Intended for controlled testing only. Unrelated to place selection, which
  /// has its own rule for mocked locations.
  final bool acceptsMocked;

  static void _requirePositive(Duration value, String name) {
    if (value <= Duration.zero) {
      throw ArgumentError.value(value, name, 'Must be positive');
    }
  }
}
