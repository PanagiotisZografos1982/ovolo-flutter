import 'expense_category_matcher.dart';
import 'greek_amount_parser.dart';
import 'greek_date_parser.dart';
import 'merchant_description_parser.dart';
import 'parsed_field.dart';

/// Immutable suggestions extracted from a voice expense transcript.
///
/// Each field retains its original parsing outcome and source evidence.
/// Missing, ambiguous and invalid fields are not automatically resolved.
///
/// This result is not a validated expense and must not be persisted
/// without an explicit user review.
final class VoiceExpenseParseResult {
  const VoiceExpenseParseResult._({
    required this.transcript,
    required this.amountCents,
    required this.category,
    required this.date,
    required this.merchant,
    required this.description,
  });

  /// The original transcript, without trimming or normalization.
  final String transcript;

  /// Suggested monetary amount, expressed in integer euro cents.
  final ParsedField<int> amountCents;

  /// Suggested category IDs from the existing expense category catalog.
  final ParsedField<String> category;

  /// Suggested local calendar date.
  final ParsedField<DateTime> date;

  /// Suggested merchant name, preserving original source text.
  final ParsedField<String> merchant;

  /// Suggested purchase description, independent of the merchant.
  final ParsedField<String> description;
}

/// Combines the independent deterministic expense parsing components.
///
/// The caller supplies the reference date explicitly.
/// No speech recognizer, database or external service is required.
///
/// Individual parsing outcomes are preserved without guessing,
/// selecting ambiguous candidates or supplying default values.
VoiceExpenseParseResult parseVoiceExpense(
  String transcript, {
  required DateTime referenceDate,
}) {
  return VoiceExpenseParseResult._(
    transcript: transcript,
    amountCents: parseGreekAmount(transcript),
    category: parseExpenseCategory(transcript),
    date: parseGreekDate(transcript, referenceDate: referenceDate),
    merchant: parseMerchant(transcript),
    description: parseExpenseDescription(transcript),
  );
}
