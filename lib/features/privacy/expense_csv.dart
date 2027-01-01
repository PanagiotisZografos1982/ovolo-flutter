import '../../core/models/expense.dart';
import '../dashboard/dashboard_data.dart' show categoryLabel;
import '../expense_entry/widgets/expense_date_field.dart'
    show formatExpenseDate;

/// Writes [expenses] as CSV, one line each, in the given order.
///
/// Greek Excel expects semicolons between columns, a decimal comma and a byte
/// order mark before Greek text.
String expensesToCsv(Iterable<Expense> expenses) {
  final csv = StringBuffer('\uFEFFΗμερομηνία;Κατάστημα;Κατηγορία;Ποσό (€)\r\n');
  for (final expense in expenses) {
    final fields = [
      formatExpenseDate(expense.date),
      _textField(expense.merchant),
      _textField(categoryLabel(expense.categoryId)),
      _amount(expense.amountCents),
    ];
    csv.write('${fields.join(';')}\r\n');
  }
  return csv.toString();
}

String _amount(int cents) =>
    '${cents ~/ 100},${(cents % 100).toString().padLeft(2, '0')}';

String _textField(String value) {
  // Excel would run text that starts like a formula. The apostrophe stops it.
  final text = value.startsWith(RegExp(r'[=+\-@\t\r]')) ? "'$value" : value;
  if (!text.contains(RegExp('[;"\r\n]'))) return text;
  return '"${text.replaceAll('"', '""')}"';
}
