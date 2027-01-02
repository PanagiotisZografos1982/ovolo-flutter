/// Supported time-period windows for A8 spending habits and behavioral insights.
enum HabitsPeriodKind {
  /// Calendar month-to-date (`1` through `referenceDate.day`).
  currentMonth,

  /// Rolling 30 inclusive local calendar days ending on `referenceDate`.
  last30Days,

  /// Rolling 7 inclusive local calendar days ending on `referenceDate`.
  last7Days,
}

/// Immutable inclusive local calendar date range `[start, end]`.
///
/// Dates are normalized to local midnight `DateTime(year, month, day)` without
/// timezone conversion, matching [ExpenseDraft] calendar-day semantics.
/// Supported years match [ExpenseMapper] and [ExpenseRepository]: `1..9999`.
final class HabitsDateRange {
  /// Earliest calendar year supported by Ovolo expense storage.
  static const int minSupportedYear = 1;

  /// Latest calendar year supported by Ovolo expense storage.
  static const int maxSupportedYear = 9999;

  // Exact inclusive day span from 0001-01-01 through 9999-12-31.
  static const int _maxSupportedSpanDays = 3652059;

  /// Creates a validated inclusive local calendar date range `[start, end]`.
  factory HabitsDateRange({required DateTime start, required DateTime end}) {
    final normalizedStart = normalizeCalendarDate(start, name: 'start');
    final normalizedEnd = normalizeCalendarDate(end, name: 'end');
    if (normalizedEnd.isBefore(normalizedStart)) {
      throw ArgumentError('end must be on or after start', 'end');
    }
    return HabitsDateRange._(start: normalizedStart, end: normalizedEnd);
  }

  const HabitsDateRange._({required this.start, required this.end});

  /// Inclusive local calendar start date.
  final DateTime start;

  /// Inclusive local calendar end date.
  final DateTime end;

  /// Exact inclusive number of calendar days in `[start, end]`.
  ///
  /// Uses UTC day subtraction so 23-hour and 25-hour local DST transition days
  /// are always counted as single calendar days.
  int get dayCount =>
      DateTime.utc(
        end.year,
        end.month,
        end.day,
      ).difference(DateTime.utc(start.year, start.month, start.day)).inDays +
      1;

  /// Returns `true` when the calendar day of [date] falls within `[start, end]`
  /// inclusive.
  bool contains(DateTime date) {
    if (date.year < minSupportedYear || date.year > maxSupportedYear) {
      return false;
    }
    final day = DateTime(date.year, date.month, date.day);
    return !day.isBefore(start) && !day.isAfter(end);
  }

  /// Normalizes [date] to local calendar midnight and validates year `1..9999`.
  static DateTime normalizeCalendarDate(DateTime date, {String name = 'date'}) {
    RangeError.checkValueInInterval(
      date.year,
      minSupportedYear,
      maxSupportedYear,
      name,
    );
    return DateTime(date.year, date.month, date.day);
  }

  /// Returns the number of calendar days in `(year, month)`, handling leap years.
  static int daysInMonth(int year, int month) {
    RangeError.checkValueInInterval(
      year,
      minSupportedYear,
      maxSupportedYear,
      'year',
    );
    RangeError.checkValueInInterval(month, 1, 12, 'month');
    if (month == 12) return 31;
    return DateTime(year, month + 1, 0).day;
  }

