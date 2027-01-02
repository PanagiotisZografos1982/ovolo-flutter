/// Immutable summary for a repeated recorded merchant name within a period.
///
/// Represents conservatively grouped recorded merchant names (trimmed,
/// collapsed whitespace, lowercased, Greek acute accent stripped while
/// preserving Greek diaeresis, final sigma normalized in [normalizedKey] only).
/// Never implies proven visits to the same physical store or GPS association.
final class MerchantHabitSummary {
  /// Creates a validated recurring merchant-name summary.
  MerchantHabitSummary({
    required this.normalizedKey,
    required this.displayName,
    required this.expenseCount,
    required this.activeDaysCount,
    required this.totalSpentCents,
    required this.averagePerExpenseCents,
  }) {
    if (normalizedKey.trim().isEmpty) {
      throw ArgumentError.value(
        normalizedKey,
        'normalizedKey',
        'Must not be blank',
      );
    }
    if (displayName.trim().isEmpty) {
      throw ArgumentError.value(
        displayName,
        'displayName',
        'Must not be blank',
      );
    }
    if (expenseCount < 1) {
      throw ArgumentError.value(
        expenseCount,
        'expenseCount',
        'Must be at least 1',
      );
    }
    if (activeDaysCount < 1 || activeDaysCount > expenseCount) {
      throw ArgumentError.value(
        activeDaysCount,
        'activeDaysCount',
        'Must be between 1 and expenseCount',
      );
    }
    if (totalSpentCents < expenseCount) {
      throw ArgumentError.value(
        totalSpentCents,
        'totalSpentCents',
        'Must be at least expenseCount (1 cent minimum per expense)',
      );
    }
    if (averagePerExpenseCents < 1) {
      throw ArgumentError.value(
        averagePerExpenseCents,
        'averagePerExpenseCents',
        'Must be at least 1 cent',
      );
    }
  }

  /// Conservative deterministic grouping key derived from recorded merchant text.
  final String normalizedKey;

  /// Deterministic original trimmed display name chosen from recorded expenses.
  final String displayName;

  /// Number of recorded expenses matching [normalizedKey] in the period.
  final int expenseCount;

  /// Distinct local calendar days containing a matching recorded merchant name.
  final int activeDaysCount;

  /// Sum of recorded amounts for [normalizedKey] in integer euro cents.
  final int totalSpentCents;

  /// Rounded average euro cents per matching recorded expense.
  final int averagePerExpenseCents;

  /// Deterministic ordering: `expenseCount DESC`, `totalSpentCents DESC`,
  /// `activeDaysCount DESC`, then `normalizedKey ASC`.
  static int compareDeterministic(
    MerchantHabitSummary a,
    MerchantHabitSummary b,
  ) {
    final count = b.expenseCount.compareTo(a.expenseCount);
    if (count != 0) return count;
    final spent = b.totalSpentCents.compareTo(a.totalSpentCents);
    if (spent != 0) return spent;
    final days = b.activeDaysCount.compareTo(a.activeDaysCount);
    if (days != 0) return days;
    return a.normalizedKey.compareTo(b.normalizedKey);
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is MerchantHabitSummary &&
          other.normalizedKey == normalizedKey &&
          other.displayName == displayName &&
          other.expenseCount == expenseCount &&
          other.activeDaysCount == activeDaysCount &&
          other.totalSpentCents == totalSpentCents &&
          other.averagePerExpenseCents == averagePerExpenseCents;

  @override
  int get hashCode => Object.hash(
    normalizedKey,
    displayName,
    expenseCount,
    activeDaysCount,
    totalSpentCents,
    averagePerExpenseCents,
  );

  @override
  String toString() =>
      'MerchantHabitSummary(count: $expenseCount, days: $activeDaysCount, '
      'totalCents: $totalSpentCents)';
}
