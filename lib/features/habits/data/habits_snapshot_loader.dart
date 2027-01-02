import '../calculations/habits_arithmetic.dart';
import '../calculations/spending_habits_calculator.dart';
import '../domain/habits_period.dart';
import '../domain/habits_policy.dart';
import '../domain/habits_snapshot.dart';
import '../insights/behavioral_insights_engine.dart';
import 'habits_data_exception.dart';
import 'habits_expense_source.dart';

/// Stateless, UI-free coordinator connecting one [HabitsExpenseSource] read to
/// [SpendingHabitsCalculator] and [BehavioralInsightsEngine].
///
/// Holds no loading indicators, period selection state, timers, caching, or
/// database ownership. Independent overlapping calls execute cleanly against
/// fresh reads without shared mutable state.
final class HabitsSnapshotLoader {
  /// Creates a stateless snapshot loader with injectable dependencies.
  HabitsSnapshotLoader({
    required this.expenseSource,
    this.calculator = const SpendingHabitsCalculator(),
    this.insightsEngine = const BehavioralInsightsEngine(),
    HabitsPolicy? policy,
  }) : policy = policy ?? HabitsPolicy();

  /// Read-only expense source queried once per [loadSnapshot] call.
  final HabitsExpenseSource expenseSource;

  /// Pure M1–M7 spending habits calculator.
  final SpendingHabitsCalculator calculator;

  /// Pure behavioral insights evaluator, Greek presenter, and snapshot builder.
  final BehavioralInsightsEngine insightsEngine;

  /// Default policy applied unless overridden per call.
  final HabitsPolicy policy;

  /// Loads a fresh expense snapshot via a single [HabitsExpenseSource.loadAllExpenses]
  /// call and builds an immutable [HabitsSnapshot] for [period].
  ///
  /// Throws sanitized [HabitsDataException] on read failure, invalid persisted
  /// data, or calculation failure (such as duplicate IDs or int64 overflow).
  Future<HabitsSnapshot> loadSnapshot({
    required HabitsPeriod period,
    HabitsPolicy? policyOverride,
  }) async {
    final expenses = await expenseSource.loadAllExpenses();
    try {
      final calculation = calculator.calculate(
        expenses: expenses,
        period: period,
        policy: policyOverride ?? policy,
      );
      return insightsEngine.buildSnapshot(calculation);
    } on HabitsCalculationException catch (error) {
      throw HabitsDataException.fromCalculationFailure(error);
    }
  }
}
