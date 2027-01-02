/// Immutable summary of recorded spending metrics for a complete selected period.
///
/// All monetary values are integer euro cents. Derived averages and ratios carry
/// explicit denominators ([recordedExpenseCount], [activeDaysCount], and
/// [periodCalendarDays]) and are `null` when empty to avoid division by zero.
/// Days without recorded expenses do not establish zero real-world spending.
final class SpendingHabitSummary {
  /// Creates a validated spending habit summary.
  SpendingHabitSummary({
    required this.totalSpentCents,
    required this.recordedExpenseCount,
    required this.activeDaysCount,
    required this.periodCalendarDays,
    required this.activeDaysShareBasisPoints,
    required this.averageExpensesPerActiveDayTenths,
    required this.averagePerExpenseCents,
    required this.averagePerActiveDayCents,
    required this.averagePerCalendarDayCents,
  }) {
    if (periodCalendarDays < 1) {
      throw ArgumentError.value(
        periodCalendarDays,
        'periodCalendarDays',
        'Must be at least 1',
      );
    }
    if (recordedExpenseCount < 0) {
      throw ArgumentError.value(
        recordedExpenseCount,
        'recordedExpenseCount',
        'Must be nonnegative',
      );
    }
    if (totalSpentCents < 0) {
      throw ArgumentError.value(
        totalSpentCents,
        'totalSpentCents',
        'Must be nonnegative',
      );
    }
    if (activeDaysCount < 0 || activeDaysCount > periodCalendarDays) {
      throw ArgumentError.value(
        activeDaysCount,
        'activeDaysCount',
        'Must be between 0 and periodCalendarDays',
      );
    }
    if (activeDaysShareBasisPoints < 0 || activeDaysShareBasisPoints > 10000) {
      throw ArgumentError.value(
        activeDaysShareBasisPoints,
        'activeDaysShareBasisPoints',
        'Must be between 0 and 10000',
      );
    }

    if (recordedExpenseCount == 0) {
      if (totalSpentCents != 0) {
        throw ArgumentError(
          'totalSpentCents must be 0 when recordedExpenseCount is 0',
          'totalSpentCents',
        );
      }
      if (activeDaysCount != 0) {
        throw ArgumentError(
          'activeDaysCount must be 0 when recordedExpenseCount is 0',
          'activeDaysCount',
        );
      }
      if (activeDaysShareBasisPoints != 0) {
        throw ArgumentError(
          'activeDaysShareBasisPoints must be 0 when empty',
          'activeDaysShareBasisPoints',
        );
      }
      if (averageExpensesPerActiveDayTenths != null ||
          averagePerExpenseCents != null ||
          averagePerActiveDayCents != null ||
          averagePerCalendarDayCents != null) {
        throw ArgumentError(
          'Derived averages must be null when recordedExpenseCount is 0',
        );
      }
      return;
    }

    if (totalSpentCents < recordedExpenseCount) {
      throw ArgumentError(
        'totalSpentCents must be at least recordedExpenseCount (1 cent minimum per expense)',
        'totalSpentCents',
      );
    }
    if (activeDaysCount < 1 || activeDaysCount > recordedExpenseCount) {
      throw ArgumentError.value(
        activeDaysCount,
        'activeDaysCount',
        'Must be between 1 and min(recordedExpenseCount, periodCalendarDays)',
      );
    }
    if (averageExpensesPerActiveDayTenths == null ||
        averageExpensesPerActiveDayTenths! < 10) {
      throw ArgumentError.value(
        averageExpensesPerActiveDayTenths,
        'averageExpensesPerActiveDayTenths',
        'Must be at least 10 (1.0 expenses/day) when nonempty',
      );
    }
    if (averagePerExpenseCents == null || averagePerExpenseCents! < 1) {
      throw ArgumentError.value(
        averagePerExpenseCents,
        'averagePerExpenseCents',
        'Must be at least 1 cent when nonempty',
      );
    }
    if (averagePerActiveDayCents == null || averagePerActiveDayCents! < 1) {
      throw ArgumentError.value(
        averagePerActiveDayCents,
        'averagePerActiveDayCents',
        'Must be at least 1 cent when nonempty',
      );
    }
    if (averagePerCalendarDayCents == null || averagePerCalendarDayCents! < 0) {
      throw ArgumentError.value(
        averagePerCalendarDayCents,
        'averagePerCalendarDayCents',
        'Must be nonnegative when nonempty',
      );
    }
  }

  /// Convenience factory for a period with zero recorded expenses.
  factory SpendingHabitSummary.empty({required int periodCalendarDays}) =>
      SpendingHabitSummary(
        totalSpentCents: 0,
        recordedExpenseCount: 0,
        activeDaysCount: 0,
        periodCalendarDays: periodCalendarDays,
        activeDaysShareBasisPoints: 0,
        averageExpensesPerActiveDayTenths: null,
        averagePerExpenseCents: null,
        averagePerActiveDayCents: null,
        averagePerCalendarDayCents: null,
      );

  /// Sum of recorded expense amounts in euro cents.
  final int totalSpentCents;

  /// Number of recorded expenses within the selected period.
  final int recordedExpenseCount;

  /// Distinct local calendar days with at least one recorded expense.
  final int activeDaysCount;

  /// Inclusive number of calendar days in the selected period (explicit denominator).
  final int periodCalendarDays;

  /// Rounded display ratio of [activeDaysCount] to [periodCalendarDays] in
  /// basis points (`0..10000`, where `10000` represents `100.00%`).
  final int activeDaysShareBasisPoints;

  /// Rounded tenths of recorded expenses per active day (`13` = `1.3`),
  /// or `null` when [activeDaysCount] is `0`.
  final int? averageExpensesPerActiveDayTenths;

  /// Rounded average euro cents per recorded expense (denominator:
  /// [recordedExpenseCount]), or `null` when empty.
  final int? averagePerExpenseCents;

  /// Rounded average euro cents per active recording day (denominator:
  /// [activeDaysCount]), or `null` when empty.
  final int? averagePerActiveDayCents;

  /// Rounded average euro cents per calendar day across the period (denominator:
  /// [periodCalendarDays]), or `null` when empty.
  final int? averagePerCalendarDayCents;

  /// Whether zero expenses were recorded in the selected period.
  bool get isEmpty => recordedExpenseCount == 0;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SpendingHabitSummary &&
          other.totalSpentCents == totalSpentCents &&
          other.recordedExpenseCount == recordedExpenseCount &&
          other.activeDaysCount == activeDaysCount &&
          other.periodCalendarDays == periodCalendarDays &&
          other.activeDaysShareBasisPoints == activeDaysShareBasisPoints &&
          other.averageExpensesPerActiveDayTenths ==
              averageExpensesPerActiveDayTenths &&
          other.averagePerExpenseCents == averagePerExpenseCents &&
          other.averagePerActiveDayCents == averagePerActiveDayCents &&
          other.averagePerCalendarDayCents == averagePerCalendarDayCents;

  @override
  int get hashCode => Object.hash(
    totalSpentCents,
    recordedExpenseCount,
    activeDaysCount,
    periodCalendarDays,
    activeDaysShareBasisPoints,
    averageExpensesPerActiveDayTenths,
    averagePerExpenseCents,
    averagePerActiveDayCents,
    averagePerCalendarDayCents,
  );

  @override
  String toString() =>
      'SpendingHabitSummary(totalCents: $totalSpentCents, '
      'count: $recordedExpenseCount, '
      'activeDays: $activeDaysCount/$periodCalendarDays)';
}
