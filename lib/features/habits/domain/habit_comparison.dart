import 'habits_period.dart';

/// Deterministic comparison availability status, ordered by evaluation
/// precedence from highest (`periodOutOfRange`) to lowest (`available`).
enum HabitComparisonStatus {
  /// Precedence 1: No equal-duration previous window exists within supported
  /// calendar years `1..9999`.
  periodOutOfRange,

  /// Precedence 2: Selected `currentMonth` has fewer elapsed calendar days than
  /// the policy minimum (default `< 3` days).
  insufficientElapsedDays,

  /// Precedence 3: Zero recorded expenses exist in the comparable current window.
  missingCurrentData,

  /// Precedence 4: Zero recorded expenses (or zero denominator) exist in the
  /// comparable previous window. Missing records never prove zero spending.
  missingPreviousData,

  /// Precedence 5: Both windows contain valid records, but the derived delta or
  /// basis-point ratio cannot be represented safely within Dart 64-bit `int`.
  unrepresentable,

  /// Precedence 6: Equal-duration comparable records exist in both windows and
  /// all derived delta/ratio values are safely representable.
  available,
}

/// Immutable equal-duration comparison between the comparable current window
/// and the comparable previous window.
///
/// When comparing unequal month lengths (for example March 29–31 vs February
/// 28/29), [currentWindow] and [previousWindow] hold the equal-duration prefix
/// windows and [isTruncatedForEqualDuration] is `true`. Derived [deltaCents],
/// [deltaExpenseCount], and [changeBasisPoints] are non-null if and only if
/// [status] is [HabitComparisonStatus.available].
final class HabitComparison {
  /// Creates a validated period comparison matching its [status] contract.
  HabitComparison({
    required this.status,
    required this.currentWindow,
    required this.previousWindow,
    required this.isTruncatedForEqualDuration,
    required this.currentSpentCents,
    required this.currentExpenseCount,
    required this.previousSpentCents,
    required this.previousExpenseCount,
    required this.deltaCents,
    required this.deltaExpenseCount,
    required this.changeBasisPoints,
  }) {
    if (status == HabitComparisonStatus.periodOutOfRange) {
      if (currentWindow != null ||
          previousWindow != null ||
          isTruncatedForEqualDuration ||
          currentSpentCents != null ||
          currentExpenseCount != null ||
          previousSpentCents != null ||
          previousExpenseCount != null ||
          deltaCents != null ||
          deltaExpenseCount != null ||
          changeBasisPoints != null) {
        throw ArgumentError(
          'periodOutOfRange comparisons must leave windows, counts, and deltas null',
        );
      }
      return;
    }

    final current = currentWindow;
    final previous = previousWindow;
    if (current == null || previous == null) {
      throw ArgumentError(
        'currentWindow and previousWindow are required unless periodOutOfRange',
      );
    }
    if (current.dayCount != previous.dayCount) {
      throw ArgumentError(
        'Comparable windows must have identical dayCount',
      );
    }
    if (!previous.end.isBefore(current.start)) {
      throw ArgumentError(
        'previousWindow must end strictly before currentWindow starts',
      );
    }

    final curSpent = currentSpentCents;
    final curCount = currentExpenseCount;
    final prevSpent = previousSpentCents;
    final prevCount = previousExpenseCount;
    if (curSpent == null ||
        curCount == null ||
        prevSpent == null ||
        prevCount == null) {
      throw ArgumentError(
        'Comparable window totals and counts are required unless periodOutOfRange',
      );
    }
    _validateWindowTotals(curSpent, curCount, 'current');
    _validateWindowTotals(prevSpent, prevCount, 'previous');

    switch (status) {
      case HabitComparisonStatus.periodOutOfRange:
        break;
      case HabitComparisonStatus.insufficientElapsedDays:
        _requireNoDeltas();
      case HabitComparisonStatus.missingCurrentData:
        if (curCount != 0 || curSpent != 0) {
          throw ArgumentError(
            'missingCurrentData requires currentExpenseCount == 0 and currentSpentCents == 0',
          );
        }
        _requireNoDeltas();
      case HabitComparisonStatus.missingPreviousData:
        if (curCount < 1 || curSpent < 1) {
          throw ArgumentError(
            'missingPreviousData requires positive current records '
            '(missingCurrentData has higher precedence)',
          );
        }
        if (prevCount != 0 || prevSpent != 0) {
          throw ArgumentError(
            'missingPreviousData requires previousExpenseCount == 0 and previousSpentCents == 0',
          );
        }
        _requireNoDeltas();
      case HabitComparisonStatus.unrepresentable:
        if (curCount < 1 || curSpent < 1 || prevCount < 1 || prevSpent < 1) {
          throw ArgumentError(
            'unrepresentable requires positive records in both windows',
          );
        }
        _requireNoDeltas();
      case HabitComparisonStatus.available:
        if (curCount < 1 || curSpent < 1 || prevCount < 1 || prevSpent < 1) {
          throw ArgumentError(
            'available comparison requires positive records in both windows',
          );
        }
        if (deltaCents == null ||
            deltaExpenseCount == null ||
            changeBasisPoints == null) {
          throw ArgumentError(
            'available comparison requires non-null deltaCents, '
            'deltaExpenseCount, and changeBasisPoints',
          );
        }
        if (BigInt.from(curSpent) - BigInt.from(prevSpent) !=
            BigInt.from(deltaCents!)) {
          throw ArgumentError(
            'deltaCents must equal currentSpentCents - previousSpentCents',
            'deltaCents',
          );
        }
        if (deltaExpenseCount != curCount - prevCount) {
          throw ArgumentError(
            'deltaExpenseCount must equal currentExpenseCount - previousExpenseCount',
            'deltaExpenseCount',
          );
        }
        if (deltaCents! > 0 && changeBasisPoints! < 0) {
          throw ArgumentError(
            'changeBasisPoints must be nonnegative when deltaCents > 0',
            'changeBasisPoints',
          );
        }
        if (deltaCents! < 0 && changeBasisPoints! > 0) {
          throw ArgumentError(
            'changeBasisPoints must be nonpositive when deltaCents < 0',
            'changeBasisPoints',
          );
        }
        if (deltaCents == 0 && changeBasisPoints != 0) {
          throw ArgumentError(
            'changeBasisPoints must be 0 when deltaCents == 0',
            'changeBasisPoints',
          );
        }
    }
  }

