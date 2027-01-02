import '../../../core/app/app_dependencies.dart';
import '../../../core/database/expense_repository.dart';
import '../../../core/models/expense.dart';
import 'habits_data_exception.dart';

/// Signature for an injectable read-only loader returning persisted [Expense]
/// snapshots.
typedef HabitsExpenseReader = Future<List<Expense>> Function();

/// Thin, read-only, injectable feature-level data boundary for A8 habits.
///
/// Contract:
/// - Performs exactly one underlying repository read (`ExpenseRepository.getAll()`)
///   per [loadAllExpenses] call so selected and previous comparable periods are
///   calculated from the same loaded snapshot.
/// - Returns an unmodifiable list of actual persisted [Expense] instances
///   without filtering, transforming, fabricating, or persistently caching rows.
/// - Never owns, closes, or reopens the caller-provided database.
/// - Never converts read failures into an empty list and never silently skips
///   malformed rows; errors are mapped into sanitized [HabitsDataException]s.
abstract interface class HabitsExpenseSource {
  /// Reads a fresh, immutable snapshot of all persisted expenses.
  Future<List<Expense>> loadAllExpenses();
}

/// Production [HabitsExpenseSource] backed directly by the shared read-only
/// [ExpenseRepository.getAll] query.
///
/// Consistency & scalability notes:
/// - One `getAll()` call supplies the entire calculation input. Concurrent
///   writes committed after the read are reflected only on a subsequent reload;
///   no continuous real-time sync or cross-query database lock is claimed.
/// - Reading full history scales linearly with total persisted expense count
///   and transient memory usage (not constant time).
/// - The caller retains full ownership and lifecycle responsibility for the
///   underlying database and [AppDependencies].
final class RepositoryHabitsExpenseSource implements HabitsExpenseSource {
  /// Creates a source backed by the caller-owned [ExpenseRepository].
  RepositoryHabitsExpenseSource(ExpenseRepository repository)
    : _readAll = repository.getAll;

  /// Convenience constructor using the shared [AppDependencies.expenses]
  /// repository without taking ownership of [AppDependencies].
  RepositoryHabitsExpenseSource.fromDependencies(AppDependencies dependencies)
    : _readAll = dependencies.expenses.getAll;

  /// Injectable constructor for deterministic tests without SQLite.
  const RepositoryHabitsExpenseSource.fromReader(HabitsExpenseReader readAll)
    : _readAll = readAll;

  final HabitsExpenseReader _readAll;

  @override
  Future<List<Expense>> loadAllExpenses() async {
    try {
      final expenses = await _readAll();
      return List<Expense>.unmodifiable(expenses);
    } on HabitsDataException {
      rethrow;
    } on FormatException {
      throw const HabitsDataException(
        HabitsDataFailureKind.invalidPersistedData,
        'Persisted expense storage contains invalid or unsupported data',
      );
    } on ArgumentError {
      throw const HabitsDataException(
        HabitsDataFailureKind.invalidPersistedData,
        'Persisted expense record failed domain validation',
      );
    } catch (_) {
      throw const HabitsDataException(
        HabitsDataFailureKind.readFailed,
        'Unable to read persisted expenses from storage',
      );
    }
  }
}
