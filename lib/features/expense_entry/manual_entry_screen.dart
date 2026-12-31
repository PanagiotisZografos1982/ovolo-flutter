import 'package:material_ui/material_ui.dart';

import '../../core/models/expense_draft.dart';
import '../../core/models/expense_entry_method.dart';
import '../../core/theme/ovolo_colors.dart';
import '../../core/theme/ovolo_typography.dart';
import 'expense_form.dart';
import 'expense_saver.dart';

/// Screen 04, where the user types a new expense by hand.
///
/// Pops with true after the expense is stored.
class ManualEntryScreen extends StatefulWidget {
  const ManualEntryScreen({super.key, required this.saver, this.today});

  final ExpenseSaver saver;

  /// Defaults to the current day. Tests pass a fixed day.
  final DateTime? today;

  @override
  State<ManualEntryScreen> createState() => _ManualEntryScreenState();
}

class _ManualEntryScreenState extends State<ManualEntryScreen> {
  final _initialDraft = ExpenseDraft(entryMethod: ExpenseEntryMethod.manual);
  bool _saving = false;
  bool _saveFailed = false;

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

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_saving,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Καταχώρηση απόδειξης'),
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
                const Icon(
                  Icons.receipt_long_outlined,
                  size: 48,
                  color: OvoloColors.primary,
                ),
                const SizedBox(height: 16),
                ExpenseForm(
                  initialDraft: _initialDraft,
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
              ],
            ),
          ),
        ),
      ),
    );
  }
}
