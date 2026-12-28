import 'package:flutter_test/flutter_test.dart';
import 'package:ovolo/core/models/expense_category.dart';
import 'package:ovolo/core/models/place_rule.dart';

void main() {
  PlaceRule makeRule({
    String id = 'place-42',
    String placeLabel = 'Central Market',
    double latitude = 38,
    double longitude = 23,
    double radiusMeters = 75,
    String? categoryId,
    bool isEnabled = true,
  }) => PlaceRule(
    id: id,
    placeLabel: placeLabel,
    latitude: latitude,
    longitude: longitude,
    radiusMeters: radiusMeters,
    categoryId: categoryId,
    isEnabled: isEnabled,
  );

  test(
    'preserves caller identity and Greek label with no category supplied',
    () {
      final rule = PlaceRule(
        id: 'my-place',
        placeLabel: 'Καφές στην πλατεία',
        latitude: 38,
        longitude: 23,
        radiusMeters: 75,
        isEnabled: true,
      );
      expect(rule.id, 'my-place');
      expect(rule.placeLabel, 'Καφές στην πλατεία');
      expect(rule.categoryId, isNull);
      expect(rule.isEnabled, isTrue);
    },
  );

  test('disabled rules retain their configuration', () {
    final rule = makeRule(isEnabled: false);
    expect(rule.isEnabled, isFalse);
    expect(rule.placeLabel, 'Central Market');
    expect(rule.latitude, 38);
    expect(rule.longitude, 23);
    expect(rule.radiusMeters, 75);
  });

  test('rejects empty and whitespace-only IDs and labels', () {
    for (final blank in ['', ' ', '\t\n']) {
      expect(() => makeRule(id: blank), throwsArgumentError);
      expect(() => makeRule(placeLabel: blank), throwsArgumentError);
    }
  });

  test('accepts zero and inclusive geographical boundaries', () {
    for (final (lat, lon) in [(0.0, 0.0), (-90.0, -180.0), (90.0, 180.0)]) {
      final rule = makeRule(latitude: lat, longitude: lon);
      expect(rule.latitude, lat);
      expect(rule.longitude, lon);
    }
  });

  test('rejects coordinates beyond either boundary', () {
    for (final sign in [-1, 1]) {
      expect(() => makeRule(latitude: sign * 90.01), throwsArgumentError);
      expect(() => makeRule(longitude: sign * 180.01), throwsArgumentError);
    }
  });

  test('rejects nonfinite coordinates and radii', () {
    for (final value in [
      double.nan,
      double.infinity,
      double.negativeInfinity,
    ]) {
      expect(() => makeRule(latitude: value), throwsArgumentError);
      expect(() => makeRule(longitude: value), throwsArgumentError);
      expect(() => makeRule(radiusMeters: value), throwsArgumentError);
    }
  });

  test(
    'positive radii retain their exact value without operational bounds',
    () {
      for (final radius in [0.125, 75.0, double.maxFinite]) {
        expect(makeRule(radiusMeters: radius).radiusMeters, radius);
      }
    },
  );

  test('rejects zero and negative radii', () {
    expect(() => makeRule(radiusMeters: 0), throwsArgumentError);
    expect(() => makeRule(radiusMeters: -0.5), throwsArgumentError);
  });

  for (final category in ExpenseCategoryCatalog.all) {
    test('preserves explicit ${category.id} association', () {
      expect(makeRule(categoryId: category.id).categoryId, category.id);
    });
  }

  test('rejects unknown, blank, case-mismatched and padded category IDs', () {
    for (final id in ['travel', '', '  ', 'Coffee', ' coffee', 'coffee ']) {
      expect(() => makeRule(categoryId: id), throwsArgumentError);
    }
  });

  test('disabling a rule never bypasses validation', () {
    expect(() => makeRule(isEnabled: false, id: ''), throwsArgumentError);
    expect(
      () => makeRule(isEnabled: false, placeLabel: ' '),
      throwsArgumentError,
    );
    expect(() => makeRule(isEnabled: false, latitude: 91), throwsArgumentError);
    expect(
      () => makeRule(isEnabled: false, longitude: 181),
      throwsArgumentError,
    );
    expect(
      () => makeRule(isEnabled: false, radiusMeters: 0),
      throwsArgumentError,
    );
    expect(
      () => makeRule(isEnabled: false, categoryId: 'unknown'),
      throwsArgumentError,
    );
  });

  test('edits label, center and radius while preserving identity and omitted fields', () {
    final original = makeRule(categoryId: 'food', isEnabled: false);
    final edited = original.copyWith(
      placeLabel: 'Bakery',
      latitude: 0,
      longitude: -10,
      radiusMeters: 12.5,
    );
    expect(edited.id, original.id);
    expect(edited.placeLabel, 'Bakery');
    expect(edited.latitude, 0);
    expect(edited.longitude, -10);
    expect(edited.radiusMeters, 12.5);
    expect(edited.categoryId, 'food');
    expect(edited.isEnabled, isFalse);
    expect(original.placeLabel, 'Central Market');
    expect(original.latitude, 38);
    expect(original.longitude, 23);
    expect(original.radiusMeters, 75);
  });

  test('copyWith supports both enablement transitions without losing place details', () {
    final original = makeRule();
    final disabled = original.copyWith(isEnabled: false);
    final enabled = disabled.copyWith(isEnabled: true);
    expect(original.isEnabled, isTrue);
    expect(disabled.isEnabled, isFalse);
    expect(enabled.isEnabled, isTrue);
    expect(enabled.id, original.id);
    expect(enabled.placeLabel, original.placeLabel);
    expect(enabled.latitude, original.latitude);
    expect(enabled.longitude, original.longitude);
    expect(enabled.radiusMeters, original.radiusMeters);
    expect(enabled.categoryId, isNull);
  });

  test(
    'explicit uncategorized association differs from clearing a category',
    () {
      final original = makeRule(categoryId: 'coffee');
      final edited = original.copyWith(
        categoryId: () => ExpenseCategoryCatalog.uncategorized.id,
      );
      final cleared = edited.copyWith(categoryId: () => null);
      expect(original.categoryId, 'coffee');
      expect(edited.categoryId, 'uncategorized');
      expect(cleared.categoryId, isNull);
    },
  );

  test('invalid edits throw and leave the original intact', () {
    final original = makeRule(categoryId: 'coffee');
    for (final edit in [
      () => original.copyWith(placeLabel: ' '),
      () => original.copyWith(latitude: double.nan),
      () => original.copyWith(longitude: -181),
      () => original.copyWith(radiusMeters: 0),
      () => original.copyWith(categoryId: () => 'Coffee'),
    ]) {
      expect(edit, throwsArgumentError);
    }
    expect(original.id, 'place-42');
    expect(original.placeLabel, 'Central Market');
    expect(original.latitude, 38);
    expect(original.longitude, 23);
    expect(original.radiusMeters, 75);
    expect(original.categoryId, 'coffee');
    expect(original.isEnabled, isTrue);
  });
}
