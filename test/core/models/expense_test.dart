import 'package:flutter_test/flutter_test.dart';
import 'package:ovolo/core/models/expense.dart';
import 'package:ovolo/core/models/expense_draft.dart';
import 'package:ovolo/core/models/expense_entry_method.dart';

void main() {
  final created = DateTime.utc(2026, 12, 28, 12);
  final later = created.add(const Duration(minutes: 5));
  final earlier = created.subtract(const Duration(microseconds: 1));

  ExpenseDraft draft([ExpenseEntryMethod method = ExpenseEntryMethod.camera]) =>
      ExpenseDraft(
        entryMethod: method,
        amountCents: 1299,
        merchant: 'Lunch',
        categoryId: 'food',
        date: DateTime.utc(2024, 2, 29, 23, 59),
      );

  Expense confirm(
    ExpenseDraft input, {
    String id = 'exp-42',
    DateTime? createdAt,
    DateTime? updatedAt,
  }) => Expense.fromDraft(
    draft: input,
    id: id,
    createdAt: createdAt ?? created,
    updatedAt: updatedAt ?? created,
  );

  for (final method in ExpenseEntryMethod.values) {
    test('confirms $method without GPS and preserves source on edit', () {
      final expense = confirm(draft(method));
      expect(expense.id, 'exp-42');
      expect(expense.amountCents, 1299);
      expect(expense.merchant, 'Lunch');
      expect(expense.categoryId, 'food');
      expect(expense.entryMethod, method);
      expect(expense.latitude, isNull);
      expect(expense.longitude, isNull);
      expect(expense.createdAt, created);
      expect(expense.updatedAt, created);
      expect(
        expense.copyWith(updatedAt: later, merchant: 'Cafe').entryMethod,
        method,
      );
    });
  }

  test('rejects missing required fields and blank merchant or category', () {
    for (final invalid in [
      draft().copyWith(amountCents: () => null),
      draft().copyWith(merchant: () => null),
      draft().copyWith(categoryId: () => null),
      draft().copyWith(date: () => null),
      draft().copyWith(merchant: () => '  '),
      draft().copyWith(categoryId: () => '\t'),
    ]) {
      expect(() => confirm(invalid), throwsArgumentError);
    }
  });

  test('preserves exact positive cents and rejects nonpositive amounts', () {
    for (final cents in [1, 123456789]) {
      expect(
        confirm(draft().copyWith(amountCents: () => cents)).amountCents,
        cents,
      );
    }
    for (final cents in [0, -1]) {
      expect(
        () => confirm(draft().copyWith(amountCents: () => cents)),
        throwsArgumentError,
      );
    }
  });

  test('rejects empty and whitespace-only IDs', () {
    for (final id in ['', ' \t ']) {
      expect(() => confirm(draft(), id: id), throwsArgumentError);
    }
  });

  Expense located(double? lat, double? lon) =>
      confirm(draft().copyWith(latitude: () => lat, longitude: () => lon));

  test('preserves zero coordinates and geographical boundaries', () {
    for (final (lat, lon) in [(0.0, 0.0), (-90.0, 180.0), (90.0, -180.0)]) {
      final expense = located(lat, lon);
      expect(expense.latitude, lat);
      expect(expense.longitude, lon);
    }
  });

  test('rejects unpaired, out-of-range and nonfinite coordinates', () {
    for (final value in <double?>[
      null,
      double.nan,
      double.infinity,
      double.negativeInfinity,
    ]) {
      expect(() => located(value, 0), throwsArgumentError);
      expect(() => located(0, value), throwsArgumentError);
    }
    expect(() => located(-90.1, 0), throwsArgumentError);
    expect(() => located(0, 180.1), throwsArgumentError);
  });

  test('retains the input calendar day without timezone conversion', () {
    final expense = confirm(draft());
    expect(expense.date, DateTime(2024, 2, 29));
    expect(expense.date.isUtc, isFalse);
  });

  test('requires UTC timestamps even for equivalent local instants', () {
    expect(
      () => confirm(draft(), createdAt: created.toLocal()),
      throwsArgumentError,
    );
    expect(
      () => confirm(draft(), updatedAt: later.toLocal()),
      throwsArgumentError,
    );
  });

  test(
    'accepts equal or later updates and rejects updates before creation',
    () {
      expect(confirm(draft()).updatedAt, created);
      expect(confirm(draft(), updatedAt: later).updatedAt, later);
      expect(() => confirm(draft(), updatedAt: earlier), throwsArgumentError);
    },
  );

  test('edits preserve identity, omitted GPS and the original expense', () {
    final original = located(38, 23);
    final edited = original.copyWith(
      updatedAt: later,
      amountCents: 500,
      merchant: 'Train',
      categoryId: 'travel',
      date: DateTime.utc(2026, 1, 1, 23),
    );
    expect(edited.id, original.id);
    expect(edited.entryMethod, original.entryMethod);
    expect(edited.createdAt, created);
    expect(edited.updatedAt, later);
    expect(edited.amountCents, 500);
    expect(edited.merchant, 'Train');
    expect(edited.categoryId, 'travel');
    expect(edited.date, DateTime(2026, 1, 1));
    expect(edited.latitude, 38);
    expect(edited.longitude, 23);
    expect(original.amountCents, 1299);
    expect(original.merchant, 'Lunch');
    expect(original.categoryId, 'food');
    expect(original.date, DateTime(2024, 2, 29));
    expect(original.updatedAt, created);
  });

  test('adds and clears a GPS pair without mutating earlier values', () {
    final original = confirm(draft());
    final tagged = original.copyWith(
      updatedAt: later,
      latitude: () => 0,
      longitude: () => 23,
    );
    final cleared = tagged.copyWith(
      updatedAt: later,
      latitude: () => null,
      longitude: () => null,
    );
    expect(original.latitude, isNull);
    expect(original.longitude, isNull);
    expect(tagged.latitude, 0);
    expect(tagged.longitude, 23);
    expect(cleared.latitude, isNull);
    expect(cleared.longitude, isNull);
    expect(cleared.amountCents, original.amountCents);
  });

  test('edits revalidate content, GPS and update time', () {
    final original = located(38, 23);
    for (final edit in [
      () => original.copyWith(updatedAt: earlier),
      () => original.copyWith(updatedAt: later.toLocal()),
      () => original.copyWith(updatedAt: later, amountCents: 0),
      () => original.copyWith(updatedAt: later, merchant: ' '),
      () => original.copyWith(updatedAt: later, categoryId: ''),
      () => original.copyWith(updatedAt: later, latitude: () => null),
      () => original.copyWith(updatedAt: later, longitude: () => double.nan),
    ]) {
      expect(edit, throwsArgumentError);
    }
  });
}
