import '../../core/models/budget.dart';
import '../../core/models/expense.dart';
import '../dashboard/dashboard_data.dart';

enum Achievement { steady, consistent }

/// A deterministic result for one calendar month. No rewards are persisted.
final class MonthlyOverview {
  MonthlyOverview.calculate({
    required DateTime month,
    required DateTime now,
    required List<Expense> expenses,
    required List<Budget> budgets,
  }) : month = DateTime(month.year, month.month),
       isCompleted =
           month.year < now.year ||
           (month.year == now.year && month.month < now.month),
       dashboard = DashboardData(
         month: month,
         expenses: expenses,
         budgets: budgets,
       ) {
    final total = dashboard.totalBudget;
    final respectsTotal =
        total != null && dashboard.spentCents <= total.monthlyLimitCents;
    final respectedCategories = dashboard.categoryBudgets
        .where(
          (category) =>
              category.progress.spentCents <= category.progress.limitCents,
        )
        .length;
    configuredGoals =
        dashboard.categoryBudgets.length + (total == null ? 0 : 1);
    respectedGoals = respectedCategories + (respectsTotal ? 1 : 0);

    points = isCompleted
        ? (respectsTotal ? 100 : 0) + respectedCategories * 50
        : 0;
    badges = Set.unmodifiable({
      if (isCompleted && respectedCategories >= 3) Achievement.steady,
      if (isCompleted &&
          configuredGoals > 0 &&
          respectedGoals == configuredGoals)
        Achievement.consistent,
    });

    final previous = DateTime(month.year, month.month - 1);
    final hasCurrentExpenses = expenses.any(
      (expense) => _inMonth(expense, month),
    );
    final hasPreviousExpenses = expenses.any(
      (expense) => _inMonth(expense, previous),
    );
    // Compare completed months only, with actual expense records on both sides.
    // Missing records do not establish that spending was zero.
    if (isCompleted && hasCurrentExpenses && hasPreviousExpenses) {
      final previousData = DashboardData(
        month: previous,
        expenses: expenses,
        budgets: const [],
      );
      comparisonPercent =
          (dashboard.spentCents - previousData.spentCents) /
          previousData.spentCents *
          100;
    } else {
      comparisonPercent = null;
    }
    hasExpenses = hasCurrentExpenses;
  }

  final DateTime month;
  final bool isCompleted;
  final DashboardData dashboard;
  late final int configuredGoals;
  late final int respectedGoals;
  late final int points;
  late final Set<Achievement> badges;
  late final double? comparisonPercent;
  late final bool hasExpenses;

  double get goalProgress =>
      configuredGoals == 0 ? 0 : respectedGoals / configuredGoals;

  static bool _inMonth(Expense expense, DateTime month) =>
      expense.date.year == month.year && expense.date.month == month.month;
}
