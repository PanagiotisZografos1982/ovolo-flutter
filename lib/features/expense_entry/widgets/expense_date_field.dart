import 'package:material_ui/material_ui.dart';

import '../../../core/theme/ovolo_colors.dart';
import '../../../core/theme/ovolo_typography.dart';

/// Formats a calendar day as day/month/year without leading zeros.
String formatExpenseDate(DateTime date) =>
    '${date.day}/${date.month}/${date.year}';

/// A labelled date input that opens a Greek date picker.
///
/// The form owns [value] and its validation. Days after [today] cannot be
/// picked.
class ExpenseDateField extends StatelessWidget {
  const ExpenseDateField({
    super.key,
    required this.value,
    required this.onChanged,
    this.today,
    this.errorText,
    this.enabled = true,
  });

  final DateTime? value;
  final ValueChanged<DateTime> onChanged;

  /// Defaults to the current day. Tests pass a fixed day.
  final DateTime? today;
  final String? errorText;
  final bool enabled;

  static final DateTime _firstDate = DateTime(2000);

  Future<void> _pickDate(BuildContext context) async {
    final lastDate = DateUtils.dateOnly(today ?? DateTime.now());
    // The picker asserts that its initial date is within the limits.
    var initialDate = DateUtils.dateOnly(value ?? lastDate);
    if (initialDate.isBefore(_firstDate)) initialDate = _firstDate;
    if (initialDate.isAfter(lastDate)) initialDate = lastDate;

    final picked = await showDatePicker(
      context: context,
      initialDate: initialDate,
      firstDate: _firstDate,
      lastDate: lastDate,
      currentDate: lastDate,
      // The app has no Greek delegates, so `locale` alone would fail.
      builder: (context, child) => Localizations.override(
        context: context,
        locale: const Locale('el'),
        delegates: GlobalMaterialLocalizations.delegates,
        child: child,
      ),
    );
    if (picked != null && context.mounted) onChanged(picked);
  }

  @override
  Widget build(BuildContext context) {
    final date = value;
    // Merged so that screen readers announce the label with the field.
    return MergeSemantics(
      child: Semantics(
        button: true,
        enabled: enabled,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Ημερομηνία', style: OvoloTypography.caption),
            const SizedBox(height: 4),
            InkWell(
              onTap: enabled ? () => _pickDate(context) : null,
              borderRadius: BorderRadius.circular(8),
              // The builder reads the focus state of the surrounding InkWell.
              child: Builder(
                builder: (context) => InputDecorator(
                  isFocused: Focus.of(context).hasFocus,
                  decoration: InputDecoration(
                    enabled: enabled,
                    suffixIcon: const Icon(Icons.calendar_today_outlined),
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
                  child: Text(
                    date == null
                        ? 'Επιλέξτε ημερομηνία'
                        : formatExpenseDate(date),
                    style: date == null
                        ? OvoloTypography.body.copyWith(
                            color: OvoloColors.textSecondary,
                          )
                        : OvoloTypography.body,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  static OutlineInputBorder _border(Color color) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(8),
    borderSide: BorderSide(color: color),
  );
}
