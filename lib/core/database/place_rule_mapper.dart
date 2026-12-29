import '../models/place_rule.dart';

/// Converts validated place rules to and from complete SQLite rows.
final class PlaceRuleMapper {
  PlaceRuleMapper._();

  static Map<String, Object?> toMap(PlaceRule rule) => {
    'id': rule.id,
    'place_label': rule.placeLabel,
    'latitude': rule.latitude,
    'longitude': rule.longitude,
    'radius_meters': rule.radiusMeters,
    'category_id': rule.categoryId,
    'is_enabled': rule.isEnabled ? 1 : 0,
  };

  /// Throws [FormatException] for missing, mistyped or invalid stored fields.
  static PlaceRule fromMap(Map<String, Object?> row) {
    T read<T>(String column) {
      if (!row.containsKey(column)) {
        throw FormatException('Missing place rule column: $column');
      }
      final value = row[column];
      if (value is! T) {
        throw FormatException('Expected $T for $column');
      }
      return value;
    }

    try {
      return PlaceRule(
        id: read<String>('id'),
        placeLabel: read<String>('place_label'),
        latitude: read<double>('latitude'),
        longitude: read<double>('longitude'),
        radiusMeters: read<double>('radius_meters'),
        categoryId: read<String?>('category_id'),
        isEnabled: switch (read<int>('is_enabled')) {
          0 => false,
          1 => true,
          _ => throw const FormatException('Expected 0 or 1 for is_enabled'),
        },
      );
    } on ArgumentError catch (error) {
      throw FormatException(
        'Invalid place rule ${error.name}: ${error.message}',
      );
    }
  }
}
