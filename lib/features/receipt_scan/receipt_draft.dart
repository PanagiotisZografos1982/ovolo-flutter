import '../../core/models/expense_draft.dart';
import '../../core/models/expense_entry_method.dart';
import 'parsing/receipt_date.dart';
import 'parsing/receipt_merchant.dart';
import 'parsing/receipt_text.dart';
import 'parsing/receipt_total.dart';

/// Turns recognized receipt text into a draft that the user still confirms.
///
/// What is not found stays null. The category and the location are not read
/// from the receipt, and [today] is only the latest accepted receipt date.
ExpenseDraft receiptDraftFromText(String text, {required DateTime today}) {
  final lines = parseReceiptLines(text);
  return ExpenseDraft(
    entryMethod: ExpenseEntryMethod.camera,
    amountCents: findReceiptTotal(lines),
    merchant: findReceiptMerchant(lines),
    date: findReceiptDate(lines, today: today),
  );
}
