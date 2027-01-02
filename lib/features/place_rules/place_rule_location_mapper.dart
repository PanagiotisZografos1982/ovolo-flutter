import '../../core/models/place_rule.dart';
import '../location/location_controller.dart';
import '../location/services/location_service.dart';

enum PlaceRuleMappingFailureReason {
  /// The controller has no usable fix at the moment of mapping.
  locationUnavailable,

  /// The usable fix is not the measurement that was selected.
  selectionChanged,

  /// The place rule model rejected the supplied values.
  invalidRule,

  /// The radius is too small for the accuracy of the measurement.
  radiusTooSmallForAccuracy,
}

sealed class PlaceRuleMappingResult {
  const PlaceRuleMappingResult();
}

/// A valid rule that is ready to be confirmed. It has not been saved.
final class PlaceRuleMappingSuccess extends PlaceRuleMappingResult {
  const PlaceRuleMappingSuccess(this.rule);

  final PlaceRule rule;
}

final class PlaceRuleMappingFailure extends PlaceRuleMappingResult {
  const PlaceRuleMappingFailure(this.reason);

  final PlaceRuleMappingFailureReason reason;

  String get message => switch (reason) {
    PlaceRuleMappingFailureReason.locationUnavailable =>
      'Δεν υπάρχει κατάλληλη τοποθεσία. Ζήτησε νέα τοποθεσία.',
    PlaceRuleMappingFailureReason.selectionChanged =>
      'Η τοποθεσία άλλαξε μετά την επιλογή σου. Επίλεξέ την ξανά.',
    PlaceRuleMappingFailureReason.invalidRule =>
      'Τα στοιχεία δεν είναι έγκυρα. '
          'Έλεγξε το όνομα, την ακτίνα και την κατηγορία.',
    PlaceRuleMappingFailureReason.radiusTooSmallForAccuracy =>
      'Η ακτίνα είναι μικρή για την ακρίβεια της μέτρησης. '
          'Αύξησε την ακτίνα ή ζήτησε νέα τοποθεσία.',
  };
}

/// The smallest accepted ratio of place radius to measurement accuracy.
///
/// This is a provisional Ovolo policy, not a platform requirement, and does
/// not guarantee geofence detection.
const minRadiusToAccuracyRatio = 2;

/// Prepares a new rule at [selectedFix], without saving it.
///
/// Fails with the first reason that applies, in the order in which
/// [PlaceRuleMappingFailureReason] declares them.
PlaceRuleMappingResult createPlaceRuleFromLocation({
  required LocationController locationController,
  required LocationFix selectedFix,
  required String id,
  required String placeLabel,
  required double radiusMeters,
  required String? categoryId,
  required bool isEnabled,
}) => _mapSelectedFix(
  locationController,
  selectedFix,
  () => PlaceRule(
    id: id,
    placeLabel: placeLabel,
    latitude: selectedFix.latitude,
    longitude: selectedFix.longitude,
    radiusMeters: radiusMeters,
    categoryId: categoryId,
    isEnabled: isEnabled,
  ),
);

/// Prepares a copy of [existingRule] moved to [selectedFix], without saving it.
///
/// Only the coordinates change. Failures follow the same order as in
/// [createPlaceRuleFromLocation].
PlaceRuleMappingResult relocatePlaceRule({
  required LocationController locationController,
  required LocationFix selectedFix,
  required PlaceRule existingRule,
}) => _mapSelectedFix(
  locationController,
  selectedFix,
  () => existingRule.copyWith(
    latitude: selectedFix.latitude,
    longitude: selectedFix.longitude,
  ),
);

PlaceRuleMappingResult _mapSelectedFix(
  LocationController locationController,
  LocationFix selectedFix,
  PlaceRule Function() buildRule,
) {
  // Read once, because usability depends on the current time.
  final usableFix = locationController.usableFix;
  final accuracy = usableFix?.accuracyMeters;

  if (usableFix == null || accuracy == null) {
    return const PlaceRuleMappingFailure(
      PlaceRuleMappingFailureReason.locationUnavailable,
    );
  }

  // A newer measurement must not silently replace the selected one.
  if (!identical(usableFix, selectedFix)) {
    return const PlaceRuleMappingFailure(
      PlaceRuleMappingFailureReason.selectionChanged,
    );
  }

  final PlaceRule rule;

  try {
    rule = buildRule();
  } on ArgumentError {
    // Details are dropped because they may contain coordinates.
    return const PlaceRuleMappingFailure(
      PlaceRuleMappingFailureReason.invalidRule,
    );
  }

  // The model has already rejected nonfinite and nonpositive radii.
  if (rule.radiusMeters < minRadiusToAccuracyRatio * accuracy) {
    return const PlaceRuleMappingFailure(
      PlaceRuleMappingFailureReason.radiusTooSmallForAccuracy,
    );
  }

  return PlaceRuleMappingSuccess(rule);
}
