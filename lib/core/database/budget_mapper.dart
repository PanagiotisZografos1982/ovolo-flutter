import '../models/budget.dart';

/// Converts validated budgets to and from complete SQLite rows.
final class BudgetMapper {
  BudgetMapper._();

  static Map<String, Object?> toMap(Budget budget) => {
    'id': budget.id,
    'year': budget.year,
    'month': budget.month,
    'category_id': budget.categoryId,
    'monthly_limit_cents': budget.monthlyLimitCents,
  };

  /// Throws [FormatException] for missing, mistyped or invalid stored fields.
  static Budget fromMap(Map<String, Object?> row) {
    T read<T>(String column) {
      if (!row.containsKey(column)) {
        throw FormatException('Missing budget column: $column');
      }
      final value = row[column];
      if (value is! T) {
        throw FormatException('Expected $T for $column');
      }
      return value;
    }

    try {
      return Budget(
        id: read<String>('id'),
        year: read<int>('year'),
        month: read<int>('month'),
        categoryId: read<String?>('category_id'),
        monthlyLimitCents: read<int>('monthly_limit_cents'),
      );
    } on ArgumentError catch (error) {
      throw FormatException('Invalid budget ${error.name}: ${error.message}');
    }
  }
}
