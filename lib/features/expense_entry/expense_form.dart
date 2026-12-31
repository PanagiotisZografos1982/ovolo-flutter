import 'package:material_ui/material_ui.dart';

import '../../core/models/expense_category.dart';
import '../../core/models/expense_draft.dart';
import '../../core/theme/ovolo_colors.dart';
import '../../core/theme/ovolo_typography.dart';
import '../../core/widgets/ovolo_button.dart';
import '../budgets/budget_editor.dart' show formatBudgetAmount;
import 'expense_amount.dart';
import 'expense_validation_messages.dart';
import 'widgets/expense_category_field.dart';
import 'widgets/expense_date_field.dart';
import 'widgets/expense_text_field.dart';

/// Shared expense form used for manual entry, receipt confirmation and editing.
///
/// The parent screen owns the [Scaffold], scrolling and persistence state.
class ExpenseForm extends StatefulWidget {
  const ExpenseForm({
    super.key,
    required this.initialDraft,
    required this.onSubmit,
    this.saving = false,
    this.today,
    this.submitLabel = 'Αποθήκευση καταχώρησης',
  });

  final ExpenseDraft initialDraft;
  final ValueChanged<ExpenseDraft> onSubmit;
  final bool saving;

  /// Defaults to the current day. Tests pass a fixed day.
  final DateTime? today;
  final String submitLabel;

  @override
  State<ExpenseForm> createState() => _ExpenseFormState();
}

class _ExpenseFormState extends State<ExpenseForm> {
  static const _amountIssues = {
    ExpenseValidationIssue.missingAmount,
    ExpenseValidationIssue.invalidAmount,
  };
  static const _dateIssues = {ExpenseValidationIssue.missingDate};
  static const _merchantIssues = {
    ExpenseValidationIssue.missingMerchant,
    ExpenseValidationIssue.invalidMerchant,
  };
  static const _categoryIssues = {
    ExpenseValidationIssue.missingCategory,
    ExpenseValidationIssue.invalidCategory,
  };
  static const _coordinateIssues = {
    ExpenseValidationIssue.incompleteCoordinates,
    ExpenseValidationIssue.invalidLatitude,
    ExpenseValidationIssue.invalidLongitude,
  };

  late final ExpenseDraft _initialDraft;
  late final TextEditingController _amountController;
  late final TextEditingController _merchantController;
  late final String? _initialCategoryId;

  DateTime? _date;
  String? _categoryId;
  bool _showErrors = false;

  @override
  void initState() {
    super.initState();
    _initialDraft = widget.initialDraft;

    final amountCents = _initialDraft.amountCents;
    _amountController = TextEditingController(
      text: amountCents != null && amountCents > 0
          ? formatBudgetAmount(amountCents)
          : '',
    )..addListener(_onTextChanged);

    _merchantController = TextEditingController(
      text: _initialDraft.merchant ?? '',
    )..addListener(_onTextChanged);

    _date = _initialDraft.date;

    final categoryId = _initialDraft.categoryId;
    _initialCategoryId =
        categoryId != null && ExpenseCategoryCatalog.containsId(categoryId)
        ? categoryId
        : null;
    _categoryId = _initialCategoryId;
  }

  @override
  void dispose() {
    _amountController.dispose();
    _merchantController.dispose();
    super.dispose();
  }

  void _onTextChanged() {
    if (_showErrors) setState(() {});
  }

  void _onDateChanged(DateTime value) {
    if (widget.saving) return;
    setState(() => _date = value);
  }

  void _onCategoryChanged(String? value) {
    if (widget.saving) return;
    setState(() => _categoryId = value);
  }

  ExpenseDraft _buildDraft() {
    final merchant = _merchantController.text.trim();
    return _initialDraft.copyWith(
      amountCents: () => parseExpenseAmount(_amountController.text),
      merchant: () => merchant.isEmpty ? null : merchant,
      categoryId: () => _categoryId,
      date: () => _date,
    );
  }

  void _submit() {
    if (widget.saving) return;
    FocusScope.of(context).unfocus();
    final draft = _buildDraft();
    final issues = draft.validate();
    setState(() => _showErrors = true);
    if (issues.isEmpty) {
      widget.onSubmit(draft);
    }
  }

  String? _errorFor(
    List<ExpenseValidationIssue> issues,
    Set<ExpenseValidationIssue> matching,
  ) {
    for (final issue in issues) {
      if (matching.contains(issue)) return expenseValidationMessage(issue);
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final issues = _showErrors
        ? _buildDraft().validate()
        : const <ExpenseValidationIssue>[];
    final amountError = _errorFor(issues, _amountIssues);
    final dateError = _errorFor(issues, _dateIssues);
    final merchantError = _errorFor(issues, _merchantIssues);
    final categoryError = _errorFor(issues, _categoryIssues);
    final coordinatesError = _errorFor(issues, _coordinateIssues);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        ExpenseTextField(
          label: 'Ποσό',
          controller: _amountController,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          suffixText: '€',
          errorText: amountError,
          enabled: !widget.saving,
        ),
        const SizedBox(height: 16),
        ExpenseDateField(
          value: _date,
          onChanged: _onDateChanged,
          today: widget.today,
          errorText: dateError,
          enabled: !widget.saving,
        ),
        const SizedBox(height: 16),
        ExpenseTextField(
          label: 'Κατάστημα',
          controller: _merchantController,
          errorText: merchantError,
          enabled: !widget.saving,
        ),
        const SizedBox(height: 16),
        ExpenseCategoryField(
          initialCategoryId: _initialCategoryId,
          onChanged: widget.saving ? null : _onCategoryChanged,
          errorText: categoryError,
        ),
        const SizedBox(height: 16),
        if (coordinatesError != null) ...[
          Semantics(
            liveRegion: true,
            child: Text(
              coordinatesError,
              style: OvoloTypography.body.copyWith(
                color: OvoloColors.dangerText,
              ),
            ),
          ),
          const SizedBox(height: 16),
        ],
        OvoloButton(
          label: widget.saving ? 'Αποθήκευση…' : widget.submitLabel,
          type: OvoloButtonType.primary,
          onPressed: widget.saving ? null : _submit,
        ),
      ],
    );
  }
}
