import '../../../core/models/expense.dart';
import '../domain/habit_comparison.dart';
import '../domain/habits_period.dart';
import '../domain/habits_policy.dart';
import 'habits_arithmetic.dart';

/// Pure, deterministic M6 calculator for equal-duration period comparisons.
///
/// Enforces the approved [HabitComparisonStatus] precedence:
/// 1. `periodOutOfRange`
/// 2. `insufficientElapsedDays` (`currentMonth` with `< minCurrentMonthComparisonDays`)
/// 3. `missingCurrentData`
/// 4. `missingPreviousData`
/// 5. `unrepresentable` (derived delta or basis-point ratio overflows 64-bit `int`)
/// 6. `available`
final class HabitsComparisonCalculator {
  const HabitsComparisonCalculator._();

  /// Computes M6 directly from pre-aggregated comparable-window totals and
  /// counts so callers can share a single pass over the expense snapshot.
  static HabitComparison calculateFromAggregates({
    required HabitsPeriod period,
    required HabitsPolicy policy,
    required BigInt currentSpentBig,
    required int currentExpenseCount,
    required BigInt previousSpentBig,
    required int previousExpenseCount,
  }) {
    if (!period.hasComparablePeriod) {
      return HabitComparison.periodOutOfRange();
    }

    final currentWindow = period.comparableCurrentRange!;
    final previousWindow = period.comparablePreviousRange!;

    final currentSpent = HabitsArithmetic.requireRepresentableInt(
      currentSpentBig,
      metric: 'comparable current period total',
    );
    final previousSpent = HabitsArithmetic.requireRepresentableInt(
      previousSpentBig,
      metric: 'comparable previous period total',
    );

    if (period.kind == HabitsPeriodKind.currentMonth &&
        currentWindow.dayCount < policy.minCurrentMonthComparisonDays) {
      return HabitComparison(
        status: HabitComparisonStatus.insufficientElapsedDays,
        currentWindow: currentWindow,
        previousWindow: previousWindow,
        isTruncatedForEqualDuration: period.isTruncatedForEqualDuration,
        currentSpentCents: currentSpent,
        currentExpenseCount: currentExpenseCount,
        previousSpentCents: previousSpent,
        previousExpenseCount: previousExpenseCount,
        deltaCents: null,
        deltaExpenseCount: null,
        changeBasisPoints: null,
      );
    }

    if (currentExpenseCount == 0) {
      return HabitComparison(
        status: HabitComparisonStatus.missingCurrentData,
        currentWindow: currentWindow,
        previousWindow: previousWindow,
        isTruncatedForEqualDuration: period.isTruncatedForEqualDuration,
        currentSpentCents: 0,
        currentExpenseCount: 0,
        previousSpentCents: previousSpent,
        previousExpenseCount: previousExpenseCount,
        deltaCents: null,
        deltaExpenseCount: null,
        changeBasisPoints: null,
      );
    }

    if (previousExpenseCount == 0 || previousSpentBig <= BigInt.zero) {
      return HabitComparison(
        status: HabitComparisonStatus.missingPreviousData,
        currentWindow: currentWindow,
        previousWindow: previousWindow,
        isTruncatedForEqualDuration: period.isTruncatedForEqualDuration,
        currentSpentCents: currentSpent,
        currentExpenseCount: currentExpenseCount,
        previousSpentCents: 0,
        previousExpenseCount: 0,
        deltaCents: null,
        deltaExpenseCount: null,
        changeBasisPoints: null,
      );
    }

    final deltaBig = currentSpentBig - previousSpentBig;
    final deltaCents = HabitsArithmetic.tryToRepresentableInt(deltaBig);
    final changeBasisPoints = HabitsArithmetic.tryChangeBasisPoints(
      deltaBig,
      previousSpentBig,
    );

    if (deltaCents == null || changeBasisPoints == null) {
      return HabitComparison(
        status: HabitComparisonStatus.unrepresentable,
        currentWindow: currentWindow,
        previousWindow: previousWindow,
        isTruncatedForEqualDuration: period.isTruncatedForEqualDuration,
        currentSpentCents: currentSpent,
        currentExpenseCount: currentExpenseCount,
        previousSpentCents: previousSpent,
        previousExpenseCount: previousExpenseCount,
        deltaCents: null,
        deltaExpenseCount: null,
        changeBasisPoints: null,
      );
    }

    return HabitComparison(
      status: HabitComparisonStatus.available,
      currentWindow: currentWindow,
      previousWindow: previousWindow,
      isTruncatedForEqualDuration: period.isTruncatedForEqualDuration,
      currentSpentCents: currentSpent,
      currentExpenseCount: currentExpenseCount,
      previousSpentCents: previousSpent,
      previousExpenseCount: previousExpenseCount,
      deltaCents: deltaCents,
      deltaExpenseCount: currentExpenseCount - previousExpenseCount,
      changeBasisPoints: changeBasisPoints,
    );
  }

  /// Standalone M6 entry point for isolated testing and direct callers.
  ///
  /// Rejects duplicate `Expense.id` entries via [HabitsCalculationException].
  static HabitComparison calculate({
    required Iterable<Expense> expenses,
    required HabitsPeriod period,
    HabitsPolicy? policy,
  }) {
    final effectivePolicy = policy ?? HabitsPolicy();
    final seenIds = <String>{};
    var currentSpent = BigInt.zero;
    var currentCount = 0;
    var previousSpent = BigInt.zero;
    var previousCount = 0;

    final currentWindow = period.comparableCurrentRange;
    final previousWindow = period.comparablePreviousRange;

    for (final expense in expenses) {
      if (!seenIds.add(expense.id)) {
        throw const HabitsCalculationException(
          HabitsCalculationFailureKind.duplicateExpenseId,
          'Duplicate expense ID encountered in habits input snapshot',
        );
      }
      if (currentWindow == null || previousWindow == null) {
        continue;
      }
      final day = DateTime(
        expense.date.year,
        expense.date.month,
        expense.date.day,
      );
      if (day.isAfter(period.referenceDate)) {
        continue;
      }
      if (currentWindow.contains(day)) {
        currentSpent += BigInt.from(expense.amountCents);
        currentCount++;
      } else if (previousWindow.contains(day)) {
        previousSpent += BigInt.from(expense.amountCents);
        previousCount++;
      }
    }

    return calculateFromAggregates(
      period: period,
      policy: effectivePolicy,
      currentSpentBig: currentSpent,
      currentExpenseCount: currentCount,
      previousSpentBig: previousSpent,
      previousExpenseCount: previousCount,
    );
  }
}
