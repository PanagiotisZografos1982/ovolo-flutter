import 'package:flutter_test/flutter_test.dart';
import 'package:ovolo/core/models/expense.dart';
import 'package:ovolo/core/models/expense_draft.dart';
import 'package:ovolo/core/models/expense_entry_method.dart';
import 'package:ovolo/features/habits/calculations/habits_arithmetic.dart';
import 'package:ovolo/features/habits/calculations/spending_habits_calculator.dart';
import 'package:ovolo/features/habits/domain/behavioral_insight.dart';
import 'package:ovolo/features/habits/domain/habit_comparison.dart';
import 'package:ovolo/features/habits/domain/habits_period.dart';
import 'package:ovolo/features/habits/domain/habits_policy.dart';
import 'package:ovolo/features/habits/insights/behavioral_insights_engine.dart';

Expense _exp({
  required String id,
  required int cents,
  required String category,
  required DateTime date,
  String merchant = 'Καφέ Αγορά',
  int createdMinute = 0,
}) => Expense.fromDraft(
  draft: ExpenseDraft(
    entryMethod: ExpenseEntryMethod.manual,
    amountCents: cents,
    merchant: merchant,
    categoryId: category,
    date: date,
  ),
  id: id,
  createdAt: DateTime.utc(2026, 1, 1, 0, createdMinute),
  updatedAt: DateTime.utc(2026, 1, 1, 0, createdMinute),
);

