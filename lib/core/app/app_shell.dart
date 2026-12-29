import 'package:material_ui/material_ui.dart';

import '../../features/budgets/budgets_screen.dart';
import '../../features/dashboard/dashboard_screen.dart';
import '../../features/gamification/monthly_overview_screen.dart';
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
  const AppShell({super.key, this.dependencies});

  final AppDependencies? dependencies;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  AppDestination _destination = AppDestination.dashboard;

  void _select(AppDestination destination) {
    if (_destination == destination) return;
    setState(() => _destination = destination);
  }

  @override
  Widget build(BuildContext context) {
    final isDashboard = _destination == AppDestination.dashboard;
    final isBudgets = _destination == AppDestination.budgets;
    final usesFigmaHeader = isDashboard || isBudgets;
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
                : isBudgets
                ? 'Όρια και κατηγορίες'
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
    AppDestination.dashboard => DashboardScreen(
      key: const ValueKey(AppDestination.dashboard),
      dependencies: widget.dependencies,
    ),
    AppDestination.expenses => const _DestinationPlaceholder(
      AppDestination.expenses,
    ),
    AppDestination.addExpense => const _DestinationPlaceholder(
      AppDestination.addExpense,
    ),
    AppDestination.budgets => BudgetsScreen(
      key: const ValueKey(AppDestination.budgets),
      dependencies: widget.dependencies,
    ),
    AppDestination.habits => const _DestinationPlaceholder(
      AppDestination.habits,
    ),
  };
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
