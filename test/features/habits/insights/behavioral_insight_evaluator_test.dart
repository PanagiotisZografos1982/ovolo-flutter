import 'package:flutter_test/flutter_test.dart';
import 'package:ovolo/core/models/expense.dart';
import 'package:ovolo/core/models/expense_draft.dart';
import 'package:ovolo/core/models/expense_entry_method.dart';
import 'package:ovolo/features/habits/calculations/habits_arithmetic.dart';
import 'package:ovolo/features/habits/calculations/spending_habits_calculator.dart';
import 'package:ovolo/features/habits/domain/behavioral_insight.dart';
import 'package:ovolo/features/habits/domain/habits_period.dart';
import 'package:ovolo/features/habits/domain/habits_policy.dart';
import 'package:ovolo/features/habits/insights/behavioral_insight_evaluator.dart';

Expense _exp({
  required String id,
  required int cents,
  required String category,
  required DateTime date,
  String merchant = 'Καφέ Αγορά',
}) => Expense.fromDraft(
  draft: ExpenseDraft(
    entryMethod: ExpenseEntryMethod.manual,
    amountCents: cents,
    merchant: merchant,
    categoryId: category,
    date: date,
  ),
  id: id,
  createdAt: DateTime.utc(2026, 1, 1),
  updatedAt: DateTime.utc(2026, 1, 1),
);

