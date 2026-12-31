import 'package:material_ui/material_ui.dart';

import '../../../core/models/expense_category.dart';
import '../../../core/theme/ovolo_colors.dart';
import '../../../core/theme/ovolo_typography.dart';
import '../../dashboard/dashboard_data.dart' show categoryLabel;

/// A labelled category dropdown that reports the selected category id.
///
/// Validation belongs to the form, which passes [errorText].
/// The field is disabled while [onChanged] is null.
class ExpenseCategoryField extends StatelessWidget {
  const ExpenseCategoryField({
    super.key,
    this.initialCategoryId,
    this.onChanged,
    this.errorText,
  });

  /// Unknown ids are treated as no selection.
  final String? initialCategoryId;
  final ValueChanged<String?>? onChanged;
  final String? errorText;

  @override
  Widget build(BuildContext context) {
    final id = initialCategoryId;

    // Makes screen readers announce the label together with the dropdown.
    return MergeSemantics(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Κατηγορία', style: OvoloTypography.caption),
          const SizedBox(height: 4),
          DropdownButtonFormField<String>(
            initialValue: id != null && ExpenseCategoryCatalog.containsId(id)
                ? id
                : null,
            isExpanded: true,
            style: OvoloTypography.body,
            hint: Text(
              'Επιλέξτε κατηγορία',
              style: OvoloTypography.body.copyWith(
                color: OvoloColors.textSecondary,
              ),
            ),
            items: [
              for (final category in ExpenseCategoryCatalog.all)
                DropdownMenuItem(
                  value: category.id,
                  child: Text(categoryLabel(category.id)),
                ),
            ],
            onChanged: onChanged,
            decoration: InputDecoration(
              errorText: errorText,
              errorMaxLines: 2,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 16,
                vertical: 12,
              ),
              enabledBorder: _border(OvoloColors.border),
              disabledBorder: _border(OvoloColors.border),
              focusedBorder: _border(OvoloColors.primary),
              errorBorder: _border(OvoloColors.danger),
              focusedErrorBorder: _border(OvoloColors.danger),
            ),
          ),
        ],
      ),
    );
  }

  static OutlineInputBorder _border(Color color) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(8),
    borderSide: BorderSide(color: color),
  );
}
