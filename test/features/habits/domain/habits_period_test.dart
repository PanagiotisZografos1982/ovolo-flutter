import 'package:flutter_test/flutter_test.dart';
import 'package:ovolo/features/habits/domain/habits_period.dart';

void main() {
  group('HabitsDateRange', () {
    test('normalizes local calendar dates and computes inclusive dayCount', () {
      final range = HabitsDateRange(
        start: DateTime(2026, 4, 1, 14, 30),
        end: DateTime(2026, 4, 10, 9, 15),
      );
      expect(range.start, DateTime(2026, 4, 1));
      expect(range.end, DateTime(2026, 4, 10));
      expect(range.dayCount, 10);
      expect(range.contains(DateTime(2026, 4, 1, 23, 59)), isTrue);
      expect(range.contains(DateTime(2026, 4, 10, 0, 0)), isTrue);
      expect(range.contains(DateTime(2026, 3, 31)), isFalse);
      expect(range.contains(DateTime(2026, 4, 11)), isFalse);
      expect(range.contains(DateTime(0, 12, 31)), isFalse);
      expect(range.contains(DateTime(10000, 1, 1)), isFalse);
    });

    test('counts calendar days accurately across DST transitions and leap years', () {
      // Europe/Athens spring-forward (2026-03-29) and fall-back (2026-10-25).
      final spring = HabitsDateRange(
        start: DateTime(2026, 3, 28),
        end: DateTime(2026, 3, 30),
      );
      expect(spring.dayCount, 3);

      final autumn = HabitsDateRange(
        start: DateTime(2026, 10, 24),
        end: DateTime(2026, 10, 26),
      );
      expect(autumn.dayCount, 3);

      final leapFeb = HabitsDateRange(
        start: DateTime(2024, 2, 1),
        end: DateTime(2024, 2, 29),
      );
      expect(leapFeb.dayCount, 29);

      final nonLeapFeb = HabitsDateRange(
        start: DateTime(2026, 2, 1),
        end: DateTime(2026, 2, 28),
      );
      expect(nonLeapFeb.dayCount, 28);
    });

    test('daysInMonth handles leap years, non-leap centuries, and year bounds', () {
      expect(HabitsDateRange.daysInMonth(2024, 2), 29);
      expect(HabitsDateRange.daysInMonth(2000, 2), 29);
      expect(HabitsDateRange.daysInMonth(1900, 2), 28);
      expect(HabitsDateRange.daysInMonth(2026, 2), 28);
      expect(HabitsDateRange.daysInMonth(1, 1), 31);
      expect(HabitsDateRange.daysInMonth(9999, 12), 31);
      expect(() => HabitsDateRange.daysInMonth(0, 1), throwsRangeError);
      expect(() => HabitsDateRange.daysInMonth(10000, 1), throwsRangeError);
      expect(() => HabitsDateRange.daysInMonth(2026, 0), throwsRangeError);
      expect(() => HabitsDateRange.daysInMonth(2026, 13), throwsRangeError);
    });

    test('tryAddDays handles DST, leap years, and rejects unsupported years', () {
      expect(
        HabitsDateRange.tryAddDays(DateTime(2026, 3, 29), 1),
        DateTime(2026, 3, 30),
      );
      expect(
        HabitsDateRange.tryAddDays(DateTime(2024, 3, 1), -1),
        DateTime(2024, 2, 29),
      );
      expect(
        HabitsDateRange.tryAddDays(DateTime(2026, 3, 1), -1),
        DateTime(2026, 2, 28),
      );
      expect(HabitsDateRange.tryAddDays(DateTime(1, 1, 1), -1), isNull);
      expect(HabitsDateRange.tryAddDays(DateTime(9999, 12, 31), 1), isNull);
      expect(
        HabitsDateRange.tryAddDays(DateTime(2026, 1, 1), 1000000000),
        isNull,
      );
      expect(HabitsDateRange.tryAddDays(DateTime(0, 12, 31), 1), isNull);
    });

    test('rejects reversed ranges and unsupported years', () {
      expect(
        () => HabitsDateRange(
          start: DateTime(2026, 4, 10),
          end: DateTime(2026, 4, 9),
        ),
        throwsArgumentError,
      );
      expect(
        () => HabitsDateRange(
          start: DateTime(0, 12, 31),
          end: DateTime(1, 1, 1),
        ),
        throwsRangeError,
      );
      expect(
        () => HabitsDateRange(
          start: DateTime(9999, 12, 31),
          end: DateTime(10000, 1, 1),
        ),
        throwsRangeError,
      );
    });
  });

  group('HabitsPeriod.resolve and tryResolve', () {
    test('resolves currentMonth with aligned equal-duration comparison', () {
      final period = HabitsPeriod.resolve(
        kind: HabitsPeriodKind.currentMonth,
        referenceDate: DateTime(2026, 4, 15, 18, 45),
      );
      expect(period.referenceDate, DateTime(2026, 4, 15));
      expect(
        period.selectedRange,
        HabitsDateRange(start: DateTime(2026, 4, 1), end: DateTime(2026, 4, 15)),
      );
      expect(period.comparableCurrentRange, period.selectedRange);
      expect(
        period.comparablePreviousRange,
        HabitsDateRange(start: DateTime(2026, 3, 1), end: DateTime(2026, 3, 15)),
      );
      expect(period.isTruncatedForEqualDuration, isFalse);
      expect(period.hasComparablePeriod, isTrue);
    });

    test('resolves currentMonth across year boundary', () {
      final period = HabitsPeriod.resolve(
        kind: HabitsPeriodKind.currentMonth,
        referenceDate: DateTime(2026, 1, 10),
      );
      expect(
        period.comparablePreviousRange,
        HabitsDateRange(
          start: DateTime(2025, 12, 1),
          end: DateTime(2025, 12, 10),
        ),
      );
      expect(period.isTruncatedForEqualDuration, isFalse);
    });

    test('truncates only comparable windows on unequal month lengths', () {
      // Non-leap March 31 vs February (28 days).
      final marchNonLeap = HabitsPeriod.resolve(
        kind: HabitsPeriodKind.currentMonth,
        referenceDate: DateTime(2026, 3, 31),
      );
      expect(marchNonLeap.selectedRange.dayCount, 31);
      expect(
        marchNonLeap.comparableCurrentRange,
        HabitsDateRange(start: DateTime(2026, 3, 1), end: DateTime(2026, 3, 28)),
      );
      expect(
        marchNonLeap.comparablePreviousRange,
        HabitsDateRange(start: DateTime(2026, 2, 1), end: DateTime(2026, 2, 28)),
      );
      expect(marchNonLeap.isTruncatedForEqualDuration, isTrue);

      // Leap year March 29 vs February 29 (equal 29 days, NOT truncated).
      final march29Leap = HabitsPeriod.resolve(
        kind: HabitsPeriodKind.currentMonth,
        referenceDate: DateTime(2024, 3, 29),
      );
      expect(march29Leap.isTruncatedForEqualDuration, isFalse);
      expect(march29Leap.comparableCurrentRange!.dayCount, 29);
      expect(march29Leap.comparablePreviousRange!.dayCount, 29);

      // Leap year March 30 vs February 29 (truncated to 29 days).
      final march30Leap = HabitsPeriod.resolve(
        kind: HabitsPeriodKind.currentMonth,
        referenceDate: DateTime(2024, 3, 30),
      );
      expect(march30Leap.selectedRange.dayCount, 30);
      expect(march30Leap.comparableCurrentRange!.dayCount, 29);
      expect(march30Leap.comparablePreviousRange!.dayCount, 29);
      expect(march30Leap.isTruncatedForEqualDuration, isTrue);

      // May 31 vs April (30 days).
      final may31 = HabitsPeriod.resolve(
        kind: HabitsPeriodKind.currentMonth,
        referenceDate: DateTime(2026, 5, 31),
      );
      expect(may31.selectedRange.dayCount, 31);
      expect(may31.comparableCurrentRange!.dayCount, 30);
      expect(may31.comparablePreviousRange!.dayCount, 30);
      expect(may31.isTruncatedForEqualDuration, isTrue);
    });

    test('resolves last7Days and last30Days with non-overlapping equal windows', () {
      final last7 = HabitsPeriod.resolve(
        kind: HabitsPeriodKind.last7Days,
        referenceDate: DateTime(2026, 4, 10),
      );
      expect(
        last7.selectedRange,
        HabitsDateRange(start: DateTime(2026, 4, 4), end: DateTime(2026, 4, 10)),
      );
      expect(
        last7.comparablePreviousRange,
        HabitsDateRange(
          start: DateTime(2026, 3, 28),
          end: DateTime(2026, 4, 3),
        ),
      );
      expect(last7.selectedRange.dayCount, 7);
      expect(last7.comparablePreviousRange!.dayCount, 7);
      expect(last7.isTruncatedForEqualDuration, isFalse);

      final last30 = HabitsPeriod.resolve(
        kind: HabitsPeriodKind.last30Days,
        referenceDate: DateTime(2026, 4, 15),
      );
      expect(last30.selectedRange.dayCount, 30);
      expect(last30.comparablePreviousRange!.dayCount, 30);
      expect(
        last30.comparablePreviousRange!.end,
        DateTime(2026, 3, 16),
      );
      expect(last30.selectedRange.start, DateTime(2026, 3, 17));
    });

    test('handles year-1 boundaries safely without constructing year 0', () {
      // currentMonth in 0001-01: selectedRange valid, no previous comparison.
      final janYear1 = HabitsPeriod.resolve(
        kind: HabitsPeriodKind.currentMonth,
        referenceDate: DateTime(1, 1, 15),
      );
      expect(janYear1.selectedRange.dayCount, 15);
      expect(janYear1.hasComparablePeriod, isFalse);
      expect(janYear1.comparableCurrentRange, isNull);
      expect(janYear1.comparablePreviousRange, isNull);

      // last7Days on 0001-01-06 cannot construct a 7-day window in year >= 1.
      expect(
        HabitsPeriod.tryResolve(
          kind: HabitsPeriodKind.last7Days,
          referenceDate: DateTime(1, 1, 6),
        ),
        isNull,
      );
      expect(
        () => HabitsPeriod.resolve(
          kind: HabitsPeriodKind.last7Days,
          referenceDate: DateTime(1, 1, 6),
        ),
        throwsRangeError,
      );

      // last7Days on 0001-01-07 has valid selectedRange, null previousRange.
      final day7Year1 = HabitsPeriod.resolve(
        kind: HabitsPeriodKind.last7Days,
        referenceDate: DateTime(1, 1, 7),
      );
      expect(day7Year1.selectedRange.start, DateTime(1, 1, 1));
      expect(day7Year1.hasComparablePeriod, isFalse);

      // last7Days on 0001-01-14 has both selected and previous ranges.
      final day14Year1 = HabitsPeriod.resolve(
        kind: HabitsPeriodKind.last7Days,
        referenceDate: DateTime(1, 1, 14),
      );
      expect(day14Year1.hasComparablePeriod, isTrue);
      expect(day14Year1.comparablePreviousRange!.start, DateTime(1, 1, 1));

      // last30Days on 0001-01-29 cannot construct 30 days.
      expect(
        HabitsPeriod.tryResolve(
          kind: HabitsPeriodKind.last30Days,
          referenceDate: DateTime(1, 1, 29),
        ),
        isNull,
      );

      // last30Days on 0001-01-30 has valid selectedRange, null previousRange.
      final day30Year1 = HabitsPeriod.resolve(
        kind: HabitsPeriodKind.last30Days,
        referenceDate: DateTime(1, 1, 30),
      );
      expect(day30Year1.selectedRange.start, DateTime(1, 1, 1));
      expect(day30Year1.hasComparablePeriod, isFalse);

      // last30Days on 0001-03-01 (60th day of year 1) has both windows.
      final day60Year1 = HabitsPeriod.resolve(
        kind: HabitsPeriodKind.last30Days,
        referenceDate: DateTime(1, 3, 1),
      );
      expect(day60Year1.hasComparablePeriod, isTrue);
      expect(day60Year1.comparablePreviousRange!.start, DateTime(1, 1, 1));

      // Upper year bound 9999-12-31 works cleanly; year 10000 returns null.
      final maxYear = HabitsPeriod.resolve(
        kind: HabitsPeriodKind.currentMonth,
        referenceDate: DateTime(9999, 12, 31),
      );
      expect(maxYear.isTruncatedForEqualDuration, isTrue);
      expect(
        HabitsPeriod.tryResolve(
          kind: HabitsPeriodKind.currentMonth,
          referenceDate: DateTime(10000, 1, 1),
        ),
        isNull,
      );
    });

    test('rejects inconsistent manual HabitsPeriod construction', () {
      final range = HabitsDateRange(
        start: DateTime(2026, 4, 1),
        end: DateTime(2026, 4, 10),
      );
      final prev = HabitsDateRange(
        start: DateTime(2026, 3, 1),
        end: DateTime(2026, 3, 10),
      );

      // Mismatched referenceDate.
      expect(
        () => HabitsPeriod(
          kind: HabitsPeriodKind.currentMonth,
          referenceDate: DateTime(2026, 4, 11),
          selectedRange: range,
        ),
        throwsArgumentError,
      );

      // Only one comparable range supplied.
      expect(
        () => HabitsPeriod(
          kind: HabitsPeriodKind.currentMonth,
          referenceDate: DateTime(2026, 4, 10),
          selectedRange: range,
          comparableCurrentRange: range,
        ),
        throwsArgumentError,
      );

      // Unequal comparable durations.
      expect(
        () => HabitsPeriod(
          kind: HabitsPeriodKind.currentMonth,
          referenceDate: DateTime(2026, 4, 10),
          selectedRange: range,
          comparableCurrentRange: range,
          comparablePreviousRange: HabitsDateRange(
            start: DateTime(2026, 3, 1),
            end: DateTime(2026, 3, 9),
          ),
        ),
        throwsArgumentError,
      );

      // Truncated flag set when ranges are identical.
      expect(
        () => HabitsPeriod(
          kind: HabitsPeriodKind.currentMonth,
          referenceDate: DateTime(2026, 4, 10),
          selectedRange: range,
          comparableCurrentRange: range,
          comparablePreviousRange: prev,
          isTruncatedForEqualDuration: true,
        ),
        throwsArgumentError,
      );

      // Value equality.
      final a = HabitsPeriod.resolve(
        kind: HabitsPeriodKind.last7Days,
        referenceDate: DateTime(2026, 4, 10),
      );
      final b = HabitsPeriod.resolve(
        kind: HabitsPeriodKind.last7Days,
        referenceDate: DateTime(2026, 4, 10),
      );
      expect(a, b);
      expect(a.hashCode, b.hashCode);
    });
  });
}
