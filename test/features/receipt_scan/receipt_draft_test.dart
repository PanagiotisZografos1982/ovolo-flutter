import 'package:flutter_test/flutter_test.dart';
import 'package:ovolo/core/models/expense_draft.dart';
import 'package:ovolo/core/models/expense_entry_method.dart';
import 'package:ovolo/features/receipt_scan/receipt_draft.dart';

void main() {
  final today = DateTime(2026, 12, 31);
  const name = 'ΤΟ ΣΤΕΚΙ';
  const date = '30/12/2026';
  const total = 'ΣΥΝΟΛΟ 12,50';

  ExpenseDraft draftOf(List<String> lines) =>
      receiptDraftFromText(lines.join('\n'), today: today);

  void expectFields(
    ExpenseDraft draft, {
    int? amountCents,
    String? merchant,
    DateTime? date,
  }) {
    expect(draft.entryMethod, ExpenseEntryMethod.camera);
    expect(draft.amountCents, amountCents);
    expect(draft.merchant, merchant);
    expect(draft.date, date);
    expect(draft.categoryId, isNull);
    expect(draft.latitude, isNull);
    expect(draft.longitude, isNull);
  }

  group('receiptDraftFromText', () {
    test('fills the amount, merchant and date of a full receipt', () {
      expectFields(
        draftOf([name, 'ΑΦΜ 000000000', date, 'ΚΑΦΕΣ 12,50', total]),
        amountCents: 1250,
        merchant: name,
        date: DateTime(2026, 12, 30),
      );
    });

    test('leaves only a missing amount null', () {
      expectFields(
        draftOf([name, date]),
        merchant: name,
        date: DateTime(2026, 12, 30),
      );
    });

    test('leaves only a missing merchant null', () {
      expectFields(
        draftOf([date, total]),
        amountCents: 1250,
        date: DateTime(2026, 12, 30),
      );
    });

    test('leaves a missing date null instead of using today', () {
      expectFields(draftOf([name, total]), amountCents: 1250, merchant: name);
    });

    test('finds nothing in empty text', () {
      expectFields(draftOf([]));
    });

    test('finds nothing in unrelated text', () {
      expectFields(draftOf(['~| 1l .; --', '12 34', '?']));
    });

    test('is not complete without a category', () {
      final draft = draftOf([name, date, total]);

      expect(draft.isComplete, isFalse);
      expect(draft.validate(), [ExpenseValidationIssue.missingCategory]);
    });
  });
}
