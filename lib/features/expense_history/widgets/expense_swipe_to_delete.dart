import 'package:flutter/semantics.dart' show CustomSemanticsAction;
import 'package:material_ui/material_ui.dart';

import '../../../core/models/expense.dart';
import '../../../core/theme/ovolo_colors.dart';
import '../../../core/theme/ovolo_typography.dart';
import '../../dashboard/dashboard_data.dart';

/// Lets the user delete an expense row by swiping it from right to left.
class ExpenseSwipeToDelete extends StatefulWidget {
  /// Keyed by the expense, so a removed row never passes its state to the next.
  ExpenseSwipeToDelete({
    required this.expense,
    required this.onDelete,
    required this.onDeleted,
    required this.child,
  }) : super(key: ValueKey(expense.id));

  final Expense expense;

  /// Deletes the stored expense. Throws if the deletion fails.
  final Future<void> Function() onDelete;

  /// Called once after [onDelete] succeeds. The list must remove this row.
  final VoidCallback onDeleted;

  final Widget child;

  @override
  State<ExpenseSwipeToDelete> createState() => _ExpenseSwipeToDeleteState();
}

class _ExpenseSwipeToDeleteState extends State<ExpenseSwipeToDelete> {
  // Stays true after a successful deletion, until the row is removed.
  bool _busy = false;

  /// Returns true only when the user confirmed and the expense was deleted.
  Future<bool> _confirmAndDelete() async {
    if (_busy) return false;
    _busy = true;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => _DeleteExpenseDialog(widget.expense),
    );
    if (!mounted) return false;
    // Null means the dialog closed with back or a tap outside.
    if (confirmed != true) {
      _busy = false;
      return false;
    }

    try {
      await widget.onDelete();
    } catch (_) {
      if (!mounted) return false;
      _busy = false;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(content: Text('Η διαγραφή απέτυχε. Δοκιμάστε ξανά.')),
        );
      return false;
    }
    return mounted;
  }

  Future<void> _deleteFromScreenReader() async {
    // No swipe happened, so there is no dismiss animation to wait for.
    if (await _confirmAndDelete() && mounted) widget.onDeleted();
  }

  @override
  Widget build(BuildContext context) => Dismissible(
    key: ValueKey(widget.expense.id),
    direction: DismissDirection.endToStart,
    background: const _DeleteBackground(),
    confirmDismiss: (_) => _confirmAndDelete(),
    onDismissed: (_) => widget.onDeleted(),
    // One node per row, so the action is on the item TalkBack focuses.
    child: MergeSemantics(
      child: Semantics(
        customSemanticsActions: {
          const CustomSemanticsAction(label: 'Διαγραφή'):
              _deleteFromScreenReader,
        },
        child: widget.child,
      ),
    ),
  );
}

class _DeleteBackground extends StatelessWidget {
  const _DeleteBackground();

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: OvoloColors.danger,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.end,
        children: [
          const Icon(
            Icons.delete_outline,
            size: 24,
            color: OvoloColors.onPrimary,
          ),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              'Διαγραφή',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: OvoloTypography.body.copyWith(
                color: OvoloColors.onPrimary,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

class _DeleteExpenseDialog extends StatelessWidget {
  const _DeleteExpenseDialog(this.expense);

  final Expense expense;

  @override
  Widget build(BuildContext context) => AlertDialog(
    // Long merchant names and large text can exceed the screen height.
    scrollable: true,
    backgroundColor: OvoloColors.surface,
    title: const Text('Διαγραφή εξόδου;'),
    titleTextStyle: OvoloTypography.heading,
    content: Text(
      '${expense.merchant} · ${euro(expense.amountCents)}\n'
      'Η διαγραφή δεν αναιρείται.',
    ),
    contentTextStyle: OvoloTypography.body,
    actions: [
      TextButton(
        style: TextButton.styleFrom(textStyle: OvoloTypography.body),
        onPressed: () => Navigator.pop(context, false),
        child: const Text('Ακύρωση'),
      ),
      TextButton(
        style: TextButton.styleFrom(
          foregroundColor: OvoloColors.dangerText,
          textStyle: OvoloTypography.body,
        ),
        onPressed: () => Navigator.pop(context, true),
        child: const Text('Διαγραφή'),
      ),
    ],
  );
}
