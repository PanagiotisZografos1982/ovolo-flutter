import '../../../core/models/expense_draft.dart';
import '../../../core/models/expense_entry_method.dart';
import 'parsed_field.dart';
import 'voice_expense_parser.dart';

/// Converts clear voice parsing suggestions into an editable expense draft.
///
/// Missing, ambiguous and invalid fields remain null.
///
/// This operation does not validate, persist or confirm an expense.
/// The original parsing result must be retained for user review,
/// including its source spans and description.
///
/// The entry method is always voice.
/// Location information is not inferred from the transcript.
ExpenseDraft toVoiceExpenseDraft(VoiceExpenseParseResult result) {
  return ExpenseDraft(
    entryMethod: ExpenseEntryMethod.voice,
    amountCents: _foundValue(result.amountCents),
    categoryId: _foundValue(result.category),
    date: _foundValue(result.date),
    merchant: _foundValue(result.merchant),
  );
}

/// Only an unambiguous found value can prefill a draft field.
T? _foundValue<T>(ParsedField<T> field) {
  return switch (field) {
    FoundField<T>(:final candidate) => candidate.value,
    MissingField<T>() => null,
    AmbiguousField<T>() => null,
    InvalidField<T>() => null,
  };
}
