import 'package:flutter_test/flutter_test.dart';
import 'package:ovolo/core/models/expense_draft.dart';
import 'package:ovolo/features/expense_entry/expense_validation_messages.dart';

void main() {
  test('every validation issue has a non-empty Greek message', () {
    for (final issue in ExpenseValidationIssue.values) {
      expect(expenseValidationMessage(issue).trim(), isNotEmpty);
    }
  });

  test('missingAmount shows the 5,70 example', () {
    expect(
      expenseValidationMessage(ExpenseValidationIssue.missingAmount),
      contains('5,70'),
    );
  });
}
