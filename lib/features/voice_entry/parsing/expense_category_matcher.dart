import '../../../core/models/expense_category.dart';
import 'greek_text.dart';
import 'merchant_description_parser.dart' show isPersonNotStore;
import 'parsed_field.dart';

/// Explicit category evidence, using the existing catalog IDs.
///
/// This is a bounded keyword matcher, not a general language model.
/// Unknown categories remain missing.
const _categoryAliases = <String, List<String>>{
  'coffee': [
    'καφέ',
    'καφές',
    'καφέδες',
    'καφέδων',
    'καφετέρια',
    'καφετέριας',
    'εσπρέσο',
    'εσπρέσσο',
    'καπουτσίνο',
    'φρέντο',
    'freddo',
    'espresso',
    'cappuccino',
    'coffee',
    'Starbucks',
    'Mikel',
    'Mikel Coffee',
  ],
  'supermarket': [
    'σούπερ μάρκετ',
    'σούπερ-μάρκετ',
    'σούπερ‐μάρκετ',
    'σούπερ‑μάρκετ',
    'σουπερμάρκετ',
    'supermarket',
    'super market',
    'super-market',
    'Lidl',
    'Σκλαβενίτης',
    'Σκλαβενίτη',
    'ΑΒ Βασιλόπουλος',
    'ΑΒ Βασιλόπουλο',
    'Βασιλόπουλος',
    'Βασιλόπουλο',
    'Αλφαμέγα',
  ],
  'food': [
    'φαγητό',
    'φαγητά',
    'πίτσα',
    'πίτσες',
    'σουβλάκι',
    'σουβλάκια',
    'γύρος',
    'γύρο',
    'εστιατόριο',
    'ταβέρνα',
    'μεσημεριανό',
    'βραδινό',
    'τυρόπιτα',
    'σάντουιτς',
    'burger',
    'pizza',
    'restaurant',
  ],
  'transportation': [
    'ταξί',
    'βενζίνη',
    'βενζίνης',
    'λεωφορείο',
    'λεωφορείου',
    'λεωφορεία',
    'μετρό',
    'τρένο',
    'τρένου',
    'τραμ',
    'διόδια',
    'στάθμευση',
    'πάρκινγκ',
    'parking',
    'taxi',
    'bus',
    'metro',
    'Uber',
    'μετακινήσεις',
  ],
};

final _rules = [
  for (final entry in _categoryAliases.entries)
    for (final alias in entry.value)
      (
        categoryId: entry.key,
        words: [for (final token in tokenizeGreekText(alias)) token.normalized],
      ),
];

/// Suggests a category from the original transcript.
///
/// Returns:
/// - MissingField when no supported category is recognized.
/// - FoundField when exactly one category is recognized.
/// - AmbiguousField when multiple distinct categories are recognized.
///
/// Repeated evidence for the same category is deduplicated.
/// The first matching source span is retained. When several
/// matches start at the same offset, the longest span is retained.
///
/// The uncategorized category is never selected automatically.
/// All suggestions still require user review before persistence.
ParsedField<String> parseExpenseCategory(String source) {
  final tokens = tokenizeGreekText(source);

  final candidates = <String, ParsedCandidate<String>>{};

  for (var position = 0; position < tokens.length; position++) {
    if (isPersonNotStore(tokens, position)) continue;

    for (final rule in _rules) {
      if (!ExpenseCategoryCatalog.containsId(rule.categoryId)) {
        continue;
      }

      if (!_matchesAt(tokens, position, rule.words)) {
        continue;
      }

      final start = tokens[position].start;
      final end = tokens[position + rule.words.length - 1].end;

      final existing = candidates[rule.categoryId];

      if (existing != null &&
          (existing.span.start != start || existing.span.end >= end)) {
        continue;
      }

      candidates[rule.categoryId] = ParsedCandidate(
        rule.categoryId,
        SourceSpan(source, start, end),
      );
    }
  }

  if (candidates.isEmpty) {
    return const MissingField<String>();
  }

  if (candidates.length == 1) {
    return FoundField<String>(candidates.values.single);
  }

  return AmbiguousField<String>(candidates.values);
}

bool _matchesAt(List<GreekToken> tokens, int position, List<String> words) {
  if (words.isEmpty || position + words.length > tokens.length) {
    return false;
  }

  for (var offset = 0; offset < words.length; offset++) {
    if (tokens[position + offset].normalized != words[offset]) {
      return false;
    }
  }

  return true;
}
