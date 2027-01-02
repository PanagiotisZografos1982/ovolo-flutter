import '../../../core/models/expense_category.dart';
import '../calculations/habits_arithmetic.dart';
import '../domain/habits_period.dart';

/// Pure-Dart Greek formatting helpers for A8 habits and behavioral insights.
///
/// Guarantees:
/// - Integer and [BigInt] formatting only (zero floating-point money math).
/// - Greek decimal comma (`23,40 €`) and whole-euro omission (`20 €`), matching
///   Ovolo's existing `euro()` convention while remaining safe for signed and
///   extreme 64-bit `int` values (including `minInt64`).
/// - Safe Greek fallback label for unknown category IDs (never exposes raw IDs).
/// - No double-negative signs in magnitude-based percentage/amount phrases.
final class HabitsGreekFormatter {
  HabitsGreekFormatter._();

  static final BigInt _hundred = BigInt.from(100);

  /// Safe Greek presentation label used whenever a category ID is not in
  /// [ExpenseCategoryCatalog].
  static const String unknownCategoryGreekLabel = 'Άλλη κατηγορία';

  /// Formats integer euro [cents] using Greek decimal formatting.
  ///
  /// Examples: `2000` -> `'20 €'`, `2340` -> `'23,40 €'`, `4` -> `'0,04 €'`,
  /// `-150` -> `'-1,50 €'`.
  static String formatEuroCents(int cents) {
    final value = BigInt.from(cents);
    final magnitude = _formatPositiveOrZeroEuro(value.abs());
    return value.isNegative ? '-$magnitude' : magnitude;
  }

  /// Formats the nonnegative magnitude of [cents] without any sign prefix,
  /// preventing double negatives in phrasing like «μειωμένο κατά 20% (20 €)».
  static String formatEuroMagnitudeCents(int cents) =>
      _formatPositiveOrZeroEuro(BigInt.from(cents).abs());

  /// Formats a signed euro delta with an explicit `+`/`-` prefix (`0 €` has no
  /// sign).
  static String formatSignedEuroDeltaCents(int deltaCents) {
    final value = BigInt.from(deltaCents);
    if (value == BigInt.zero) return '0 €';
    final magnitude = _formatPositiveOrZeroEuro(value.abs());
    return value.isNegative ? '-$magnitude' : '+$magnitude';
  }

  static String _formatPositiveOrZeroEuro(BigInt absCents) {
    final whole = absCents ~/ _hundred;
    final remainder = (absCents % _hundred).toInt();
    return remainder == 0
        ? '$whole €'
        : '$whole,${remainder.toString().padLeft(2, '0')} €';
  }

  /// Formats the nonnegative magnitude of [basisPoints] (`100` bps = `1%`)
  /// rounded half-up to a whole percentage (`2000` -> `'20%'`, `-2000` -> `'20%'`,
  /// `35000` -> `'350%'`).
  ///
  /// Uses [BigInt] intermediates so extreme 64-bit values never overflow.
  static String formatBasisPointsMagnitudePercent(int basisPoints) {
    final rounded = HabitsArithmetic.roundHalfUpNonNegativeBig(
      BigInt.from(basisPoints).abs(),
      _hundred,
    );
    return '$rounded%';
  }

  /// Formats a signed percentage from [basisPoints] with explicit `+`/`-` sign
  /// (`0%` has no sign).
  static String formatSignedBasisPointsPercent(int basisPoints) {
    final value = BigInt.from(basisPoints);
    final rounded = HabitsArithmetic.roundHalfUpNonNegativeBig(
      value.abs(),
      _hundred,
    );
    if (rounded == BigInt.zero) return '0%';
    return value.isNegative ? '-$rounded%' : '+$rounded%';
  }

  /// Formats a whole percentage directly from exact integer [numerator] and
  /// strictly positive [denominator] in a single half-up rounding step,
  /// preventing double rounding through basis points.
  ///
  /// Uses approximate Greek wording («περίπου X%») when the exact ratio is not
  /// a whole percentage, and «κάτω από 1%» for non-zero ratios smaller than
  /// `0.5%` so tiny non-zero shares or changes are never misrepresented as `0%`.
  static String formatDirectRatioPercent({
    required BigInt numerator,
    required BigInt denominator,
    bool includeSign = false,
  }) {
    if (denominator <= BigInt.zero) {
      throw ArgumentError('denominator must be positive', 'denominator');
    }
    if (numerator == BigInt.zero) return '0%';

    final absNum = numerator.abs();
    final scaled = absNum * _hundred;
    final rounded = HabitsArithmetic.roundHalfUpNonNegativeBig(
      scaled,
      denominator,
    );
    if (rounded == BigInt.zero) {
      return 'κάτω από 1%';
    }
    final isApproximate = scaled % denominator != BigInt.zero;
    final sign = includeSign ? (numerator.isNegative ? '-' : '+') : '';
    return isApproximate ? 'περίπου $sign$rounded%' : '$sign$rounded%';
  }

  /// Formats an integer tenths count (e.g. `13` -> `'1,3'`, `20` -> `'2'`)
  /// using the Greek decimal comma without floating-point conversion.
  static String formatTenths(int tenths) {
    final value = BigInt.from(tenths);
    final abs = value.abs();
    final whole = abs ~/ BigInt.from(10);
    final frac = (abs % BigInt.from(10)).toInt();
    final mag = frac == 0 ? '$whole' : '$whole,$frac';
    return value.isNegative ? '-$mag' : mag;
  }

  /// Formats a local calendar date in Greek `D/M/YYYY` format.
  static String formatCalendarDate(DateTime date) =>
      '${date.day}/${date.month}/${date.year}';

  /// Formats an inclusive [HabitsDateRange] in explicit Greek form.
  static String formatDateRange(HabitsDateRange range) {
    if (range.start == range.end) {
      return formatCalendarDate(range.start);
    }
    return '${formatCalendarDate(range.start)} – ${formatCalendarDate(range.end)}';
  }

  /// Maps a known [ExpenseCategoryCatalog] ID to its Greek label, or returns
  /// [unknownCategoryGreekLabel] for any unrecognized category ID so raw IDs
  /// are never surfaced to users.
  static String safeCategoryLabel(String categoryId) {
    if (!ExpenseCategoryCatalog.containsId(categoryId)) {
      return unknownCategoryGreekLabel;
    }
    return switch (categoryId) {
      'coffee' => 'Καφές',
      'supermarket' => 'Σούπερ-Μάρκετ',
      'food' => 'Φαγητό',
      'transportation' => 'Μετακινήσεις',
      'uncategorized' => 'Χωρίς κατηγορία',
      _ => unknownCategoryGreekLabel,
    };
  }

  /// Greek singular/plural for expense records («1 καταχώρηση» / «3 καταχωρήσεις»).
  static String formatExpenseRecordCount(int count) =>
      count == 1 ? '1 καταχώρηση' : '$count καταχωρήσεις';

  /// Greek singular/plural for low-value expense count («1 δαπάνη» / «4 δαπάνες»).
  static String formatSmallExpenseCount(int count) =>
      count == 1 ? '1 δαπάνη' : '$count δαπάνες';

  /// Greek singular/plural for distinct days («1 ημέρα» / «3 διαφορετικές ημέρες»).
  static String formatDistinctDaysCount(int count) =>
      count == 1 ? '1 ημέρα' : '$count διαφορετικές ημέρες';
}
