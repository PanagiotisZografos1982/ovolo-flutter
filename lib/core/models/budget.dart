import 'expense_category.dart';

/// A spending limit for one calendar month.
final class Budget {
  const Budget._({
    required this.id,
    required this.year,
    required this.month,
    required this.categoryId,
    required this.monthlyLimitCents,
  });

  factory Budget({
    required String id,
    required int year,
    required int month,
    required String? categoryId,
    required int monthlyLimitCents,
  }) {
    if (id.trim().isEmpty) {
      throw ArgumentError.value(id, 'id', 'Must not be blank');
    }
    if (year < 1) {
      throw ArgumentError.value(year, 'year', 'Must be positive');
    }
    if (month < 1 || month > 12) {
      throw ArgumentError.value(month, 'month', 'Must be between 1 and 12');
    }
    if (categoryId != null && !ExpenseCategoryCatalog.containsId(categoryId)) {
      throw ArgumentError.value(
        categoryId,
        'categoryId',
        'Unknown expense category',
      );
    }
    if (monthlyLimitCents < 0) {
      throw ArgumentError.value(
        monthlyLimitCents,
        'monthlyLimitCents',
        'Must be nonnegative',
      );
    }
    return Budget._(
      id: id,
      year: year,
      month: month,
      categoryId: categoryId,
      monthlyLimitCents: monthlyLimitCents,
    );
  }

  final String id;
  final int year;
  final int month;

  /// Null covers all expenses. Uncategorized has its own catalog ID.
  final String? categoryId;

  /// Euro cents. Zero represents an explicit zero-spending limit.
  final int monthlyLimitCents;

  bool get isTotal => categoryId == null;
  bool get isCategorySpecific => categoryId != null;

  Budget copyWith({required int monthlyLimitCents}) => Budget(
    id: id,
    year: year,
    month: month,
    categoryId: categoryId,
    monthlyLimitCents: monthlyLimitCents,
  );
}
