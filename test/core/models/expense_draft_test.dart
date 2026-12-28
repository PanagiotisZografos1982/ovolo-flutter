import 'package:flutter_test/flutter_test.dart';
import 'package:ovolo/core/models/expense_draft.dart';
import 'package:ovolo/core/models/expense_entry_method.dart';

void main() {
  final complete = ExpenseDraft(
    entryMethod: ExpenseEntryMethod.camera,
    amountCents: 450,
    merchant: 'Morning coffee',
    categoryId: 'food',
    date: DateTime(2026, 12, 28),
  );

  for (final method in ExpenseEntryMethod.values) {
    test('$method permits incomplete input and preserves its source', () {
      final draft = ExpenseDraft(entryMethod: method);
      expect(draft.isComplete, isFalse);
      expect(
        draft.validate(),
        unorderedEquals([
          ExpenseValidationIssue.missingAmount,
          ExpenseValidationIssue.missingMerchant,
          ExpenseValidationIssue.missingCategory,
          ExpenseValidationIssue.missingDate,
        ]),
      );
      final partial = draft.copyWith(amountCents: () => 1);
      expect(partial.entryMethod, method);
      expect(partial.categoryId, isNull);
      expect(
        partial.validate(),
        unorderedEquals([
          ExpenseValidationIssue.missingMerchant,
          ExpenseValidationIssue.missingCategory,
          ExpenseValidationIssue.missingDate,
        ]),
      );
    });
  }

  test('positive euro cents and a description are sufficient without GPS', () {
    expect(complete.validate(), isEmpty);
    expect(complete.isComplete, isTrue);
    expect(complete.copyWith(amountCents: () => 1).isComplete, isTrue);
  });

  test('calendar date keeps input day and discards time and UTC marker', () {
    final draft = complete.copyWith(
      date: () => DateTime.utc(2024, 2, 29, 23, 59),
    );
    expect(draft.date, DateTime(2024, 2, 29));
    expect(draft.date!.isUtc, isFalse);
  });

  test('zero and negative cents are invalid rather than missing', () {
    for (final amount in [0, -1]) {
      final draft = complete.copyWith(amountCents: () => amount);
      expect(draft.validate(), [ExpenseValidationIssue.invalidAmount]);
      expect(draft.isComplete, isFalse);
    }
  });

  test('blank merchant and category are invalid rather than missing', () {
    for (final blank in ['', ' \t ']) {
      final draft = complete.copyWith(
        merchant: () => blank,
        categoryId: () => blank,
      );
      expect(
        draft.validate(),
        unorderedEquals([
          ExpenseValidationIssue.invalidMerchant,
          ExpenseValidationIssue.invalidCategory,
        ]),
      );
    }
  });

  ExpenseDraft located(double? lat, double? lon) =>
      complete.copyWith(latitude: () => lat, longitude: () => lon);

  test('GPS accepts zero and inclusive boundaries', () {
    expect(located(0, 0).isComplete, isTrue);
    expect(located(-90, -180).isComplete, isTrue);
    expect(located(90, 180).isComplete, isTrue);
  });

  test('either missing coordinate prevents confirmation', () {
    for (final draft in [located(0, null), located(null, 0)]) {
      expect(draft.validate(), [ExpenseValidationIssue.incompleteCoordinates]);
    }
  });

  test('out-of-range coordinates are reported independently', () {
    for (final sign in [-1, 1]) {
      expect(located(sign * 90.01, 0).validate(), [
        ExpenseValidationIssue.invalidLatitude,
      ]);
      expect(located(0, sign * 180.01).validate(), [
        ExpenseValidationIssue.invalidLongitude,
      ]);
    }
  });

  test('both coordinates reject NaN and infinities', () {
    for (final value in [
      double.nan,
      double.infinity,
      double.negativeInfinity,
    ]) {
      expect(
        located(value, value).validate(),
        unorderedEquals([
          ExpenseValidationIssue.invalidLatitude,
          ExpenseValidationIssue.invalidLongitude,
        ]),
      );
    }
  });

  test(
    'editing preserves omitted fields and leaves the original unchanged',
    () {
      final edited = complete.copyWith(
        merchant: () => 'Bakery',
        categoryId: () => 'groceries',
      );
      expect(edited.merchant, 'Bakery');
      expect(edited.categoryId, 'groceries');
      expect(edited.amountCents, 450);
      expect(edited.date, complete.date);
      expect(complete.merchant, 'Morning coffee');
      expect(complete.categoryId, 'food');
    },
  );

  test(
    'all nullable values can be cleared without changing the source draft',
    () {
      final original = located(38, 23);
      final cleared = original.copyWith(
        amountCents: () => null,
        merchant: () => null,
        categoryId: () => null,
        date: () => null,
        latitude: () => null,
        longitude: () => null,
      );
      expect(cleared.entryMethod, ExpenseEntryMethod.camera);
      expect(cleared.amountCents, isNull);
      expect(cleared.merchant, isNull);
      expect(cleared.categoryId, isNull);
      expect(cleared.date, isNull);
      expect(cleared.latitude, isNull);
      expect(cleared.longitude, isNull);
      expect(original.isComplete, isTrue);
      expect(original.latitude, 38);
      expect(original.longitude, 23);
    },
  );
}
