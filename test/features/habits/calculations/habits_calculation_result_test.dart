import 'package:flutter_test/flutter_test.dart';
import 'package:ovolo/features/habits/calculations/habits_calculation_result.dart';
import 'package:ovolo/features/habits/domain/category_habit_summary.dart';
import 'package:ovolo/features/habits/domain/habit_comparison.dart';
import 'package:ovolo/features/habits/domain/habits_period.dart';
import 'package:ovolo/features/habits/domain/habits_policy.dart';
import 'package:ovolo/features/habits/domain/small_recurring_pattern.dart';
import 'package:ovolo/features/habits/domain/spending_habit_summary.dart';

void main() {
  final period = HabitsPeriod.resolve(
    kind: HabitsPeriodKind.currentMonth,
    referenceDate: DateTime(2026, 4, 10),
  );
  final policy = HabitsPolicy();

  HabitComparison emptyComparison() => HabitComparison(
    status: HabitComparisonStatus.missingCurrentData,
    currentWindow: period.comparableCurrentRange,
    previousWindow: period.comparablePreviousRange,
    isTruncatedForEqualDuration: false,
    currentSpentCents: 0,
    currentExpenseCount: 0,
    previousSpentCents: 0,
    previousExpenseCount: 0,
    deltaCents: null,
    deltaExpenseCount: null,
    changeBasisPoints: null,
  );

  group('HabitsCalculationResult', () {
    test('rejects inconsistent comparableCurrentActiveDaysCount and empty mismatches', () {
      expect(
        () => HabitsCalculationResult(
          period: period,
          policy: policy,
          summary: SpendingHabitSummary.empty(periodCalendarDays: 10),
          categories: const [],
          smallRecurring: SmallRecurringPattern.empty(thresholdCents: 1000),
          recurringMerchants: const [],
          topInsightEligibleMerchant: null,
          comparison: emptyComparison(),
          comparableCurrentActiveDaysCount: 1, // invalid when comparable count is 0
          excludedFutureExpenseCount: 0,
        ),
        throwsArgumentError,
      );

      expect(
        () => HabitsCalculationResult(
          period: period,
          policy: policy,
          summary: SpendingHabitSummary.empty(periodCalendarDays: 10),
          categories: [
            CategoryHabitSummary(
              categoryId: 'coffee',
              spentCents: 300,
              expenseCount: 1,
              activeDaysCount: 1,
              averagePerExpenseCents: 300,
              shareBasisPoints: 10000,
            ),
          ],
          smallRecurring: SmallRecurringPattern.empty(thresholdCents: 1000),
          recurringMerchants: const [],
          topInsightEligibleMerchant: null,
          comparison: emptyComparison(),
          comparableCurrentActiveDaysCount: 0,
          excludedFutureExpenseCount: 0,
        ),
        throwsArgumentError,
      );
    });
  });
}
