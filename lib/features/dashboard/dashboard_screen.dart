import 'package:material_ui/material_ui.dart';

import '../../core/app/app_dependencies.dart';
import '../../core/models/expense.dart';
import '../../core/theme/ovolo_colors.dart';
import '../../core/theme/ovolo_typography.dart';
import '../../core/widgets/ovolo_button.dart';
import 'dashboard_data.dart';

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key, required this.dependencies, this.loadData});

  final AppDependencies? dependencies;
  final Future<DashboardData> Function()? loadData;

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  late Future<DashboardData>? _data;

  @override
  void initState() {
    super.initState();
    _data = _load();
  }

  @override
  void didUpdateWidget(DashboardScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.dependencies != widget.dependencies ||
        oldWidget.loadData != widget.loadData) {
      _data = _load();
    }
  }

  Future<DashboardData>? _load() {
    final loader = widget.loadData;
    if (loader != null) return Future.sync(loader);
    final deps = widget.dependencies;
    return deps == null ? null : DashboardData.load(deps, DateTime.now());
  }

  @override
  Widget build(BuildContext context) {
    if (_data == null) {
      return const Center(child: Text('Η βάση δεδομένων δεν είναι διαθέσιμη.'));
    }
    return FutureBuilder<DashboardData>(
      future: _data,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Center(child: Text('Φόρτωση…'));
        }
        if (snapshot.hasError) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('Αδυναμία φόρτωσης εξόδων και προϋπολογισμών.'),
                  const SizedBox(height: 12),
                  OvoloButton(
                    label: 'Δοκιμή ξανά',
                    type: OvoloButtonType.primary,
                    onPressed: () {
                      final next = _load();
                      setState(() {
                        _data = next;
                      });
                    },
                  ),
                ],
              ),
            ),
          );
        }
        final data = snapshot.requireData;
        return ListView(
          padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
          children: [
            _MonthlySummary(data),
            if (data.categoryBudgets.isEmpty)
              const _DashboardCard(
                child: Text('Δεν έχουν οριστεί προϋπολογισμοί κατηγοριών.'),
              ),
            for (final category in data.categoryBudgets)
              _CategoryBudgetCard(
                label: categoryLabel(category.category.id),
                progress: category.progress,
              ),
            if (data.recentExpenses.isEmpty)
              const _DashboardCard(
                child: Text('Δεν υπάρχουν καταχωρημένα έξοδα.'),
              ),
            for (final expense in data.recentExpenses) _RecentExpense(expense),
          ],
        );
      },
    );
  }
}

class _DashboardCard extends StatelessWidget {
  const _DashboardCard({required this.child, this.bordered = false});

  final Widget child;
  final bool bordered;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 8),
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: OvoloColors.surface,
      borderRadius: BorderRadius.circular(16),
      border: bordered ? Border.all(color: OvoloColors.border) : null,
    ),
    child: child,
  );
}

final _secondaryCaption = OvoloTypography.caption.copyWith(
  color: OvoloColors.textSecondary,
);

class _MonthlySummary extends StatelessWidget {
  const _MonthlySummary(this.data);

  final DashboardData data;

  @override
  Widget build(BuildContext context) {
    final budget = data.totalBudget;
    return _DashboardCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(greekMonth(data.month), style: _secondaryCaption),
          const SizedBox(height: 4),
          Text(euro(data.spentCents), style: OvoloTypography.title),
          const SizedBox(height: 4),
          Text(
            budget == null
                ? 'Δεν έχει οριστεί μηνιαίο όριο'
                : 'από ${euro(budget.monthlyLimitCents)} όριο',
            style: _secondaryCaption,
          ),
          if (budget != null) ...[
            const SizedBox(height: 12),
            _ProgressBar(
              BudgetProgress(
                spentCents: data.spentCents,
                limitCents: budget.monthlyLimitCents,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

extension on BudgetStatus {
  Color get fill => switch (this) {
    BudgetStatus.ok => OvoloColors.success,
    BudgetStatus.warning => OvoloColors.warning,
    BudgetStatus.over => OvoloColors.danger,
  };

  (String, Color, Color) get badge => switch (this) {
    BudgetStatus.ok => (
      'Εντός',
      OvoloColors.successBackground,
      OvoloColors.successText,
    ),
    BudgetStatus.warning => (
      'Κοντά',
      OvoloColors.warningBackground,
      OvoloColors.warningText,
    ),
    BudgetStatus.over => (
      'Ξεπέρασες',
      OvoloColors.dangerBackground,
      OvoloColors.dangerText,
    ),
  };
}

class _ProgressBar extends StatelessWidget {
  const _ProgressBar(this.progress);

  final BudgetProgress progress;

  @override
  Widget build(BuildContext context) => LinearProgressIndicator(
    value: progress.fraction,
    color: progress.status.fill,
    backgroundColor: OvoloColors.border,
    minHeight: 8,
    trackGap: 0,
    stopIndicatorRadius: 0,
    borderRadius: BorderRadius.circular(999),
    semanticsLabel:
        'Ξοδεμένα ${euro(progress.spentCents)} / Όριο ${euro(progress.limitCents)}',
  );
}

class _CategoryBudgetCard extends StatelessWidget {
  const _CategoryBudgetCard({required this.label, required this.progress});

  final String label;
  final BudgetProgress progress;

  @override
  Widget build(BuildContext context) {
    final (badge, background, foreground) = progress.status.badge;
    return _DashboardCard(
      bordered: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(label, style: OvoloTypography.body)),
              const SizedBox(width: 8),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: background,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 4,
                  ),
                  child: Text(
                    badge,
                    style: OvoloTypography.caption.copyWith(color: foreground),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _ProgressBar(progress),
          const SizedBox(height: 12),
          Text.rich(
            TextSpan(
              style: _secondaryCaption,
              children: [
                const TextSpan(text: 'Ξοδεμένα '),
                TextSpan(
                  text: euro(progress.spentCents),
                  style: OvoloTypography.caption,
                ),
                const TextSpan(text: ' / Όριο '),
                TextSpan(
                  text: euro(progress.limitCents),
                  style: OvoloTypography.caption,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _RecentExpense extends StatelessWidget {
  const _RecentExpense(this.expense);

  final Expense expense;

  IconData get _icon => switch (expense.categoryId) {
    'coffee' => Icons.local_cafe_outlined,
    'supermarket' => Icons.shopping_cart_outlined,
    'food' => Icons.restaurant,
    'transportation' => Icons.directions_bus_outlined,
    _ => Icons.receipt_long_outlined,
  };

  @override
  Widget build(BuildContext context) {
    final date = expense.date;
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: OvoloColors.surface,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: const BoxDecoration(
              color: OvoloColors.primaryTint,
              shape: BoxShape.circle,
            ),
            child: Icon(_icon, size: 24, color: OvoloColors.primary),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 2,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(expense.merchant, style: OvoloTypography.body),
                const SizedBox(height: 4),
                Text(
                  '${categoryLabel(expense.categoryId)} · ${date.day}/${date.month}/${date.year}',
                  style: _secondaryCaption,
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              euro(expense.amountCents),
              style: OvoloTypography.body,
              textAlign: TextAlign.end,
            ),
          ),
        ],
      ),
    );
  }
}