void main() {
  const calculator = SpendingHabitsCalculator();
  const evaluator = BehavioralInsightEvaluator();

  group('BehavioralInsightEvaluator — global evidence gate', () {
    final period = HabitsPeriod.resolve(
      kind: HabitsPeriodKind.last30Days,
      referenceDate: DateTime(2026, 4, 20),
    );

    test('distinguishes empty, 1-2 records, 3 records on 1 day, and exact 3-records/2-days gate', () {
      // Empty.
      final empty = evaluator.evaluate(
        calculator.calculate(expenses: const [], period: period),
      );
      expect(empty.availability, HabitsInsightAvailability.empty);
      expect(empty.candidates, isEmpty);

      // 1 expense -> insufficientData.
      final one = evaluator.evaluate(
        calculator.calculate(
          expenses: [_exp(id: '1', cents: 1500, category: 'food', date: DateTime(2026, 4, 1))],
          period: period,
        ),
      );
      expect(one.availability, HabitsInsightAvailability.insufficientData);

      // 2 expenses on 2 days -> insufficientData.
      final two = evaluator.evaluate(
        calculator.calculate(
          expenses: [
            _exp(id: '1', cents: 1500, category: 'food', date: DateTime(2026, 4, 1)),
            _exp(id: '2', cents: 1500, category: 'coffee', date: DateTime(2026, 4, 2)),
          ],
          period: period,
        ),
      );
      expect(two.availability, HabitsInsightAvailability.insufficientData);

      // 3 expenses on 1 single day -> insufficientData.
      final threeOneDay = evaluator.evaluate(
        calculator.calculate(
          expenses: [
            _exp(id: '1', cents: 1500, category: 'food', date: DateTime(2026, 4, 1)),
            _exp(id: '2', cents: 1500, category: 'coffee', date: DateTime(2026, 4, 1)),
            _exp(id: '3', cents: 1500, category: 'supermarket', date: DateTime(2026, 4, 1)),
          ],
          period: period,
        ),
      );
      expect(threeOneDay.availability, HabitsInsightAvailability.insufficientData);

      // Exact global gate: 3 expenses across 2 days, no rule triggered -> noNotablePatterns.
      final balancedThree = evaluator.evaluate(
        calculator.calculate(
          expenses: [
            _exp(id: '1', cents: 1500, category: 'food', merchant: 'Α', date: DateTime(2026, 4, 1)),
            _exp(id: '2', cents: 1500, category: 'coffee', merchant: 'Β', date: DateTime(2026, 4, 2)),
            _exp(id: '3', cents: 1500, category: 'supermarket', merchant: 'Γ', date: DateTime(2026, 4, 2)),
          ],
          period: period,
        ),
      );
      expect(balancedThree.availability, HabitsInsightAvailability.noNotablePatterns);
      expect(balancedThree.candidates, isEmpty);
    });
  });

  group('BehavioralInsightEvaluator — Rules 1 & 2 comparison thresholds', () {
    final period = HabitsPeriod.resolve(
      kind: HabitsPeriodKind.currentMonth,
      referenceDate: DateTime(2026, 4, 15),
    );

    List<Expense> pairExpenses({
      required List<int> prevAmounts,
      required List<int> curAmounts,
      List<DateTime>? curDates,
    }) {
      const categories = ['food', 'supermarket', 'transportation'];
      return [
        for (var i = 0; i < prevAmounts.length; i++)
          _exp(
            id: 'p$i',
            cents: prevAmounts[i],
            category: categories[i % categories.length],
            merchant: 'Prev$i',
            date: DateTime(2026, 3, 1 + i),
          ),
        for (var i = 0; i < curAmounts.length; i++)
          _exp(
            id: 'c$i',
            cents: curAmounts[i],
            category: categories[i % categories.length],
            merchant: 'Cur$i',
            date: curDates != null ? curDates[i] : DateTime(2026, 4, 1 + i),
          ),
      ];
    }

    test('enforces exact 10-euro and exact 20% thresholds without rounded-up false triggers', () {
      // 999c increase (+33% > 20%, but delta 999 < 1000) -> suppressed.
      final belowDelta = evaluator.evaluate(
        calculator.calculate(
          expenses: pairExpenses(
            prevAmounts: [1000, 1000, 1000], // 3000c
            curAmounts: [1333, 1333, 1333], // 3999c (+999c)
          ),
          period: period,
        ),
      );
      expect(belowDelta.candidates, isEmpty);

      // Exact +1000c and exact +20% (5000 -> 6000) -> eligible increase.
      final exactIncrease = evaluator.evaluate(
        calculator.calculate(
          expenses: pairExpenses(
            prevAmounts: [1500, 1500, 2000], // 5000c
            curAmounts: [2000, 2000, 2000], // 6000c (+1000c, +20%)
          ),
          period: period,
        ),
      );
      expect(
        exactIncrease.candidates.map((c) => c.type),
        contains(BehavioralInsightType.periodSpendingIncrease),
      );
      expect(
        exactIncrease.candidates.map((c) => c.type),
        isNot(contains(BehavioralInsightType.periodSpendingDecrease)),
      );

      // Exact -1000c and exact -20% (5000 -> 4000) -> eligible decrease.
      final exactDecrease = evaluator.evaluate(
        calculator.calculate(
          expenses: pairExpenses(
            prevAmounts: [1500, 1500, 2000], // 5000c
            curAmounts: [1300, 1300, 1400], // 4000c (-1000c, -20%)
          ),
          period: period,
        ),
      );
      expect(
        exactDecrease.candidates.first.type,
        BehavioralInsightType.periodSpendingDecrease,
      );

      // Rounded 20.00% trap: 19996 / 100000 rounds to 2000 bps, but exact ratio is 19.996% < 20% -> suppressed!
      final rounded20Increase = calculator.calculate(
        expenses: pairExpenses(
          prevAmounts: [30000, 30000, 40000], // 100,000c
          curAmounts: [40000, 40000, 39996], // 119,996c (+19,996c -> 2000 bps)
        ),
        period: period,
      );
      expect(rounded20Increase.comparison.changeBasisPoints, 2000);
      final evalRoundedInc = evaluator.evaluate(rounded20Increase);
      expect(
        evalRoundedInc.candidates.where(
          (c) => c.type == BehavioralInsightType.periodSpendingIncrease,
        ),
        isEmpty,
      );

      // Rounded -20.00% trap: -19996 / 100000 -> -2000 bps, exact ratio 19.996% < 20% -> suppressed!
      final rounded20Decrease = calculator.calculate(
        expenses: pairExpenses(
          prevAmounts: [30000, 30000, 40000], // 100,000c
          curAmounts: [26668, 26668, 26668], // 80,004c (-19,996c -> -2000 bps)
        ),
        period: period,
      );
      expect(rounded20Decrease.comparison.changeBasisPoints, -2000);
      final evalRoundedDec = evaluator.evaluate(rounded20Decrease);
      expect(
        evalRoundedDec.candidates.where(
          (c) => c.type == BehavioralInsightType.periodSpendingDecrease,
        ),
        isEmpty,
      );

      // Increase > 100% (+350%) -> eligible.
      final above100 = evaluator.evaluate(
        calculator.calculate(
          expenses: pairExpenses(
            prevAmounts: [1000, 1000, 1000], // 3000c
            curAmounts: [4500, 4500, 4500], // 13500c (+350%)
          ),
          period: period,
        ),
      );
      expect(
        above100.candidates.first.type,
        BehavioralInsightType.periodSpendingIncrease,
      );
      expect(above100.candidates.first.evidence.percentageBasisPoints, 35000);
    });

    test('uses comparableCurrentActiveDaysCount on truncated March 31 and suppresses unavailable comparisons', () {
      // Truncated March 31: full month has 5 expenses on 3 days, but comparable window (Mar 1..28) has 3 expenses on ONLY 1 day!
      final march31 = HabitsPeriod.resolve(
        kind: HabitsPeriodKind.currentMonth,
        referenceDate: DateTime(2026, 3, 31),
      );
      final calc = calculator.calculate(
        expenses: [
          _exp(id: 'p1', cents: 1500, category: 'food', merchant: 'P1', date: DateTime(2026, 2, 1)),
          _exp(id: 'p2', cents: 1500, category: 'supermarket', merchant: 'P2', date: DateTime(2026, 2, 5)),
          _exp(id: 'p3', cents: 1500, category: 'coffee', merchant: 'P3', date: DateTime(2026, 2, 10)),
          // Comparable window: 3 expenses (+100%) all on Mar 10 (only 1 distinct day!).
          _exp(id: 'c1', cents: 3000, category: 'food', merchant: 'C1', date: DateTime(2026, 3, 10)),
          _exp(id: 'c2', cents: 3000, category: 'supermarket', merchant: 'C2', date: DateTime(2026, 3, 10)),
          _exp(id: 'c3', cents: 3000, category: 'transportation', merchant: 'C3', date: DateTime(2026, 3, 10)),
          // Truncated days add 2 more distinct days to full-month summary (activeDays = 3).
          _exp(id: 't1', cents: 1500, category: 'coffee', merchant: 'T1', date: DateTime(2026, 3, 29)),
          _exp(id: 't2', cents: 1500, category: 'food', merchant: 'T2', date: DateTime(2026, 3, 30)),
        ],
        period: march31,
      );
      expect(calc.summary.activeDaysCount, 3);
      expect(calc.comparableCurrentActiveDaysCount, 1);

      final eval = evaluator.evaluate(calc);
      expect(
        eval.candidates.where(
          (c) =>
              c.type == BehavioralInsightType.periodSpendingIncrease ||
              c.type == BehavioralInsightType.periodSpendingDecrease,
        ),
        isEmpty,
      );

      // Unavailable comparison (unrepresentable ratio) suppresses comparison rules cleanly.
      final unrep = calculator.calculate(
        expenses: [
          _exp(id: 'u1', cents: HabitsArithmetic.maxInt64 - 2, category: 'food', merchant: 'U1', date: DateTime(2026, 3, 1)),
          _exp(id: 'u2', cents: 1, category: 'coffee', merchant: 'U2', date: DateTime(2026, 3, 2)),
          _exp(id: 'u3', cents: 1, category: 'supermarket', merchant: 'U3', date: DateTime(2026, 3, 3)),
          _exp(id: 'up1', cents: 1, category: 'food', merchant: 'UP1', date: DateTime(2026, 2, 1)),
          _exp(id: 'up2', cents: 1, category: 'coffee', merchant: 'UP2', date: DateTime(2026, 2, 2)),
          _exp(id: 'up3', cents: 1, category: 'supermarket', merchant: 'UP3', date: DateTime(2026, 2, 3)),
        ],
        period: march31,
      );
      final evalUnrep = evaluator.evaluate(unrep);
      expect(
        evalUnrep.candidates.where(
          (c) => c.type == BehavioralInsightType.periodSpendingIncrease,
        ),
        isEmpty,
      );
    });
  });

  group('BehavioralInsightEvaluator — Rule 4 category concentration & suppression', () {
    final period = HabitsPeriod.resolve(
      kind: HabitsPeriodKind.last30Days,
      referenceDate: DateTime(2026, 4, 20),
    );

    test('suppresses rounded-up 50%, unknown dominant, uncategorized dominant, and single category', () {
      // Rounded 50.00% trap: 49996 / 100000 -> shareBasisPoints = 5000, exact < 50% -> suppressed!
      final rounded50 = calculator.calculate(
        expenses: [
          _exp(id: 'a1', cents: 25000, category: 'food', merchant: 'M1', date: DateTime(2026, 4, 1)),
          _exp(id: 'a2', cents: 24996, category: 'food', merchant: 'M2', date: DateTime(2026, 4, 2)),
          _exp(id: 'b1', cents: 25002, category: 'supermarket', merchant: 'M3', date: DateTime(2026, 4, 3)),
          _exp(id: 'c1', cents: 25002, category: 'transportation', merchant: 'M4', date: DateTime(2026, 4, 4)),
        ],
        period: period,
      );
      expect(rounded50.categories.first.categoryId, 'food');
      expect(rounded50.categories.first.shareBasisPoints, 5000);
      expect(
        evaluator.evaluate(rounded50).candidates.where(
          (c) => c.type == BehavioralInsightType.categoryConcentration,
        ),
        isEmpty,
      );

      // Unknown highest-ranked category suppresses Rule 4 and does NOT promote #2 known category!
      final unknownTop = calculator.calculate(
        expenses: [
          _exp(id: 'u1', cents: 3000, category: 'legacy_x', merchant: 'M1', date: DateTime(2026, 4, 1)),
          _exp(id: 'u2', cents: 3000, category: 'legacy_x', merchant: 'M2', date: DateTime(2026, 4, 2)),
          _exp(id: 'f1', cents: 2000, category: 'food', merchant: 'M3', date: DateTime(2026, 4, 3)),
          _exp(id: 'f2', cents: 2000, category: 'food', merchant: 'M4', date: DateTime(2026, 4, 4)),
        ],
        period: period,
      );
      expect(
        evaluator.evaluate(unknownTop).candidates.where(
          (c) => c.type == BehavioralInsightType.categoryConcentration,
        ),
        isEmpty,
      );

      // Uncategorized highest-ranked category suppresses Rule 4 and does NOT promote #2!
      final uncategorizedTop = calculator.calculate(
        expenses: [
          _exp(id: 'u1', cents: 3000, category: 'uncategorized', merchant: 'M1', date: DateTime(2026, 4, 1)),
          _exp(id: 'u2', cents: 3000, category: 'uncategorized', merchant: 'M2', date: DateTime(2026, 4, 2)),
          _exp(id: 'f1', cents: 2000, category: 'food', merchant: 'M3', date: DateTime(2026, 4, 3)),
          _exp(id: 'f2', cents: 2000, category: 'food', merchant: 'M4', date: DateTime(2026, 4, 4)),
        ],
        period: period,
      );
      expect(
        evaluator.evaluate(uncategorizedTop).candidates.where(
          (c) => c.type == BehavioralInsightType.categoryConcentration,
        ),
        isEmpty,
      );

      // Exact 50%/50% deterministic tie between coffee and food -> selects coffee.
      final exactTie = calculator.calculate(
        expenses: [
          _exp(id: 'f1', cents: 1500, category: 'food', merchant: 'M1', date: DateTime(2026, 4, 1)),
          _exp(id: 'f2', cents: 1500, category: 'food', merchant: 'M2', date: DateTime(2026, 4, 2)),
          _exp(id: 'c1', cents: 1500, category: 'coffee', merchant: 'M3', date: DateTime(2026, 4, 1)),
          _exp(id: 'c2', cents: 1500, category: 'coffee', merchant: 'M4', date: DateTime(2026, 4, 2)),
        ],
        period: period,
      );
      final evalTie = evaluator.evaluate(exactTie);
      expect(evalTie.candidates.single.type, BehavioralInsightType.categoryConcentration);
      expect(evalTie.candidates.single.evidence.categoryId, 'coffee');
    });
  });

  group('BehavioralInsightEvaluator — Rule 5, priority cap, and custom policy', () {
    test('enforces strict priority, max 3 cap, uncapped merchant eligibility, and custom HabitsPolicy', () {
      final period = HabitsPeriod.resolve(
        kind: HabitsPeriodKind.last30Days,
        referenceDate: DateTime(2026, 4, 30),
      );

      // Trigger Rules 1, 3, 4, and 5 simultaneously -> cap to 3 -> [1, 3, 4], dropping 5.
      final fourRulesCalc = calculator.calculate(
        expenses: [
          // Previous 30 days: 3000c (3 expenses).
          _exp(id: 'p1', cents: 1000, category: 'food', merchant: 'P1', date: DateTime(2026, 3, 5)),
          _exp(id: 'p2', cents: 1000, category: 'food', merchant: 'P2', date: DateTime(2026, 3, 10)),
          _exp(id: 'p3', cents: 1000, category: 'food', merchant: 'P3', date: DateTime(2026, 3, 15)),
          // Current 30 days: 6000c (+100%, Rule 1), 4 small coffee expenses across 4 days (Rule 3),
          // coffee 4500c / 6000c = 75% (Rule 4), merchant Φούρνος 4 times across 4 days (Rule 5).
          _exp(id: 'c1', cents: 500, category: 'coffee', merchant: 'Φούρνος', date: DateTime(2026, 4, 1)),
          _exp(id: 'c2', cents: 500, category: 'coffee', merchant: 'Φούρνος', date: DateTime(2026, 4, 2)),
          _exp(id: 'c3', cents: 500, category: 'coffee', merchant: 'Φούρνος', date: DateTime(2026, 4, 3)),
          _exp(id: 'c4', cents: 500, category: 'coffee', merchant: 'Φούρνος', date: DateTime(2026, 4, 4)),
          _exp(id: 'c5', cents: 2500, category: 'coffee', merchant: 'Άλλο', date: DateTime(2026, 4, 5)),
          _exp(id: 'c6', cents: 1500, category: 'food', merchant: 'Εστιατόριο', date: DateTime(2026, 4, 6)),
        ],
        period: period,
      );

      final defaultEval = evaluator.evaluate(fourRulesCalc);
      expect(defaultEval.availability, HabitsInsightAvailability.available);
      expect(defaultEval.candidates.map((c) => c.type), [
        BehavioralInsightType.periodSpendingIncrease,
        BehavioralInsightType.smallRecurringSpending,
        BehavioralInsightType.categoryConcentration,
      ]);

      // Custom policy with maxDisplayedInsights = 2 and higher concentration threshold (80%) drops Rule 4 -> selects [1, 3].
      final customPolicy = HabitsPolicy(
        maxDisplayedInsights: 2,
        minCategoryConcentrationPercent: 80,
      );
      final customCalc = calculator.calculate(
        expenses: [
          _exp(id: 'p1', cents: 1000, category: 'food', merchant: 'P1', date: DateTime(2026, 3, 5)),
          _exp(id: 'p2', cents: 1000, category: 'food', merchant: 'P2', date: DateTime(2026, 3, 10)),
          _exp(id: 'p3', cents: 1000, category: 'food', merchant: 'P3', date: DateTime(2026, 3, 15)),
          _exp(id: 'c1', cents: 500, category: 'coffee', merchant: 'Φούρνος', date: DateTime(2026, 4, 1)),
          _exp(id: 'c2', cents: 500, category: 'coffee', merchant: 'Φούρνος', date: DateTime(2026, 4, 2)),
          _exp(id: 'c3', cents: 500, category: 'coffee', merchant: 'Φούρνος', date: DateTime(2026, 4, 3)),
          _exp(id: 'c4', cents: 500, category: 'coffee', merchant: 'Φούρνος', date: DateTime(2026, 4, 4)),
          _exp(id: 'c5', cents: 2500, category: 'coffee', merchant: 'Άλλο', date: DateTime(2026, 4, 5)),
          _exp(id: 'c6', cents: 1500, category: 'food', merchant: 'Εστιατόριο', date: DateTime(2026, 4, 6)),
        ],
        period: period,
        policy: customPolicy,
      );
      final customEval = evaluator.evaluate(customCalc);
      expect(customEval.candidates.map((c) => c.type), [
        BehavioralInsightType.periodSpendingIncrease,
        BehavioralInsightType.smallRecurringSpending,
      ]);

      // Merchant eligibility outside capped top-3 display list still emits Rule 5!
      final uncappedMerchantCalc = calculator.calculate(
        expenses: [
          for (final m in ['Μ1', 'Μ2', 'Μ3']) ...[
            _exp(id: '${m}_1', cents: 1500, category: 'food', merchant: m, date: DateTime(2026, 4, 1)),
            _exp(id: '${m}_2', cents: 1500, category: 'supermarket', merchant: m, date: DateTime(2026, 4, 1)),
            _exp(id: '${m}_3', cents: 1500, category: 'transportation', merchant: m, date: DateTime(2026, 4, 2)),
            _exp(id: '${m}_4', cents: 1500, category: 'coffee', merchant: m, date: DateTime(2026, 4, 2)),
          ],
          // 4th merchant has 3 records across 3 distinct days (> 1000c so Rule 3 doesn't trigger).
          _exp(id: 'm4_1', cents: 1200, category: 'food', merchant: 'Καφέ Κεντρικό', date: DateTime(2026, 4, 5)),
          _exp(id: 'm4_2', cents: 1200, category: 'supermarket', merchant: 'Καφέ Κεντρικό', date: DateTime(2026, 4, 6)),
          _exp(id: 'm4_3', cents: 1200, category: 'transportation', merchant: 'Καφέ Κεντρικό', date: DateTime(2026, 4, 7)),
        ],
        period: period,
      );
      expect(
        uncappedMerchantCalc.recurringMerchants.map((m) => m.displayName),
        isNot(contains('Καφέ Κεντρικό')),
      );
      final uncappedEval = evaluator.evaluate(uncappedMerchantCalc);
      expect(uncappedEval.candidates.single.type, BehavioralInsightType.recurringMerchant);
      expect(
        uncappedEval.candidates.single.evidence.merchantDisplayName,
        'Καφέ Κεντρικό',
      );
    });
  });
}
