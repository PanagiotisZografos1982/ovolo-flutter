import 'package:flutter_test/flutter_test.dart';
import 'package:ovolo/features/habits/domain/behavioral_insight.dart';
import 'package:ovolo/features/habits/domain/category_habit_summary.dart';
import 'package:ovolo/features/habits/domain/habit_comparison.dart';
import 'package:ovolo/features/habits/domain/habits_period.dart';
import 'package:ovolo/features/habits/domain/habits_snapshot.dart';
import 'package:ovolo/features/habits/domain/merchant_habit_summary.dart';
import 'package:ovolo/features/habits/domain/small_recurring_pattern.dart';
import 'package:ovolo/features/habits/domain/spending_habit_summary.dart';

void main() {
  final period = HabitsPeriod.resolve(
    kind: HabitsPeriodKind.currentMonth,
    referenceDate: DateTime(2026, 3, 31),
  );

  CategoryHabitSummary sampleCategory() => CategoryHabitSummary(
    categoryId: 'coffee',
    spentCents: 1500,
    expenseCount: 4,
    activeDaysCount: 3,
    averagePerExpenseCents: 375,
    shareBasisPoints: 10000,
  );

  SpendingHabitSummary sampleSummary() => SpendingHabitSummary(
    totalSpentCents: 1500,
    recordedExpenseCount: 4,
    activeDaysCount: 3,
    periodCalendarDays: 31,
    activeDaysShareBasisPoints: 968,
    averageExpensesPerActiveDayTenths: 13,
    averagePerExpenseCents: 375,
    averagePerActiveDayCents: 500,
    averagePerCalendarDayCents: 48,
  );

  HabitComparison sampleComparison() => HabitComparison(
    status: HabitComparisonStatus.available,
    currentWindow: period.comparableCurrentRange,
    previousWindow: period.comparablePreviousRange,
    isTruncatedForEqualDuration: true,
    currentSpentCents: 1200,
    currentExpenseCount: 3,
    previousSpentCents: 1000,
    previousExpenseCount: 3,
    deltaCents: 200,
    deltaExpenseCount: 0,
    changeBasisPoints: 2000,
  );

  BehavioralInsight sampleSmallInsight() => BehavioralInsight(
    type: BehavioralInsightType.smallRecurringSpending,
    priority: 3,
    observation: 'Κατέγραψες 4 μικρές δαπάνες έως 10 €.',
    suggestion: 'Ίσως αξίζει να εξετάσεις τις μικρές καθημερινές δαπάνες σου.',
    evidence: InsightEvidence(
      periodRange: period.selectedRange,
      expenseCount: 4,
      distinctDaysCount: 3,
      amountCents: 1500,
      thresholdCents: 1000,
      percentageBasisPoints: 10000,
    ),
  );

  group('HabitsSnapshot', () {
    test('constructs immutable empty and populated snapshots with equality', () {
      final emptyComparison = HabitComparison(
        status: HabitComparisonStatus.missingCurrentData,
        currentWindow: period.comparableCurrentRange,
        previousWindow: period.comparablePreviousRange,
        isTruncatedForEqualDuration: true,
        currentSpentCents: 0,
        currentExpenseCount: 0,
        previousSpentCents: 0,
        previousExpenseCount: 0,
        deltaCents: null,
        deltaExpenseCount: null,
        changeBasisPoints: null,
      );

      final empty = HabitsSnapshot(
        period: period,
        summary: SpendingHabitSummary.empty(periodCalendarDays: 31),
        categories: const [],
        smallRecurring: SmallRecurringPattern.empty(thresholdCents: 1000),
        recurringMerchants: const [],
        comparison: emptyComparison,
        insightAvailability: HabitsInsightAvailability.empty,
        insights: const [],
        excludedFutureExpenseCount: 2,
      );
      expect(empty.isEmpty, isTrue);
      expect(empty.excludedFutureExpenseCount, 2);

      final mutableCategories = [sampleCategory()];
      final mutableMerchants = [
        MerchantHabitSummary(
          normalizedKey: 'καφε αγορα',
          displayName: 'Καφέ Αγορά',
          expenseCount: 3,
          activeDaysCount: 3,
          totalSpentCents: 900,
          averagePerExpenseCents: 300,
        ),
      ];
      final mutableInsights = [sampleSmallInsight()];

      final populated = HabitsSnapshot(
        period: period,
        summary: sampleSummary(),
        categories: mutableCategories,
        smallRecurring: SmallRecurringPattern(
          thresholdCents: 1000,
          expenseCount: 4,
          distinctDaysCount: 3,
          totalSpentCents: 1500,
          shareOfTotalSpentBasisPoints: 10000,
          shareOfTotalCountBasisPoints: 10000,
          dominantCategoryId: 'coffee',
          qualifiesAsRecurringPattern: true,
        ),
        recurringMerchants: mutableMerchants,
        comparison: sampleComparison(),
        insightAvailability: HabitsInsightAvailability.available,
        insights: mutableInsights,
        excludedFutureExpenseCount: 0,
      );

      // Mutating caller lists does not affect snapshot, and snapshot lists are unmodifiable.
      mutableCategories.clear();
      mutableMerchants.clear();
      mutableInsights.clear();
      expect(populated.categories, hasLength(1));
      expect(populated.recurringMerchants, hasLength(1));
      expect(populated.insights, hasLength(1));
      expect(() => populated.categories.add(sampleCategory()), throwsUnsupportedError);
      expect(() => populated.recurringMerchants.clear(), throwsUnsupportedError);
      expect(() => populated.insights.clear(), throwsUnsupportedError);

      // Year-1 periodOutOfRange snapshot is valid.
      final year1Period = HabitsPeriod.resolve(
        kind: HabitsPeriodKind.currentMonth,
        referenceDate: DateTime(1, 1, 10),
      );
      final year1Snapshot = HabitsSnapshot(
        period: year1Period,
        summary: SpendingHabitSummary.empty(periodCalendarDays: 10),
        categories: const [],
        smallRecurring: SmallRecurringPattern.empty(thresholdCents: 1000),
        recurringMerchants: const [],
        comparison: HabitComparison.periodOutOfRange(),
        insightAvailability: HabitsInsightAvailability.empty,
        insights: const [],
        excludedFutureExpenseCount: 0,
      );
      expect(year1Snapshot.comparison.status, HabitComparisonStatus.periodOutOfRange);
    });

    test('rejects contradictory insights, duplicate types, and cross-field mismatches', () {
      final increase = BehavioralInsight(
        type: BehavioralInsightType.periodSpendingIncrease,
        priority: 1,
        observation: 'Αύξηση.',
        suggestion: 'Πρόταση.',
        evidence: InsightEvidence(
          periodRange: period.comparableCurrentRange!,
          comparisonPreviousRange: period.comparablePreviousRange!,
          expenseCount: 3,
          distinctDaysCount: 2,
          amountCents: 12000,
          comparisonPreviousAmountCents: 10000,
          comparisonPreviousExpenseCount: 3,
          deltaCents: 2000,
          percentageBasisPoints: 2000,
        ),
      );
      final decrease = BehavioralInsight(
        type: BehavioralInsightType.periodSpendingDecrease,
        priority: 2,
        observation: 'Μείωση.',
        suggestion: 'Πρόταση.',
        evidence: InsightEvidence(
          periodRange: period.comparableCurrentRange!,
          comparisonPreviousRange: period.comparablePreviousRange!,
          expenseCount: 3,
          distinctDaysCount: 2,
          amountCents: 8000,
          comparisonPreviousAmountCents: 10000,
          comparisonPreviousExpenseCount: 3,
          deltaCents: -2000,
          percentageBasisPoints: -2000,
        ),
      );

      // Simultaneous increase + decrease rejected.
      expect(
        () => HabitsSnapshot(
          period: period,
          summary: sampleSummary(),
          categories: [sampleCategory()],
          smallRecurring: SmallRecurringPattern.empty(thresholdCents: 1000),
          recurringMerchants: const [],
          comparison: sampleComparison(),
          insightAvailability: HabitsInsightAvailability.available,
          insights: [increase, decrease],
          excludedFutureExpenseCount: 0,
        ),
        throwsArgumentError,
      );

      // Duplicate insight types rejected.
      expect(
        () => HabitsSnapshot(
          period: period,
          summary: sampleSummary(),
          categories: [sampleCategory()],
          smallRecurring: SmallRecurringPattern.empty(thresholdCents: 1000),
          recurringMerchants: const [],
          comparison: sampleComparison(),
          insightAvailability: HabitsInsightAvailability.available,
          insights: [sampleSmallInsight(), sampleSmallInsight()],
          excludedFutureExpenseCount: 0,
        ),
        throwsArgumentError,
      );

      // Non-empty insights when insightAvailability is noNotablePatterns rejected.
      expect(
        () => HabitsSnapshot(
          period: period,
          summary: sampleSummary(),
          categories: [sampleCategory()],
          smallRecurring: SmallRecurringPattern.empty(thresholdCents: 1000),
          recurringMerchants: const [],
          comparison: sampleComparison(),
          insightAvailability: HabitsInsightAvailability.noNotablePatterns,
          insights: [sampleSmallInsight()],
          excludedFutureExpenseCount: 0,
        ),
        throwsArgumentError,
      );

      // Mismatched periodCalendarDays rejected.
      expect(
        () => HabitsSnapshot(
          period: period,
          summary: SpendingHabitSummary.empty(periodCalendarDays: 30),
          categories: const [],
          smallRecurring: SmallRecurringPattern.empty(thresholdCents: 1000),
          recurringMerchants: const [],
          comparison: sampleComparison(),
          insightAvailability: HabitsInsightAvailability.empty,
          insights: const [],
          excludedFutureExpenseCount: 0,
        ),
        throwsArgumentError,
      );

      // Negative excludedFutureExpenseCount rejected.
      expect(
        () => HabitsSnapshot(
          period: period,
          summary: sampleSummary(),
          categories: [sampleCategory()],
          smallRecurring: SmallRecurringPattern.empty(thresholdCents: 1000),
          recurringMerchants: const [],
          comparison: sampleComparison(),
          insightAvailability: HabitsInsightAvailability.noNotablePatterns,
          insights: const [],
          excludedFutureExpenseCount: -1,
        ),
        throwsArgumentError,
      );
    });
  });
}
