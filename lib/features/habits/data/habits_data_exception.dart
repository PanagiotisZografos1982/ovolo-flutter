import '../calculations/habits_arithmetic.dart';

/// Explicit failure categories at the A8 habits data and snapshot-loading
/// boundary.
enum HabitsDataFailureKind {
  /// The underlying repository or SQLite database failed to read expenses
  /// (for example a closed database or storage read error).
  readFailed,

  /// Persisted expense storage contained malformed or unsupported data (for
  /// example an invalid row or unrecognized stored category ID).
  invalidPersistedData,

  /// Expense loading succeeded, but deterministic A8 calculation failed (for
  /// example duplicate expense IDs or unrepresentable monetary totals).
  calculationFailed,
}

/// Sanitized, privacy-safe exception surfaced by the A8 data boundary.
///
/// Never exposes raw SQLite error text, database file paths, merchant names,
/// coordinates, expense IDs, or financial amounts.
final class HabitsDataException implements Exception {
  /// Creates a sanitized habits data exception.
  const HabitsDataException(
    this.kind,
    this.diagnosticMessage, {
    this.calculationFailureKind,
  });

  /// Wraps a sanitized [HabitsCalculationException] into the unified data
  /// boundary error contract.
  factory HabitsDataException.fromCalculationFailure(
    HabitsCalculationException error,
  ) => HabitsDataException(
    HabitsDataFailureKind.calculationFailed,
    error.message,
    calculationFailureKind: error.kind,
  );

  /// Machine-readable category of failure for controller handling.
  final HabitsDataFailureKind kind;

  /// Sanitized developer-facing diagnostic message containing no user data or
  /// storage paths.
  final String diagnosticMessage;

  /// Underlying calculation failure kind when [kind] is
  /// [HabitsDataFailureKind.calculationFailed], otherwise `null`.
  final HabitsCalculationFailureKind? calculationFailureKind;

  @override
  String toString() =>
      'HabitsDataException(${kind.name}: $diagnosticMessage'
      '${calculationFailureKind == null ? '' : ', calculation: ${calculationFailureKind!.name}'})';
}