  /// Adds [deltaDays] using DST-safe calendar arithmetic.
  ///
  /// Returns `null` if [date] or the resulting date falls outside supported
  /// calendar years `1..9999`, rather than silently constructing unsupported
  /// dates (such as year 0 or year 10000).
  static DateTime? tryAddDays(DateTime date, int deltaDays) {
    if (date.year < minSupportedYear || date.year > maxSupportedYear) {
      return null;
    }
    if (deltaDays.abs() > _maxSupportedSpanDays) {
      return null;
    }
    final candidate = DateTime(date.year, date.month, date.day + deltaDays);
    if (candidate.year < minSupportedYear ||
        candidate.year > maxSupportedYear) {
      return null;
    }
    return candidate;
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is HabitsDateRange && other.start == start && other.end == end;

  @override
  int get hashCode => Object.hash(start, end);

  @override
  String toString() =>
      'HabitsDateRange(${_iso(start)}..${_iso(end)}, days: $dayCount)';

  static String _iso(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-'
      '${d.month.toString().padLeft(2, '0')}-'
      '${d.day.toString().padLeft(2, '0')}';
}

/// Resolved, immutable calendar boundaries for a selected habits period and its
/// optional equal-duration comparison windows.
///
/// Summary metrics always use the complete [selectedRange]. When comparing an
/// incomplete or full [HabitsPeriodKind.currentMonth] against a shorter previous
/// month (for example March 29–31 vs February 28/29), only
/// [comparableCurrentRange] and [comparablePreviousRange] are aligned to the
/// equal-duration prefix `[1..min(referenceDate.day, prevMonthDays)]` and
/// [isTruncatedForEqualDuration] is set to `true`.
final class HabitsPeriod {
  /// Creates a validated resolved period with explicit window invariants.
  HabitsPeriod({
    required this.kind,
    required DateTime referenceDate,
    required this.selectedRange,
    this.comparableCurrentRange,
    this.comparablePreviousRange,
    this.isTruncatedForEqualDuration = false,
  }) : referenceDate = HabitsDateRange.normalizeCalendarDate(
         referenceDate,
         name: 'referenceDate',
       ) {
    if (selectedRange.end != this.referenceDate) {
      throw ArgumentError(
        'selectedRange.end must equal normalized referenceDate',
        'selectedRange',
      );
    }
    final expectedDays = switch (kind) {
      HabitsPeriodKind.currentMonth => this.referenceDate.day,
      HabitsPeriodKind.last30Days => 30,
      HabitsPeriodKind.last7Days => 7,
    };
    if (selectedRange.dayCount != expectedDays) {
      throw ArgumentError(
        'selectedRange dayCount does not match period kind',
        'selectedRange',
      );
    }
    if (kind == HabitsPeriodKind.currentMonth &&
        (selectedRange.start.year != this.referenceDate.year ||
            selectedRange.start.month != this.referenceDate.month ||
            selectedRange.start.day != 1)) {
      throw ArgumentError(
        'currentMonth selectedRange must start on day 1 of referenceDate month',
        'selectedRange',
      );
    }
    if ((comparableCurrentRange == null) != (comparablePreviousRange == null)) {
      throw ArgumentError(
        'comparableCurrentRange and comparablePreviousRange must both be null '
        'or both be non-null',
      );
    }
    if (comparableCurrentRange == null) {
      if (isTruncatedForEqualDuration) {
        throw ArgumentError(
          'isTruncatedForEqualDuration cannot be true without comparable ranges',
          'isTruncatedForEqualDuration',
        );
      }
      return;
    }

    final current = comparableCurrentRange!;
    final previous = comparablePreviousRange!;
    if (current.dayCount != previous.dayCount) {
      throw ArgumentError(
        'Comparable current and previous windows must have equal dayCount',
      );
    }
    if (current.start != selectedRange.start ||
        current.end.isAfter(selectedRange.end)) {
      throw ArgumentError(
        'comparableCurrentRange must be an aligned prefix of selectedRange',
        'comparableCurrentRange',
      );
    }
    if (!previous.end.isBefore(current.start)) {
      throw ArgumentError(
        'comparablePreviousRange must end strictly before comparableCurrentRange',
        'comparablePreviousRange',
      );
    }
    final actuallyTruncated = current != selectedRange;
    if (isTruncatedForEqualDuration != actuallyTruncated) {
      throw ArgumentError(
        'isTruncatedForEqualDuration must match whether comparableCurrentRange '
        'differs from selectedRange',
        'isTruncatedForEqualDuration',
      );
    }
    if (isTruncatedForEqualDuration && kind != HabitsPeriodKind.currentMonth) {
      throw ArgumentError(
        'Only currentMonth periods can be truncated for equal duration',
        'isTruncatedForEqualDuration',
      );
    }
  }

  /// Resolves calendar boundaries for [kind] at [referenceDate], returning
  /// `null` when [referenceDate] or the complete selected rolling window falls
  /// outside supported years `1..9999`.
  ///
  /// When the selected window is valid but the previous comparison window falls
  /// before `0001-01-01`, returns a valid [HabitsPeriod] with `null` comparable
  /// windows ([hasComparablePeriod] is `false`).
  static HabitsPeriod? tryResolve({
    required HabitsPeriodKind kind,
    required DateTime referenceDate,
  }) {
    if (referenceDate.year < HabitsDateRange.minSupportedYear ||
        referenceDate.year > HabitsDateRange.maxSupportedYear) {
      return null;
    }
    final ref = DateTime(
      referenceDate.year,
      referenceDate.month,
      referenceDate.day,
    );

    switch (kind) {
      case HabitsPeriodKind.currentMonth:
        final selected = HabitsDateRange(
          start: DateTime(ref.year, ref.month, 1),
          end: ref,
        );
        if (ref.year == HabitsDateRange.minSupportedYear && ref.month == 1) {
          return HabitsPeriod(
            kind: kind,
            referenceDate: ref,
            selectedRange: selected,
          );
        }
        final prevYear = ref.month == 1 ? ref.year - 1 : ref.year;
        final prevMonth = ref.month == 1 ? 12 : ref.month - 1;
        final prevMonthDays = HabitsDateRange.daysInMonth(prevYear, prevMonth);
        final comparableDays = ref.day <= prevMonthDays
            ? ref.day
            : prevMonthDays;
        final truncated = ref.day > prevMonthDays;
        final comparableCurrent = truncated
            ? HabitsDateRange(
                start: selected.start,
                end: DateTime(ref.year, ref.month, comparableDays),
              )
            : selected;
        final comparablePrevious = HabitsDateRange(
          start: DateTime(prevYear, prevMonth, 1),
          end: DateTime(prevYear, prevMonth, comparableDays),
        );
        return HabitsPeriod(
          kind: kind,
          referenceDate: ref,
          selectedRange: selected,
          comparableCurrentRange: comparableCurrent,
          comparablePreviousRange: comparablePrevious,
          isTruncatedForEqualDuration: truncated,
        );

      case HabitsPeriodKind.last30Days:
        return _tryResolveRolling(kind: kind, ref: ref, durationDays: 30);

      case HabitsPeriodKind.last7Days:
        return _tryResolveRolling(kind: kind, ref: ref, durationDays: 7);
    }
  }

  /// Resolves calendar boundaries for [kind] at [referenceDate], throwing
  /// [RangeError] if [referenceDate] or the selected rolling period cannot be
  /// represented within supported years `1..9999`.
  factory HabitsPeriod.resolve({
    required HabitsPeriodKind kind,
    required DateTime referenceDate,
  }) {
    final resolved = tryResolve(kind: kind, referenceDate: referenceDate);
    if (resolved == null) {
      throw RangeError(
        'Cannot resolve ${kind.name} within supported calendar years '
        '${HabitsDateRange.minSupportedYear}..${HabitsDateRange.maxSupportedYear}',
      );
    }
    return resolved;
  }

  static HabitsPeriod? _tryResolveRolling({
    required HabitsPeriodKind kind,
    required DateTime ref,
    required int durationDays,
  }) {
    final start = HabitsDateRange.tryAddDays(ref, -(durationDays - 1));
    if (start == null) {
      return null;
    }
    final selected = HabitsDateRange(start: start, end: ref);
    final prevEnd = HabitsDateRange.tryAddDays(ref, -durationDays);
    final prevStart = HabitsDateRange.tryAddDays(ref, -(durationDays * 2 - 1));
    if (prevStart == null || prevEnd == null) {
      return HabitsPeriod(
        kind: kind,
        referenceDate: ref,
        selectedRange: selected,
      );
    }
    return HabitsPeriod(
      kind: kind,
      referenceDate: ref,
      selectedRange: selected,
      comparableCurrentRange: selected,
      comparablePreviousRange: HabitsDateRange(start: prevStart, end: prevEnd),
    );
  }

  /// Selected period type.
  final HabitsPeriodKind kind;

  /// Explicit local calendar reference date (never implicitly `DateTime.now()`).
  final DateTime referenceDate;

  /// Complete inclusive selected period used for summary metrics.
  final HabitsDateRange selectedRange;

  /// Comparable current window, or `null` when previous comparison is out of range.
  final HabitsDateRange? comparableCurrentRange;

  /// Equal-duration previous window, or `null` when out of supported year bounds.
  final HabitsDateRange? comparablePreviousRange;

  /// Whether [comparableCurrentRange] was truncated to match a shorter previous month.
  final bool isTruncatedForEqualDuration;

  /// Whether an equal-duration previous comparison window is representable.
  bool get hasComparablePeriod => comparablePreviousRange != null;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is HabitsPeriod &&
          other.kind == kind &&
          other.referenceDate == referenceDate &&
          other.selectedRange == selectedRange &&
          other.comparableCurrentRange == comparableCurrentRange &&
          other.comparablePreviousRange == comparablePreviousRange &&
          other.isTruncatedForEqualDuration == isTruncatedForEqualDuration;

  @override
  int get hashCode => Object.hash(
    kind,
    referenceDate,
    selectedRange,
    comparableCurrentRange,
    comparablePreviousRange,
    isTruncatedForEqualDuration,
  );

  @override
  String toString() =>
      'HabitsPeriod(kind: ${kind.name}, selected: $selectedRange, '
      'hasComparison: $hasComparablePeriod, '
      'truncated: $isTruncatedForEqualDuration)';
}
