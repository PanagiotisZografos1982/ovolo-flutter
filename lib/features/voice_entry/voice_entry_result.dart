import '../../core/models/expense_draft.dart';
import 'parsing/voice_expense_draft_mapper.dart';
import 'parsing/voice_expense_parser.dart';

/// What the user confirmed on the voice entry page.
///
/// This is not a stored expense. Only [draft]'s amount has been confirmed. Its
/// other fields are suggestions, or null where the text was missing, ambiguous
/// or invalid, so the user must still review and save the expense in a form.
final class VoiceEntryResult {
  VoiceEntryResult({required this.parsed, required int confirmedAmountCents})
    : draft = toVoiceExpenseDraft(parsed)
          .copyWith(amountCents: () => confirmedAmountCents) {
    if (confirmedAmountCents <= 0) {
      throw ArgumentError.value(confirmedAmountCents, 'confirmedAmountCents');
    }
  }

  /// All suggestions with their source text, including the purchase description,
  /// which [ExpenseDraft] has no field for.
  final VoiceExpenseParseResult parsed;

  /// Entry method voice, with the amount that the user confirmed.
  final ExpenseDraft draft;

  /// The recognized text, including the user's corrections.
  String get transcript => parsed.transcript;
}