void main() {
  const calculator = SpendingHabitsCalculator();
  const engine = BehavioralInsightsEngine();

  group('BehavioralInsightsEngine — Greek wording, policy fidelity, and E2E snapshot assembly', () {
    test('produces neutral decrease wording without double negatives or savings claims', () {
      final period = HabitsPeriod.resolve(
        kind: HabitsPeriodKind.currentMonth,
        referenceDate: DateTime(2026, 4, 15),
      );
      final expenses = [
        // Previous (Mar 1..15): 100 € across 3 expenses.
        _exp(id: 'p1', cents: 4000, category: 'supermarket', merchant: 'P1', date: DateTime(2026, 3, 2)),
        _exp(id: 'p2', cents: 3000, category: 'food', merchant: 'P2', date: DateTime(2026, 3, 6)),
        _exp(id: 'p3', cents: 3000, category: 'transportation', merchant: 'P3', date: DateTime(2026, 3, 12)),
        // Current (Apr 1..15): 80 € across 3 expenses (-20%, -20 €).
        _exp(id: 'c1', cents: 3000, category: 'supermarket', merchant: 'C1', date: DateTime(2026, 4, 2)),
        _exp(id: 'c2', cents: 2500, category: 'food', merchant: 'C2', date: DateTime(2026, 4, 6)),
        _exp(id: 'c3', cents: 2500, category: 'transportation', merchant: 'C3', date: DateTime(2026, 4, 12)),
      ];

      final snapshot = engine.buildSnapshot(
        calculator.calculate(expenses: expenses, period: period),
      );

      expect(snapshot.insightAvailability, HabitsInsightAvailability.available);
      expect(snapshot.insights, hasLength(1));
      final insight = snapshot.insights.single;
      expect(insight.type, BehavioralInsightType.periodSpendingDecrease);
      expect(insight.observation, contains('μειωμένο κατά 20% (20 €)'));
      expect(insight.observation, contains('1/3/2026 – 15/3/2026'));
      expect(insight.observation, isNot(contains('-20%')));
      expect(insight.observation, isNot(contains('-20 €')));
      expect(insight.suggestion, contains('συγκρίσιμες'));
      expect(insight.suggestion, isNot(contains('εξοικονόμησ')));
      expect(insight.suggestion, isNot(contains('αυτοέλεγχ')));
      expect(insight.evidence.deltaCents, -2000);
      expect(insight.evidence.amountCents, 8000);
      expect(insight.evidence.comparisonPreviousAmountCents, 10000);
    });

    test('renders truncated comparison ranges, custom small-expense threshold, category label, and merchant phrasing', () {
      final march31 = HabitsPeriod.resolve(
        kind: HabitsPeriodKind.currentMonth,
        referenceDate: DateTime(2026, 3, 31),
      );
      final customPolicy = HabitsPolicy(
        smallExpenseThresholdCents: 500,
        minSmallRecurringTotalCentsLongPeriod: 1200,
      );

      // Build expenses triggering Rule 1 (truncated increase), Rule 3 (custom <= 5 €), Rule 4 (coffee >= 50%).
      final expenses = <Expense>[
        // Feb 1..28: 30 € across 3 expenses.
        _exp(id: 'p1', cents: 1000, category: 'food', merchant: 'P1', date: DateTime(2026, 2, 1)),
        _exp(id: 'p2', cents: 1000, category: 'supermarket', merchant: 'P2', date: DateTime(2026, 2, 10)),
        _exp(id: 'p3', cents: 1000, category: 'coffee', merchant: 'P3', date: DateTime(2026, 2, 20)),
        // Mar 1..28: 40 € across 4 expenses (+33%, +10 €) on 3 days; 4 small coffee expenses <= 5 € totaling 14 €.
        _exp(id: 'c1', cents: 350, category: 'coffee', merchant: 'Καφέ Αγορά', date: DateTime(2026, 3, 1)),
        _exp(id: 'c2', cents: 350, category: 'coffee', merchant: 'Καφέ Αγορά', date: DateTime(2026, 3, 5)),
        _exp(id: 'c3', cents: 350, category: 'coffee', merchant: 'Καφέ Αγορά', date: DateTime(2026, 3, 10)),
        _exp(id: 'c4', cents: 350, category: 'coffee', merchant: 'Καφέ Αγορά', date: DateTime(2026, 3, 15)),
        _exp(id: 'c5', cents: 2600, category: 'coffee', merchant: 'Άλλο Καφέ', date: DateTime(2026, 3, 16)),
        // Mar 30 (truncated from comparison, included in full-month summary!).
        _exp(id: 't1', cents: 1000, category: 'food', merchant: 'Ταβέρνα', date: DateTime(2026, 3, 30)),
      ];

      final forward = engine.buildSnapshot(
        calculator.calculate(
          expenses: expenses,
          period: march31,
          policy: customPolicy,
        ),
      );
      final reversed = engine.buildSnapshot(
        calculator.calculate(
          expenses: expenses.reversed.toList(),
          period: march31,
          policy: customPolicy,
        ),
      );

      // Input-order independence & immutability.
      expect(forward, reversed);
      expect(() => forward.insights.clear(), throwsUnsupportedError);
      expect(() => forward.categories.clear(), throwsUnsupportedError);
      expect(() => forward.recurringMerchants.clear(), throwsUnsupportedError);

      // Full-month summary preserved independently of truncated comparison.
      expect(forward.summary.totalSpentCents, 5000);
      expect(forward.comparison.currentSpentCents, 4000);
      expect(forward.comparison.isTruncatedForEqualDuration, isTrue);

      // Top 3 insights in strict priority order: Increase, SmallRecurring, CategoryConcentration.
      expect(forward.insights.map((i) => i.type), [
        BehavioralInsightType.periodSpendingIncrease,
        BehavioralInsightType.smallRecurringSpending,
        BehavioralInsightType.categoryConcentration,
      ]);

      // Truncated comparison explicitly cites BOTH 1/3..28/3 and 1/2..28/2 ranges,
      // and uses approximate wording because 1000 / 3000 = 33.333...% is rounded.
      expect(forward.insights[0].observation, contains('1/3/2026 – 28/3/2026'));
      expect(forward.insights[0].observation, contains('1/2/2026 – 28/2/2026'));
      expect(forward.insights[0].observation, contains('περίπου 33% (10 €)'));

      // Custom policy threshold 5 € used directly in Greek message.
      expect(
        forward.insights[1].observation,
        'Κατέγραψες 4 δαπάνες έως 5 € σε 4 διαφορετικές ημέρες, συνολικής αξίας 14 €.',
      );

      // Category concentration uses Greek catalog label & exact share (4000/5000 = exact 80%, no "περίπου").
      expect(
        forward.insights[2].observation,
        'Η κατηγορία «Καφές» συγκεντρώνει το 80% του συνολικού καταγεγραμμένου ποσού.',
      );

      // Separate merchant-only E2E check verifies accurate conservative merchant wording.
      final merchantSnapshot = engine.buildSnapshot(
        calculator.calculate(
          expenses: [
            _exp(id: 'm1', cents: 1500, category: 'food', merchant: 'Καφέ Κεντρικό', date: DateTime(2026, 3, 1)),
            _exp(id: 'm2', cents: 1500, category: 'supermarket', merchant: 'Καφέ Κεντρικό', date: DateTime(2026, 3, 2)),
            _exp(id: 'm3', cents: 1500, category: 'transportation', merchant: 'Καφέ Κεντρικό', date: DateTime(2026, 3, 3)),
          ],
          period: march31,
        ),
      );
      expect(merchantSnapshot.insights, hasLength(1));
      expect(merchantSnapshot.insights.single.type, BehavioralInsightType.recurringMerchant);
      expect(
        merchantSnapshot.insights.single.observation,
        'Η ονομασία εμπόρου «Καφέ Κεντρικό» εμφανίζεται σε 3 καταχωρήσεις σε 3 διαφορετικές ημέρες.',
      );
      expect(merchantSnapshot.insights.single.observation, isNot(contains('επισκέφθηκ')));
    });

    test('handles large near-int64 monetary values end-to-end without overflow', () {
      final period = HabitsPeriod.resolve(
        kind: HabitsPeriodKind.last30Days,
        referenceDate: DateTime(2026, 4, 20),
      );
      // Total stays within maxInt64; category concentration is exact 60% (>= 50%).
      const hugeA = 3000000000000000000;
      const hugeB = 3000000000000000000;
      const hugeC = 2000000000000000000;
      const hugeD = 1000000000000000000;
      assert(hugeA + hugeB + hugeC + hugeD < HabitsArithmetic.maxInt64);

      final snapshot = engine.buildSnapshot(
        calculator.calculate(
          expenses: [
            _exp(id: 'h1', cents: hugeA, category: 'food', merchant: 'A', date: DateTime(2026, 4, 1)),
            _exp(id: 'h2', cents: hugeB, category: 'food', merchant: 'B', date: DateTime(2026, 4, 2)),
            _exp(id: 'h3', cents: hugeC, category: 'supermarket', merchant: 'C', date: DateTime(2026, 4, 3)),
            _exp(id: 'h4', cents: hugeD, category: 'coffee', merchant: 'D', date: DateTime(2026, 4, 4)),
          ],
          period: period,
        ),
      );

      expect(snapshot.comparison.status, HabitComparisonStatus.missingPreviousData);
      expect(snapshot.insightAvailability, HabitsInsightAvailability.available);
      expect(snapshot.insights.single.type, BehavioralInsightType.categoryConcentration);
      // 6e18 / 9e18 = 66.666...% rounds to 67%, so approximate wording is used.
      expect(snapshot.insights.single.observation, contains('περίπου το 67%'));
    });

    test('uses approximate wording for rounded decrease percentages and exact wording for exact ratios', () {
      final period = HabitsPeriod.resolve(
        kind: HabitsPeriodKind.currentMonth,
        referenceDate: DateTime(2026, 4, 15),
      );
      // Previous: 3000c, Current: 2000c -> -1000 / 3000 = -33.333...% (approximate 33%).
      final approxDecrease = engine.buildSnapshot(
        calculator.calculate(
          expenses: [
            _exp(id: 'p1', cents: 1000, category: 'food', merchant: 'P1', date: DateTime(2026, 3, 1)),
            _exp(id: 'p2', cents: 1000, category: 'supermarket', merchant: 'P2', date: DateTime(2026, 3, 5)),
            _exp(id: 'p3', cents: 1000, category: 'transportation', merchant: 'P3', date: DateTime(2026, 3, 10)),
            _exp(id: 'c1', cents: 700, category: 'food', merchant: 'C1', date: DateTime(2026, 4, 1)),
            _exp(id: 'c2', cents: 700, category: 'supermarket', merchant: 'C2', date: DateTime(2026, 4, 5)),
            _exp(id: 'c3', cents: 600, category: 'transportation', merchant: 'C3', date: DateTime(2026, 4, 10)),
          ],
          period: period,
        ),
      );
      expect(
        approxDecrease.insights.single.type,
        BehavioralInsightType.periodSpendingDecrease,
      );
      expect(
        approxDecrease.insights.single.observation,
        contains('μειωμένο κατά περίπου 33% (10 €)'),
      );
    });

    test('avoids double rounding via basis points for comparison and category concentration messages', () {
      final period = HabitsPeriod.resolve(
        kind: HabitsPeriodKind.currentMonth,
        referenceDate: DateTime(2026, 4, 15),
      );

      // Exact +20.4996% (204,996 / 1,000,000): basis points round to 2050,
      // but direct integer percentage MUST be 20% (not double-rounded 21%).
      final incCalc = calculator.calculate(
        expenses: [
          _exp(id: 'p1', cents: 400000, category: 'food', merchant: 'P1', date: DateTime(2026, 3, 1)),
          _exp(id: 'p2', cents: 300000, category: 'supermarket', merchant: 'P2', date: DateTime(2026, 3, 5)),
          _exp(id: 'p3', cents: 300000, category: 'transportation', merchant: 'P3', date: DateTime(2026, 3, 10)),
          _exp(id: 'c1', cents: 400000, category: 'food', merchant: 'C1', date: DateTime(2026, 4, 1)),
          _exp(id: 'c2', cents: 400000, category: 'supermarket', merchant: 'C2', date: DateTime(2026, 4, 5)),
          _exp(id: 'c3', cents: 404996, category: 'transportation', merchant: 'C3', date: DateTime(2026, 4, 10)),
        ],
        period: period,
      );
      expect(incCalc.comparison.changeBasisPoints, 2050);
      final incSnap = engine.buildSnapshot(incCalc);
      expect(
        incSnap.insights.single.observation,
        contains('αυξημένο κατά περίπου 20% (2049,96 €)'),
      );
      expect(incSnap.insights.single.observation, isNot(contains('21%')));

      // Exact -20.4996% (-204,996 / 1,000,000): basis points round to -2050,
      // direct integer percentage MUST be 20% (not 21%).
      final decCalc = calculator.calculate(
        expenses: [
          _exp(id: 'p1', cents: 400000, category: 'food', merchant: 'P1', date: DateTime(2026, 3, 1)),
          _exp(id: 'p2', cents: 300000, category: 'supermarket', merchant: 'P2', date: DateTime(2026, 3, 5)),
          _exp(id: 'p3', cents: 300000, category: 'transportation', merchant: 'P3', date: DateTime(2026, 3, 10)),
          _exp(id: 'c1', cents: 300000, category: 'food', merchant: 'C1', date: DateTime(2026, 4, 1)),
          _exp(id: 'c2', cents: 300000, category: 'supermarket', merchant: 'C2', date: DateTime(2026, 4, 5)),
          _exp(id: 'c3', cents: 195004, category: 'transportation', merchant: 'C3', date: DateTime(2026, 4, 10)),
        ],
        period: period,
      );
      expect(decCalc.comparison.changeBasisPoints, -2050);
      final decSnap = engine.buildSnapshot(decCalc);
      expect(
        decSnap.insights.single.observation,
        contains('μειωμένο κατά περίπου 20% (2049,96 €)'),
      );
      expect(decSnap.insights.single.observation, isNot(contains('21%')));

      // Category concentration exact 50.4996% (504,996 / 1,000,000):
      // shareBasisPoints rounds to 5050, direct integer percentage MUST be 50% (not 51%).
      final catCalc = calculator.calculate(
        expenses: [
          _exp(id: 'f1', cents: 300000, category: 'food', merchant: 'M1', date: DateTime(2026, 4, 1)),
          _exp(id: 'f2', cents: 204996, category: 'food', merchant: 'M2', date: DateTime(2026, 4, 2)),
          _exp(id: 's1', cents: 495004, category: 'supermarket', merchant: 'M3', date: DateTime(2026, 4, 3)),
        ],
        period: period,
      );
      expect(catCalc.categories.first.shareBasisPoints, 5050);
      final catSnap = engine.buildSnapshot(catCalc);
      expect(
        catSnap.insights.single.observation,
        contains('συγκεντρώνει περίπου το 50%'),
      );
      expect(catSnap.insights.single.observation, isNot(contains('51%')));
    });
  });
}
