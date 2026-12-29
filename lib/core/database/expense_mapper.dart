import '../models/expense.dart';
import '../models/expense_category.dart';
import '../models/expense_draft.dart';
import '../models/expense_entry_method.dart';

/// Converts confirmed expenses to and from complete SQLite rows.
final class ExpenseMapper {
  ExpenseMapper._();

  static Map<String, Object?> toMap(Expense expense) => {
    'id': expense.id,
    'amount_cents': expense.amountCents,
    'merchant': expense.merchant,
    'category_id': _category(expense.categoryId),
    'expense_date': _formatDay(expense.date),
    'entry_method': switch (expense.entryMethod) {
      ExpenseEntryMethod.manual => 'manual',
      ExpenseEntryMethod.camera => 'camera',
      ExpenseEntryMethod.voice => 'voice',
    },
    'latitude': expense.latitude,
    'longitude': expense.longitude,
    'created_at_us': expense.createdAt.microsecondsSinceEpoch,
    'updated_at_us': expense.updatedAt.microsecondsSinceEpoch,
  };

  /// Throws [FormatException] for missing, mistyped or invalid stored fields.
  static Expense fromMap(Map<String, Object?> row) {
    T read<T>(String column) {
      if (!row.containsKey(column)) {
        throw FormatException('Missing expense column: $column');
      }
      final value = row[column];
      if (value is! T) {
        throw FormatException('Expected $T for $column');
      }
      return value;
    }

    DateTime timestamp(String column) {
      final micros = read<int>(column);
      try {
        return DateTime.fromMicrosecondsSinceEpoch(micros, isUtc: true);
      } on ArgumentError {
        throw FormatException('Timestamp out of range: $column');
      }
    }

    final draft = ExpenseDraft(
      amountCents: read<int>('amount_cents'),
      merchant: read<String>('merchant'),
      categoryId: _category(read<String>('category_id')),
      date: _parseDay(read<String>('expense_date')),
      entryMethod: switch (read<String>('entry_method')) {
        'manual' => ExpenseEntryMethod.manual,
        'camera' => ExpenseEntryMethod.camera,
        'voice' => ExpenseEntryMethod.voice,
        _ => throw const FormatException('Unknown entry_method'),
      },
      latitude: read<double?>('latitude'),
      longitude: read<double?>('longitude'),
    );
    try {
      return Expense.fromDraft(
        draft: draft,
        id: read<String>('id'),
        createdAt: timestamp('created_at_us'),
        updatedAt: timestamp('updated_at_us'),
      );
    } on ArgumentError catch (error) {
      final reason = error.name == 'draft' ? error.invalidValue : error.name;
      throw FormatException('Invalid expense: $reason');
    }
  }

  static String _category(String id) {
    if (!ExpenseCategoryCatalog.containsId(id)) {
      throw const FormatException('Unknown category_id');
    }
    return id;
  }

  static String _formatDay(DateTime date) {
    if (date.year < 1 || date.year > 9999) {
      throw const FormatException('expense_date year must be 0001..9999');
    }
    return '${date.year.toString().padLeft(4, '0')}-'
        '${date.month.toString().padLeft(2, '0')}-'
        '${date.day.toString().padLeft(2, '0')}';
  }

  static DateTime _parseDay(String value) {
    if (!RegExp(r'^[0-9]{4}-[0-9]{2}-[0-9]{2}$').hasMatch(value)) {
      throw const FormatException('Expected YYYY-MM-DD for expense_date');
    }
    final date = DateTime(
      int.parse(value.substring(0, 4)),
      int.parse(value.substring(5, 7)),
      int.parse(value.substring(8)),
    );
    // DateTime normalizes impossible dates such as February 30.
    if (_formatDay(date) != value) {
      throw const FormatException('Invalid calendar day for expense_date');
    }
    return date;
  }
}
