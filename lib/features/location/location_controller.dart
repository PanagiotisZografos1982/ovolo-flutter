import 'package:flutter/foundation.dart';

import 'services/location_service.dart';

enum LocationState { idle, loading, success, failure }

/// Quality issues are separate from acquisition failures.
enum LocationQualityIssue {
  stale,
  futureTimestamp,
  approximate,
  unknownPrecision,
  unknownAccuracy,
  lowAccuracy,
  mocked,
}

/// Manages one user-initiated location selection.
///
/// The caller owns the service and supplies its read operation.
/// No location is requested during construction.
///
/// A successful acquisition is not necessarily suitable for saving
/// a place. Call usableFix again immediately before using the fix.
final class LocationController extends ChangeNotifier {
  LocationController({required this._readLocation, DateTime Function()? now})
    : _now = now ?? DateTime.now;

  final Future<LocationReadResult> Function() _readLocation;
  final DateTime Function() _now;

  static const maxFixAge = Duration(seconds: 60);
  static const futureTolerance = Duration(seconds: 5);
  static const maxAccuracyMeters = 50.0;

  LocationState _state = LocationState.idle;
  LocationFix? _fix;
  LocationFailureReason? _failureReason;

  bool _disposed = false;

  LocationState get state => _state;
  LocationFix? get fix => _fix;
  LocationFailureReason? get failureReason => _failureReason;

  bool get isLoading => _state == LocationState.loading;

  bool get canRequestLocation => !_disposed && !isLoading;

  /// Re-evaluates measurement quality using the current time.
  ///
  /// The UI must refresh when necessary and recheck usableFix
  /// at the point where a location is actually selected.
  List<LocationQualityIssue> get qualityIssues {
    final fix = _fix;

    if (fix == null) return const [];

    final age = _now().difference(fix.timestamp);
    final accuracy = fix.accuracyMeters;

    return List<LocationQualityIssue>.unmodifiable([
      if (age > maxFixAge) LocationQualityIssue.stale,
      if (age < -futureTolerance) LocationQualityIssue.futureTimestamp,
      if (fix.precision == LocationPrecision.approximate)
        LocationQualityIssue.approximate,
      if (fix.precision == LocationPrecision.unknown)
        LocationQualityIssue.unknownPrecision,
      if (accuracy == null || accuracy <= 0)
        LocationQualityIssue.unknownAccuracy
      else if (accuracy > maxAccuracyMeters)
        LocationQualityIssue.lowAccuracy,
      if (fix.isMocked) LocationQualityIssue.mocked,
    ]);
  }

  /// Mocked locations are disclosed but not automatically blocked.
  ///
  /// This allows emulator testing without presenting mock data
  /// as a verified physical location.
  LocationFix? get usableFix {
    if (_disposed || _state != LocationState.success) {
      return null;
    }

    final hasBlockingIssue = qualityIssues.any(
      (issue) => issue != LocationQualityIssue.mocked,
    );

    return hasBlockingIssue ? null : _fix;
  }

  bool get canUseFix => usableFix != null;

  String get statusText => switch (_state) {
    LocationState.idle => 'Δεν έχει επιλεγεί τοποθεσία.',
    LocationState.loading => 'Γίνεται λήψη τοποθεσίας…',
    LocationState.success => 'Η τοποθεσία ελήφθη.',
    LocationState.failure => 'Δεν ήταν δυνατή η λήψη τοποθεσίας.',
  };

  String? get errorMessage => switch (_failureReason) {
    null => null,
    LocationFailureReason.serviceDisabled =>
      'Ενεργοποίησε τις υπηρεσίες τοποθεσίας της συσκευής.',
    LocationFailureReason.permissionDenied =>
      'Δεν δόθηκε άδεια πρόσβασης στην τοποθεσία.',
    LocationFailureReason.permissionDeniedForever =>
      'Η πρόσβαση στην τοποθεσία έχει αποκλειστεί. '
          'Έλεγξε τις ρυθμίσεις της εφαρμογής.',
    LocationFailureReason.permissionUnavailable =>
      'Η άδεια τοποθεσίας δεν είναι διαθέσιμη.',
    LocationFailureReason.timeout =>
      'Η λήψη τοποθεσίας καθυστέρησε. '
          'Δοκίμασε ξανά.',
    LocationFailureReason.busy =>
      'Μια λήψη τοποθεσίας βρίσκεται ήδη σε εξέλιξη.',
    LocationFailureReason.invalidFix =>
      'Η συσκευή επέστρεψε μη έγκυρα στοιχεία τοποθεσίας.',
    LocationFailureReason.failure => 'Παρουσιάστηκε πρόβλημα. Δοκίμασε ξανά.',
  };

  List<String> get qualityMessages =>
      List<String>.unmodifiable(qualityIssues.map(_qualityMessage));

  static String _qualityMessage(LocationQualityIssue issue) => switch (issue) {
    LocationQualityIssue.stale =>
      'Η μέτρηση είναι παλιά. Ζήτησε νέα τοποθεσία.',
    LocationQualityIssue.futureTimestamp =>
      'Η χρονική στιγμή της μέτρησης δεν είναι έγκυρη.',
    LocationQualityIssue.approximate =>
      'Έχει δοθεί μόνο κατά προσέγγιση τοποθεσία.',
    LocationQualityIssue.unknownPrecision =>
      'Δεν είναι γνωστός ο τύπος άδειας ακρίβειας.',
    LocationQualityIssue.unknownAccuracy =>
      'Δεν είναι γνωστή η ακρίβεια της μέτρησης.',
    LocationQualityIssue.lowAccuracy =>
      'Η ακρίβεια της μέτρησης δεν είναι επαρκής.',
    LocationQualityIssue.mocked =>
      'Η τοποθεσία έχει επισημανθεί ως προσομοιωμένη.',
  };

  /// Starts one location request.
  ///
  /// Repeated requests are ignored while a read is pending.
  /// Previous coordinates are removed before retrying.
  Future<void> requestLocation() async {
    if (!canRequestLocation) return;

    _state = LocationState.loading;
    _fix = null;
    _failureReason = null;

    notifyListeners();

    if (_disposed) return;

    LocationReadResult result;

    try {
      result = await _readLocation();
    } catch (_) {
      result = const LocationReadFailure(LocationFailureReason.failure);
    }

    // The page may have been closed during acquisition.
    if (_disposed) return;

    switch (result) {
      case LocationReadSuccess(:final fix):
        _fix = fix;
        _state = LocationState.success;

      case LocationReadFailure(:final reason):
        _failureReason = reason;
        _state = LocationState.failure;
    }

    notifyListeners();
  }

  /// Clears a completed selection.
  ///
  /// Does not pretend to cancel an active native request.
  void clear() {
    if (_disposed || isLoading) return;

    if (_state == LocationState.idle) return;

    _fix = null;
    _failureReason = null;
    _state = LocationState.idle;

    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _fix = null;
    _failureReason = null;
    _state = LocationState.idle;

    super.dispose();
  }
}
