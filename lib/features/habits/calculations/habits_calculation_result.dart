import '../domain/category_habit_summary.dart';
import '../domain/habit_comparison.dart';
import '../domain/habits_period.dart';
import '../domain/habits_policy.dart';
import '../domain/merchant_habit_summary.dart';
import '../domain/small_recurring_pattern.dart';
import '../domain/spending_habit_summary.dart';

/// Immutable intermediate output produced by the A8.4 calculation engine and
/// consumed by the A8.5 behavioral insights engine.
///
/// Exists specifically so A8.4 never fabricates a final [HabitsSnapshot] with
/// placeholder insight availability before behavioral evaluation runs, while
/// exposing every exact unrounded total, count, and denominator needed by A8.5
/// to evaluate policy thresholds without reconstructing them from rounded
/// display percentages.
final class HabitsCalculationResult {
  /// Creates a validated immutable calculation result.
  HabitsCalculationResult({
    required this.period,
    required this.policy,
    required this.summary,
    required List<CategoryHabitSummary> categories,
    required this.smallRecurring,
    required List<MerchantHabitSummary> recurringMerchants,
    required this.topInsightEligibleMerchant,
    required this.comparison,
    required this.comparableCurrentActiveDaysCount,
    required this.excludedFutureExpenseCount,
  }) : categories = List.unmodifiable(categories),
       recurringMerchants = List.unmodifiable(recurringMerchants) {
    if (excludedFutureExpenseCount < 0) {
      throw ArgumentError.value(
        excludedFutureExpenseCount,
        'excludedFutureExpenseCount',
        'Must be nonnegative',
      );
    }
    if (summary.periodCalendarDays != period.selectedRange.dayCount) {
      throw ArgumentError(
        'summary.periodCalendarDays must match period.selectedRange.dayCount',
        'summary',
      );
    }
    if (summary.isEmpty) {
      if (this.categories.isNotEmpty ||
          smallRecurring.expenseCount != 0 ||
          this.recurringMerchants.isNotEmpty ||
          topInsightEligibleMerchant != null) {
        throw ArgumentError(
          'Categories, smallRecurring, and recurring merchants must be empty '
          'when summary is empty',
        );
      }
    } else if (this.categories.isEmpty) {
      throw ArgumentError(
        'categories must not be empty when summary has recorded expenses',
        'categories',
      );
    }
    if (this.recurringMerchants.length >
        policy.maxDisplayedRecurringMerchants) {
      throw ArgumentError(
        'recurringMerchants exceeds policy.maxDisplayedRecurringMerchants',
        'recurringMerchants',
      );
    }

    if (!period.hasComparablePeriod) {
      if (comparison.status != HabitComparisonStatus.periodOutOfRange) {
        throw ArgumentError(
          'comparison must be periodOutOfRange when period has no comparable window',
          'comparison',
        );
      }
      if (comparableCurrentActiveDaysCount != 0) {
        throw ArgumentError(
          'comparableCurrentActiveDaysCount must be 0 when periodOutOfRange',
          'comparableCurrentActiveDaysCount',
        );
      }
    } else {
      if (comparison.status == HabitComparisonStatus.periodOutOfRange) {
        throw ArgumentError(
          'comparison cannot be periodOutOfRange when period has comparable windows',
          'comparison',
        );
      }
      if (comparison.currentWindow != period.comparableCurrentRange ||
          comparison.previousWindow != period.comparablePreviousRange ||
          comparison.isTruncatedForEqualDuration !=
              period.isTruncatedForEqualDuration) {
        throw ArgumentError(
          'comparison windows must match period comparable ranges',
          'comparison',
        );
      }
      final compCount = comparison.currentExpenseCount!;
      final compDaysLimit = comparison.comparableDays!;
      if (compCount == 0) {
        if (comparableCurrentActiveDaysCount != 0) {
          throw ArgumentError(
            'comparableCurrentActiveDaysCount must be 0 when comparable current window is empty',
            'comparableCurrentActiveDaysCount',
          );
        }
      } else if (comparableCurrentActiveDaysCount < 1 ||
          comparableCurrentActiveDaysCount > compCount ||
          comparableCurrentActiveDaysCount > compDaysLimit) {
        throw ArgumentError.value(
          comparableCurrentActiveDaysCount,
          'comparableCurrentActiveDaysCount',
          'Must be between 1 and min(currentExpenseCount, comparableDays)',
        );
      }
    }
  }

  /// Resolved calendar boundaries for this calculation.
  final HabitsPeriod period;

  /// Policy heuristics applied during this calculation.
  final HabitsPolicy policy;

  /// M1–M3 summary metrics over the complete [period.selectedRange].
  final SpendingHabitSummary summary;

  /// M4 deterministically ranked category breakdown over [period.selectedRange].
  final List<CategoryHabitSummary> categories;

  /// M5 recurring low-value expense summary over [period.selectedRange].
  final SmallRecurringPattern smallRecurring;

  /// M7 bounded recurring recorded merchant names for display (up to
  /// `policy.maxDisplayedRecurringMerchants`).
  final List<MerchantHabitSummary> recurringMerchants;

  /// Highest-ranked merchant name meeting the stricter merchant-insight
  /// thresholds (`minRecurringMerchantInsightExpenseCount` and
  /// `minRecurringMerchantInsightActiveDays`), or `null` when none qualify.
  final MerchantHabitSummary? topInsightEligibleMerchant;

  /// M6 equal-duration comparison over the comparable current/previous windows.
  final HabitComparison comparison;

  /// Distinct local calendar days with recorded expenses inside
  /// `period.comparableCurrentRange` (`0` when unavailable or empty).
  ///
  /// Preserved separately from `summary.activeDaysCount` so truncated
  /// unequal-month comparisons supply exact comparable-window day counts to
  /// behavioral insight evidence.
  final int comparableCurrentActiveDaysCount;

  /// Count of expenses strictly after [period.referenceDate] across the entire
  /// loaded expense snapshot.
  final int excludedFutureExpenseCount;

  /// Whether zero expenses were recorded in [period.selectedRange].
  bool get isEmpty => summary.isEmpty;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is HabitsCalculationResult &&
          other.period == period &&
          other.policy == policy &&
          other.summary == summary &&
          _listEquals(other.categories, categories) &&
          other.smallRecurring == smallRecurring &&
          _listEquals(other.recurringMerchants, recurringMerchants) &&
          other.topInsightEligibleMerchant == topInsightEligibleMerchant &&
          other.comparison == comparison &&
          other.comparableCurrentActiveDaysCount ==
              comparableCurrentActiveDaysCount &&
          other.excludedFutureExpenseCount == excludedFutureExpenseCount;

  @override
  int get hashCode => Object.hash(
    period,
    policy,
    summary,
    Object.hashAll(categories),
    smallRecurring,
    Object.hashAll(recurringMerchants),
    topInsightEligibleMerchant,
    comparison,
    comparableCurrentActiveDaysCount,
    excludedFutureExpenseCount,
  );

  static bool _listEquals<T>(List<T> a, List<T> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}
