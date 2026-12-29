import 'package:flutter_test/flutter_test.dart';
import 'package:ovolo/core/database/budget_mapper.dart';
import 'package:ovolo/core/models/budget.dart';
import 'package:ovolo/core/models/expense_category.dart';

void main() {
  const row = <String, Object?>{
    'id': 'budget-1',
    'year': 2026,
    'month': 7,
    'category_id': null,
    'monthly_limit_cents': 12345,
  };

  void reject(String column, Object? value) {
    expect(
      () => BudgetMapper.fromMap({...row, column: value}),
      throwsFormatException,
    );
  }

  test(
    'total budget round trips with exactly five columns and a null category',
    () {
      final budget = Budget(
        id: 'budget-1',
        year: 2026,
        month: 7,
        categoryId: null,
        monthlyLimitCents: 12345,
      );
      final data = BudgetMapper.toMap(budget);
      expect(data, row);
      final restored = BudgetMapper.fromMap(data);
      expect(restored.id, budget.id);
      expect(restored.year, budget.year);
      expect(restored.month, budget.month);
      expect(restored.categoryId, isNull);
      expect(restored.isTotal, isTrue);
      expect(restored.monthlyLimitCents, budget.monthlyLimitCents);
    },
  );

  for (final category in ExpenseCategoryCatalog.all) {
    test('round trips ${category.id} as a category-specific budget', () {
      final data = {...row, 'category_id': category.id};
      final budget = BudgetMapper.fromMap(data);
      expect(budget.categoryId, category.id);
      expect(budget.isCategorySpecific, isTrue);
      expect(BudgetMapper.toMap(budget), data);
    });
  }

  test('preserves zero, single cents and integers beyond double precision', () {
    for (final cents in [0, 1, 9007199254740993]) {
      final budget = BudgetMapper.fromMap({
        ...row,
        'monthly_limit_cents': cents,
      });
      expect(budget.monthlyLimitCents, cents);
      final stored = BudgetMapper.toMap(budget)['monthly_limit_cents'];
      expect(stored, isA<int>());
      expect(stored, cents);
    }
  });

  test(
    'preserves January, December and positive years without a date conversion',
    () {
      for (final (year, month) in [(1, 1), (9999, 12), (10000, 1)]) {
        final data = {...row, 'year': year, 'month': month};
        final budget = BudgetMapper.fromMap(data);
        expect(budget.year, year);
        expect(budget.month, month);
        expect(BudgetMapper.toMap(budget), data);
      }
    },
  );

  test(
    'preserves nonblank IDs exactly, including case and surrounding spaces',
    () {
      const id = '  Budget-AbC  ';
      final budget = BudgetMapper.fromMap({...row, 'id': id});
      expect(budget.id, id);
      expect(BudgetMapper.toMap(budget)['id'], id);
    },
  );

  test('identifies every missing column including category_id', () {
    for (final column in row.keys) {
      final data = {...row}..remove(column);
      expect(
        () => BudgetMapper.fromMap(data),
        throwsA(
          isA<FormatException>().having(
            (error) => error.message,
            'message',
            contains(column),
          ),
        ),
      );
    }
  });

  test('rejects incorrect Dart types and null in required columns', () {
    for (final column in row.keys) {
      if (column != 'category_id') reject(column, null);
      reject(column, false);
    }
    reject('id', 42);
    reject('category_id', 1);
    for (final column in ['year', 'month', 'monthly_limit_cents']) {
      reject(column, '1');
      reject(column, 1.0);
      reject(column, 1.5);
    }
  });

  test('rejects unknown, blank and inexact category IDs without fallback', () {
    for (final id in ['travel', '', ' ', 'Coffee', ' coffee', 'coffee ']) {
      reject('category_id', id);
    }
  });

  test('rejects invalid years and months', () {
    for (final year in [0, -1]) {
      reject('year', year);
    }
    for (final month in [-1, 0, 13]) {
      reject('month', month);
    }
  });

  test('rejects negative limits', () {
    reject('monthly_limit_cents', -1);
  });

  test('rejects blank IDs', () {
    for (final id in ['', ' ', '\t\n']) {
      reject('id', id);
    }
  });
}
