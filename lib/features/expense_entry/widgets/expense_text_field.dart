import 'package:material_ui/material_ui.dart';

import '../../../core/theme/ovolo_colors.dart';
import '../../../core/theme/ovolo_typography.dart';

/// A labelled text input that shows [errorText] below the field.
///
/// Validation belongs to the form that owns [controller].
class ExpenseTextField extends StatelessWidget {
  const ExpenseTextField({
    super.key,
    required this.label,
    required this.controller,
    this.errorText,
    this.keyboardType,
    this.suffixText,
    this.enabled = true,
  });

  final String label;
  final TextEditingController controller;
  final String? errorText;
  final TextInputType? keyboardType;
  final String? suffixText;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: OvoloTypography.caption),
        const SizedBox(height: 4),
        TextField(
          controller: controller,
          enabled: enabled,
          keyboardType: keyboardType,
          style: OvoloTypography.body,
          decoration: InputDecoration(
            suffixText: suffixText,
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
    );
  }

  static OutlineInputBorder _border(Color color) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(8),
    borderSide: BorderSide(color: color),
  );
}
