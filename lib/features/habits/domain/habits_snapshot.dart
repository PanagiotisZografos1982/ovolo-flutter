import 'behavioral_insight.dart';
import 'category_habit_summary.dart';
import 'habit_comparison.dart';
import 'habits_period.dart';
import 'merchant_habit_summary.dart';
import 'small_recurring_pattern.dart';
import 'spending_habit_summary.dart';

/// Complete, immutable, self-consistent habits and behavioral insights snapshot
/// for one resolved [period].
///
/// Collections are wrapped in unmodifiable views and cross-field invariants are
/// enforced at construction time so callers and UI layers never observe partial
/// or contradictory snapshots.
final class HabitsSnapshot {
  /// Creates a validated immutable habits snapshot.
  HabitsSnapshot({
    required this.period,
    required this.summary,
    required List<CategoryHabitSummary> categories,
    required this.smallRecurring,
    required List<MerchantHabitSummary> recurringMerchants,
    required this.comparison,
    required this.insightAvailability,
    required List<BehavioralInsight> insights,
    required this.excludedFutureExpenseCount,
  }) : categories = List.unmodifiable(categories),
       recurringMerchants = List.unmodifiable(recurringMerchants),
       insights = List.unmodifiable(insights) {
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
      if (this.categories.isNotEmpty) {
        throw ArgumentError(
          'categories must be empty when summary is empty',
          'categories',
        );
      }
      if (smallRecurring.expenseCount != 0) {
        throw ArgumentError(
          'smallRecurring must be empty when summary is empty',
          'smallRecurring',
        );
      }
      if (this.recurringMerchants.isNotEmpty) {
        throw ArgumentError(
          'recurringMerchants must be empty when summary is empty',
          'recurringMerchants',
        );
      }
      if (insightAvailability != HabitsInsightAvailability.empty) {
        throw ArgumentError(
          'insightAvailability must be empty when summary is empty',
          'insightAvailability',
        );
      }
    } else {
      if (this.categories.isEmpty) {
        throw ArgumentError(
          'categories must not be empty when summary has recorded expenses',
          'categories',
        );
      }
      if (insightAvailability == HabitsInsightAvailability.empty) {
        throw ArgumentError(
          'insightAvailability cannot be empty when summary has recorded expenses',
          'insightAvailability',
        );
      }
    }

    if (insightAvailability == HabitsInsightAvailability.available) {
      if (this.insights.isEmpty) {
        throw ArgumentError(
          'insights must not be empty when insightAvailability is available',
          'insights',
        );
      }
    } else if (this.insights.isNotEmpty) {
      throw ArgumentError(
        'insights must be empty unless insightAvailability is available',
        'insights',
      );
    }

    final seenTypes = <BehavioralInsightType>{};
    for (final insight in this.insights) {
      if (!seenTypes.add(insight.type)) {
        throw ArgumentError(
          'Duplicate insight type in snapshot: ${insight.type.name}',
          'insights',
        );
      }
    }
    if (seenTypes.contains(BehavioralInsightType.periodSpendingIncrease) &&
        seenTypes.contains(BehavioralInsightType.periodSpendingDecrease)) {
      throw ArgumentError(
        'Snapshot cannot contain both periodSpendingIncrease and '
        'periodSpendingDecrease',
        'insights',
      );
    }

    if (!period.hasComparablePeriod) {
      if (comparison.status != HabitComparisonStatus.periodOutOfRange) {
        throw ArgumentError(
          'comparison must be periodOutOfRange when period has no comparable window',
          'comparison',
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
    }
  }

  /// Resolved calendar boundaries for this snapshot.
  final HabitsPeriod period;

  /// Summary metrics for the complete [period.selectedRange].
  final SpendingHabitSummary summary;

  /// Ranked recorded-spending categories in [period.selectedRange].
  final List<CategoryHabitSummary> categories;

  /// Low-value expense pattern summary for [period.selectedRange].
  final SmallRecurringPattern smallRecurring;

  /// Conservatively grouped recurring recorded merchant names.
  final List<MerchantHabitSummary> recurringMerchants;

  /// Equal-duration comparison against the previous comparable window.
  final HabitComparison comparison;

  /// Availability state for [insights].
  final HabitsInsightAvailability insightAvailability;

  /// Prioritized, bounded, non-contradictory behavioral insights.
  final List<BehavioralInsight> insights;

  /// Count of expenses strictly after [period.referenceDate] across the entire
  /// loaded expense snapshot that were excluded from current observations.
  final int excludedFutureExpenseCount;

  /// Whether zero expenses were recorded in the selected period.
  bool get isEmpty => summary.isEmpty;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is HabitsSnapshot &&
          other.period == period &&
          other.summary == summary &&
          _listEquals(other.categories, categories) &&
          other.smallRecurring == smallRecurring &&
          _listEquals(other.recurringMerchants, recurringMerchants) &&
          other.comparison == comparison &&
          other.insightAvailability == insightAvailability &&
          _listEquals(other.insights, insights) &&
          other.excludedFutureExpenseCount == excludedFutureExpenseCount;

  @override
  int get hashCode => Object.hash(
    period,
    summary,
    Object.hashAll(categories),
    smallRecurring,
    Object.hashAll(recurringMerchants),
    comparison,
    insightAvailability,
    Object.hashAll(insights),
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

  @override
  String toString() =>
      'HabitsSnapshot(period: $period, empty: $isEmpty, '
      'categories: ${categories.length}, '
      'merchants: ${recurringMerchants.length}, '
      'insights: ${insights.length}, '
      'excludedFuture: $excludedFutureExpenseCount)';
}
