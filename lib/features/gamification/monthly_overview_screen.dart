import 'package:material_ui/material_ui.dart';

import '../../core/app/app_dependencies.dart';
import '../../core/theme/ovolo_colors.dart';
import '../../core/theme/ovolo_typography.dart';
import '../../core/widgets/ovolo_button.dart';
import '../dashboard/dashboard_data.dart';
import '../insights/spending_insights_card.dart';
import 'gamification_engine.dart';

class MonthlyOverviewScreen extends StatefulWidget {
  const MonthlyOverviewScreen({
    super.key,
    required this.dependencies,
    this.now,
    this.initialMonth,
    this.loadOverview,
  });

  final AppDependencies? dependencies;
  final DateTime? now;

  /// The month shown first. Defaults to the previous month.
  final DateTime? initialMonth;

  final Future<MonthlyOverview> Function(DateTime month, DateTime now)?
  loadOverview;

  @override
  State<MonthlyOverviewScreen> createState() => _MonthlyOverviewScreenState();
}

class _MonthlyOverviewScreenState extends State<MonthlyOverviewScreen> {
  late final DateTime _now;
  late DateTime _month;
  late Future<MonthlyOverview>? _result;

  @override
  void initState() {
    super.initState();
    _now = widget.now ?? DateTime.now();
    final initial = widget.initialMonth;
    _month = initial == null
        ? DateTime(_now.year, _now.month - 1)
        : DateTime(initial.year, initial.month);
    if (_month.year < 1) _month = DateTime(1, 1);
    _result = _load();
  }

  Future<MonthlyOverview>? _load() {
    final loader = widget.loadOverview;
    if (loader != null) return Future.sync(() => loader(_month, _now));
    final deps = widget.dependencies;
    if (deps == null) return null;
    final month = _month;
    return _read(deps, month, _now);
  }

  Future<MonthlyOverview> _read(
    AppDependencies deps,
    DateTime month,
    DateTime now,
  ) async {
    final expenses = await deps.expenses.getAll();
    final budgets = await deps.budgets.getByMonth(month.year, month.month);
    return MonthlyOverview.calculate(
      month: month,
      now: now,
      expenses: expenses,
      budgets: budgets,
    );
  }

  void _changeMonth(int offset) {
    setState(() {
      _month = DateTime(_month.year, _month.month + offset);
      _result = _load();
    });
  }

  @override
  Widget build(BuildContext context) {
    final canGoForward =
        _month.year < _now.year ||
        (_month.year == _now.year && _month.month < _now.month);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Μηνιαία σύνοψη'),
        actions: [
          IconButton(
            tooltip: 'Ανανέωση σύνοψης',
            icon: const Icon(Icons.refresh),
            onPressed: _result == null
                ? null
                : () {
                    setState(() {
                      _result = _load();
                    });
                  },
          ),
        ],
        titleTextStyle: OvoloTypography.heading,
        backgroundColor: OvoloColors.surface,
        toolbarHeight: 48,
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Row(
              children: [
                IconButton(
                  tooltip: 'Προηγούμενος μήνας',
                  onPressed: _month.year == 1 && _month.month == 1
                      ? null
                      : () => _changeMonth(-1),
                  icon: const Icon(Icons.chevron_left),
                ),
                Expanded(
                  child: Text(
                    '${greekMonth(_month)} ${_month.year}',
                    textAlign: TextAlign.center,
                  ),
                ),
                IconButton(
                  tooltip: 'Επόμενος μήνας',
                  onPressed: canGoForward ? () => _changeMonth(1) : null,
                  icon: const Icon(Icons.chevron_right),
                ),
              ],
            ),
          ),
          Expanded(
            child: _result == null
                ? const Center(
                    child: Text('Η βάση δεδομένων δεν είναι διαθέσιμη.'),
                  )
                : FutureBuilder<MonthlyOverview>(
                    future: _result,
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
                                const Text(
                                  'Αδυναμία φόρτωσης μηνιαίας σύνοψης.',
                                ),
                                const SizedBox(height: 12),
                                OvoloButton(
                                  label: 'Δοκιμή ξανά',
                                  type: OvoloButtonType.primary,
                                  onPressed: () {
                                    setState(() {
                                      _result = _load();
                                    });
                                  },
                                ),
                              ],
                            ),
                          ),
                        );
                      }
                      return _OverviewContent(snapshot.requireData);
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _OverviewContent extends StatelessWidget {
  const _OverviewContent(this.result);

  final MonthlyOverview result;

  @override
  Widget build(BuildContext context) {
    final total = result.dashboard.totalBudget;
    final comparison = result.comparisonPercent;
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        _OverviewCard(
          children: [
            Text(greekMonth(result.month), style: OvoloTypography.heading),
            Text(
              '${result.respectedGoals} από ${result.configuredGoals} στόχους',
              style: OvoloTypography.title,
            ),
            _Progress(value: result.goalProgress, color: OvoloColors.success),
            if (total != null) ...[
              Text(
                'Συνολικό όριο: ${euro(result.dashboard.spentCents)} / ${euro(total.monthlyLimitCents)}',
                style: OvoloTypography.caption,
              ),
              _BudgetBar(
                BudgetProgress(
                  spentCents: result.dashboard.spentCents,
                  limitCents: total.monthlyLimitCents,
                ),
              ),
            ] else
              const Text(
                'Δεν έχει οριστεί συνολικό μηνιαίο όριο.',
                style: OvoloTypography.caption,
              ),
            if (!result.isCompleted)
              const Text(
                'Οι επιβραβεύσεις υπολογίζονται μετά τη λήξη του μήνα.',
                style: OvoloTypography.caption,
              ),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: _AchievementBadge(
                    label: 'Σταθερός',
                    earned: result.badges.contains(Achievement.steady),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: _AchievementBadge(
                    label: 'Συνεπής',
                    earned: result.badges.contains(Achievement.consistent),
                  ),
                ),
              ],
            ),
            Text(
              'Πόντοι μήνα: ${result.points}',
              style: OvoloTypography.caption,
            ),
          ],
        ),
        if (result.configuredGoals == 0)
          const Text('Δεν έχουν οριστεί προϋπολογισμοί για αυτόν τον μήνα.'),
        if (!result.hasExpenses)
          const Text('Δεν υπάρχουν καταχωρημένα έξοδα για αυτόν τον μήνα.'),
        for (final category in result.dashboard.categoryBudgets)
          _CategoryProgress(
            label: categoryLabel(category.category.id),
            progress: category.progress,
          ),
        if (comparison != null)
          Text(
            '${comparison > 0 ? '+' : ''}${comparison.toStringAsFixed(0)}% σε σχέση με τον ${greekMonth(DateTime(result.month.year, result.month.month - 1)).replaceFirst(RegExp(r'ς$'), '')}',
            style: OvoloTypography.body.copyWith(
              color: OvoloColors.textSecondary,
            ),
          )
        else
          Text(
            'Δεν υπάρχουν επαρκή στοιχεία για μηνιαία σύγκριση.',
            style: OvoloTypography.body.copyWith(
              color: OvoloColors.textSecondary,
            ),
          ),
        const SizedBox(height: 16),
        SpendingInsightsCard(insights: result.insights),
      ],
    );
  }
}

