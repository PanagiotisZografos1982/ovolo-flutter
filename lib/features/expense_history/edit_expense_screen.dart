import 'package:material_ui/material_ui.dart';

import '../../core/models/expense.dart';
import '../../core/models/expense_draft.dart';
import '../../core/theme/ovolo_colors.dart';
import '../../core/theme/ovolo_typography.dart';
import '../expense_entry/expense_form.dart';

/// Edits a stored expense with the shared form.
///
/// Pops with true after the changes are stored.
class EditExpenseScreen extends StatefulWidget {
  const EditExpenseScreen({
    super.key,
    required this.expense,
    required this.update,
    this.today,
    this.now,
  });

  final Expense expense;

  /// Returns false when the expense no longer exists.
  final Future<bool> Function(Expense) update;

  /// Defaults to the current day. Tests pass a fixed day.
  final DateTime? today;

  /// Defaults to [DateTime.now]. Tests pass a fixed clock.
  final DateTime Function()? now;

  @override
  State<EditExpenseScreen> createState() => _EditExpenseScreenState();
}

class _EditExpenseScreenState extends State<EditExpenseScreen> {
  late final _initialDraft = ExpenseDraft(
    entryMethod: widget.expense.entryMethod,
    amountCents: widget.expense.amountCents,
    merchant: widget.expense.merchant,
    categoryId: widget.expense.categoryId,
    date: widget.expense.date,
    latitude: widget.expense.latitude,
    longitude: widget.expense.longitude,
  );
  bool _saving = false;
  String? _errorMessage;

  Expense _applyChanges(ExpenseDraft draft) {
    final now = (widget.now ?? DateTime.now)().toUtc();
    final previous = widget.expense.updatedAt;
    return widget.expense.copyWith(
      amountCents: draft.amountCents,
      merchant: draft.merchant,
      categoryId: draft.categoryId,
      date: draft.date,
      // The repository rejects older timestamps, even if the clock moved back.
      updatedAt: now.isBefore(previous) ? previous : now,
    );
  }

  Future<void> _save(ExpenseDraft draft) async {
    // The form locks only after a rebuild, and a second call would pop twice.
    if (_saving) return;
    setState(() {
      _saving = true;
      _errorMessage = null;
    });
    String? error;
    try {
      final updated = await widget.update(_applyChanges(draft));
      if (!updated) error = 'Το έξοδο δεν υπάρχει πια.';
    } catch (_) {
      error = 'Η αποθήκευση απέτυχε. Δοκιμάστε ξανά.';
    }
    if (!mounted) return;
    if (error == null) {
      // The form stays locked while the screen closes.
      Navigator.pop(context, true);
      return;
    }
    setState(() {
      _saving = false;
      _errorMessage = error;
    });
  }

  @override
  Widget build(BuildContext context) {
    final errorMessage = _errorMessage;
    return PopScope(
      canPop: !_saving,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Επεξεργασία εξόδου'),
          titleTextStyle: OvoloTypography.heading,
          toolbarHeight: 48,
          backgroundColor: OvoloColors.surface,
        ),
        body: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ExpenseForm(
                  initialDraft: _initialDraft,
                  onSubmit: _save,
                  saving: _saving,
                  today: widget.today,
                  submitLabel: 'Αποθήκευση αλλαγών',
                ),
                if (errorMessage != null) ...[
                  const SizedBox(height: 16),
                  Semantics(
                    liveRegion: true,
                    child: Text(
                      errorMessage,
                      style: OvoloTypography.body.copyWith(
                        color: OvoloColors.dangerText,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
