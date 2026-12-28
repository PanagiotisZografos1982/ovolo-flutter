import 'package:flutter_test/flutter_test.dart';
import 'package:ovolo/core/models/expense_category.dart';
import 'package:ovolo/core/models/expense_draft.dart';
import 'package:ovolo/core/models/expense_entry_method.dart';

void main() {
  const catalog = ExpenseCategoryCatalog.all;

  test('five stable IDs map to the expected keys in initial display order', () {
    expect(catalog, hasLength(5));
    expect(catalog.map((category) => (category.id, category.labelKey)), [
      ('coffee', 'categoryCoffee'),
      ('supermarket', 'categorySupermarket'),
      ('food', 'categoryFood'),
      ('transportation', 'categoryTransportation'),
      ('uncategorized', 'categoryUncategorized'),
    ]);
  });

  test(
    'IDs are lowercase and unique, and label keys are nonblank and unique',
    () {
      final ids = catalog.map((category) => category.id).toSet();
      final keys = catalog.map((category) => category.labelKey).toSet();
      expect(ids, hasLength(catalog.length));
      expect(ids, everyElement(matches(RegExp(r'^[a-z][a-z0-9_]*$'))));
      expect(keys, hasLength(catalog.length));
      expect(keys.map((key) => key.trim()), everyElement(isNotEmpty));
    },
  );

  test('every exact ID resolves to its catalog entry', () {
    for (final category in catalog) {
      expect(ExpenseCategoryCatalog.findById(category.id), same(category));
      expect(ExpenseCategoryCatalog.containsId(category.id), isTrue);
    }
  });

  test('unknown, blank and inexact IDs have no fallback', () {
    for (final id in [
      'travel',
      'unknown',
      '',
      '  ',
      'Coffee',
      'food ',
      ' FOOD',
    ]) {
      expect(ExpenseCategoryCatalog.findById(id), isNull);
      expect(ExpenseCategoryCatalog.containsId(id), isFalse);
    }
  });

  test('uncategorized appears exactly once', () {
    expect(
      catalog.where((category) => category.id == 'uncategorized').single,
      same(ExpenseCategoryCatalog.uncategorized),
    );
  });

  test('catalog rejects additions and replacement', () {
    expect(
      () => catalog.add(ExpenseCategoryCatalog.food),
      throwsUnsupportedError,
    );
    expect(
      () => catalog[0] = ExpenseCategoryCatalog.food,
      throwsUnsupportedError,
    );
  });

  final draft = ExpenseDraft(
    entryMethod: ExpenseEntryMethod.manual,
    amountCents: 250,
    merchant: 'Morning coffee',
    date: DateTime(2026, 12, 28),
  );

  test('missing and blank draft categories stay unresolved', () {
    expect(draft.copyWith().categoryId, isNull);
    expect(draft.validate(), [ExpenseValidationIssue.missingCategory]);
    final blank = draft.copyWith(categoryId: () => '  ');
    expect(blank.validate(), [ExpenseValidationIssue.invalidCategory]);
    expect(ExpenseCategoryCatalog.findById(blank.categoryId!), isNull);
  });

  test(
    'coffee and uncategorized can each be explicitly selected and cleared',
    () {
      for (final category in [
        ExpenseCategoryCatalog.coffee,
        ExpenseCategoryCatalog.uncategorized,
      ]) {
        final selected = draft.copyWith(categoryId: () => category.id);
        expect(selected.categoryId, category.id);
        expect(selected.isComplete, isTrue);
        expect(selected.copyWith(categoryId: () => null).validate(), [
          ExpenseValidationIssue.missingCategory,
        ]);
      }
      expect(draft.categoryId, isNull);
    },
  );
}
