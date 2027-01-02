import 'package:flutter_test/flutter_test.dart';
import 'package:ovolo/core/models/expense.dart';
import 'package:ovolo/core/models/expense_draft.dart';
import 'package:ovolo/core/models/expense_entry_method.dart';
import 'package:ovolo/features/habits/calculations/habits_arithmetic.dart';
import 'package:ovolo/features/habits/calculations/habits_comparison_calculator.dart';
import 'package:ovolo/features/habits/domain/habit_comparison.dart';
import 'package:ovolo/features/habits/domain/habits_period.dart';

Expense _exp(String id, int cents, DateTime date) => Expense.fromDraft(
  draft: ExpenseDraft(
    entryMethod: ExpenseEntryMethod.manual,
    amountCents: cents,
    merchant: 'Merchant $id',
    categoryId: 'coffee',
    date: date,
  ),
  id: id,
  createdAt: DateTime.utc(2026, 1, 1),
  updatedAt: DateTime.utc(2026, 1, 1),
);

void main() {
  group('HabitsComparisonCalculator', () {
    test('enforces comparison status precedence across all six statuses', () {
      // 1. periodOutOfRange (year 1 January currentMonth).
      final year1 = HabitsPeriod.resolve(
        kind: HabitsPeriodKind.currentMonth,
        referenceDate: DateTime(1, 1, 2),
      );
      final outOfRange = HabitsComparisonCalculator.calculate(
        expenses: const [],
        period: year1,
      );
      expect(outOfRange.status, HabitComparisonStatus.periodOutOfRange);

      // 2. insufficientElapsedDays takes precedence over missingCurrentData.
      final day2 = HabitsPeriod.resolve(
        kind: HabitsPeriodKind.currentMonth,
        referenceDate: DateTime(2026, 4, 2),
      );
      final tooFewDays = HabitsComparisonCalculator.calculate(
        expenses: const [],
        period: day2,
      );
      expect(tooFewDays.status, HabitComparisonStatus.insufficientElapsedDays);

      // 3. missingCurrentData takes precedence over missingPreviousData.
      final day10 = HabitsPeriod.resolve(
        kind: HabitsPeriodKind.currentMonth,
        referenceDate: DateTime(2026, 4, 10),
      );
      final missingCurrent = HabitsComparisonCalculator.calculate(
        expenses: const [],
        period: day10,
      );
      expect(missingCurrent.status, HabitComparisonStatus.missingCurrentData);

      // 4. missingPreviousData when current has records but previous is empty.
      final missingPrev = HabitsComparisonCalculator.calculate(
        expenses: [_exp('c1', 500, DateTime(2026, 4, 5))],
        period: day10,
      );
      expect(missingPrev.status, HabitComparisonStatus.missingPreviousData);
      expect(missingPrev.currentSpentCents, 500);
      expect(missingPrev.previousSpentCents, 0);

      // 5. unrepresentable when changeBasisPoints overflows int64.
      final unrepresentable = HabitsComparisonCalculator.calculate(
        expenses: [
          _exp('c1', HabitsArithmetic.maxInt64, DateTime(2026, 4, 5)),
          _exp('p1', 1, DateTime(2026, 3, 5)),
        ],
        period: day10,
      );
      expect(unrepresentable.status, HabitComparisonStatus.unrepresentable);
      expect(unrepresentable.deltaCents, isNull);
      expect(unrepresentable.changeBasisPoints, isNull);

      // 6. available with unclamped positive percentage (+350%).
      final available = HabitsComparisonCalculator.calculate(
        expenses: [
          _exp('c1', 4500, DateTime(2026, 4, 5)),
          _exp('p1', 1000, DateTime(2026, 3, 5)),
        ],
        period: day10,
      );
      expect(available.status, HabitComparisonStatus.available);
      expect(available.deltaCents, 3500);
      expect(available.changeBasisPoints, 35000);
    });

    test('applies inclusive boundaries, truncates unequal months, and excludes future expenses', () {
      // Non-leap March 31: comparable windows are Mar 1..28 vs Feb 1..28.
      final march31 = HabitsPeriod.resolve(
        kind: HabitsPeriodKind.currentMonth,
        referenceDate: DateTime(2026, 3, 31),
      );
      final comparison = HabitsComparisonCalculator.calculate(
        expenses: [
          // Immediately outside previous start (Jan 31) -> excluded.
          _exp('before_prev', 9999, DateTime(2026, 1, 31)),
          // Inclusive previous boundaries (Feb 1 and Feb 28) -> included.
          _exp('prev_start', 600, DateTime(2026, 2, 1)),
          _exp('prev_end', 400, DateTime(2026, 2, 28)),
          // Inclusive comparable current boundaries (Mar 1 and Mar 28) -> included.
          _exp('cur_start', 700, DateTime(2026, 3, 1)),
          _exp('cur_end', 500, DateTime(2026, 3, 28)),
          // Truncated days (Mar 29..31) -> excluded from comparison!
          _exp('cur_truncated', 8000, DateTime(2026, 3, 29)),
          // Future expense -> excluded.
          _exp('future', 9000, DateTime(2026, 4, 1)),
        ],
        period: march31,
      );

      expect(comparison.status, HabitComparisonStatus.available);
      expect(comparison.isTruncatedForEqualDuration, isTrue);
      expect(comparison.comparableDays, 28);
      expect(comparison.currentSpentCents, 1200);
      expect(comparison.currentExpenseCount, 2);
      expect(comparison.previousSpentCents, 1000);
      expect(comparison.previousExpenseCount, 2);
      expect(comparison.deltaCents, 200);
      expect(comparison.changeBasisPoints, 2000);
    });

    test('handles leap year March 29 vs February 29 and year transition January vs December', () {
      final leapMarch29 = HabitsPeriod.resolve(
        kind: HabitsPeriodKind.currentMonth,
        referenceDate: DateTime(2024, 3, 29),
      );
      final leapResult = HabitsComparisonCalculator.calculate(
        expenses: [
          _exp('c1', 1500, DateTime(2024, 3, 29)),
          _exp('p1', 1000, DateTime(2024, 2, 29)),
        ],
        period: leapMarch29,
      );
      expect(leapResult.status, HabitComparisonStatus.available);
      expect(leapResult.isTruncatedForEqualDuration, isFalse);
      expect(leapResult.comparableDays, 29);
      expect(leapResult.changeBasisPoints, 5000);

      final jan10 = HabitsPeriod.resolve(
        kind: HabitsPeriodKind.currentMonth,
        referenceDate: DateTime(2026, 1, 10),
      );
      final janResult = HabitsComparisonCalculator.calculate(
        expenses: [
          _exp('c1', 800, DateTime(2026, 1, 10)),
          _exp('p1', 1000, DateTime(2025, 12, 10)),
          _exp('p_out', 9999, DateTime(2025, 12, 11)),
        ],
        period: jan10,
      );
      expect(janResult.status, HabitComparisonStatus.available);
      expect(janResult.deltaCents, -200);
      expect(janResult.changeBasisPoints, -2000);
    });

    test('rejects duplicate IDs and throws sanitized exception on unrepresentable previous total', () {
      final period = HabitsPeriod.resolve(
        kind: HabitsPeriodKind.last7Days,
        referenceDate: DateTime(2026, 4, 10),
      );
      expect(
        () => HabitsComparisonCalculator.calculate(
          expenses: [
            _exp('dup', 100, DateTime(2026, 4, 5)),
            _exp('dup', 200, DateTime(2026, 4, 6)),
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
        () => HabitsComparisonCalculator.calculate(
          expenses: [
            _exp('c1', 100, DateTime(2026, 4, 5)),
            _exp('p1', HabitsArithmetic.maxInt64, DateTime(2026, 4, 1)),
            _exp('p2', 1, DateTime(2026, 4, 2)),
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
  });
}
