import 'package:flutter_test/flutter_test.dart';
import 'package:ovolo/core/database/place_rule_mapper.dart';
import 'package:ovolo/core/models/expense_category.dart';
import 'package:ovolo/core/models/place_rule.dart';

void main() {
  const row = <String, Object?>{
    'id': '  Place-A  ',
    'place_label': '  Πλατεία  ',
    'latitude': 37.98,
    'longitude': 23.72,
    'radius_meters': 0.125,
    'category_id': null,
    'is_enabled': 0,
  };

  void reject(String column, Object? value) {
    expect(
      () => PlaceRuleMapper.fromMap({...row, column: value}),
      throwsFormatException,
    );
  }

  for (final (enabled, flag) in [(true, 1), (false, 0)]) {
    test('round trips all seven fields with is_enabled = $flag', () {
      final rule = PlaceRule(
        id: '  Place-A  ',
        placeLabel: '  Πλατεία  ',
        latitude: 37.98,
        longitude: 23.72,
        radiusMeters: 0.125,
        isEnabled: enabled,
      );
      final data = PlaceRuleMapper.toMap(rule);
      expect(data, {...row, 'is_enabled': flag});
      expect(data['is_enabled'], isA<int>());
      final restored = PlaceRuleMapper.fromMap(data);
      expect(restored.id, rule.id);
      expect(restored.placeLabel, rule.placeLabel);
      expect(restored.latitude, rule.latitude);
      expect(restored.longitude, rule.longitude);
      expect(restored.radiusMeters, rule.radiusMeters);
      expect(restored.categoryId, isNull);
      expect(restored.isEnabled, enabled);
    });
  }

  for (final category in ExpenseCategoryCatalog.all) {
    test('preserves explicit ${category.id} association', () {
      final data = {...row, 'category_id': category.id};
      final rule = PlaceRuleMapper.fromMap(data);
      expect(rule.categoryId, category.id);
      expect(PlaceRuleMapper.toMap(rule), data);
    });
  }

  test(
    'preserves zero, inclusive coordinate bounds and finite radius extremes',
    () {
      for (final (lat, lon, radius) in [
        (0.0, 0.0, 1.0),
        (-90.0, 180.0, double.minPositive),
        (90.0, -180.0, double.maxFinite),
      ]) {
        final data = {
          ...row,
          'latitude': lat,
          'longitude': lon,
          'radius_meters': radius,
        };
        expect(PlaceRuleMapper.toMap(PlaceRuleMapper.fromMap(data)), data);
      }
    },
  );

  test('identifies each missing column including category_id', () {
    for (final column in row.keys) {
      final data = {...row}..remove(column);
      expect(
        () => PlaceRuleMapper.fromMap(data),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            contains(column),
          ),
        ),
      );
    }
  });

  test('rejects incorrect types and null in required fields', () {
    for (final column in row.keys) {
      if (column != 'category_id') reject(column, null);
      reject(column, true);
    }
    for (final column in ['id', 'place_label', 'category_id']) {
      reject(column, 1);
    }
    for (final column in ['latitude', 'longitude', 'radius_meters']) {
      reject(column, 1);
      reject(column, '1.0');
    }
  });

  test('rejects flags other than integer zero and one', () {
    for (final value in <Object>[-1, 2, 0.0, 1.0, '1', false]) {
      reject('is_enabled', value);
    }
  });

  test('rejects blank IDs and labels', () {
    for (final column in ['id', 'place_label']) {
      reject(column, '');
      reject(column, '  \t');
    }
  });

  test('rejects nonfinite coordinates and radii even when disabled', () {
    for (final column in ['latitude', 'longitude', 'radius_meters']) {
      for (final value in [
        double.nan,
        double.infinity,
        double.negativeInfinity,
      ]) {
        reject(column, value);
      }
    }
  });

  test('rejects out-of-range coordinates and nonpositive radii', () {
    reject('latitude', -90.01);
    reject('latitude', 90.01);
    reject('longitude', -180.01);
    reject('longitude', 180.01);
    reject('radius_meters', 0.0);
    reject('radius_meters', -0.5);
  });

  test('rejects unknown and malformed categories without fallback', () {
    for (final id in ['travel', '', ' ', 'Coffee', ' coffee', 'coffee ']) {
      reject('category_id', id);
    }
  });
}
