import 'habits_period.dart';

/// Immutable, validated product heuristics for A8 habits and behavioral insights.
///
/// These thresholds are transparent, deterministic product heuristics designed
/// to prevent noisy or premature insights on sparse data. They are not
/// scientifically validated financial-behavior classifications.
final class HabitsPolicy {
  /// Creates a validated habits policy. Defaults match the approved A8.2 policy.
  HabitsPolicy({
    this.smallExpenseThresholdCents = 1000,
    this.minInsightExpenseCount = 3,
    this.minInsightActiveDays = 2,
    this.maxDisplayedInsights = 3,
    this.minCurrentMonthComparisonDays = 3,
    this.minComparisonExpenseCountPerPeriod = 3,
    this.minComparisonDeltaCents = 1000,
    this.minComparisonChangePercent = 20,
    this.minSmallRecurringDistinctDays = 3,
    this.minSmallRecurringCountShortPeriod = 3,
    this.minSmallRecurringTotalCentsShortPeriod = 600,
    this.minSmallRecurringCountLongPeriod = 4,
    this.minSmallRecurringTotalCentsLongPeriod = 1000,
    this.minCategoryConcentrationPercent = 50,
    this.minCategoryConcentrationExpenseCount = 2,
    this.minRecurringMerchantListExpenseCount = 2,
    this.minRecurringMerchantListActiveDays = 2,
    this.maxDisplayedRecurringMerchants = 3,
    this.minRecurringMerchantInsightExpenseCount = 3,
    this.minRecurringMerchantInsightActiveDays = 3,
  }) {
    _requireAtLeast(smallExpenseThresholdCents, 1, 'smallExpenseThresholdCents');
    _requireAtLeast(minInsightExpenseCount, 1, 'minInsightExpenseCount');
    _requireRange(
      minInsightActiveDays,
      1,
      minInsightExpenseCount,
      'minInsightActiveDays',
    );
    _requireAtLeast(maxDisplayedInsights, 1, 'maxDisplayedInsights');
    _requireRange(
      minCurrentMonthComparisonDays,
      1,
      28,
      'minCurrentMonthComparisonDays',
    );
    _requireAtLeast(
      minComparisonExpenseCountPerPeriod,
      1,
      'minComparisonExpenseCountPerPeriod',
    );
    _requireAtLeast(minComparisonDeltaCents, 1, 'minComparisonDeltaCents');
    _requireRange(
      minComparisonChangePercent,
      1,
      1000,
      'minComparisonChangePercent',
    );
    _requireAtLeast(
      minSmallRecurringDistinctDays,
      1,
      'minSmallRecurringDistinctDays',
    );
    _requireAtLeast(
      minSmallRecurringCountShortPeriod,
      minSmallRecurringDistinctDays,
      'minSmallRecurringCountShortPeriod',
    );
    _requireAtLeast(
      minSmallRecurringTotalCentsShortPeriod,
      1,
      'minSmallRecurringTotalCentsShortPeriod',
    );
    _requireAtLeast(
      minSmallRecurringCountLongPeriod,
      minSmallRecurringDistinctDays,
      'minSmallRecurringCountLongPeriod',
    );
    _requireAtLeast(
      minSmallRecurringTotalCentsLongPeriod,
      1,
      'minSmallRecurringTotalCentsLongPeriod',
    );
    _requireRange(
      minCategoryConcentrationPercent,
      1,
      100,
      'minCategoryConcentrationPercent',
    );
    _requireAtLeast(
      minCategoryConcentrationExpenseCount,
      1,
      'minCategoryConcentrationExpenseCount',
    );
    _requireAtLeast(
      minRecurringMerchantListExpenseCount,
      2,
      'minRecurringMerchantListExpenseCount',
    );
    _requireRange(
      minRecurringMerchantListActiveDays,
      2,
      minRecurringMerchantListExpenseCount,
      'minRecurringMerchantListActiveDays',
    );
    _requireAtLeast(
      maxDisplayedRecurringMerchants,
      1,
      'maxDisplayedRecurringMerchants',
    );
    _requireAtLeast(
      minRecurringMerchantInsightExpenseCount,
      minRecurringMerchantListExpenseCount,
      'minRecurringMerchantInsightExpenseCount',
    );
    _requireRange(
      minRecurringMerchantInsightActiveDays,
      minRecurringMerchantListActiveDays,
      minRecurringMerchantInsightExpenseCount,
      'minRecurringMerchantInsightActiveDays',
    );
  }

  /// Upper inclusive euro-cent bound for low-value expenses (`1000` = `10 €`).
  final int smallExpenseThresholdCents;

  /// Global minimum recorded expense count required before emitting any insight.
  final int minInsightExpenseCount;

  /// Global minimum distinct recording days required before emitting any insight.
  final int minInsightActiveDays;

  /// Upper bound on concurrently displayed behavioral insights.
  final int maxDisplayedInsights;

  /// Minimum elapsed calendar days required for [HabitsPeriodKind.currentMonth]
  /// period comparisons.
  final int minCurrentMonthComparisonDays;

  /// Minimum recorded expenses required in each comparable window for
  /// period-increase or period-decrease insights.
  final int minComparisonExpenseCountPerPeriod;

  /// Minimum absolute euro-cent delta required for period change insights.
  final int minComparisonDeltaCents;

  /// Exact relative percent threshold (`20` = `20/100`) evaluated using exact
  /// integer ratio cross-multiplication before display rounding.
  final int minComparisonChangePercent;

  /// Minimum distinct calendar days for recurring small-expense detection.
  final int minSmallRecurringDistinctDays;

  /// Minimum small-expense count for [HabitsPeriodKind.last7Days].
  final int minSmallRecurringCountShortPeriod;

