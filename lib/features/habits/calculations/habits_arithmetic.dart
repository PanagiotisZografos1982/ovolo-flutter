/// Categories of sanitized, explicit calculation failures in A8.
enum HabitsCalculationFailureKind {
  /// Two or more expenses in the supplied snapshot share the same `Expense.id`.
  duplicateExpenseId,

  /// A calculated monetary total or derived integer metric cannot be
  /// represented safely within Dart signed 64-bit `int` bounds.
  unrepresentableMonetaryTotal,
}

/// Sanitized exception thrown when A8 calculations cannot safely represent a
/// result or detect corrupted duplicate expense identities.
///
/// Never includes raw merchant names, monetary values, or user identifiers.
final class HabitsCalculationException implements Exception {
  /// Creates a sanitized calculation exception.
  const HabitsCalculationException(this.kind, this.message);

  /// Machine-readable category of calculation failure.
  final HabitsCalculationFailureKind kind;

  /// Sanitized developer-facing explanation without user data.
  final String message;

  @override
  String toString() => 'HabitsCalculationException(${kind.name}: $message)';
}

/// Pure integer and [BigInt] arithmetic helpers for A8 spending calculations.
///
/// Guarantees:
/// - Exact integer euro-cent accumulation via [BigInt] intermediates.
/// - Integer half-up rounding without floating-point drift, `NaN`, or `Infinity`.
/// - Exact unrounded cross-multiplied ratio comparisons for policy thresholds.
/// - Explicit signed 64-bit `int` representability checks before narrowing.
final class HabitsArithmetic {
  HabitsArithmetic._();

  /// Maximum Dart signed 64-bit integer (`2^63 - 1`).
  static const int maxInt64 = 0x7fffffffffffffff;

  /// Minimum Dart signed 64-bit integer (`-2^63`).
  static const int minInt64 = -0x7fffffffffffffff - 1;

  static final BigInt _maxInt64Big = BigInt.from(maxInt64);
  static final BigInt _minInt64Big = BigInt.from(minInt64);
  static final BigInt _hundred = BigInt.from(100);
  static final BigInt _tenThousand = BigInt.from(10000);

  /// Returns `true` when [value] fits within signed 64-bit `int` bounds.
  static bool isRepresentableInt(BigInt value) =>
      value >= _minInt64Big && value <= _maxInt64Big;

  /// Converts [value] to `int`, or returns `null` if it exceeds 64-bit bounds.
  static int? tryToRepresentableInt(BigInt value) =>
      isRepresentableInt(value) ? value.toInt() : null;

  /// Converts [value] to `int`, throwing a sanitized
  /// [HabitsCalculationException] if it cannot be represented safely.
  static int requireRepresentableInt(BigInt value, {required String metric}) {
    if (!isRepresentableInt(value)) {
      throw HabitsCalculationException(
        HabitsCalculationFailureKind.unrepresentableMonetaryTotal,
        'Calculated $metric exceeds representable 64-bit integer bounds',
      );
    }
    return value.toInt();
  }

  /// Rounds `numerator / denominator` half-up for nonnegative [numerator] and
  /// strictly positive [denominator].
  static BigInt roundHalfUpNonNegativeBig(
    BigInt numerator,
    BigInt denominator,
  ) {
    if (numerator.isNegative) {
      throw ArgumentError('numerator must be nonnegative', 'numerator');
    }
    if (denominator <= BigInt.zero) {
      throw ArgumentError('denominator must be positive', 'denominator');
    }
    return (numerator + (denominator >> 1)) ~/ denominator;
  }

  /// Rounds `numerator / denominator` half-up and requires 64-bit `int`
  /// representability.
  static int roundHalfUpNonNegativeInt(
    BigInt numerator,
    BigInt denominator, {
    required String metric,
  }) => requireRepresentableInt(
    roundHalfUpNonNegativeBig(numerator, denominator),
    metric: metric,
  );

  /// Rounds signed `numerator / denominator` symmetrically half-up away from
  /// zero, returning `null` if the rounded result exceeds 64-bit `int` bounds.
  static int? tryRoundHalfUpSignedInt(BigInt numerator, BigInt denominator) {
    if (denominator <= BigInt.zero) {
      throw ArgumentError('denominator must be positive', 'denominator');
    }
    final magnitude = roundHalfUpNonNegativeBig(numerator.abs(), denominator);
    final signed = numerator.isNegative ? -magnitude : magnitude;
    return tryToRepresentableInt(signed);
  }

  /// Computes independently rounded share in basis points (`0..10000`) for
  /// `0 <= part <= whole` and `whole > 0`.
  static int shareBasisPoints(BigInt part, BigInt whole) {
    if (whole <= BigInt.zero) {
      throw ArgumentError('whole must be positive', 'whole');
    }
    if (part.isNegative || part > whole) {
      throw ArgumentError('part must be between 0 and whole', 'part');
    }
    return roundHalfUpNonNegativeBig(part * _tenThousand, whole).toInt();
  }

  /// Computes signed percentage change in basis points (`10000` = `+100%`)
  /// without clamping large positive increases. Returns `null` when the result
  /// overflows 64-bit `int`.
  static int? tryChangeBasisPoints(BigInt delta, BigInt previous) {
    if (previous <= BigInt.zero) {
      throw ArgumentError('previous must be positive', 'previous');
    }
    return tryRoundHalfUpSignedInt(delta * _tenThousand, previous);
  }

  /// Evaluates exact unrounded ratio `numerator / denominator >= percent / 100`
  /// using exact [BigInt] cross-multiplication before any display rounding.
  static bool meetsExactPercentageAtLeast({
    required BigInt numerator,
    required BigInt denominator,
    required int percentThreshold,
  }) {
    if (numerator.isNegative) {
      throw ArgumentError('numerator must be nonnegative', 'numerator');
    }
    if (denominator <= BigInt.zero) {
      throw ArgumentError('denominator must be positive', 'denominator');
    }
    if (percentThreshold < 0) {
      throw ArgumentError(
        'percentThreshold must be nonnegative',
        'percentThreshold',
      );
    }
    return numerator * _hundred >= denominator * BigInt.from(percentThreshold);
  }

  /// Evaluates exact unrounded relative change `|delta| / previous >= percent / 100`
  /// using exact [BigInt] cross-multiplication before any display rounding.
  static bool meetsExactRelativeChangeAtLeast({
    required BigInt delta,
    required BigInt previousTotal,
    required int percentThreshold,
  }) => meetsExactPercentageAtLeast(
    numerator: delta.abs(),
    denominator: previousTotal,
    percentThreshold: percentThreshold,
  );
}
