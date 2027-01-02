import '../../../core/models/expense_category.dart';

/// Immutable recorded-spending breakdown for a single category within a period.
///
/// Unknown category IDs encountered in pure-Dart inputs are preserved with
/// [isKnownCategory] set to `false` so totals and counts remain accurate without
/// displaying raw unknown IDs in UI or emitting misleading category insights.
///
/// [shareBasisPoints] is rounded independently per category for display; shares
/// across categories may therefore not sum to exactly `10000` (`100%`).
final class CategoryHabitSummary {
  /// Creates a validated category habit summary.
  CategoryHabitSummary({
    required this.categoryId,
    required this.spentCents,
    required this.expenseCount,
    required this.activeDaysCount,
    required this.averagePerExpenseCents,
    required this.shareBasisPoints,
  }) : isKnownCategory = ExpenseCategoryCatalog.containsId(categoryId) {
    if (categoryId.trim().isEmpty) {
      throw ArgumentError.value(categoryId, 'categoryId', 'Must not be blank');
    }
    if (expenseCount < 1) {
      throw ArgumentError.value(
        expenseCount,
        'expenseCount',
        'Must be at least 1',
      );
    }
    if (spentCents < expenseCount) {
      throw ArgumentError.value(
        spentCents,
        'spentCents',
        'Must be at least expenseCount (1 cent minimum per expense)',
      );
    }
    if (activeDaysCount < 1 || activeDaysCount > expenseCount) {
      throw ArgumentError.value(
        activeDaysCount,
        'activeDaysCount',
        'Must be between 1 and expenseCount',
      );
    }
    if (averagePerExpenseCents < 1) {
      throw ArgumentError.value(
        averagePerExpenseCents,
        'averagePerExpenseCents',
        'Must be at least 1 cent',
      );
    }
    if (shareBasisPoints < 0 || shareBasisPoints > 10000) {
      throw ArgumentError.value(
        shareBasisPoints,
        'shareBasisPoints',
        'Must be between 0 and 10000',
      );
    }
  }

  /// Exact stored category identifier (from [ExpenseCategoryCatalog] when known).
  final String categoryId;

  /// Whether [categoryId] belongs to [ExpenseCategoryCatalog].
  final bool isKnownCategory;

  /// Sum of recorded expense amounts in this category in integer euro cents.
  final int spentCents;

  /// Number of recorded expenses in this category.
  final int expenseCount;

  /// Distinct local calendar days with at least one recorded expense here.
  final int activeDaysCount;

  /// Rounded average euro cents per recorded expense in this category.
  final int averagePerExpenseCents;

  /// Independently rounded share of period total spending in basis points
  /// (`0..10000`, where `5000` represents `50.00%`). Threshold decisions must
  /// use exact integer ratios rather than this rounded display value.
  final int shareBasisPoints;

  /// Deterministic ordering: `spentCents DESC`, `expenseCount DESC`,
  /// `activeDaysCount DESC`, then `categoryId ASC`.
  static int compareDeterministic(
    CategoryHabitSummary a,
    CategoryHabitSummary b,
  ) {
    final spent = b.spentCents.compareTo(a.spentCents);
    if (spent != 0) return spent;
    final count = b.expenseCount.compareTo(a.expenseCount);
    if (count != 0) return count;
    final days = b.activeDaysCount.compareTo(a.activeDaysCount);
    if (days != 0) return days;
    return a.categoryId.compareTo(b.categoryId);
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is CategoryHabitSummary &&
          other.categoryId == categoryId &&
          other.isKnownCategory == isKnownCategory &&
          other.spentCents == spentCents &&
          other.expenseCount == expenseCount &&
          other.activeDaysCount == activeDaysCount &&
          other.averagePerExpenseCents == averagePerExpenseCents &&
          other.shareBasisPoints == shareBasisPoints;

  @override
  int get hashCode => Object.hash(
    categoryId,
    isKnownCategory,
    spentCents,
    expenseCount,
    activeDaysCount,
    averagePerExpenseCents,
    shareBasisPoints,
  );

  @override
  String toString() =>
      'CategoryHabitSummary(id: $categoryId, known: $isKnownCategory, '
      'spentCents: $spentCents, count: $expenseCount, '
      'shareBps: $shareBasisPoints)';
}
