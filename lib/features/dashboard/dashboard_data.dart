import '../../core/app/app_dependencies.dart';
import '../../core/models/budget.dart';
import '../../core/models/expense.dart';
import '../../core/models/expense_category.dart';

enum BudgetStatus { ok, warning, over }

/// Warning starts at 80% of the limit; exceeding the limit is over.
final class BudgetProgress {
  const BudgetProgress({required this.spentCents, required this.limitCents});

  final int spentCents;
  final int limitCents;

  BudgetStatus get status {
    if (spentCents > limitCents) return BudgetStatus.over;
    if (limitCents > 0 && spentCents >= limitCents - limitCents ~/ 5) {
      return BudgetStatus.warning;
    }
    return BudgetStatus.ok;
  }

  double get fraction => limitCents == 0
      ? (spentCents == 0 ? 0 : 1)
      : (spentCents / limitCents).clamp(0.0, 1.0);
}

final class DashboardData {
  DashboardData({
    required this.month,
    required List<Expense> expenses,
    required List<Budget> budgets,
  }) {
    final monthlySpending = <String, int>{};
    final monthlyCounts = <String, int>{};
    var total = 0;
    for (final expense in expenses) {
      if (expense.date.year != month.year ||
          expense.date.month != month.month) {
        continue;
      }
      total += expense.amountCents;
      monthlyCounts.update(
        expense.categoryId,
        (value) => value + 1,
        ifAbsent: () => 1,
      );
      monthlySpending.update(
        expense.categoryId,
        (value) => value + expense.amountCents,
        ifAbsent: () => expense.amountCents,
      );
    }
    spentCents = total;
    spendingByCategory = Map.unmodifiable(monthlySpending);
    purchaseCountByCategory = Map.unmodifiable(monthlyCounts);
    monthlyExpenseCount = monthlyCounts.values.fold(
      0,
      (total, count) => total + count,
    );
    final monthlyBudgets = budgets.where(
      (b) => b.year == month.year && b.month == month.month,
    );
    totalBudget = monthlyBudgets.where((b) => b.isTotal).firstOrNull;
    final byCategory = {
      for (final b in monthlyBudgets)
        if (b.categoryId != null) b.categoryId!: b,
    };
    categoryBudgets = List.unmodifiable([
      for (final category in ExpenseCategoryCatalog.all)
        if (byCategory[category.id] case final budget?)
          (
            category: category,
            progress: BudgetProgress(
              spentCents: monthlySpending[category.id] ?? 0,
              limitCents: budget.monthlyLimitCents,
            ),
          ),
    ]);
    // The repository supplies descending expense date, creation time and ID tie-break.
    recentExpenses = List.unmodifiable(expenses.take(3));
  }

  final DateTime month;
  late final int spentCents;
  late final Map<String, int> spendingByCategory;
  late final Map<String, int> purchaseCountByCategory;
  late final int monthlyExpenseCount;
  late final Budget? totalBudget;
  late final List<({ExpenseCategory category, BudgetProgress progress})>
  categoryBudgets;
  late final List<Expense> recentExpenses;

  static Future<DashboardData> load(
    AppDependencies dependencies,
    DateTime now,
  ) async {
    final expenses = await dependencies.expenses.getAll();
    final budgets = await dependencies.budgets.getByMonth(now.year, now.month);
    return DashboardData(month: now, expenses: expenses, budgets: budgets);
  }
}

String greekMonth(DateTime month) => const [
  'Ιανουάριος',
  'Φεβρουάριος',
  'Μάρτιος',
  'Απρίλιος',
  'Μάιος',
  'Ιούνιος',
  'Ιούλιος',
  'Αύγουστος',
  'Σεπτέμβριος',
  'Οκτώβριος',
  'Νοέμβριος',
  'Δεκέμβριος',
][month.month - 1];

String euro(int cents) {
  final whole = cents ~/ 100;
  final remainder = cents % 100;
  return remainder == 0
      ? '$whole €'
      : '$whole,${remainder.toString().padLeft(2, '0')} €';
}

String categoryLabel(String id) => switch (id) {
  'coffee' => 'Καφές',
  'supermarket' => 'Σούπερ-Μάρκετ',
  'food' => 'Φαγητό',
  'transportation' => 'Μετακινήσεις',
  'uncategorized' => 'Χωρίς κατηγορία',
  _ => id,
};
