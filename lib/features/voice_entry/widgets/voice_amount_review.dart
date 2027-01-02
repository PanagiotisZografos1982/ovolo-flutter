import 'package:material_ui/material_ui.dart';

import '../../../core/theme/ovolo_typography.dart';
import '../../../core/widgets/ovolo_button.dart';
import '../../budgets/budget_editor.dart' show formatBudgetAmount;
import '../../expense_entry/widgets/expense_text_field.dart';
import '../parsing/parsed_field.dart';
import 'voice_button.dart';

/// Lets the user choose or type the amount of a voice expense.
///
/// A recognized amount is only offered and never filled in on its own, because
/// misheard speech can look like a perfectly clear amount.
class VoiceAmountReview extends StatelessWidget {
  const VoiceAmountReview({
    super.key,
    required this.amountCents,
    required this.controller,
    this.errorText,
  });

  final ParsedField<int> amountCents;

  /// The amount in euros that the user chose or typed.
  final TextEditingController controller;
  final String? errorText;

  @override
  Widget build(BuildContext context) {
    final (message, candidates) = switch (amountCents) {
      FoundField(:final candidate) => (
        'Συγκρίνετε το ποσό με αυτό που είπατε και πατήστε το, αν είναι σωστό.',
        [candidate],
      ),
      AmbiguousField(:final candidates) => (
        'Το ποσό δεν είναι σαφές. Επιλέξτε το σωστό ή γράψτε το.',
        candidates,
      ),
      InvalidField(:final candidates) => (
        'Κάποιο ποσό δεν διαβάστηκε σωστά. Ελέγξτε το ή γράψτε το.',
        candidates,
      ),
      MissingField() => (
        'Δεν βρέθηκε ποσό στο κείμενο. Γράψτε το.',
        const <ParsedCandidate<int>>[],
      ),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: const Text('Έλεγχος ποσού', style: OvoloTypography.heading),
        ),
        const SizedBox(height: 8),
        Text(message, style: OvoloTypography.body),
        for (final cents in {for (final c in candidates) c.value}) ...[
          const SizedBox(height: 12),
          VoiceButton(
            label: 'Χρήση ${formatBudgetAmount(cents)} €',
            type: OvoloButtonType.secondary,
            onPressed: () => controller.text = formatBudgetAmount(cents),
          ),
        ],
        const SizedBox(height: 16),
        ExpenseTextField(
          label: 'Ποσό',
          controller: controller,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          suffixText: '€',
          errorText: errorText,
        ),
      ],
    );
  }
}
