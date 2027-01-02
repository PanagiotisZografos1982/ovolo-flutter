import 'package:flutter_test/flutter_test.dart';
import 'package:ovolo/features/habits/domain/habits_period.dart';
import 'package:ovolo/features/habits/domain/habits_policy.dart';

void main() {
  group('HabitsPolicy', () {
    test('defaults match approved A8.2 heuristics', () {
      final policy = HabitsPolicy();
      expect(policy.smallExpenseThresholdCents, 1000);
      expect(policy.minInsightExpenseCount, 3);
      expect(policy.minInsightActiveDays, 2);
      expect(policy.maxDisplayedInsights, 3);
      expect(policy.minCurrentMonthComparisonDays, 3);
      expect(policy.minComparisonExpenseCountPerPeriod, 3);
      expect(policy.minComparisonDeltaCents, 1000);
      expect(policy.minComparisonChangePercent, 20);
      expect(policy.minSmallRecurringDistinctDays, 3);
      expect(policy.minSmallRecurringCountFor(HabitsPeriodKind.last7Days), 3);
      expect(
        policy.minSmallRecurringTotalCentsFor(HabitsPeriodKind.last7Days),
        600,
      );
      expect(policy.minSmallRecurringCountFor(HabitsPeriodKind.last30Days), 4);
      expect(
        policy.minSmallRecurringTotalCentsFor(HabitsPeriodKind.last30Days),
        1000,
      );
      expect(
        policy.minSmallRecurringCountFor(HabitsPeriodKind.currentMonth),
        4,
      );
      expect(
        policy.minSmallRecurringTotalCentsFor(HabitsPeriodKind.currentMonth),
        1000,
      );
      expect(policy.minCategoryConcentrationPercent, 50);
      expect(policy.minCategoryConcentrationExpenseCount, 2);
      expect(policy.minRecurringMerchantListExpenseCount, 2);
      expect(policy.minRecurringMerchantListActiveDays, 2);
      expect(policy.maxDisplayedRecurringMerchants, 3);
      expect(policy.minRecurringMerchantInsightExpenseCount, 3);
      expect(policy.minRecurringMerchantInsightActiveDays, 3);
      expect(policy, HabitsPolicy());
      expect(policy.hashCode, HabitsPolicy().hashCode);
    });

    test('rejects invalid policy bounds and inconsistent thresholds', () {
      expect(
        () => HabitsPolicy(smallExpenseThresholdCents: 0),
        throwsArgumentError,
      );
      expect(
        () => HabitsPolicy(minInsightExpenseCount: 2, minInsightActiveDays: 3),
        throwsArgumentError,
      );
      expect(() => HabitsPolicy(maxDisplayedInsights: 0), throwsArgumentError);
      expect(
        () => HabitsPolicy(minCurrentMonthComparisonDays: 29),
        throwsArgumentError,
      );
      expect(
        () => HabitsPolicy(minComparisonChangePercent: 0),
        throwsArgumentError,
      );
      expect(
        () => HabitsPolicy(
          minSmallRecurringDistinctDays: 4,
          minSmallRecurringCountShortPeriod: 3,
        ),
        throwsArgumentError,
      );
      expect(
        () => HabitsPolicy(minCategoryConcentrationPercent: 101),
        throwsArgumentError,
      );
      expect(
        () => HabitsPolicy(minRecurringMerchantListExpenseCount: 1),
        throwsArgumentError,
      );
      expect(
        () => HabitsPolicy(
          minRecurringMerchantListExpenseCount: 3,
          minRecurringMerchantInsightExpenseCount: 2,
        ),
        throwsArgumentError,
      );
      expect(
        () => HabitsPolicy(
          minRecurringMerchantInsightExpenseCount: 3,
          minRecurringMerchantInsightActiveDays: 4,
        ),
        throwsArgumentError,
      );
    });
  });
}
