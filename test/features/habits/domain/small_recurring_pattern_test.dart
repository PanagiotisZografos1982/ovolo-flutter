import 'package:flutter_test/flutter_test.dart';
import 'package:ovolo/features/habits/domain/small_recurring_pattern.dart';

void main() {
  group('SmallRecurringPattern', () {
    test('empty factory builds valid zero-record pattern', () {
      final empty = SmallRecurringPattern.empty(thresholdCents: 1000);
      expect(empty.expenseCount, 0);
      expect(empty.distinctDaysCount, 0);
      expect(empty.totalSpentCents, 0);
      expect(empty.dominantCategoryId, isNull);
      expect(empty.isDominantCategoryKnown, isFalse);
      expect(empty.qualifiesAsRecurringPattern, isFalse);
      expect(empty, SmallRecurringPattern.empty(thresholdCents: 1000));
      expect(
        empty.hashCode,
        SmallRecurringPattern.empty(thresholdCents: 1000).hashCode,
      );
    });

    test('validates qualifying pattern, unknown dominant category, and BigInt upper bound', () {
      final qualifying = SmallRecurringPattern(
        thresholdCents: 1000,
        expenseCount: 4,
        distinctDaysCount: 3,
        totalSpentCents: 1550,
        shareOfTotalSpentBasisPoints: 3100,
        shareOfTotalCountBasisPoints: 5714,
        dominantCategoryId: 'coffee',
        qualifiesAsRecurringPattern: true,
      );
      expect(qualifying.isDominantCategoryKnown, isTrue);

      final unknownDom = SmallRecurringPattern(
        thresholdCents: 1000,
        expenseCount: 2,
        distinctDaysCount: 2,
        totalSpentCents: 2000,
        shareOfTotalSpentBasisPoints: 10000,
        shareOfTotalCountBasisPoints: 10000,
        dominantCategoryId: 'unknown_legacy',
        qualifiesAsRecurringPattern: false,
      );
      expect(unknownDom.isDominantCategoryKnown, isFalse);

      // Large threshold * count uses BigInt without overflowing 64-bit int.
      final hugeBound = SmallRecurringPattern(
        thresholdCents: 1000000000000,
        expenseCount: 10000000,
        distinctDaysCount: 30,
        totalSpentCents: 9000000000000000000,
        shareOfTotalSpentBasisPoints: 10000,
        shareOfTotalCountBasisPoints: 10000,
        dominantCategoryId: 'coffee',
        qualifiesAsRecurringPattern: true,
      );
      expect(hugeBound.totalSpentCents, 9000000000000000000);
    });

    test('rejects invalid totals, counts, shares, and empty inconsistencies', () {
      expect(
        () => SmallRecurringPattern.empty(thresholdCents: 0),
        throwsArgumentError,
      );

      // Total exceeds count * thresholdCents.
      expect(
        () => SmallRecurringPattern(
          thresholdCents: 1000,
          expenseCount: 2,
          distinctDaysCount: 2,
          totalSpentCents: 2001,
          shareOfTotalSpentBasisPoints: 5000,
          shareOfTotalCountBasisPoints: 5000,
          dominantCategoryId: 'coffee',
          qualifiesAsRecurringPattern: false,
        ),
        throwsArgumentError,
      );

      // Empty count cannot qualify or have dominant category.
      expect(
        () => SmallRecurringPattern(
          thresholdCents: 1000,
          expenseCount: 0,
          distinctDaysCount: 0,
          totalSpentCents: 0,
          shareOfTotalSpentBasisPoints: 0,
          shareOfTotalCountBasisPoints: 0,
          dominantCategoryId: null,
          qualifiesAsRecurringPattern: true,
        ),
        throwsArgumentError,
      );

      // Missing dominant category when count > 0.
      expect(
        () => SmallRecurringPattern(
          thresholdCents: 1000,
          expenseCount: 1,
          distinctDaysCount: 1,
          totalSpentCents: 300,
          shareOfTotalSpentBasisPoints: 10000,
          shareOfTotalCountBasisPoints: 10000,
          dominantCategoryId: ' ',
          qualifiesAsRecurringPattern: false,
        ),
        throwsArgumentError,
      );
    });
  });
}
