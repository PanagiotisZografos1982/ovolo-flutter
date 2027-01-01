import 'package:flutter_test/flutter_test.dart';
import 'package:ovolo/core/models/expense.dart';
import 'package:ovolo/core/models/expense_draft.dart';
import 'package:ovolo/core/models/expense_entry_method.dart';
import 'package:ovolo/features/privacy/expense_csv.dart';

void main() {
  const header = '\uFEFFΗμερομηνία;Κατάστημα;Κατηγορία;Ποσό (€)\r\n';
  final timestamp = DateTime.utc(2027);

  Expense expense({
    String merchant = 'Καφέ Γωνία',
    String categoryId = 'coffee',
    int amountCents = 570,
    DateTime? date,
  }) => Expense.fromDraft(
    draft: ExpenseDraft(
      entryMethod: ExpenseEntryMethod.manual,
      amountCents: amountCents,
      merchant: merchant,
      categoryId: categoryId,
      date: date ?? DateTime(2027, 1, 2),
    ),
    id: 'expense',
    createdAt: timestamp,
    updatedAt: timestamp,
  );

  String merchantField(String merchant) {
    final row = expensesToCsv([expense(merchant: merchant)])
        .substring(header.length);
    return row.substring('2/1/2027;'.length, row.indexOf(';Καφές;'));
  }

  test('writes only the header when there are no expenses', () {
    expect(expensesToCsv([]), header);
  });

  test('writes one line per expense in the given order', () {
    final csv = expensesToCsv([
      expense(),
      expense(
        merchant: 'Σκλαβενίτης',
        categoryId: 'supermarket',
        amountCents: 123405,
        date: DateTime(2026, 12, 31),
      ),
    ]);

    expect(
      csv,
      '${header}2/1/2027;Καφέ Γωνία;Καφές;5,70\r\n'
      '31/12/2026;Σκλαβενίτης;Σούπερ-Μάρκετ;1234,05\r\n',
    );
  });

  test('always writes two decimals', () {
    expect(expensesToCsv([expense(amountCents: 5)]), endsWith(';0,05\r\n'));
    expect(expensesToCsv([expense(amountCents: 200)]), endsWith(';2,00\r\n'));
  });

  test('quotes text that would break the columns', () {
    expect(merchantField('Α;Β'), '"Α;Β"');
    expect(merchantField('Το "Στέκι"'), '"Το ""Στέκι"""');
    expect(merchantField('Α\nΒ'), '"Α\nΒ"');
  });

  test('does not let text run as a formula', () {
    expect(merchantField('=1+1'), "'=1+1");
    expect(merchantField('-50% Shop'), "'-50% Shop");
    expect(merchantField('@home;x'), '"\'@home;x"');
    expect(merchantField('Α-Β'), 'Α-Β');
  });
}
