import 'package:flutter_test/flutter_test.dart';
import 'package:ovolo/features/habits/domain/spending_habit_summary.dart';

void main() {
  group('SpendingHabitSummary', () {
    test('empty factory creates consistent zero-record summary', () {
      final summary = SpendingHabitSummary.empty(periodCalendarDays: 30);
      expect(summary.isEmpty, isTrue);
      expect(summary.totalSpentCents, 0);
      expect(summary.recordedExpenseCount, 0);
      expect(summary.activeDaysCount, 0);
      expect(summary.periodCalendarDays, 30);
      expect(summary.activeDaysShareBasisPoints, 0);
      expect(summary.averageExpensesPerActiveDayTenths, isNull);
      expect(summary.averagePerExpenseCents, isNull);
      expect(summary.averagePerActiveDayCents, isNull);
      expect(summary.averagePerCalendarDayCents, isNull);
      expect(summary, SpendingHabitSummary.empty(periodCalendarDays: 30));
      expect(
        summary.hashCode,
        SpendingHabitSummary.empty(periodCalendarDays: 30).hashCode,
      );
    });

    test('supports nonempty summary including 1-cent and max-int64 bounds', () {
      // 1-cent expense over 30 days rounds calendar-day average to 0 cents.
      final tiny = SpendingHabitSummary(
        totalSpentCents: 1,
        recordedExpenseCount: 1,
        activeDaysCount: 1,
        periodCalendarDays: 30,
        activeDaysShareBasisPoints: 333,
        averageExpensesPerActiveDayTenths: 10,
        averagePerExpenseCents: 1,
        averagePerActiveDayCents: 1,
        averagePerCalendarDayCents: 0,
      );
      expect(tiny.isEmpty, isFalse);
      expect(tiny.averagePerCalendarDayCents, 0);

      // 64-bit signed int maximum monetary value.
      const maxInt64 = 9223372036854775807;
      final huge = SpendingHabitSummary(
        totalSpentCents: maxInt64,
        recordedExpenseCount: 1,
        activeDaysCount: 1,
        periodCalendarDays: 1,
        activeDaysShareBasisPoints: 10000,
        averageExpensesPerActiveDayTenths: 10,
        averagePerExpenseCents: maxInt64,
        averagePerActiveDayCents: maxInt64,
        averagePerCalendarDayCents: maxInt64,
      );
      expect(huge.totalSpentCents, maxInt64);
    });

    test('rejects invalid invariants and impossible empty/nonempty states', () {
      expect(
        () => SpendingHabitSummary.empty(periodCalendarDays: 0),
        throwsArgumentError,
      );

      // Non-zero total when count is 0.
      expect(
        () => SpendingHabitSummary(
          totalSpentCents: 100,
          recordedExpenseCount: 0,
          activeDaysCount: 0,
          periodCalendarDays: 7,
          activeDaysShareBasisPoints: 0,
          averageExpensesPerActiveDayTenths: null,
          averagePerExpenseCents: null,
          averagePerActiveDayCents: null,
          averagePerCalendarDayCents: null,
        ),
        throwsArgumentError,
      );

      // Non-null average when count is 0.
      expect(
        () => SpendingHabitSummary(
          totalSpentCents: 0,
          recordedExpenseCount: 0,
          activeDaysCount: 0,
          periodCalendarDays: 7,
          activeDaysShareBasisPoints: 0,
          averageExpensesPerActiveDayTenths: null,
          averagePerExpenseCents: 0,
          averagePerActiveDayCents: null,
          averagePerCalendarDayCents: null,
        ),
        throwsArgumentError,
      );

      // Total less than expense count (violates 1-cent minimum per expense).
      expect(
        () => SpendingHabitSummary(
          totalSpentCents: 2,
          recordedExpenseCount: 3,
          activeDaysCount: 2,
          periodCalendarDays: 7,
          activeDaysShareBasisPoints: 2857,
          averageExpensesPerActiveDayTenths: 15,
          averagePerExpenseCents: 1,
          averagePerActiveDayCents: 1,
          averagePerCalendarDayCents: 0,
        ),
        throwsArgumentError,
      );

      // Active days exceeding recordedExpenseCount.
      expect(
        () => SpendingHabitSummary(
          totalSpentCents: 500,
          recordedExpenseCount: 2,
          activeDaysCount: 3,
          periodCalendarDays: 7,
          activeDaysShareBasisPoints: 4286,
          averageExpensesPerActiveDayTenths: 10,
          averagePerExpenseCents: 250,
          averagePerActiveDayCents: 167,
          averagePerCalendarDayCents: 71,
        ),
        throwsArgumentError,
      );

      // Basis points out of 0..10000.
      expect(
        () => SpendingHabitSummary(
          totalSpentCents: 500,
          recordedExpenseCount: 1,
          activeDaysCount: 1,
          periodCalendarDays: 1,
          activeDaysShareBasisPoints: 10001,
          averageExpensesPerActiveDayTenths: 10,
          averagePerExpenseCents: 500,
          averagePerActiveDayCents: 500,
          averagePerCalendarDayCents: 500,
        ),
        throwsArgumentError,
      );

      // Tenths below 10 when nonempty.
      expect(
        () => SpendingHabitSummary(
          totalSpentCents: 500,
          recordedExpenseCount: 1,
          activeDaysCount: 1,
          periodCalendarDays: 7,
          activeDaysShareBasisPoints: 1429,
          averageExpensesPerActiveDayTenths: 9,
          averagePerExpenseCents: 500,
          averagePerActiveDayCents: 500,
          averagePerCalendarDayCents: 71,
        ),
        throwsArgumentError,
      );
    });
  });
}
