import 'package:flutter_test/flutter_test.dart';
import 'package:ovolo/core/models/expense.dart';
import 'package:ovolo/core/models/expense_draft.dart';
import 'package:ovolo/core/models/expense_entry_method.dart';
import 'package:ovolo/features/receipt_scan/receipt_category_suggestion.dart';

void main() {
  final timestamp = DateTime.utc(2026, 12, 31);
  const merchant = 'ΤΟ ΣΤΕΚΙ';

  Expense expense(String categoryId, {String merchant = merchant}) =>
      Expense.fromDraft(
        draft: ExpenseDraft(
          entryMethod: ExpenseEntryMethod.manual,
          amountCents: 250,
          merchant: merchant,
          categoryId: categoryId,
          date: DateTime(2026, 12, 31),
        ),
        id: 'expense',
        createdAt: timestamp,
        updatedAt: timestamp,
      );

  void expectSuggestion(
    ReceiptCategorySuggestion? suggestion,
    String categoryId,
    int count,
  ) {
    expect(suggestion?.categoryId, categoryId);
    expect(suggestion?.count, count);
  }

  group('suggestReceiptCategory chooses the category', () {
    test('when there is only one', () {
      expectSuggestion(
        suggestReceiptCategory(merchant, [expense('food'), expense('food')]),
        'food',
        2,
      );
    });

    test('that is the most frequent, in any list order', () {
      final expenses = [
        expense('food'),
        expense('coffee'),
        expense('supermarket'),
        expense('coffee'),
      ];
      expectSuggestion(suggestReceiptCategory(merchant, expenses), 'coffee', 2);
      expectSuggestion(
        suggestReceiptCategory(merchant, expenses.reversed.toList()),
        'coffee',
        2,
      );
    });

    test('ignoring other merchants', () {
      expectSuggestion(
        suggestReceiptCategory(merchant, [
          expense('coffee'),
          expense('food', merchant: 'ΑΡΤΟΠΟΙΕΙΟ'),
          expense('food', merchant: 'ΑΡΤΟΠΟΙΕΙΟ'),
        ]),
        'coffee',
        1,
      );
    });

    test('ignoring uncategorized and unknown categories', () {
      expectSuggestion(
        suggestReceiptCategory(merchant, [
          expense('uncategorized'),
          expense('uncategorized'),
          expense('unknown'),
          expense('unknown'),
          expense('coffee'),
        ]),
        'coffee',
        1,
      );
    });

    test('despite a tie below the first place', () {
      expectSuggestion(
        suggestReceiptCategory(merchant, [
          expense('food'),
          expense('supermarket'),
          expense('coffee'),
          expense('coffee'),
        ]),
        'coffee',
        2,
      );
    });
  });

  group('suggestReceiptCategory treats as the same merchant', () {
    const cases = {
      'case, accents and dots': (
        'ΥΠΕΡΑΓΟΡΑ ΘΑΛΑΣΣΑ Α.Ε.',
        'Υπεραγορά Θάλασσα ΑΕ',
      ),
      'spaces': ('ΤΟ  ΣΤΕΚΙ Α. Ε.', 'ΤΟΣΤΕΚΙ ΑΕ'),
      // The first name is written with Latin letters.
      'Latin lookalikes': ('KABA', 'ΚΑΒΑ'),
    };
    for (final MapEntry(key: description, value: (scanned, saved))
        in cases.entries) {
      test(description, () {
        expectSuggestion(
          suggestReceiptCategory(scanned, [expense('food', merchant: saved)]),
          'food',
          1,
        );
      });
    }
  });

  group('suggestReceiptCategory returns null for', () {
    test('a tie, in any list order', () {
      final expenses = [expense('food'), expense('coffee')];
      expect(suggestReceiptCategory(merchant, expenses), isNull);
      expect(
        suggestReceiptCategory(merchant, expenses.reversed.toList()),
        isNull,
      );
    });

    test('a similar but different name', () {
      final expenses = [
        expense('supermarket', merchant: 'ΥΠΕΡΑΓΟΡΑ ΘΑΛΑΣΣΑ ΑΕ'),
      ];
      for (final name in [
        'ΥΠΕΡΑΓΟΡΑ ΘΑΛΑΣΣΑ',
        'ΥΠΕΡΑΓΟΡΑ ΘΑΛΑΣΣΑ ΟΕ',
        'ΥΠΕΡΑΓΟΡΑ ΘΑΛΑΣΑ ΑΕ',
      ]) {
        expect(suggestReceiptCategory(name, expenses), isNull, reason: name);
      }
    });

    for (final id in ['uncategorized', 'unknown']) {
      test('only $id expenses', () {
        expect(suggestReceiptCategory(merchant, [expense(id)]), isNull);
      });
    }

    test('no expenses', () {
      expect(suggestReceiptCategory(merchant, []), isNull);
    });

    test('no merchant', () {
      expect(suggestReceiptCategory(null, [expense('food')]), isNull);
    });

    test('a name with only dots and spaces', () {
      expect(
        suggestReceiptCategory('. .', [expense('food', merchant: '...')]),
        isNull,
      );
    });
  });
}
