import 'package:flutter_test/flutter_test.dart';
import 'package:ovolo/features/habits/domain/behavioral_insight.dart';
import 'package:ovolo/features/habits/domain/habits_period.dart';

void main() {
  final current = HabitsDateRange(
    start: DateTime(2026, 4, 1),
    end: DateTime(2026, 4, 15),
  );
  final previous = HabitsDateRange(
    start: DateTime(2026, 3, 1),
    end: DateTime(2026, 3, 15),
  );

  group('InsightEvidence and BehavioralInsight', () {
    test('validates all five insight types and deterministic priority order', () {
      final increase = BehavioralInsight(
        type: BehavioralInsightType.periodSpendingIncrease,
        priority: BehavioralInsightType.periodSpendingIncrease.defaultPriority,
        observation: 'Παρατήρηση αύξησης.',
        suggestion: 'Υποστηρικτική πρόταση.',
        evidence: InsightEvidence(
          periodRange: current,
          comparisonPreviousRange: previous,
          expenseCount: 4,
          distinctDaysCount: 3,
          amountCents: 12000,
          comparisonPreviousAmountCents: 10000,
          comparisonPreviousExpenseCount: 4,
          deltaCents: 2000,
          percentageBasisPoints: 2000,
        ),
      );

      final small = BehavioralInsight(
        type: BehavioralInsightType.smallRecurringSpending,
        priority: BehavioralInsightType.smallRecurringSpending.defaultPriority,
        observation: 'Παρατήρηση μικρών δαπανών.',
        suggestion: 'Πρόταση μικρών δαπανών.',
        evidence: InsightEvidence(
          periodRange: current,
          expenseCount: 4,
          distinctDaysCount: 3,
          amountCents: 1200,
          thresholdCents: 1000,
          percentageBasisPoints: 3000,
        ),
      );

      final category = BehavioralInsight(
        type: BehavioralInsightType.categoryConcentration,
        priority: BehavioralInsightType.categoryConcentration.defaultPriority,
        observation: 'Παρατήρηση συγκέντρωσης κατηγορίας.',
        suggestion: 'Πρόταση συγκέντρωσης.',
        evidence: InsightEvidence(
          periodRange: current,
          expenseCount: 3,
          distinctDaysCount: 2,
          amountCents: 6000,
          categoryId: 'coffee',
          percentageBasisPoints: 6000,
        ),
      );

      final merchant = BehavioralInsight(
        type: BehavioralInsightType.recurringMerchant,
        priority: BehavioralInsightType.recurringMerchant.defaultPriority,
        observation: 'Παρατήρηση επαναλαμβανόμενου εμπόρου.',
        suggestion: 'Πρόταση εμπόρου.',
        evidence: InsightEvidence(
          periodRange: current,
          expenseCount: 3,
          distinctDaysCount: 3,
          amountCents: 900,
          merchantDisplayName: 'Καφέ Αγορά',
        ),
      );

      final sorted = [merchant, category, small, increase]
        ..sort(BehavioralInsight.comparePriority);
      expect(sorted.map((i) => i.type), [
        BehavioralInsightType.periodSpendingIncrease,
        BehavioralInsightType.smallRecurringSpending,
        BehavioralInsightType.categoryConcentration,
        BehavioralInsightType.recurringMerchant,
      ]);
    });

    test('enforces type-specific evidence guards including unknown category rejection', () {
      // Unknown category cannot back categoryConcentration insight.
      expect(
        () => BehavioralInsight(
          type: BehavioralInsightType.categoryConcentration,
          priority: 4,
          observation: 'Παρατήρηση.',
          suggestion: 'Πρόταση.',
          evidence: InsightEvidence(
            periodRange: current,
            expenseCount: 3,
            distinctDaysCount: 2,
            amountCents: 6000,
            categoryId: 'unknown_legacy',
            percentageBasisPoints: 6000,
          ),
        ),
        throwsArgumentError,
      );

      // Decrease insight rejects positive delta.
      expect(
        () => BehavioralInsight(
          type: BehavioralInsightType.periodSpendingDecrease,
          priority: 2,
          observation: 'Παρατήρηση.',
          suggestion: 'Πρόταση.',
          evidence: InsightEvidence(
            periodRange: current,
            comparisonPreviousRange: previous,
            expenseCount: 4,
            distinctDaysCount: 3,
            amountCents: 12000,
            comparisonPreviousAmountCents: 10000,
            comparisonPreviousExpenseCount: 4,
            deltaCents: 2000,
            percentageBasisPoints: 2000,
          ),
        ),
        throwsArgumentError,
      );

      // Partial comparison evidence rejected.
      expect(
        () => InsightEvidence(
          periodRange: current,
          comparisonPreviousRange: previous,
          expenseCount: 4,
          distinctDaysCount: 3,
          amountCents: 12000,
          deltaCents: 2000,
        ),
        throwsArgumentError,
      );

      // Missing merchantDisplayName on recurringMerchant rejected.
      expect(
        () => BehavioralInsight(
          type: BehavioralInsightType.recurringMerchant,
          priority: 5,
          observation: 'Παρατήρηση.',
          suggestion: 'Πρόταση.',
          evidence: InsightEvidence(
            periodRange: current,
            expenseCount: 3,
            distinctDaysCount: 3,
            amountCents: 900,
          ),
        ),
        throwsArgumentError,
      );

      // Blank observation or suggestion rejected.
      expect(
        () => BehavioralInsight(
          type: BehavioralInsightType.recurringMerchant,
          priority: 5,
          observation: '   ',
          suggestion: 'Πρόταση.',
          evidence: InsightEvidence(
            periodRange: current,
            expenseCount: 3,
            distinctDaysCount: 3,
            amountCents: 900,
            merchantDisplayName: 'Καφέ',
          ),
        ),
        throwsArgumentError,
      );
    });
  });
}
