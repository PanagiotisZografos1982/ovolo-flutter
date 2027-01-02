import '../../../core/models/expense_category.dart';

/// Immutable summary of recorded low-value expenses (`<= thresholdCents`) within
/// a selected period.
///
/// Always captures accurate counts and totals even when below the recurring
/// pattern threshold; [qualifiesAsRecurringPattern] indicates whether the
/// approved frequency, distinct-day, and total-amount heuristics were met.
final class SmallRecurringPattern {
  /// Creates a validated small recurring expense pattern summary.
  SmallRecurringPattern({
    required this.thresholdCents,
    required this.expenseCount,
    required this.distinctDaysCount,
    required this.totalSpentCents,
    required this.shareOfTotalSpentBasisPoints,
    required this.shareOfTotalCountBasisPoints,
    required this.dominantCategoryId,
    required this.qualifiesAsRecurringPattern,
  }) {
    if (thresholdCents < 1) {
      throw ArgumentError.value(
        thresholdCents,
        'thresholdCents',
        'Must be at least 1 cent',
      );
    }
    if (expenseCount < 0) {
      throw ArgumentError.value(
        expenseCount,
        'expenseCount',
        'Must be nonnegative',
      );
    }
    if (totalSpentCents < 0) {
      throw ArgumentError.value(
        totalSpentCents,
        'totalSpentCents',
        'Must be nonnegative',
      );
    }
    if (shareOfTotalSpentBasisPoints < 0 ||
        shareOfTotalSpentBasisPoints > 10000) {
      throw ArgumentError.value(
        shareOfTotalSpentBasisPoints,
        'shareOfTotalSpentBasisPoints',
        'Must be between 0 and 10000',
      );
    }
    if (shareOfTotalCountBasisPoints < 0 ||
        shareOfTotalCountBasisPoints > 10000) {
      throw ArgumentError.value(
        shareOfTotalCountBasisPoints,
        'shareOfTotalCountBasisPoints',
        'Must be between 0 and 10000',
      );
    }

    if (expenseCount == 0) {
      if (distinctDaysCount != 0 ||
          totalSpentCents != 0 ||
          shareOfTotalSpentBasisPoints != 0 ||
          shareOfTotalCountBasisPoints != 0 ||
          dominantCategoryId != null ||
          qualifiesAsRecurringPattern) {
        throw ArgumentError(
          'Non-zero counts, shares, dominant category, or qualification are '
          'invalid when expenseCount is 0',
        );
      }
      return;
    }

    if (distinctDaysCount < 1 || distinctDaysCount > expenseCount) {
      throw ArgumentError.value(
        distinctDaysCount,
        'distinctDaysCount',
        'Must be between 1 and expenseCount',
      );
    }
    final maxPossibleCents =
        BigInt.from(expenseCount) * BigInt.from(thresholdCents);
    if (totalSpentCents < expenseCount ||
        BigInt.from(totalSpentCents) > maxPossibleCents) {
      throw ArgumentError.value(
        totalSpentCents,
        'totalSpentCents',
        'Must be between expenseCount and expenseCount * thresholdCents',
      );
    }
    if (dominantCategoryId == null || dominantCategoryId!.trim().isEmpty) {
      throw ArgumentError.value(
        dominantCategoryId,
        'dominantCategoryId',
        'Must be non-blank when expenseCount > 0',
      );
    }
  }

  /// Convenience factory for a period with zero qualifying small expenses.
  factory SmallRecurringPattern.empty({required int thresholdCents}) =>
      SmallRecurringPattern(
        thresholdCents: thresholdCents,
        expenseCount: 0,
        distinctDaysCount: 0,
        totalSpentCents: 0,
        shareOfTotalSpentBasisPoints: 0,
        shareOfTotalCountBasisPoints: 0,
        dominantCategoryId: null,
        qualifiesAsRecurringPattern: false,
      );

  /// Inclusive euro-cent threshold defining a low-value expense (`1000` = `10 €`).
  final int thresholdCents;

  /// Number of recorded expenses with `amountCents <= thresholdCents`.
  final int expenseCount;

  /// Distinct local calendar days containing at least one low-value expense.
  final int distinctDaysCount;

  /// Cumulative euro cents across recorded low-value expenses.
  final int totalSpentCents;

  /// Independently rounded share of period total spending (`0..10000` bps).
  final int shareOfTotalSpentBasisPoints;

  /// Independently rounded share of period recorded expense count (`0..10000` bps).
  final int shareOfTotalCountBasisPoints;

  /// Most frequent category among low-value expenses, or `null` when empty.
  final String? dominantCategoryId;

  /// Whether the approved recurring small-expense heuristic thresholds were met.
  final bool qualifiesAsRecurringPattern;

  /// Whether [dominantCategoryId] belongs to [ExpenseCategoryCatalog].
  bool get isDominantCategoryKnown =>
      dominantCategoryId != null &&
      ExpenseCategoryCatalog.containsId(dominantCategoryId!);

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SmallRecurringPattern &&
          other.thresholdCents == thresholdCents &&
          other.expenseCount == expenseCount &&
          other.distinctDaysCount == distinctDaysCount &&
          other.totalSpentCents == totalSpentCents &&
          other.shareOfTotalSpentBasisPoints == shareOfTotalSpentBasisPoints &&
          other.shareOfTotalCountBasisPoints == shareOfTotalCountBasisPoints &&
          other.dominantCategoryId == dominantCategoryId &&
          other.qualifiesAsRecurringPattern == qualifiesAsRecurringPattern;

  @override
  int get hashCode => Object.hash(
    thresholdCents,
    expenseCount,
    distinctDaysCount,
    totalSpentCents,
    shareOfTotalSpentBasisPoints,
    shareOfTotalCountBasisPoints,
    dominantCategoryId,
    qualifiesAsRecurringPattern,
  );

  @override
  String toString() =>
      'SmallRecurringPattern(thresholdCents: $thresholdCents, '
      'count: $expenseCount, days: $distinctDaysCount, '
      'totalCents: $totalSpentCents, '
      'qualifies: $qualifiesAsRecurringPattern)';
}
