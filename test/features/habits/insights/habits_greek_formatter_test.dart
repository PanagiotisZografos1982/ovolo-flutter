import 'package:flutter_test/flutter_test.dart';
import 'package:ovolo/features/habits/calculations/habits_arithmetic.dart';
import 'package:ovolo/features/habits/domain/habits_period.dart';
import 'package:ovolo/features/habits/insights/habits_greek_formatter.dart';

void main() {
  group('HabitsGreekFormatter', () {
    test('formats Greek euro amounts accurately including extreme 64-bit bounds', () {
      expect(HabitsGreekFormatter.formatEuroCents(0), '0 €');
      expect(HabitsGreekFormatter.formatEuroCents(4), '0,04 €');
      expect(HabitsGreekFormatter.formatEuroCents(100), '1 €');
      expect(HabitsGreekFormatter.formatEuroCents(2340), '23,40 €');
      expect(HabitsGreekFormatter.formatEuroCents(-150), '-1,50 €');
      expect(HabitsGreekFormatter.formatEuroMagnitudeCents(-2000), '20 €');
      expect(HabitsGreekFormatter.formatSignedEuroDeltaCents(2000), '+20 €');
      expect(HabitsGreekFormatter.formatSignedEuroDeltaCents(-2050), '-20,50 €');
      expect(HabitsGreekFormatter.formatSignedEuroDeltaCents(0), '0 €');
      expect(
        HabitsGreekFormatter.formatEuroCents(HabitsArithmetic.maxInt64),
        '92233720368547758,07 €',
      );
      expect(
        HabitsGreekFormatter.formatEuroCents(HabitsArithmetic.minInt64),
        '-92233720368547758,08 €',
      );
      expect(
        HabitsGreekFormatter.formatEuroMagnitudeCents(HabitsArithmetic.minInt64),
        '92233720368547758,08 €',
      );
    });

    test('formats percentages without double negatives, fake precision, or overflow', () {
      expect(HabitsGreekFormatter.formatBasisPointsMagnitudePercent(0), '0%');
      expect(HabitsGreekFormatter.formatBasisPointsMagnitudePercent(2000), '20%');
      expect(HabitsGreekFormatter.formatBasisPointsMagnitudePercent(2049), '20%');
      expect(HabitsGreekFormatter.formatBasisPointsMagnitudePercent(2050), '21%');
      expect(HabitsGreekFormatter.formatBasisPointsMagnitudePercent(-2000), '20%');
      expect(HabitsGreekFormatter.formatBasisPointsMagnitudePercent(35000), '350%');
      expect(
        HabitsGreekFormatter.formatBasisPointsMagnitudePercent(
          HabitsArithmetic.maxInt64,
        ),
        '92233720368547758%',
      );
      expect(HabitsGreekFormatter.formatSignedBasisPointsPercent(2000), '+20%');
      expect(HabitsGreekFormatter.formatSignedBasisPointsPercent(-2000), '-20%');
      expect(HabitsGreekFormatter.formatSignedBasisPointsPercent(0), '0%');
    });

    test('formats dates, ranges, safe Greek category labels, and singular/plural counts', () {
      expect(
        HabitsGreekFormatter.formatCalendarDate(DateTime(2026, 4, 5)),
        '5/4/2026',
      );
      expect(
        HabitsGreekFormatter.formatDateRange(
          HabitsDateRange(
            start: DateTime(2026, 4, 5),
            end: DateTime(2026, 4, 5),
          ),
        ),
        '5/4/2026',
      );
      expect(
        HabitsGreekFormatter.formatDateRange(
          HabitsDateRange(
            start: DateTime(2026, 3, 1),
            end: DateTime(2026, 3, 28),
          ),
        ),
        '1/3/2026 – 28/3/2026',
      );

      expect(HabitsGreekFormatter.safeCategoryLabel('coffee'), 'Καφές');
      expect(HabitsGreekFormatter.safeCategoryLabel('supermarket'), 'Σούπερ-Μάρκετ');
      expect(HabitsGreekFormatter.safeCategoryLabel('food'), 'Φαγητό');
      expect(HabitsGreekFormatter.safeCategoryLabel('transportation'), 'Μετακινήσεις');
      expect(HabitsGreekFormatter.safeCategoryLabel('uncategorized'), 'Χωρίς κατηγορία');
      // Unknown raw category IDs are never exposed to users.
      expect(
        HabitsGreekFormatter.safeCategoryLabel('raw_internal_legacy_id'),
        HabitsGreekFormatter.unknownCategoryGreekLabel,
      );

      expect(HabitsGreekFormatter.formatExpenseRecordCount(1), '1 καταχώρηση');
      expect(HabitsGreekFormatter.formatExpenseRecordCount(3), '3 καταχωρήσεις');
      expect(HabitsGreekFormatter.formatSmallExpenseCount(1), '1 δαπάνη');
      expect(HabitsGreekFormatter.formatSmallExpenseCount(4), '4 δαπάνες');
      expect(HabitsGreekFormatter.formatDistinctDaysCount(1), '1 ημέρα');
      expect(
        HabitsGreekFormatter.formatDistinctDaysCount(3),
        '3 διαφορετικές ημέρες',
      );
    });

    test('formats direct unrounded ratios without double rounding and formats tenths', () {
      expect(
        HabitsGreekFormatter.formatDirectRatioPercent(
          numerator: BigInt.from(204996),
          denominator: BigInt.from(1000000),
          includeSign: true,
        ),
        'περίπου +20%',
      );
      expect(
        HabitsGreekFormatter.formatDirectRatioPercent(
          numerator: BigInt.from(-204996),
          denominator: BigInt.from(1000000),
          includeSign: true,
        ),
        'περίπου -20%',
      );
      expect(
        HabitsGreekFormatter.formatDirectRatioPercent(
          numerator: BigInt.from(200000),
          denominator: BigInt.from(1000000),
          includeSign: true,
        ),
        '+20%',
      );
      expect(
        HabitsGreekFormatter.formatDirectRatioPercent(
          numerator: BigInt.from(504996),
          denominator: BigInt.from(1000000),
        ),
        'περίπου 50%',
      );
      expect(
        HabitsGreekFormatter.formatDirectRatioPercent(
          numerator: BigInt.from(1),
          denominator: BigInt.from(1000000),
        ),
        'κάτω από 1%',
      );
      expect(
        HabitsGreekFormatter.formatDirectRatioPercent(
          numerator: BigInt.zero,
          denominator: BigInt.from(1000),
          includeSign: true,
        ),
        '0%',
      );
      expect(HabitsGreekFormatter.formatTenths(13), '1,3');
      expect(HabitsGreekFormatter.formatTenths(20), '2');
    });
  });
}