class _OverviewCard extends StatelessWidget {
  const _OverviewCard({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 16),
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: OvoloColors.surface,
      border: Border.all(color: OvoloColors.border),
      borderRadius: BorderRadius.circular(16),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var index = 0; index < children.length; index++) ...[
          if (index > 0) const SizedBox(height: 12),
          children[index],
        ],
      ],
    ),
  );
}

class _AchievementBadge extends StatelessWidget {
  const _AchievementBadge({required this.label, required this.earned});

  final String label;
  final bool earned;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Container(
        width: 56,
        height: 56,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: earned
              ? OvoloColors.warningBackground
              : OvoloColors.disabledBackground,
        ),
        child: Icon(
          Icons.emoji_events_outlined,
          size: 24,
          color: earned ? OvoloColors.warningText : OvoloColors.disabledText,
        ),
      ),
      const SizedBox(height: 8),
      Text(
        label,
        style: OvoloTypography.body.copyWith(
          color: earned ? OvoloColors.textPrimary : OvoloColors.disabledText,
        ),
        textAlign: TextAlign.center,
      ),
      const SizedBox(height: 4),
      Text(
        earned ? 'Κατακτήθηκε' : 'Κλειδωμένο',
        style: OvoloTypography.caption.copyWith(
          color: earned ? OvoloColors.textSecondary : OvoloColors.disabledText,
        ),
        textAlign: TextAlign.center,
      ),
    ],
  );
}

class _Progress extends StatelessWidget {
  const _Progress({required this.value, required this.color});

  final double value;
  final Color color;

  @override
  Widget build(BuildContext context) => LinearProgressIndicator(
    value: value,
    color: color,
    backgroundColor: OvoloColors.border,
    minHeight: 8,
    trackGap: 0,
    stopIndicatorRadius: 0,
    borderRadius: BorderRadius.circular(999),
  );
}

class _BudgetBar extends StatelessWidget {
  const _BudgetBar(this.progress);

  final BudgetProgress progress;

  @override
  Widget build(BuildContext context) => _Progress(
    value: progress.fraction,
    color: switch (progress.status) {
      BudgetStatus.ok => OvoloColors.success,
      BudgetStatus.warning => OvoloColors.warning,
      BudgetStatus.over => OvoloColors.danger,
    },
  );
}

class _CategoryProgress extends StatelessWidget {
  const _CategoryProgress({required this.label, required this.progress});

  final String label;
  final BudgetProgress progress;

  @override
  Widget build(BuildContext context) {
    final (badge, background, foreground) = switch (progress.status) {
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
    return _OverviewCard(
      children: [
        Row(
          children: [
            Expanded(child: Text(label, style: OvoloTypography.body)),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              decoration: BoxDecoration(
                color: background,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                badge,
                style: OvoloTypography.caption.copyWith(color: foreground),
              ),
            ),
          ],
        ),
        _BudgetBar(progress),
        Text(
          'Ξοδεμένα ${euro(progress.spentCents)} / Όριο ${euro(progress.limitCents)}',
          style: OvoloTypography.caption.copyWith(
            color: OvoloColors.textSecondary,
          ),
        ),
      ],
    );
  }
}