  /// Minimum cumulative small-expense cents for [HabitsPeriodKind.last7Days].
  final int minSmallRecurringTotalCentsShortPeriod;

  /// Minimum small-expense count for [HabitsPeriodKind.last30Days] and
  /// [HabitsPeriodKind.currentMonth].
  final int minSmallRecurringCountLongPeriod;

  /// Minimum cumulative small-expense cents for [HabitsPeriodKind.last30Days]
  /// and [HabitsPeriodKind.currentMonth].
  final int minSmallRecurringTotalCentsLongPeriod;

  /// Exact category-share percent threshold (`50` = `50/100`) evaluated using
  /// exact integer ratio cross-multiplication before display rounding.
  final int minCategoryConcentrationPercent;

  /// Minimum recorded expenses in the dominant known category for a
  /// category-concentration insight.
  final int minCategoryConcentrationExpenseCount;

  /// Minimum recorded occurrences for a merchant name to appear in the
  /// recurring-merchants summary list.
  final int minRecurringMerchantListExpenseCount;

  /// Minimum distinct calendar days for a merchant name to appear in the
  /// recurring-merchants summary list.
  final int minRecurringMerchantListActiveDays;

  /// Maximum number of recurring merchant names displayed in the summary list.
  final int maxDisplayedRecurringMerchants;

  /// Minimum recorded occurrences for a merchant name to trigger an insight.
  final int minRecurringMerchantInsightExpenseCount;

  /// Minimum distinct calendar days for a merchant name to trigger an insight.
  final int minRecurringMerchantInsightActiveDays;

  /// Minimum small-expense count applicable to [kind].
  int minSmallRecurringCountFor(HabitsPeriodKind kind) => switch (kind) {
    HabitsPeriodKind.last7Days => minSmallRecurringCountShortPeriod,
    HabitsPeriodKind.last30Days ||
    HabitsPeriodKind.currentMonth => minSmallRecurringCountLongPeriod,
  };

  /// Minimum cumulative small-expense cents applicable to [kind].
  int minSmallRecurringTotalCentsFor(HabitsPeriodKind kind) => switch (kind) {
    HabitsPeriodKind.last7Days => minSmallRecurringTotalCentsShortPeriod,
    HabitsPeriodKind.last30Days ||
    HabitsPeriodKind.currentMonth => minSmallRecurringTotalCentsLongPeriod,
  };

  static void _requireAtLeast(int value, int min, String name) {
    if (value < min) {
      throw ArgumentError.value(value, name, 'Must be at least $min');
    }
  }

  static void _requireRange(int value, int min, int max, String name) {
    if (value < min || value > max) {
      throw ArgumentError.value(
        value,
        name,
        'Must be between $min and $max inclusive',
      );
    }
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is HabitsPolicy &&
          other.smallExpenseThresholdCents == smallExpenseThresholdCents &&
          other.minInsightExpenseCount == minInsightExpenseCount &&
          other.minInsightActiveDays == minInsightActiveDays &&
          other.maxDisplayedInsights == maxDisplayedInsights &&
          other.minCurrentMonthComparisonDays ==
              minCurrentMonthComparisonDays &&
          other.minComparisonExpenseCountPerPeriod ==
              minComparisonExpenseCountPerPeriod &&
          other.minComparisonDeltaCents == minComparisonDeltaCents &&
          other.minComparisonChangePercent == minComparisonChangePercent &&
          other.minSmallRecurringDistinctDays ==
              minSmallRecurringDistinctDays &&
          other.minSmallRecurringCountShortPeriod ==
              minSmallRecurringCountShortPeriod &&
          other.minSmallRecurringTotalCentsShortPeriod ==
              minSmallRecurringTotalCentsShortPeriod &&
          other.minSmallRecurringCountLongPeriod ==
              minSmallRecurringCountLongPeriod &&
          other.minSmallRecurringTotalCentsLongPeriod ==
              minSmallRecurringTotalCentsLongPeriod &&
          other.minCategoryConcentrationPercent ==
              minCategoryConcentrationPercent &&
          other.minCategoryConcentrationExpenseCount ==
              minCategoryConcentrationExpenseCount &&
          other.minRecurringMerchantListExpenseCount ==
              minRecurringMerchantListExpenseCount &&
          other.minRecurringMerchantListActiveDays ==
              minRecurringMerchantListActiveDays &&
          other.maxDisplayedRecurringMerchants ==
              maxDisplayedRecurringMerchants &&
          other.minRecurringMerchantInsightExpenseCount ==
              minRecurringMerchantInsightExpenseCount &&
          other.minRecurringMerchantInsightActiveDays ==
              minRecurringMerchantInsightActiveDays;

  @override
  int get hashCode => Object.hashAll([
    smallExpenseThresholdCents,
    minInsightExpenseCount,
    minInsightActiveDays,
    maxDisplayedInsights,
    minCurrentMonthComparisonDays,
    minComparisonExpenseCountPerPeriod,
    minComparisonDeltaCents,
    minComparisonChangePercent,
    minSmallRecurringDistinctDays,
    minSmallRecurringCountShortPeriod,
    minSmallRecurringTotalCentsShortPeriod,
    minSmallRecurringCountLongPeriod,
    minSmallRecurringTotalCentsLongPeriod,
    minCategoryConcentrationPercent,
    minCategoryConcentrationExpenseCount,
    minRecurringMerchantListExpenseCount,
    minRecurringMerchantListActiveDays,
    maxDisplayedRecurringMerchants,
    minRecurringMerchantInsightExpenseCount,
    minRecurringMerchantInsightActiveDays,
  ]);
}
