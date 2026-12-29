import 'package:material_ui/material_ui.dart';

import '../../core/app/app_dependencies.dart';
import '../../core/models/budget.dart';
import '../../core/models/expense_category.dart';
import '../../core/theme/ovolo_colors.dart';
import '../../core/theme/ovolo_typography.dart';
import '../../core/widgets/ovolo_button.dart';
import '../dashboard/dashboard_data.dart' show categoryLabel;
import 'budget_editor.dart';

class BudgetsScreen extends StatefulWidget {
  const BudgetsScreen({super.key, required this.dependencies});

  final AppDependencies? dependencies;

  @override
  State<BudgetsScreen> createState() => _BudgetsScreenState();
}

class _BudgetsScreenState extends State<BudgetsScreen> {
  final _form = GlobalKey<FormState>();
  final _controllers = <String?, TextEditingController>{
    null: TextEditingController(),
    for (final category in ExpenseCategoryCatalog.all)
      category.id: TextEditingController(),
  };

  // Keep the frame's three categories first and include the remaining catalog.
  static const _categoryOrder = [
    'supermarket',
    'transportation',
    'food',
    'coffee',
    'uncategorized',
  ];

  BudgetEditor? _editor;
  Map<String?, int> _initial = {};
  bool _loading = true;
  bool _loadFailed = false;
  bool _saving = false;
  String? _feedback;
  bool _saveFailed = false;

  @override
  void initState() {
    super.initState();
    final deps = widget.dependencies;
    if (deps != null) {
      _editor = BudgetEditor(deps.budgets, DateTime.now());
      _load();
    }
  }

  @override
  void dispose() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  void _apply(List<Budget> budgets) {
    _initial = {
      for (final budget in budgets) budget.categoryId: budget.monthlyLimitCents,
    };
    for (final entry in _controllers.entries) {
      final cents = _initial[entry.key];
      entry.value.text = cents == null ? '' : formatBudgetAmount(cents);
    }
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadFailed = false;
    });
    try {
      final budgets = await _editor!.load();
      if (!mounted) return;
      setState(() {
        _apply(budgets);
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loadFailed = true;
        _loading = false;
      });
    }
  }

  Future<void> _save() async {
    if (_saving || !_form.currentState!.validate()) return;
    final changes = <String?, int>{};
    for (final entry in _controllers.entries) {
      final amount = parseBudgetAmount(entry.value.text);
      if (amount != null && amount != _initial[entry.key]) {
        changes[entry.key] = amount;
      }
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _saving = true;
      _feedback = null;
      _saveFailed = false;
    });
    try {
      final budgets = await _editor!.save(changes);
      if (!mounted) return;
      setState(() {
        _apply(budgets);
        _saving = false;
        _feedback = 'Οι αλλαγές αποθηκεύτηκαν.';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _saveFailed = true;
        _feedback = 'Η αποθήκευση απέτυχε. Κάποιες αλλαγές ενδέχεται να έχουν αποθηκευτεί. Δοκιμάστε ξανά.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_editor == null) {
      return const Center(child: Text('Η βάση δεδομένων δεν είναι διαθέσιμη.'));
    }
    if (_loading) return const Center(child: Text('Φόρτωση…'));
    if (_loadFailed) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Αδυναμία φόρτωσης ορίων.'),
              const SizedBox(height: 12),
              OvoloButton(
                label: 'Δοκιμή ξανά',
                type: OvoloButtonType.primary,
                onPressed: _load,
              ),
            ],
          ),
        ),
      );
    }
    return Form(
      key: _form,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _card([_input(null, 'Συνολικό μηνιαίο όριο')]),
            const SizedBox(height: 16),
            _card([
              const Text(
                'Μηνιαία όρια ανά κατηγορία',
                style: OvoloTypography.heading,
              ),
              for (final id in _categoryOrder) ...[
                const SizedBox(height: 12),
                _input(id, categoryLabel(id)),
              ],
            ]),
            const SizedBox(height: 16),
            OvoloButton(
              label: _saving ? 'Αποθήκευση…' : 'Αποθήκευση αλλαγών',
              type: OvoloButtonType.primary,
              onPressed: _saving ? null : _save,
            ),
            const SizedBox(height: 8),
            Text(
              'Κενό πεδίο: καμία αλλαγή. Το 0 ορίζει μηδενικό όριο.',
              style: OvoloTypography.caption.copyWith(
                color: OvoloColors.textSecondary,
              ),
            ),
            if (_feedback != null) ...[
              const SizedBox(height: 8),
              Semantics(
                liveRegion: true,
                child: Text(
                  _feedback!,
                  style: OvoloTypography.body.copyWith(
                    color: _saveFailed
                        ? OvoloColors.dangerText
                        : OvoloColors.successText,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _card(List<Widget> children) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: OvoloColors.surface,
      borderRadius: BorderRadius.circular(16),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    ),
  );

  Widget _input(String? categoryId, String label) {
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(8),
      borderSide: const BorderSide(color: OvoloColors.border),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: OvoloTypography.caption),
        const SizedBox(height: 4),
        TextFormField(
          key: ValueKey('budget-${categoryId ?? 'total'}'),
          controller: _controllers[categoryId],
          enabled: !_saving,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          style: OvoloTypography.body,
          decoration: InputDecoration(
            hintText: 'Χωρίς όριο',
            hintStyle: OvoloTypography.body.copyWith(
              color: OvoloColors.textSecondary,
            ),
            suffixText: '€',
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 12,
            ),
            border: border,
            enabledBorder: border,
            focusedBorder: border.copyWith(
              borderSide: const BorderSide(color: OvoloColors.primary),
            ),
            errorMaxLines: 2,
          ),
          validator: (value) {
            try {
              parseBudgetAmount(value ?? '');
              return null;
            } on FormatException {
              return 'Εισάγετε έγκυρο ποσό έως δύο δεκαδικά.';
            }
          },
        ),
      ],
    );
  }
}
