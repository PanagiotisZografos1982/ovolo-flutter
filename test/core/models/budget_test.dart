import 'package:flutter_test/flutter_test.dart';
import 'package:ovolo/core/models/budget.dart';
import 'package:ovolo/core/models/expense_category.dart';

void main() {
  Budget makeBudget({
    String id = 'budget-42',
    int year = 2026,
    int month = 7,
    String? categoryId,
    int cents = 12345,
  }) => Budget(
    id: id,
    year: year,
    month: month,
    categoryId: categoryId,
    monthlyLimitCents: cents,
  );

  test('null category covers the entire calendar month', () {
    final budget = makeBudget();
    expect(budget.id, 'budget-42');
    expect(budget.year, 2026);
    expect(budget.month, 7);
    expect(budget.categoryId, isNull);
    expect(budget.isTotal, isTrue);
    expect(budget.isCategorySpecific, isFalse);
  });

  for (final category in ExpenseCategoryCatalog.all) {
    test('${category.id} creates a category-specific budget', () {
      final budget = makeBudget(categoryId: category.id);
      expect(budget.categoryId, category.id);
      expect(budget.isCategorySpecific, isTrue);
      expect(budget.isTotal, isFalse);
    });
  }

  test('uncategorized and total are distinct even at zero cents', () {
    final total = makeBudget(cents: 0);
    final uncategorized = makeBudget(
      id: 'budget-43',
      categoryId: ExpenseCategoryCatalog.uncategorized.id,
      cents: 0,
    );
    expect(total.isTotal, isTrue);
    expect(uncategorized.isTotal, isFalse);
    expect(uncategorized.categoryId, 'uncategorized');
    expect(uncategorized.monthlyLimitCents, 0);
  });

  test('preserves zero, single cents and larger integer amounts exactly', () {
    for (final cents in [0, 1, 1299, 123456789]) {
      expect(makeBudget(cents: cents).monthlyLimitCents, cents);
    }
  });

  test('rejects negative limits', () {
    expect(() => makeBudget(cents: -1), throwsArgumentError);
  });

  test('rejects empty and whitespace-only budget IDs', () {
    for (final id in ['', ' ', '\t\n']) {
      expect(() => makeBudget(id: id), throwsArgumentError);
    }
  });

  test('rejects blank, unknown, incorrectly cased and padded category IDs', () {
    for (final id in ['', '  ', 'travel', 'Food', 'FOOD', ' food', 'food ']) {
      expect(() => makeBudget(categoryId: id), throwsArgumentError);
    }
  });

  test('year starts at one', () {
    expect(makeBudget(year: 1).year, 1);
    for (final year in [0, -1]) {
      expect(() => makeBudget(year: year), throwsArgumentError);
    }
  });

  test('accepts January through December without shifting the period', () {
    for (var month = 1; month <= 12; month++) {
      expect(makeBudget(month: month).month, month);
    }
  });

  test('rejects months outside the calendar range', () {
    for (final month in [-1, 0, 13]) {
      expect(() => makeBudget(month: month), throwsArgumentError);
    }
  });

  for (final scope in [null, ExpenseCategoryCatalog.food.id]) {
    test('copyWith preserves identity and scope for ${scope ?? "total"}', () {
      final original = makeBudget(categoryId: scope);
      final edited = original.copyWith(monthlyLimitCents: 999);
      expect(edited.id, original.id);
      expect(edited.year, original.year);
      expect(edited.month, original.month);
      expect(edited.categoryId, scope);
      expect(edited.monthlyLimitCents, 999);
      expect(original.monthlyLimitCents, 12345);
    });
  }

  test('copyWith accepts an explicit zero limit', () {
    final original = makeBudget();
    expect(original.copyWith(monthlyLimitCents: 0).monthlyLimitCents, 0);
    expect(original.monthlyLimitCents, 12345);
  });

  test('copyWith rejects a negative limit and preserves the original', () {
    final original = makeBudget(cents: 0);
    expect(() => original.copyWith(monthlyLimitCents: -1), throwsArgumentError);
    expect(original.monthlyLimitCents, 0);
  });
}
