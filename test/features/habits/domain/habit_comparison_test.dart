import 'package:flutter_test/flutter_test.dart';
import 'package:ovolo/features/habits/domain/habit_comparison.dart';
import 'package:ovolo/features/habits/domain/habits_period.dart';

void main() {
  final currentWindow = HabitsDateRange(
    start: DateTime(2026, 3, 1),
    end: DateTime(2026, 3, 28),
  );
  final previousWindow = HabitsDateRange(
    start: DateTime(2026, 2, 1),
    end: DateTime(2026, 2, 28),
  );

  group('HabitComparison', () {
    test('preserves deterministic precedence order in HabitComparisonStatus', () {
      expect(HabitComparisonStatus.values, [
        HabitComparisonStatus.periodOutOfRange,
        HabitComparisonStatus.insufficientElapsedDays,
        HabitComparisonStatus.missingCurrentData,
        HabitComparisonStatus.missingPreviousData,
        HabitComparisonStatus.unrepresentable,
        HabitComparisonStatus.available,
      ]);
    });

    test('constructs all valid comparison statuses cleanly', () {
      final outOfRange = HabitComparison.periodOutOfRange();
      expect(outOfRange.isAvailable, isFalse);
      expect(outOfRange.comparableDays, isNull);
      expect(outOfRange.deltaCents, isNull);

      final insufficientDays = HabitComparison(
        status: HabitComparisonStatus.insufficientElapsedDays,
        currentWindow: HabitsDateRange(
          start: DateTime(2026, 4, 1),
          end: DateTime(2026, 4, 2),
        ),
        previousWindow: HabitsDateRange(
          start: DateTime(2026, 3, 1),
          end: DateTime(2026, 3, 2),
        ),
        isTruncatedForEqualDuration: false,
        currentSpentCents: 1000,
        currentExpenseCount: 2,
        previousSpentCents: 800,
        previousExpenseCount: 2,
        deltaCents: null,
        deltaExpenseCount: null,
        changeBasisPoints: null,
      );
      expect(insufficientDays.comparableDays, 2);

      final missingCurrent = HabitComparison(
        status: HabitComparisonStatus.missingCurrentData,
        currentWindow: currentWindow,
        previousWindow: previousWindow,
        isTruncatedForEqualDuration: true,
        currentSpentCents: 0,
        currentExpenseCount: 0,
        previousSpentCents: 0,
        previousExpenseCount: 0,
        deltaCents: null,
        deltaExpenseCount: null,
        changeBasisPoints: null,
      );
      expect(missingCurrent.isAvailable, isFalse);

      final missingPrevious = HabitComparison(
        status: HabitComparisonStatus.missingPreviousData,
        currentWindow: currentWindow,
        previousWindow: previousWindow,
        isTruncatedForEqualDuration: true,
        currentSpentCents: 5000,
        currentExpenseCount: 4,
        previousSpentCents: 0,
        previousExpenseCount: 0,
        deltaCents: null,
        deltaExpenseCount: null,
        changeBasisPoints: null,
      );
      expect(missingPrevious.isAvailable, isFalse);

      final unrepresentable = HabitComparison(
        status: HabitComparisonStatus.unrepresentable,
        currentWindow: currentWindow,
        previousWindow: previousWindow,
        isTruncatedForEqualDuration: false,
        currentSpentCents: 9223372036854775807,
        currentExpenseCount: 1,
        previousSpentCents: 1,
        previousExpenseCount: 1,
        deltaCents: null,
        deltaExpenseCount: null,
        changeBasisPoints: null,
      );
      expect(unrepresentable.isAvailable, isFalse);

      final available = HabitComparison(
        status: HabitComparisonStatus.available,
        currentWindow: currentWindow,
        previousWindow: previousWindow,
        isTruncatedForEqualDuration: true,
        currentSpentCents: 12000,
        currentExpenseCount: 6,
        previousSpentCents: 10000,
        previousExpenseCount: 5,
        deltaCents: 2000,
        deltaExpenseCount: 1,
        changeBasisPoints: 2000,
      );
      expect(available.isAvailable, isTrue);
      expect(available.comparableDays, 28);

      final unchanged = HabitComparison(
        status: HabitComparisonStatus.available,
        currentWindow: currentWindow,
        previousWindow: previousWindow,
        isTruncatedForEqualDuration: false,
        currentSpentCents: 10000,
        currentExpenseCount: 4,
        previousSpentCents: 10000,
        previousExpenseCount: 5,
        deltaCents: 0,
        deltaExpenseCount: -1,
        changeBasisPoints: 0,
      );
      expect(unchanged.deltaCents, 0);
      expect(unchanged.changeBasisPoints, 0);
    });

    test('rejects invalid precedence, sign mismatches, and inconsistent deltas', () {
      // missingPreviousData is invalid when current is also empty.
      expect(
        () => HabitComparison(
          status: HabitComparisonStatus.missingPreviousData,
          currentWindow: currentWindow,
          previousWindow: previousWindow,
          isTruncatedForEqualDuration: false,
          currentSpentCents: 0,
          currentExpenseCount: 0,
          previousSpentCents: 0,
          previousExpenseCount: 0,
          deltaCents: null,
          deltaExpenseCount: null,
          changeBasisPoints: null,
        ),
        throwsArgumentError,
      );

      // Mismatched deltaCents.
      expect(
        () => HabitComparison(
          status: HabitComparisonStatus.available,
          currentWindow: currentWindow,
          previousWindow: previousWindow,
          isTruncatedForEqualDuration: false,
          currentSpentCents: 12000,
          currentExpenseCount: 6,
          previousSpentCents: 10000,
          previousExpenseCount: 5,
          deltaCents: 1999,
          deltaExpenseCount: 1,
          changeBasisPoints: 2000,
        ),
        throwsArgumentError,
      );

      // Opposite sign on changeBasisPoints.
      expect(
        () => HabitComparison(
          status: HabitComparisonStatus.available,
          currentWindow: currentWindow,
          previousWindow: previousWindow,
          isTruncatedForEqualDuration: false,
          currentSpentCents: 8000,
          currentExpenseCount: 4,
          previousSpentCents: 10000,
          previousExpenseCount: 5,
          deltaCents: -2000,
          deltaExpenseCount: -1,
          changeBasisPoints: 2000,
        ),
        throwsArgumentError,
      );

      // Non-null delta on unavailable status.
      expect(
        () => HabitComparison(
          status: HabitComparisonStatus.unrepresentable,
          currentWindow: currentWindow,
          previousWindow: previousWindow,
          isTruncatedForEqualDuration: false,
          currentSpentCents: 9223372036854775807,
          currentExpenseCount: 1,
          previousSpentCents: 1,
          previousExpenseCount: 1,
          deltaCents: 9223372036854775806,
          deltaExpenseCount: 0,
          changeBasisPoints: null,
        ),
        throwsArgumentError,
      );

      // Overlapping windows rejected.
      expect(
        () => HabitComparison(
          status: HabitComparisonStatus.missingCurrentData,
          currentWindow: HabitsDateRange(
            start: DateTime(2026, 3, 1),
            end: DateTime(2026, 3, 10),
          ),
          previousWindow: HabitsDateRange(
            start: DateTime(2026, 2, 20),
            end: DateTime(2026, 3, 1),
          ),
          isTruncatedForEqualDuration: false,
          currentSpentCents: 0,
          currentExpenseCount: 0,
          previousSpentCents: 0,
          previousExpenseCount: 0,
          deltaCents: null,
          deltaExpenseCount: null,
          changeBasisPoints: null,
        ),
        throwsArgumentError,
      );
    });
  });
}