  /// Convenience factory for a period with no supported previous window.
  factory HabitComparison.periodOutOfRange() => HabitComparison(
    status: HabitComparisonStatus.periodOutOfRange,
    currentWindow: null,
    previousWindow: null,
    isTruncatedForEqualDuration: false,
    currentSpentCents: null,
    currentExpenseCount: null,
    previousSpentCents: null,
    previousExpenseCount: null,
    deltaCents: null,
    deltaExpenseCount: null,
    changeBasisPoints: null,
  );

  /// Precedence-ordered comparison status.
  final HabitComparisonStatus status;

  /// Actual comparable current date window, or `null` if [periodOutOfRange].
  final HabitsDateRange? currentWindow;

  /// Actual comparable previous date window, or `null` if [periodOutOfRange].
  final HabitsDateRange? previousWindow;

  /// Whether [currentWindow] was truncated from the full selected month to match
  /// a shorter previous month.
  final bool isTruncatedForEqualDuration;

  /// Total recorded cents in [currentWindow], or `null` if [periodOutOfRange].
  final int? currentSpentCents;

  /// Recorded expense count in [currentWindow], or `null` if [periodOutOfRange].
  final int? currentExpenseCount;

  /// Total recorded cents in [previousWindow], or `null` if [periodOutOfRange].
  final int? previousSpentCents;

  /// Recorded expense count in [previousWindow], or `null` if [periodOutOfRange].
  final int? previousExpenseCount;

  /// Signed euro-cent difference (`currentSpentCents - previousSpentCents`),
  /// non-null iff [status] is [HabitComparisonStatus.available].
  final int? deltaCents;

  /// Signed count difference (`currentExpenseCount - previousExpenseCount`),
  /// non-null iff [status] is [HabitComparisonStatus.available].
  final int? deltaExpenseCount;

  /// Signed rounded display percentage change in basis points (`2000` = `+20%`),
  /// non-null iff [status] is [HabitComparisonStatus.available]. Insight
  /// threshold decisions use exact ratios rather than this rounded display value.
  final int? changeBasisPoints;

  /// Equal calendar-day duration of both comparable windows, or `null` if out
  /// of range.
  int? get comparableDays => currentWindow?.dayCount;

  /// Whether a valid, safely representable comparison is available.
  bool get isAvailable => status == HabitComparisonStatus.available;

  void _requireNoDeltas() {
    if (deltaCents != null ||
        deltaExpenseCount != null ||
        changeBasisPoints != null) {
      throw ArgumentError(
        'Deltas and changeBasisPoints must be null unless status is available',
      );
    }
  }

  static void _validateWindowTotals(int spent, int count, String prefix) {
    if (count < 0) {
      throw ArgumentError.value(count, '${prefix}ExpenseCount', 'Nonnegative');
    }
    if (spent < 0) {
      throw ArgumentError.value(spent, '${prefix}SpentCents', 'Nonnegative');
    }
    if (count == 0 && spent != 0) {
      throw ArgumentError(
        '${prefix}SpentCents must be 0 when ${prefix}ExpenseCount is 0',
      );
    }
    if (count > 0 && spent < count) {
      throw ArgumentError(
        '${prefix}SpentCents must be at least ${prefix}ExpenseCount',
      );
    }
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is HabitComparison &&
          other.status == status &&
          other.currentWindow == currentWindow &&
          other.previousWindow == previousWindow &&
          other.isTruncatedForEqualDuration == isTruncatedForEqualDuration &&
          other.currentSpentCents == currentSpentCents &&
          other.currentExpenseCount == currentExpenseCount &&
          other.previousSpentCents == previousSpentCents &&
          other.previousExpenseCount == previousExpenseCount &&
          other.deltaCents == deltaCents &&
          other.deltaExpenseCount == deltaExpenseCount &&
          other.changeBasisPoints == changeBasisPoints;

  @override
  int get hashCode => Object.hash(
    status,
    currentWindow,
    previousWindow,
    isTruncatedForEqualDuration,
    currentSpentCents,
    currentExpenseCount,
    previousSpentCents,
    previousExpenseCount,
    deltaCents,
    deltaExpenseCount,
    changeBasisPoints,
  );

  @override
  String toString() =>
      'HabitComparison(status: ${status.name}, '
      'comparableDays: $comparableDays, '
      'deltaCents: $deltaCents, changeBps: $changeBasisPoints)';
}
