import 'expense_category.dart';

/// A saved place configuration. Enablement does not grant location access.
final class PlaceRule {
  const PlaceRule._({
    required this.id,
    required this.placeLabel,
    required this.latitude,
    required this.longitude,
    required this.radiusMeters,
    required this.categoryId,
    required this.isEnabled,
  });

  factory PlaceRule({
    required String id,
    required String placeLabel,
    required double latitude,
    required double longitude,
    required double radiusMeters,
    required bool isEnabled,
    String? categoryId,
  }) {
    if (id.trim().isEmpty) {
      throw ArgumentError.value(id, 'id', 'Must not be blank');
    }
    if (placeLabel.trim().isEmpty) {
      throw ArgumentError.value(placeLabel, 'placeLabel', 'Must not be blank');
    }
    if (!latitude.isFinite || latitude.abs() > 90) {
      throw ArgumentError.value(
        latitude,
        'latitude',
        'Must be finite and between -90 and 90',
      );
    }
    if (!longitude.isFinite || longitude.abs() > 180) {
      throw ArgumentError.value(
        longitude,
        'longitude',
        'Must be finite and between -180 and 180',
      );
    }
    if (!radiusMeters.isFinite || radiusMeters <= 0) {
      throw ArgumentError.value(
        radiusMeters,
        'radiusMeters',
        'Must be finite and positive',
      );
    }
    if (categoryId != null && !ExpenseCategoryCatalog.containsId(categoryId)) {
      throw ArgumentError.value(
        categoryId,
        'categoryId',
        'Unknown expense category',
      );
    }
    return PlaceRule._(
      id: id,
      placeLabel: placeLabel,
      latitude: latitude,
      longitude: longitude,
      radiusMeters: radiusMeters,
      categoryId: categoryId,
      isEnabled: isEnabled,
    );
  }

  final String id;
  final String placeLabel;
  final double latitude;
  final double longitude;
  final double radiusMeters;
  final String? categoryId;
  final bool isEnabled;

  /// Omit categoryId to keep the association or return null to clear it.
  PlaceRule copyWith({
    String? placeLabel,
    double? latitude,
    double? longitude,
    double? radiusMeters,
    String? Function()? categoryId,
    bool? isEnabled,
  }) => PlaceRule(
    id: id,
    placeLabel: placeLabel ?? this.placeLabel,
    latitude: latitude ?? this.latitude,
    longitude: longitude ?? this.longitude,
    radiusMeters: radiusMeters ?? this.radiusMeters,
    categoryId: categoryId == null ? this.categoryId : categoryId(),
    isEnabled: isEnabled ?? this.isEnabled,
  );
}
