import 'package:material_ui/material_ui.dart';

import '../../features/budgets/budgets_screen.dart';
import '../../features/dashboard/dashboard_screen.dart';
import '../../features/expense_entry/expense_saver.dart';
import '../../features/expense_entry/manual_entry_screen.dart';
import '../../features/expense_entry/widgets/new_expense_sheet.dart';
import '../../features/expense_history/expense_history_screen.dart';
import '../../features/gamification/monthly_overview_screen.dart';
import '../../features/privacy/data_privacy_screen.dart';
import '../../features/receipt_scan/receipt_entry_flow.dart';
import '../theme/ovolo_colors.dart';
import '../theme/ovolo_typography.dart';
import 'app_dependencies.dart';

/// The shared top-level destinations, in navigation order.
enum AppDestination {
  dashboard('Dashboard', Icons.dashboard_outlined),
  expenses('Expenses', Icons.receipt_long_outlined),
  addExpense('Add Expense', Icons.add_circle_outline),
  budgets('Budgets', Icons.account_balance_wallet_outlined),
  habits('Habits', Icons.location_on_outlined);

  const AppDestination(this.label, this.icon);

  final String label;
  final IconData icon;
}

/// Hosts the main destinations using the application-owned dependencies.
class AppShell extends StatefulWidget {
  const AppShell({super.key, this.dependencies, this.receiptEntry});

  final AppDependencies? dependencies;

  /// Defaults to the device camera and reader. Tests pass fake ones.
  final ReceiptEntryFlow? receiptEntry;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  AppDestination _destination = AppDestination.dashboard;
  late final _receiptEntry = widget.receiptEntry ?? ReceiptEntryFlow();

  // A new value creates the Dashboard again, so it reads the database again.
  int _dashboardVersion = 0;

  void _openDataPrivacy(AppDependencies dependencies) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => DataPrivacyScreen(
          loadExpenses: dependencies.expenses.getAll,
          deleteAllData: () async {
            await dependencies.deleteAllData();
            if (mounted) setState(() => _dashboardVersion++);
          },
        ),
      ),
    );
  }

  void _select(AppDestination destination) {
    if (_destination == destination) return;
    setState(() => _destination = destination);
  }

  Future<void> _openManualEntry(AppDependencies dependencies) async {
    final saver = ExpenseSaver(insert: dependencies.expenses.insert);
    final saved = await Navigator.of(context).push(
      MaterialPageRoute<bool>(builder: (_) => ManualEntryScreen(saver: saver)),
    );
    if (!mounted || saved != true) return;
    // The Dashboard is created again, so it reads the new expense.
    _select(AppDestination.dashboard);
  }

  Future<void> _openReceiptEntry(AppDependencies dependencies) async {
    final saved = await _receiptEntry.open(
      context,
      saver: ExpenseSaver(insert: dependencies.expenses.insert),
      loadExpenses: dependencies.expenses.getAll,
    );
    if (!mounted || !saved) return;
    _select(AppDestination.dashboard);
  }

  @override
  Widget build(BuildContext context) {
    final dependencies = widget.dependencies;
    final isDashboard = _destination == AppDestination.dashboard;
    final isExpenses = _destination == AppDestination.expenses;
    final isBudgets = _destination == AppDestination.budgets;
    final isAddExpense = _destination == AppDestination.addExpense;
    final usesFigmaHeader =
        isDashboard || isExpenses || isBudgets || isAddExpense;
    return PopScope<Object?>(
      canPop: isDashboard,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && !isDashboard) {
          _select(AppDestination.dashboard);
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            isDashboard
                ? 'Αρχική'
                : isExpenses
                ? 'Ιστορικό'
                : isBudgets
                ? 'Όρια και κατηγορίες'
                : isAddExpense
                ? 'Καταχώρηση'
                : _destination.label,
          ),
          backgroundColor: usesFigmaHeader ? OvoloColors.surface : null,
          actions: isDashboard
              ? [
                  IconButton(
                    tooltip: 'Μηνιαία σύνοψη',
                    icon: const Icon(Icons.emoji_events_outlined),
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => MonthlyOverviewScreen(
                          dependencies: widget.dependencies,
                        ),
                      ),
                    ),
                  ),
                  // Moves to the Settings screen when that exists.
                  IconButton(
                    tooltip: 'Δεδομένα και απόρρητο',
                    icon: const Icon(Icons.privacy_tip_outlined),
                    onPressed: dependencies == null
                        ? null
                        : () => _openDataPrivacy(dependencies),
                  ),
                ]
              : null,
          toolbarHeight: usesFigmaHeader ? 48 : null,
          titleTextStyle: usesFigmaHeader ? OvoloTypography.heading : null,
          leading: isDashboard
              ? null
              : BackButton(onPressed: () => _select(AppDestination.dashboard)),
        ),
        body: _buildDestination(_destination),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _destination.index,
          onDestinationSelected: (index) =>
              _select(AppDestination.values[index]),
          destinations: [
            for (final destination in AppDestination.values)
              NavigationDestination(
                icon: Icon(destination.icon),
                label: destination.label,
              ),
          ],
        ),
      ),
    );
  }

  // Replace each placeholder here with the corresponding feature widget.
  // Pass the required repositories from widget.dependencies into its constructor.
  Widget _buildDestination(AppDestination destination) => switch (destination) {
    AppDestination.dashboard => KeyedSubtree(
      key: ValueKey(_dashboardVersion),
      child: DashboardScreen(
        key: const ValueKey(AppDestination.dashboard),
        dependencies: widget.dependencies,
      ),
    ),
    AppDestination.expenses => ExpenseHistoryScreen(
      key: const ValueKey(AppDestination.expenses),
      dependencies: widget.dependencies,
    ),
    AppDestination.addExpense => _buildNewExpense(),
    AppDestination.budgets => BudgetsScreen(
      key: const ValueKey(AppDestination.budgets),
      dependencies: widget.dependencies,
    ),
    AppDestination.habits => const _DestinationPlaceholder(
      AppDestination.habits,
    ),
  };

  // Stays at the bottom and scrolls when it is taller than the body.
  Widget _buildNewExpense() {
    final dependencies = widget.dependencies;
    return Align(
      alignment: Alignment.bottomCenter,
      child: SingleChildScrollView(
        child: NewExpenseSheet(
          key: const ValueKey(AppDestination.addExpense),
          // Voice stays disabled until its screen is connected.
          onPhoto: dependencies == null
              ? null
              : () => _openReceiptEntry(dependencies),
          onManual: dependencies == null
              ? null
              : () => _openManualEntry(dependencies),
          onCancel: () => _select(AppDestination.dashboard),
        ),
      ),
    );
  }
}

class _DestinationPlaceholder extends StatelessWidget {
  const _DestinationPlaceholder(this.destination);

  final AppDestination destination;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Text(
        '${destination.label} placeholder',
        key: ValueKey(destination),
        style: Theme.of(context).textTheme.bodyLarge,
      ),
    );
  }
}
