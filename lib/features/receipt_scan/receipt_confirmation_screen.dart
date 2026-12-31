import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/models/expense.dart';
import '../../core/models/expense_draft.dart';
import '../../core/theme/ovolo_colors.dart';
import '../../core/theme/ovolo_typography.dart';
import '../../core/widgets/ovolo_button.dart';
import '../expense_entry/expense_form.dart';
import '../expense_entry/expense_saver.dart';
import 'receipt_category_suggestion.dart';
import 'receipt_draft.dart';
import 'widgets/suggestion_chip.dart';

/// Screen 04b, where the user checks and corrects what a receipt scan read.
///
/// Stores nothing before the user saves. Pops with true after that.
class ReceiptConfirmationScreen extends StatefulWidget {
  const ReceiptConfirmationScreen({
    super.key,
    required this.recognizedText,
    required this.saver,
    required this.loadExpenses,
    required this.onRetake,
    this.today,
  });

  final String recognizedText;
  final ExpenseSaver saver;

  /// Earlier expenses, used only to suggest a category.
  final Future<List<Expense>> Function() loadExpenses;

  /// The caller closes or replaces this screen.
  final VoidCallback onRetake;

  /// Defaults to the current day. Tests pass a fixed day.
  final DateTime? today;

  @override
  State<ReceiptConfirmationScreen> createState() =>
      _ReceiptConfirmationScreenState();
}

class _ReceiptConfirmationScreenState extends State<ReceiptConfirmationScreen> {
  late ExpenseDraft _draft;
  ReceiptCategorySuggestion? _suggestion;
  bool _loading = true;
  bool _saving = false;
  bool _saveFailed = false;

  @override
  void initState() {
    super.initState();
    _draft = receiptDraftFromText(
      widget.recognizedText,
      today: widget.today ?? DateTime.now(),
    );
    unawaited(_loadSuggestion());
  }

  Future<void> _loadSuggestion() async {
    var expenses = const <Expense>[];
    try {
      expenses = await widget.loadExpenses();
    } catch (_) {
      // The suggestion is optional, so the user continues without it.
    }
    if (!mounted) return;
    final suggestion = suggestReceiptCategory(_draft.merchant, expenses);
    setState(() {
      _suggestion = suggestion;
      if (suggestion != null) {
        _draft = _draft.copyWith(categoryId: () => suggestion.categoryId);
      }
      _loading = false;
    });
  }

  Future<void> _save(ExpenseDraft draft) async {
    // The form locks only after a rebuild, and a second call would pop twice.
    if (_saving) return;
    setState(() {
      _saving = true;
      _saveFailed = false;
    });
    try {
      await widget.saver.save(draft);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _saveFailed = true;
      });
      return;
    }
    // The form stays locked while the screen closes.
    if (mounted) Navigator.pop(context, true);
  }

  void _retake() {
    // The button also closes only after a rebuild.
    if (_saving) return;
    widget.onRetake();
  }

  /// Null when the amount, the date and the merchant were all read.
  String? get _missingMessage {
    final missing = [
      if (_draft.amountCents == null) 'ποσό',
      if (_draft.date == null) 'ημερομηνία',
      if (_draft.merchant == null) 'κατάστημα',
    ];
    if (missing.isEmpty) return null;
    return 'Δεν διαβάσαμε: ${missing.join(', ')}. Συμπληρώστε ό,τι λείπει.';
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_saving,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Επιβεβαίωση απόδειξης'),
          titleTextStyle: OvoloTypography.heading,
          toolbarHeight: 48,
          backgroundColor: OvoloColors.surface,
        ),
        body: SafeArea(
          // The form reads its initial draft once, so it waits for the category.
          child: _loading
              ? const Center(child: Text('Φόρτωση…'))
              : _buildConfirmation(),
        ),
      ),
    );
  }

  Widget _buildConfirmation() {
    final missingMessage = _missingMessage;
    final suggestion = _suggestion;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Icon(
            Icons.receipt_long_outlined,
            size: 48,
            color: OvoloColors.primary,
          ),
          const SizedBox(height: 16),
          const Text(
            'Ελέγξτε τα στοιχεία πριν τα αποθηκεύσετε.',
            style: OvoloTypography.body,
          ),
          if (missingMessage != null) ...[
            const SizedBox(height: 8),
            Text(missingMessage, style: OvoloTypography.body),
          ],
          const SizedBox(height: 16),
          if (suggestion != null) ...[
            Align(
              alignment: Alignment.centerLeft,
              child: SuggestionChip(
                categoryId: suggestion.categoryId,
                count: suggestion.count,
              ),
            ),
            const SizedBox(height: 16),
          ],
          ExpenseForm(
            initialDraft: _draft,
            onSubmit: _save,
            saving: _saving,
            today: widget.today,
          ),
          if (_saveFailed) ...[
            const SizedBox(height: 16),
            Semantics(
              liveRegion: true,
              child: Text(
                'Η αποθήκευση απέτυχε. Δοκιμάστε ξανά.',
                style: OvoloTypography.body.copyWith(
                  color: OvoloColors.dangerText,
                ),
              ),
            ),
          ],
          const SizedBox(height: 16),
          OvoloButton(
            label: 'Νέα φωτογραφία',
            type: OvoloButtonType.secondary,
            onPressed: _saving ? null : _retake,
          ),
        ],
      ),
    );
  }
}
