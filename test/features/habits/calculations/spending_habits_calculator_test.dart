import 'package:flutter_test/flutter_test.dart';
import 'package:ovolo/core/models/expense.dart';
import 'package:ovolo/core/models/expense_draft.dart';
import 'package:ovolo/core/models/expense_entry_method.dart';
import 'package:ovolo/features/habits/calculations/habits_arithmetic.dart';
import 'package:ovolo/features/habits/calculations/spending_habits_calculator.dart';
import 'package:ovolo/features/habits/domain/habit_comparison.dart';
import 'package:ovolo/features/habits/domain/habits_period.dart';

Expense _expense({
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

  group('SpendingHabitsCalculator — empty, single, and core M1–M3', () {
    test('handles empty dataset and counts future expenses across snapshot', () {
      final period = HabitsPeriod.resolve(
        kind: HabitsPeriodKind.currentMonth,
        referenceDate: DateTime(2026, 4, 10),
      );
      final result = calculator.calculate(
        expenses: [
          _expense(
            id: 'f1',
            cents: 500,
            category: 'coffee',
            date: DateTime(2026, 4, 11),
          ),
          _expense(
            id: 'f2',
            cents: 1200,
            category: 'food',
            date: DateTime(2026, 6, 1),
          ),
        ],
        period: period,
      );

      expect(result.isEmpty, isTrue);
      expect(result.summary.totalSpentCents, 0);
      expect(result.summary.recordedExpenseCount, 0);
      expect(result.summary.activeDaysCount, 0);
      expect(result.summary.periodCalendarDays, 10);
      expect(result.summary.averagePerExpenseCents, isNull);
      expect(result.summary.averagePerActiveDayCents, isNull);
      expect(result.summary.averagePerCalendarDayCents, isNull);
      expect(result.categories, isEmpty);
      expect(result.smallRecurring.expenseCount, 0);
      expect(result.recurringMerchants, isEmpty);
      expect(result.topInsightEligibleMerchant, isNull);
      expect(result.comparison.status, HabitComparisonStatus.missingCurrentData);
      expect(result.comparableCurrentActiveDaysCount, 0);
      expect(result.excludedFutureExpenseCount, 2);
    });

    test('computes single 1-cent expense and multi-expense same-day vs multi-day averages', () {
      final period = HabitsPeriod.resolve(
        kind: HabitsPeriodKind.last7Days,
        referenceDate: DateTime(2026, 4, 10),
      );

      // Single 1-cent expense over 7 days -> calendar-day average rounds to 0 cents.
      final single = calculator.calculate(
        expenses: [
          _expense(
            id: 's1',
            cents: 1,
            category: 'coffee',
            date: DateTime(2026, 4, 10),
          ),
        ],
        period: period,
      );
      expect(single.summary.totalSpentCents, 1);
      expect(single.summary.recordedExpenseCount, 1);
      expect(single.summary.activeDaysCount, 1);
      expect(single.summary.activeDaysShareBasisPoints, 1429); // 10000/7
      expect(single.summary.averageExpensesPerActiveDayTenths, 10);
      expect(single.summary.averagePerExpenseCents, 1);
      expect(single.summary.averagePerActiveDayCents, 1);
      expect(single.summary.averagePerCalendarDayCents, 0);

      // Multiple records on 1 day vs 2 distinct days: total = 1000c, count = 3, days = 2.
      final multi = calculator.calculate(
        expenses: [
          _expense(
            id: 'm1',
            cents: 250,
            category: 'coffee',
            date: DateTime(2026, 4, 4), // inclusive start boundary
          ),
          _expense(
            id: 'm2',
            cents: 350,
            category: 'coffee',
            date: DateTime(2026, 4, 4), // same day
          ),
          _expense(
            id: 'm3',
            cents: 400,
            category: 'food',
            date: DateTime(2026, 4, 10), // inclusive end boundary
          ),
        ],
        period: period,
      );
      expect(multi.summary.totalSpentCents, 1000);
      expect(multi.summary.recordedExpenseCount, 3);
      expect(multi.summary.activeDaysCount, 2);
      expect(multi.summary.activeDaysShareBasisPoints, 2857); // 20000/7
      expect(multi.summary.averageExpensesPerActiveDayTenths, 15); // 30/2
      expect(multi.summary.averagePerExpenseCents, 333); // 1000/3
      expect(multi.summary.averagePerActiveDayCents, 500); // 1000/2
      expect(multi.summary.averagePerCalendarDayCents, 143); // 1000/7
    });
  });

  group('SpendingHabitsCalculator — M4 categories, ties, and unknown categories', () {
    test('preserves unknown categories, breaks ties deterministically, and rounds shares independently', () {
      final period = HabitsPeriod.resolve(
        kind: HabitsPeriodKind.last30Days,
        referenceDate: DateTime(2026, 4, 30),
      );
      // 3 equal-spend categories of 1000c each -> independent 3333 bps each (sum 9999).
      final result = calculator.calculate(
        expenses: [
          _expense(
            id: 'u1',
            cents: 1000,
            category: 'legacy_unknown',
            date: DateTime(2026, 4, 5),
          ),
          _expense(
            id: 'f1',
            cents: 500,
            category: 'food',
            date: DateTime(2026, 4, 5),
          ),
          _expense(
            id: 'f2',
            cents: 500,
            category: 'food',
            date: DateTime(2026, 4, 6),
          ),
          _expense(
            id: 'c1',
            cents: 500,
            category: 'coffee',
            date: DateTime(2026, 4, 5),
          ),
          _expense(
            id: 'c2',
            cents: 500,
            category: 'coffee',
            date: DateTime(2026, 4, 5),
          ),
        ],
        period: period,
      );

      // Tie-break on spentCents (1000 each):
      // food (count 2, days 2) > coffee (count 2, days 1) > legacy_unknown (count 1).
      expect(result.categories.map((c) => c.categoryId), [
        'food',
        'coffee',
        'legacy_unknown',
      ]);
      expect(result.categories[0].isKnownCategory, isTrue);
      expect(result.categories[2].isKnownCategory, isFalse);
      expect(result.categories.map((c) => c.shareBasisPoints), [
        3333,
        3333,
        3333,
      ]);
      expect(
        result.categories.fold(0, (s, c) => s + c.shareBasisPoints),
        9999,
      );
    });
  });

  group('SpendingHabitsCalculator — M5 small recurring exact boundaries', () {
    test('enforces 1000-cent inclusive amount limit and last7Days thresholds', () {
      final last7 = HabitsPeriod.resolve(
        kind: HabitsPeriodKind.last7Days,
        referenceDate: DateTime(2026, 4, 10),
      );

      // 1001 cents excluded; 1000 cents included.
      final amountBoundary = calculator.calculate(
        expenses: [
          _expense(
            id: 'a1',
            cents: 999,
            category: 'coffee',
            date: DateTime(2026, 4, 4),
          ),
          _expense(
            id: 'a2',
            cents: 1000,
            category: 'coffee',
            date: DateTime(2026, 4, 5),
          ),
          _expense(
            id: 'a3',
            cents: 1001,
            category: 'coffee',
            date: DateTime(2026, 4, 6),
          ),
        ],
        period: last7,
      );
      expect(amountBoundary.smallRecurring.expenseCount, 2);
      expect(amountBoundary.smallRecurring.totalSpentCents, 1999);
      expect(amountBoundary.smallRecurring.qualifiesAsRecurringPattern, isFalse);

      // last7Days immediately below total (599c across 3 days, 3 records) -> false.
      final belowTotal7d = calculator.calculate(
        expenses: [
          _expense(id: 'b1', cents: 200, category: 'coffee', date: DateTime(2026, 4, 4)),
          _expense(id: 'b2', cents: 200, category: 'coffee', date: DateTime(2026, 4, 5)),
          _expense(id: 'b3', cents: 199, category: 'coffee', date: DateTime(2026, 4, 6)),
        ],
        period: last7,
      );
      expect(belowTotal7d.smallRecurring.totalSpentCents, 599);
      expect(belowTotal7d.smallRecurring.qualifiesAsRecurringPattern, isFalse);

      // last7Days exact boundary (3 records, 3 distinct days, 600c) -> true.
      final exact7d = calculator.calculate(
        expenses: [
          _expense(id: 'e1', cents: 200, category: 'coffee', date: DateTime(2026, 4, 4)),
          _expense(id: 'e2', cents: 200, category: 'coffee', date: DateTime(2026, 4, 5)),
          _expense(id: 'e3', cents: 200, category: 'coffee', date: DateTime(2026, 4, 6)),
        ],
        period: last7,
      );
      expect(exact7d.smallRecurring.qualifiesAsRecurringPattern, isTrue);

      // last7Days 3 records on only 2 distinct days -> false.
      final belowDays7d = calculator.calculate(
        expenses: [
          _expense(id: 'd1', cents: 300, category: 'coffee', date: DateTime(2026, 4, 4)),
          _expense(id: 'd2', cents: 300, category: 'coffee', date: DateTime(2026, 4, 4)),
          _expense(id: 'd3', cents: 300, category: 'coffee', date: DateTime(2026, 4, 5)),
        ],
        period: last7,
      );
      expect(belowDays7d.smallRecurring.distinctDaysCount, 2);
      expect(belowDays7d.smallRecurring.qualifiesAsRecurringPattern, isFalse);
    });

    test('enforces last30Days and currentMonth exact small-recurring boundaries', () {
      for (final kind in [
        HabitsPeriodKind.last30Days,
        HabitsPeriodKind.currentMonth,
      ]) {
        final period = HabitsPeriod.resolve(
          kind: kind,
          referenceDate: DateTime(2026, 4, 20),
        );

        // 3 records (below 4) with 1200c -> false.
        final belowCount = calculator.calculate(
          expenses: [
            _expense(id: 'c1', cents: 400, category: 'coffee', date: DateTime(2026, 4, 1)),
            _expense(id: 'c2', cents: 400, category: 'coffee', date: DateTime(2026, 4, 2)),
            _expense(id: 'c3', cents: 400, category: 'coffee', date: DateTime(2026, 4, 3)),
          ],
          period: period,
        );
        expect(belowCount.smallRecurring.qualifiesAsRecurringPattern, isFalse);

        // 4 records across 3 days totaling 999c (below 1000c) -> false.
        final belowTotal = calculator.calculate(
          expenses: [
            _expense(id: 't1', cents: 250, category: 'coffee', date: DateTime(2026, 4, 1)),
            _expense(id: 't2', cents: 250, category: 'coffee', date: DateTime(2026, 4, 1)),
            _expense(id: 't3', cents: 250, category: 'coffee', date: DateTime(2026, 4, 2)),
            _expense(id: 't4', cents: 249, category: 'coffee', date: DateTime(2026, 4, 3)),
          ],
          period: period,
        );
        expect(belowTotal.smallRecurring.totalSpentCents, 999);
        expect(belowTotal.smallRecurring.qualifiesAsRecurringPattern, isFalse);

        // Exact boundary: 4 records, 3 distinct days, 1000c -> true.
        final exact = calculator.calculate(
          expenses: [
            _expense(id: 'x1', cents: 250, category: 'coffee', date: DateTime(2026, 4, 1)),
            _expense(id: 'x2', cents: 250, category: 'coffee', date: DateTime(2026, 4, 1)),
            _expense(id: 'x3', cents: 250, category: 'coffee', date: DateTime(2026, 4, 2)),
            _expense(id: 'x4', cents: 250, category: 'coffee', date: DateTime(2026, 4, 3)),
          ],
          period: period,
        );
        expect(exact.smallRecurring.qualifiesAsRecurringPattern, isTrue);
        expect(exact.smallRecurring.dominantCategoryId, 'coffee');
      }
    });
  });

  group('SpendingHabitsCalculator — M7 merchants, diaeresis, and topInsightEligibleMerchant', () {
    test('groups conservatively, selects deterministic display names, and tracks insight-eligible merchant beyond top-3 display cap', () {
      final period = HabitsPeriod.resolve(
        kind: HabitsPeriodKind.last30Days,
        referenceDate: DateTime(2026, 4, 30),
      );
      final expenses = <Expense>[
        // Three 4-count merchants across only 2 days (fill top 3 displayed list, ineligible for 3-day insight).
        for (final m in ['Α-Μαγαζί', 'Β-Μαγαζί', 'Γ-Μαγαζί']) ...[
          _expense(id: '${m}_1', cents: 500, category: 'food', merchant: m, date: DateTime(2026, 4, 1)),
          _expense(id: '${m}_2', cents: 500, category: 'food', merchant: m, date: DateTime(2026, 4, 1)),
          _expense(id: '${m}_3', cents: 500, category: 'food', merchant: m, date: DateTime(2026, 4, 2)),
          _expense(id: '${m}_4', cents: 500, category: 'food', merchant: m, date: DateTime(2026, 4, 2)),
        ],
        // 4th merchant: 3 entries across 3 distinct days with accent/case variants -> insight-eligible!
        _expense(
          id: 'd1',
          cents: 300,
          category: 'coffee',
          merchant: 'μαϊου καφε',
          date: DateTime(2026, 4, 3),
          createdMinute: 1,
        ),
        _expense(
          id: 'd2',
          cents: 300,
          category: 'coffee',
          merchant: 'Μαΐου Καφέ',
          date: DateTime(2026, 4, 4),
          createdMinute: 2,
        ),
        _expense(
          id: 'd3',
          cents: 300,
          category: 'coffee',
          merchant: 'Μαΐου Καφέ',
          date: DateTime(2026, 4, 5),
          createdMinute: 3,
        ),
        // Same spelling WITHOUT diaeresis must NOT merge with Μαΐου Καφέ.
        _expense(
          id: 'nd1',
          cents: 300,
          category: 'coffee',
          merchant: 'Μαίου Καφέ',
          date: DateTime(2026, 4, 6),
        ),
        _expense(
          id: 'nd2',
          cents: 300,
          category: 'coffee',
          merchant: 'Μαίου Καφέ',
          date: DateTime(2026, 4, 7),
        ),
      ];

      final result = calculator.calculate(expenses: expenses, period: period);

      // Display list capped at 3.
      expect(result.recurringMerchants, hasLength(3));
      expect(result.recurringMerchants.map((m) => m.displayName), [
        'Α-Μαγαζί',
        'Β-Μαγαζί',
        'Γ-Μαγαζί',
      ]);

      // Insight-eligible merchant still discovered accurately despite being #4!
      expect(result.topInsightEligibleMerchant, isNotNull);
      expect(result.topInsightEligibleMerchant!.displayName, 'Μαΐου Καφέ');
      expect(result.topInsightEligibleMerchant!.normalizedKey, 'μαϊου καφε');
      expect(result.topInsightEligibleMerchant!.expenseCount, 3);
      expect(result.topInsightEligibleMerchant!.activeDaysCount, 3);
    });
  });

  group('SpendingHabitsCalculator — end-to-end M1–M7, edits/deletes, integrity, and large dataset', () {
    test('exercises M1–M7 together on truncated March 31, preserves input order independence, and reflects edits/deletions', () {
      final march31 = HabitsPeriod.resolve(
        kind: HabitsPeriodKind.currentMonth,
        referenceDate: DateTime(2026, 3, 31),
      );
      final baseExpenses = <Expense>[
        // Previous comparable window (Feb 1..28): 3 expenses, 3000c.
        _expense(id: 'p1', cents: 1000, category: 'food', merchant: 'Ταβέρνα', date: DateTime(2026, 2, 2)),
        _expense(id: 'p2', cents: 1000, category: 'supermarket', merchant: 'Μάρκετ', date: DateTime(2026, 2, 15)),
        _expense(id: 'p3', cents: 1000, category: 'coffee', merchant: 'Φούρνος', date: DateTime(2026, 2, 28)),
        // Comparable current window (Mar 1..28): 4 expenses on 3 days, 4200c.
        _expense(id: 'c1', cents: 300, category: 'coffee', merchant: 'Φούρνος', date: DateTime(2026, 3, 1)),
        _expense(id: 'c2', cents: 300, category: 'coffee', merchant: 'ΦΟΥΡΝΟΣ', date: DateTime(2026, 3, 10)),
        _expense(id: 'c3', cents: 400, category: 'coffee', merchant: 'Φούρνος', date: DateTime(2026, 3, 20)),
        _expense(id: 'c4', cents: 3200, category: 'supermarket', merchant: 'Μάρκετ', date: DateTime(2026, 3, 20)),
        // Truncated days (Mar 29..31): included in M1–M5 & M7, excluded from M6!
        _expense(id: 't1', cents: 500, category: 'coffee', merchant: 'Φούρνος', date: DateTime(2026, 3, 30)),
        // Future expense (Apr 1): excluded everywhere, counted in excludedFutureExpenseCount.
        _expense(id: 'f1', cents: 9999, category: 'food', merchant: 'Μελλοντικό', date: DateTime(2026, 4, 1)),
      ];

      final originalCopy = List<Expense>.from(baseExpenses);
      final forward = calculator.calculate(expenses: baseExpenses, period: march31);
      final reversed = calculator.calculate(
        expenses: baseExpenses.reversed.toList(),
        period: march31,
      );

      // Input immutability + permutation determinism.
      expect(baseExpenses, originalCopy);
      expect(forward, reversed);
      expect(
        () => forward.categories.clear(),
        throwsUnsupportedError,
      );
      expect(
        () => forward.recurringMerchants.clear(),
        throwsUnsupportedError,
      );

      // M1–M3 over full selectedRange (Mar 1..31): 4200 + 500 = 4700c, 5 records, 4 active days.
      expect(forward.summary.totalSpentCents, 4700);
      expect(forward.summary.recordedExpenseCount, 5);
      expect(forward.summary.activeDaysCount, 4);
      expect(forward.summary.periodCalendarDays, 31);
      expect(forward.summary.averagePerExpenseCents, 940);
      expect(forward.summary.averagePerActiveDayCents, 1175);
      expect(forward.summary.averagePerCalendarDayCents, 152); // 4700/31

      // M4 categories: supermarket 3200c (6809 bps), coffee 1500c (3191 bps).
      expect(forward.categories.map((c) => c.categoryId), ['supermarket', 'coffee']);
      expect(forward.categories[0].shareBasisPoints, 6809);
      expect(forward.categories[1].shareBasisPoints, 3191);

      // M5 small recurring: 4 coffee expenses (300+300+400+500 = 1500c across 4 days) -> qualifies!
      expect(forward.smallRecurring.expenseCount, 4);
      expect(forward.smallRecurring.distinctDaysCount, 4);
      expect(forward.smallRecurring.totalSpentCents, 1500);
      expect(forward.smallRecurring.qualifiesAsRecurringPattern, isTrue);

      // M6 comparison strictly on Mar 1..28 (4200c, 4 records, 3 days) vs Feb 1..28 (3000c, 3 records).
      expect(forward.comparison.status, HabitComparisonStatus.available);
      expect(forward.comparison.isTruncatedForEqualDuration, isTrue);
      expect(forward.comparison.currentSpentCents, 4200);
      expect(forward.comparison.previousSpentCents, 3000);
      expect(forward.comparison.deltaCents, 1200);
      expect(forward.comparison.changeBasisPoints, 4000); // +40%
      expect(forward.comparableCurrentActiveDaysCount, 3);

      // M7 merchant: Φούρνος (4 entries across 4 days, 1500c, avg 375c).
      expect(forward.recurringMerchants, hasLength(1));
      expect(forward.recurringMerchants.single.displayName, 'Φούρνος');
      expect(forward.recurringMerchants.single.expenseCount, 4);
      expect(forward.recurringMerchants.single.activeDaysCount, 4);
      expect(forward.excludedFutureExpenseCount, 1);

      // Recalculation after edit (c4 updated 3200 -> 1200) and deletion (t1 removed).
      final editedSnapshot = <Expense>[
        for (final e in baseExpenses)
          if (e.id != 't1')
            e.id == 'c4'
                ? e.copyWith(
                    amountCents: 1200,
                    updatedAt: DateTime.utc(2026, 3, 31, 12),
                  )
                : e,
      ];
      final afterMutation = calculator.calculate(
        expenses: editedSnapshot,
        period: march31,
      );
      expect(afterMutation.summary.totalSpentCents, 2200);
      expect(afterMutation.summary.recordedExpenseCount, 4);
      expect(afterMutation.smallRecurring.expenseCount, 3);
      expect(afterMutation.smallRecurring.qualifiesAsRecurringPattern, isFalse);
      expect(afterMutation.comparison.currentSpentCents, 2200);
      expect(afterMutation.comparison.deltaCents, -800);
    });

    test('rejects duplicate IDs and overflows above int64 with sanitized exceptions', () {
      final period = HabitsPeriod.resolve(
        kind: HabitsPeriodKind.last7Days,
        referenceDate: DateTime(2026, 4, 10),
      );

      expect(
        () => calculator.calculate(
          expenses: [
            _expense(id: 'same', cents: 100, category: 'coffee', date: DateTime(2026, 4, 5)),
            _expense(id: 'same', cents: 200, category: 'food', date: DateTime(2026, 4, 6)),
          ],
          period: period,
        ),
        throwsA(
          isA<HabitsCalculationException>().having(
            (e) => e.kind,
            'kind',
            HabitsCalculationFailureKind.duplicateExpenseId,
          ),
        ),
      );

      expect(
        () => calculator.calculate(
          expenses: [
            _expense(
              id: 'o1',
              cents: HabitsArithmetic.maxInt64,
              category: 'food',
              date: DateTime(2026, 4, 5),
            ),
            _expense(
              id: 'o2',
              cents: 1,
              category: 'food',
              date: DateTime(2026, 4, 6),
            ),
          ],
          period: period,
        ),
        throwsA(
          isA<HabitsCalculationException>().having(
            (e) => e.kind,
            'kind',
            HabitsCalculationFailureKind.unrepresentableMonetaryTotal,
          ),
        ),
      );
    });

    test('computes deterministic exact totals on a representative larger 180-expense dataset', () {
      // 60 consecutive days ending 2026-04-30 (30 previous + 30 current), 3 expenses/day = 180 expenses + 5 future.
      final ref = DateTime(2026, 4, 30);
      final period = HabitsPeriod.resolve(
        kind: HabitsPeriodKind.last30Days,
        referenceDate: ref,
      );
      final dataset = <Expense>[];
      var seq = 0;

      // Previous 30 days (Mar 2..Mar 31): 3 expenses/day = 90 expenses, 500c + 1000c + 1500c = 3000c/day -> 90,000c.
      for (var offset = 59; offset >= 30; offset--) {
        final day = DateTime(ref.year, ref.month, ref.day - offset);
        dataset.add(_expense(id: 'e${seq++}', cents: 500, category: 'coffee', merchant: 'Καφέ Κέντρο', date: day));
        dataset.add(_expense(id: 'e${seq++}', cents: 1000, category: 'food', merchant: 'Φούρνος Πλατείας', date: day));
        dataset.add(_expense(id: 'e${seq++}', cents: 1500, category: 'supermarket', merchant: 'Σούπερ Μάρκετ', date: day));
      }

      // Current 30 days (Apr 1..Apr 30): 3 expenses/day = 90 expenses, 300c + 700c + 2600c = 3600c/day -> 108,000c (+20%).
      for (var offset = 29; offset >= 0; offset--) {
        final day = DateTime(ref.year, ref.month, ref.day - offset);
        dataset.add(_expense(id: 'e${seq++}', cents: 300, category: 'coffee', merchant: 'Καφέ Κέντρο', date: day));
        dataset.add(_expense(id: 'e${seq++}', cents: 700, category: 'transportation', merchant: 'Μετρό', date: day));
        dataset.add(_expense(id: 'e${seq++}', cents: 2600, category: 'supermarket', merchant: 'Σούπερ Μάρκετ', date: day));
      }

      // 5 future expenses.
      for (var i = 1; i <= 5; i++) {
        dataset.add(
          _expense(
            id: 'future_$i',
            cents: 1000,
            category: 'food',
            date: DateTime(2026, 5, i),
          ),
        );
      }

      final result = calculator.calculate(expenses: dataset, period: period);

      expect(result.summary.recordedExpenseCount, 90);
      expect(result.summary.activeDaysCount, 30);
      expect(result.summary.totalSpentCents, 108000);
      expect(result.summary.averagePerExpenseCents, 1200);
      expect(result.summary.averagePerActiveDayCents, 3600);
      expect(result.summary.averagePerCalendarDayCents, 3600);
      expect(result.summary.averageExpensesPerActiveDayTenths, 30);
      expect(result.summary.activeDaysShareBasisPoints, 10000);

      // Small expenses <= 1000c: 30 coffee (9000c) + 30 transportation (21000c) = 60 records, 30 days, 30000c.
      expect(result.smallRecurring.expenseCount, 60);
      expect(result.smallRecurring.distinctDaysCount, 30);
      expect(result.smallRecurring.totalSpentCents, 30000);
      expect(result.smallRecurring.dominantCategoryId, 'transportation'); // tie on 30 count, 21000c > 9000c
      expect(result.smallRecurring.qualifiesAsRecurringPattern, isTrue);

      // Comparison: 108,000 vs 90,000 -> +18,000c = exact +20% (+2000 bps).
      expect(result.comparison.status, HabitComparisonStatus.available);
      expect(result.comparison.deltaCents, 18000);
      expect(result.comparison.changeBasisPoints, 2000);
      expect(result.excludedFutureExpenseCount, 5);

      // Merchants tied at 30 entries each -> ranked by totalSpentCents DESC.
      expect(result.recurringMerchants.map((m) => m.displayName), [
        'Σούπερ Μάρκετ',
        'Μετρό',
        'Καφέ Κέντρο',
      ]);
    });
  });
}
