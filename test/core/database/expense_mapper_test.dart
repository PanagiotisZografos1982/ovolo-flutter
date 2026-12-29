import 'package:flutter_test/flutter_test.dart';
import 'package:ovolo/core/database/expense_mapper.dart';
import 'package:ovolo/core/models/expense.dart';
import 'package:ovolo/core/models/expense_category.dart';
import 'package:ovolo/core/models/expense_draft.dart';
import 'package:ovolo/core/models/expense_entry_method.dart';

void main() {
  const row = <String, Object?>{
    'id': 'expense-1',
    'amount_cents': 1299,
    'merchant': '  Καφές στην πλατεία  ',
    'category_id': 'coffee',
    'expense_date': '2024-02-29',
    'entry_method': 'manual',
    'latitude': null,
    'longitude': null,
    'created_at_us': 1709200000000123,
    'updated_at_us': 1709200000000124,
  };

  Expense expense({
    ExpenseEntryMethod method = ExpenseEntryMethod.manual,
    String category = 'coffee',
    DateTime? day,
    int cents = 1299,
    double? latitude,
    double? longitude,
  }) => Expense.fromDraft(
    draft: ExpenseDraft(
      entryMethod: method,
      merchant: '  Καφές στην πλατεία  ',
      categoryId: category,
      amountCents: cents,
      date: day ?? DateTime.utc(2024, 2, 29, 23, 59),
      latitude: latitude,
      longitude: longitude,
    ),
    id: 'expense-1',
    createdAt: DateTime.fromMicrosecondsSinceEpoch(
      1709200000000123,
      isUtc: true,
    ),
    updatedAt: DateTime.fromMicrosecondsSinceEpoch(
      1709200000000124,
      isUtc: true,
    ),
  );

  void reject(Map<String, Object?> changes) {
    expect(
      () => ExpenseMapper.fromMap({...row, ...changes}),
      throwsFormatException,
    );
  }

  for (final (method, stored) in [
    (ExpenseEntryMethod.manual, 'manual'),
    (ExpenseEntryMethod.camera, 'camera'),
    (ExpenseEntryMethod.voice, 'voice'),
  ]) {
    test('round trips $stored with exact columns and untrimmed Greek text', () {
      final original = expense(method: method);
      final data = ExpenseMapper.toMap(original);
      expect(data, {...row, 'entry_method': stored});
      final restored = ExpenseMapper.fromMap(data);
      expect(restored.id, original.id);
      expect(restored.merchant, original.merchant);
      expect(restored.categoryId, original.categoryId);
      expect(restored.entryMethod, method);
      expect(restored.amountCents, original.amountCents);
      expect(restored.date, DateTime(2024, 2, 29));
      expect(restored.latitude, isNull);
      expect(restored.longitude, isNull);
    });
  }

  test('keeps cents as integers beyond double precision', () {
    for (final cents in [1, 9007199254740993]) {
      final data = ExpenseMapper.toMap(expense(cents: cents));
      expect(data['amount_cents'], isA<int>());
      expect(ExpenseMapper.fromMap(data).amountCents, cents);
    }
  });

  test('preserves UTC instants one microsecond apart', () {
    final restored = ExpenseMapper.fromMap(row);
    expect(restored.createdAt.isUtc, isTrue);
    expect(restored.updatedAt.isUtc, isTrue);
    expect(restored.createdAt.microsecondsSinceEpoch, row['created_at_us']);
    expect(restored.updatedAt.microsecondsSinceEpoch, row['updated_at_us']);
  });

  test(
    'keeps the calendar day at year boundaries without timezone conversion',
    () {
      for (final (day, stored) in [
        (DateTime(1, 1, 1), '0001-01-01'),
        (DateTime.utc(2025, 12, 31, 23, 59), '2025-12-31'),
        (DateTime.utc(2026, 1, 1), '2026-01-01'),
        (DateTime(9999, 12, 31), '9999-12-31'),
      ]) {
        final data = ExpenseMapper.toMap(expense(day: day));
        expect(data['expense_date'], stored);
        final result = ExpenseMapper.fromMap(data).date;
        expect(result.isUtc, isFalse);
        expect(result, DateTime(day.year, day.month, day.day));
      }
    },
  );

  test('rejects unsupported years before storage', () {
    for (final year in [-1, 0, 10000]) {
      final original = expense(day: DateTime(year, 1, 1));
      expect(() => ExpenseMapper.toMap(original), throwsFormatException);
    }
  });

  test(
    'rejects impossible dates, unsupported years and noncanonical strings',
    () {
      for (final date in [
        '0000-01-01',
        '10000-01-01',
        '2023-02-29',
        '2024-02-30',
        '2024-00-01',
        '2024-13-01',
        '2024-01-00',
        '2024-2-01',
        '2024-02-01 ',
        '2024-02-01T00:00:00Z',
      ]) {
        reject({'expense_date': date});
      }
    },
  );

  test('preserves zero, fractional and boundary coordinates', () {
    for (final (lat, lon) in [(0.0, 0.0), (37.98, 23.72), (-90.0, 180.0)]) {
      final data = ExpenseMapper.toMap(expense(latitude: lat, longitude: lon));
      expect(data['latitude'], lat);
      expect(data['longitude'], lon);
      final restored = ExpenseMapper.fromMap(data);
      expect(restored.latitude, lat);
      expect(restored.longitude, lon);
    }
  });

  test('rejects incomplete, nonfinite and out-of-range GPS pairs', () {
    for (final bad in [
      null,
      double.nan,
      double.infinity,
      double.negativeInfinity,
    ]) {
      reject({'latitude': bad, 'longitude': 0.0});
      reject({'latitude': 0.0, 'longitude': bad});
    }
    reject({'latitude': 90.01, 'longitude': 0.0});
    reject({'latitude': 0.0, 'longitude': -180.01});
  });

  test('preserves every catalog ID including explicit uncategorized', () {
    for (final category in ExpenseCategoryCatalog.all) {
      final data = ExpenseMapper.toMap(expense(category: category.id));
      expect(data['category_id'], category.id);
      expect(ExpenseMapper.fromMap(data).categoryId, category.id);
    }
  });

  test('rejects unknown and inexact categories in both directions', () {
    for (final id in ['travel', 'Coffee', ' coffee ']) {
      reject({'category_id': id});
      expect(
        () => ExpenseMapper.toMap(expense(category: id)),
        throwsFormatException,
      );
    }
  });

  test('rejects unknown and inexact entry methods', () {
    for (final method in ['gps', 'Manual', 'voice ']) {
      reject({'entry_method': method});
    }
  });

  test('identifies every missing column including nullable GPS columns', () {
    for (final key in row.keys) {
      final data = {...row}..remove(key);
      expect(
        () => ExpenseMapper.fromMap(data),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            contains(key),
          ),
        ),
      );
    }
  });

  test('rejects incorrect Dart types without parsing or truncation', () {
    for (final key in row.keys) {
      final wrong = row[key] is String ? 1 : '0';
      reject({key: wrong});
      if (row[key] != null) reject({key: null});
    }
    reject({'amount_cents': 1299.0});
    reject({'created_at_us': 1.5});
    reject({'latitude': 0, 'longitude': 0});
  });

  test('rejects invalid domain values and reversed timestamps', () {
    reject({'id': ' '});
    reject({'merchant': '\t'});
    reject({'amount_cents': 0});
    reject({'amount_cents': -1});
    reject({'updated_at_us': 0});
  });

  test('rejects timestamps beyond the DateTime range', () {
    reject({'created_at_us': -8640000000000000001});
    reject({'updated_at_us': 8640000000000000001});
  });
}
