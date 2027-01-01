import 'package:material_ui/material_ui.dart';

import '../../core/app/app_dependencies.dart';
import '../../core/models/expense.dart';
import '../../core/theme/ovolo_colors.dart';
import '../../core/theme/ovolo_typography.dart';
import '../../core/widgets/ovolo_button.dart';
import '../expense_entry/widgets/expense_date_field.dart';
import '../gamification/monthly_overview_screen.dart';
import 'edit_expense_screen.dart';
import 'widgets/expense_list_item.dart';
import 'widgets/expense_swipe_to_delete.dart';
import 'widgets/month_selector.dart';
import 'widgets/month_total_card.dart';

/// The expenses of one month, newest first. The app shell adds the app bar.
class ExpenseHistoryScreen extends StatefulWidget {
  const ExpenseHistoryScreen({
    super.key,
    required this.dependencies,
    this.now,
    this.loadExpenses,
    this.deleteExpense,
  });

  final AppDependencies? dependencies;

  /// Defaults to the current time. Tests pass a fixed one.
  final DateTime? now;

  /// Replaces the repository query in tests.
  final Future<List<Expense>> Function(int year, int month)? loadExpenses;

  /// Replaces the repository deletion in tests.
  final Future<void> Function(String id)? deleteExpense;

  @override
  State<ExpenseHistoryScreen> createState() => _ExpenseHistoryScreenState();
}

class _ExpenseHistoryScreenState extends State<ExpenseHistoryScreen> {
  late DateTime _month;

  /// Null until the month has loaded.
  List<Expense>? _expenses;
  bool _failed = false;

  /// Identifies the latest load, so that older answers are ignored.
  int _request = 0;

  /// A load that started before a deletion may still return these.
  final _deletedIds = <String>{};

  DateTime get _now => widget.now ?? DateTime.now();

  @override
  void initState() {
    super.initState();
    _month = DateTime(_now.year, _now.month);
    _load();
  }

  @override
  void didUpdateWidget(ExpenseHistoryScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.dependencies != widget.dependencies) {
      _expenses = null;
      _failed = false;
      _load();
    }
  }

  /// Keeps the current list on screen until the new one arrives.
  Future<void> _load() async {
    final request = ++_request;
    final load =
        widget.loadExpenses ?? widget.dependencies?.expenses.getByMonth;
    if (load == null) return;
    List<Expense>? loaded;
    try {
      loaded = await load(_month.year, _month.month);
    } catch (_) {
      // Stays null, which shows the error below.
    }
    if (!mounted || request != _request) return;
    setState(() {
      _expenses = loaded
          ?.where((expense) => !_deletedIds.contains(expense.id))
          .toList();
      _failed = loaded == null;
    });
  }

  /// Shows the loading text instead of the current list.
  void _loadMonth(DateTime month) {
    setState(() {
      _month = month;
      _expenses = null;
      _failed = false;
    });
    _load();
  }

  Future<void> _edit(AppDependencies dependencies, Expense expense) async {
    await Navigator.of(context).push(
      MaterialPageRoute<bool>(
        builder: (_) => EditExpenseScreen(
          expense: expense,
          update: dependencies.expenses.update,
          today: widget.now,
        ),
      ),
    );
    if (!mounted) return;
    await _load();
  }

  Future<void> _delete(Expense expense) async {
    final delete = widget.deleteExpense;
    if (delete != null) {
      await delete(expense.id);
    } else {
      // False means that it was already deleted, which is fine too.
      await widget.dependencies!.expenses.deleteById(expense.id);
    }
    _deletedIds.add(expense.id);
  }

  void _removeFromList(Expense expense) {
    setState(() {
      _expenses = _expenses?.where((other) => other.id != expense.id).toList();
    });
  }

  void _openOverview() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => MonthlyOverviewScreen(
          dependencies: widget.dependencies,
          now: widget.now,
          initialMonth: _month,
        ),
      ),
    );
  }

  String _dayLabel(DateTime day) {
    final now = _now;
    if (DateUtils.isSameDay(day, now)) return 'Σήμερα';
    final yesterday = DateTime(now.year, now.month, now.day - 1);
    if (DateUtils.isSameDay(day, yesterday)) return 'Χθες';
    return formatExpenseDate(day);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.dependencies == null && widget.loadExpenses == null) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text(
            'Η βάση δεδομένων δεν είναι διαθέσιμη.',
            textAlign: TextAlign.center,
          ),
        ),
      );
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final textScale = MediaQuery.textScalerOf(context).scale(16) / 16;
        // On a short screen or with large text a fixed card hides the list.
        final fixedCard = constraints.maxHeight / textScale >= 400;
        final expenses = _expenses;
        final card = expenses == null
            ? null
            : MonthTotalCard(
                month: _month,
                totalCents: expenses.fold(
                  0,
                  (total, expense) => total + expense.amountCents,
                ),
                count: expenses.length,
                onTap: _openOverview,
              );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
              child: MonthSelector(
                month: _month,
                lastMonth: _now,
                onChanged: _loadMonth,
              ),
            ),
            Expanded(
              child: expenses == null
                  ? _buildMessage()
                  : _buildList(expenses, fixedCard ? null : card),
            ),
            if (fixedCard && card != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 8, 24, 16),
                child: card,
              ),
          ],
        );
      },
    );
  }

  /// The loading text, or the error with a retry button.
  Widget _buildMessage() {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: _failed
            ? Column(
                children: [
                  const Text(
                    'Αδυναμία φόρτωσης εξόδων.',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 12),
                  OvoloButton(
                    label: 'Δοκιμή ξανά',
                    type: OvoloButtonType.primary,
                    onPressed: () => _loadMonth(_month),
                  ),
                ],
              )
            : const Text('Φόρτωση…'),
      ),
    );
  }

  /// Ends with [card] when it scrolls together with the expenses.
  Widget _buildList(List<Expense> expenses, Widget? card) {
    return ListView(
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
      children: [
        if (expenses.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 24),
            child: Text(
              'Δεν υπάρχουν έξοδα για αυτόν τον μήνα.',
              textAlign: TextAlign.center,
            ),
          ),
        for (final (index, expense) in expenses.indexed) ...[
          if (index == 0 ||
              !DateUtils.isSameDay(expenses[index - 1].date, expense.date))
            _DayHeader(_dayLabel(expense.date)),
          _buildRow(expense),
        ],
        ?card,
      ],
    );
  }

  Widget _buildRow(Expense expense) {
    final dependencies = widget.dependencies;
    return Padding(
      key: ValueKey(expense.id),
      // Outside the swipe, so that the gap never turns red.
      padding: const EdgeInsets.only(bottom: 8),
      child: ExpenseSwipeToDelete(
        expense: expense,
        onDelete: () => _delete(expense),
        onDeleted: () => _removeFromList(expense),
        child: ExpenseListItem(
          expense: expense,
          onTap: dependencies == null
              ? null
              : () => _edit(dependencies, expense),
        ),
      ),
    );
  }
}

class _DayHeader extends StatelessWidget {
  const _DayHeader(this.label);

  final String label;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 8),
    child: Semantics(
      header: true,
      child: Text(
        label,
        style: OvoloTypography.caption.copyWith(
          color: OvoloColors.textSecondary,
        ),
      ),
    ),
  );
}
