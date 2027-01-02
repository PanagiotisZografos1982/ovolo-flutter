import 'greek_number_parser.dart';
import 'greek_text.dart';
import 'parsed_field.dart';

/// Known merchant identities and supported spoken spellings.
///
/// The identity is used internally for deduplication.
/// Returned values always preserve the original source text.
const _merchantAliases = <String, List<String>>{
  'starbucks': ['Starbucks', 'Στάρμπακς'],
  'mikel': ['Mikel', 'Mikel Coffee', 'Μίκελ'],
  'lidl': ['Lidl', 'Λιντλ'],
  'sklavenitis': ['Σκλαβενίτης', 'Σκλαβενίτη'],
  'ab': [
    'ΑΒ Βασιλόπουλος',
    'ΑΒ Βασιλόπουλο',
    'ΑΒ Βασιλόπουλου',
    'Βασιλόπουλος',
    'Βασιλόπουλο',
  ],
  'alphamega': ['Αλφαμέγα', 'Alphamega'],
  'gregorys': ['Γρηγόρης', 'Γρηγόρη'],
  'public': ['Public', 'Πάμπλικ'],
  'jumbo': ['Jumbo', 'Τζάμπο'],
  'kotsovolos': ['Κωτσόβολος', 'Κωτσόβολο', 'Κοτσόβολος', 'Κοτσόβολο'],
  'eko': ['ΕΚΟ'],
  'cosmote': ['Cosmote'],
  'dei': ['ΔΕΗ'],
};

final _merchantRules = [
  for (final entry in _merchantAliases.entries)
    for (final alias in entry.value)
      (
        identity: entry.key,
        words: [for (final token in tokenizeGreekText(alias)) token.normalized],
      ),
]..sort((a, b) => b.words.length.compareTo(a.words.length));

const _descriptionCues = {
  'για',
  'αγορασα',
  'αγορασαμε',
  'πηρα',
  'πηραμε',
  'παρηγγειλα',
  'παραγγειλα',
  'παραγγειλαμε',
};

/// Verbs that introduce a purchase only together with one of these words.
/// On their own they are too general, as in "έκανα λάθος".
const _limitedDescriptionCues = {
  'εβαλα': {'βενζινη', 'πετρελαιο', 'αεριο', 'καυσιμα'},
  'εκανα': {'ψωνια', 'αγορεσ'},
};

/// Store names that are also common surnames.
const _surnameStores = {'βασιλοπουλοσ', 'βασιλοπουλο'};

/// Words that can come directly before such a store name.
const _surnameStoreIntroductions = {
  ..._storeIntroductions,
  ..._storeMarkers,
  'ο',
  'και',
  'μαρκετ',
  'σουπερμαρκετ',
};

const _storeMarkers = {'καταστημα', 'μαγαζι', 'επιχειρηση'};

const _storeIntroductions = {
  'στο',
  'στον',
  'στη',
  'στην',
  'το',
  'τον',
  'τη',
  'την',
  'απο',
  'σε',
};

const _boundaries = {
  ..._descriptionCues,
  ..._storeMarkers,
  'απο',
  'στο',
  'στον',
  'στη',
  'στην',
  'στα',
  'στισ',
  'στουσ',
  'σε',
  'με',
  'πριν',
  'μετα',
  'σημερα',
  'χθεσ',
  'χτεσ',
  'εχθεσ',
  'προχθεσ',
  'προχτεσ',
  'αυριο',
  'μεθαυριο',
  'πληρωσα',
  'πληρωσαμε',
  'εδωσα',
  'εδωσαμε',
  'ξοδεψα',
  'ξοδεψαμε',
  'κοστισε',
  'κοστιζουν',
  'συνολικα',
  'συνολο',
  'περιπου',
  'ποσο',
  'ημερομηνια',
  'ευρω',
  'euro',
  'euros',
  'eur',
  'λεπτο',
  'λεπτα',
  'λεπτων',
  'σεντ',
  'cent',
  'cents',
  'δολαριο',
  'δολαρια',
  'usd',
  'λιρα',
  'λιρεσ',
  'gbp',
  'να',
  'επειδη',
  'αλλα',
  'ομωσ',
  'οχι',
  'δεν',
  'δε',
  'μην',
  'πισω',
  'ημερεσ',
  'μερεσ',
  'ωρα',
  'ωρεσ',
};

const _edgeWords = {
  'και',
  'ο',
  'η',
  'το',
  'τον',
  'τη',
  'την',
  'τα',
  'του',
  'τησ',
  'τουσ',
};

final _monthWords = {
  for (final word in [
    'Ιανουάριος',
    'Ιανουαρίου',
    'Ιανουάριο',
    'Γενάρη',
    'Φεβρουάριος',
    'Φεβρουαρίου',
    'Φεβρουάριο',
    'Φλεβάρη',
    'Μάρτιος',
    'Μαρτίου',
    'Μάρτιο',
    'Μάρτη',
    'Απρίλιος',
    'Απριλίου',
    'Απρίλιο',
    'Απρίλη',
    'Μάιος',
    'Μαΐου',
    'Μάιο',
    'Μαιου',
    'Μάη',
    'Ιούνιος',
    'Ιουνίου',
    'Ιούνιο',
    'Ιούνη',
    'Ιούλιος',
    'Ιουλίου',
    'Ιούλιο',
    'Ιούλη',
    'Αύγουστος',
    'Αυγούστου',
    'Αύγουστο',
    'Σεπτέμβριος',
    'Σεπτεμβρίου',
    'Σεπτέμβριο',
    'Οκτώβριος',
    'Οκτωβρίου',
    'Οκτώβριο',
    'Νοέμβριος',
    'Νοεμβρίου',
    'Νοέμβριο',
    'Δεκέμβριος',
    'Δεκεμβρίου',
    'Δεκέμβριο',
  ])
    normalizeGreekText(word),
};

final _letter = RegExp(r'^\p{L}', unicode: true);

typedef _MerchantMatch = ({String identity, int endToken});

/// Extracts known merchant names from the original transcript.
///
/// Unknown names following an explicit store marker, such as
/// "στο κατάστημα Μικρή Αγορά", are returned as ambiguous suggestions.
///
/// Other unknown merchants remain missing.
/// Different merchants are never silently resolved.
ParsedField<String> parseMerchant(String source) {
  final tokens = tokenizeGreekText(source);

  final candidates = <String, ParsedCandidate<String>>{};

  var needsReview = false;
  var position = 0;

  while (position < tokens.length) {
    final known = _merchantAt(tokens, position);

    if (known != null) {
      final span = _span(source, tokens, position, known.endToken);

      candidates.putIfAbsent(
        known.identity,
        () => ParsedCandidate(span.text, span),
      );

      position = known.endToken;
      continue;
    }

    final current = tokens[position].normalized;
    final previous = position > 0 ? tokens[position - 1].normalized : null;

    if (_storeMarkers.contains(current) &&
        _storeIntroductions.contains(previous)) {
      final start = position + 1;

      // A known merchant will be handled by the next iteration.
      if (_merchantAt(tokens, start) == null) {
        final end = _phraseEnd(tokens, start);

        // Do not guess from a long or incomplete unknown name.
        if (end > start && end - start <= 4) {
          final span = _span(source, tokens, start, end);

          candidates.putIfAbsent(
            'unknown:${normalizeGreekText(span.text)}',
            () => ParsedCandidate(span.text, span),
          );

          needsReview = true;
          position = end;
          continue;
        }
      }
    }

    position++;
  }

  return _result(candidates.values, needsReview: needsReview);
}

/// Extracts short purchase phrases following explicit purchase cues.
///
/// An optional leading integer quantity is preserved.
/// The parser stops at monetary, date, location and merchant boundaries.
///
/// Unknown descriptions remain missing.
/// Separate distinct descriptions remain ambiguous.
ParsedField<String> parseExpenseDescription(String source) {
  final tokens = tokenizeGreekText(source);

  final candidates = <String, ParsedCandidate<String>>{};

  for (var position = 0; position < tokens.length; position++) {
    final start = position + 1;
    final cue = tokens[position].normalized;
    final next = start < tokens.length ? tokens[start].normalized : null;

    if (!_descriptionCues.contains(cue) &&
        !(_limitedDescriptionCues[cue]?.contains(next) ?? false)) {
      continue;
    }

    if (start >= tokens.length) continue;

    var contentStart = start;

    final number = parseGreekNumber(tokens, start);

    if (number is UnsupportedGreekNumber) {
      continue;
    }

    if (number is GreekNumber) {
      if (number.hasHalf || number.whole <= 0) continue;

      contentStart = number.endToken;
    }

    // Reject a quantity with no actual purchase phrase after it.
    if (contentStart >= tokens.length || _isBoundary(tokens, contentStart)) {
      continue;
    }

    final end = _phraseEnd(tokens, contentStart);

    if (end <= contentStart) continue;

    final span = _span(source, tokens, start, end);

    candidates.putIfAbsent(
      normalizeGreekText(span.text),
      () => ParsedCandidate(span.text, span),
    );
  }

  return _result(candidates.values);
}

/// Whether the token is a surname shared with a store but is introduced like
/// a person, as in "στον κύριο Βασιλόπουλο".
bool isPersonNotStore(List<GreekToken> tokens, int position) {
  if (position < 1 || !_surnameStores.contains(tokens[position].normalized)) {
    return false;
  }

  final previous = tokens[position - 1].normalized;

  return _letter.hasMatch(previous) &&
      !_surnameStoreIntroductions.contains(previous);
}

_MerchantMatch? _merchantAt(List<GreekToken> tokens, int position) {
  if (position < 0 || position >= tokens.length) {
    return null;
  }

  if (isPersonNotStore(tokens, position)) return null;

  for (final rule in _merchantRules) {
    final end = position + rule.words.length;

    if (end > tokens.length) continue;

    var matches = true;

    for (var offset = 0; offset < rule.words.length; offset++) {
      if (tokens[position + offset].normalized != rule.words[offset]) {
        matches = false;
        break;
      }
    }

    if (matches) {
      return (identity: rule.identity, endToken: end);
    }
  }

  return null;
}

bool _isBoundary(List<GreekToken> tokens, int position) {
  if (position >= tokens.length) return true;

  final word = tokens[position].normalized;

  return !_letter.hasMatch(word) ||
      _boundaries.contains(word) ||
      _monthWords.contains(word) ||
      _merchantAt(tokens, position) != null ||
      parseGreekNumber(tokens, position) is GreekNumberSpan;
}

int _phraseEnd(List<GreekToken> tokens, int start) {
  var end = start;

  while (end < tokens.length && !_isBoundary(tokens, end)) {
    end++;
  }

  // Remove a trailing conjunction or incomplete article.
  while (end > start && _edgeWords.contains(tokens[end - 1].normalized)) {
    end--;
  }

  // A phrase consisting only of articles is not useful.
  final hasContent = tokens
      .getRange(start, end)
      .any((token) => !_edgeWords.contains(token.normalized));

  return hasContent ? end : start;
}

SourceSpan _span(String source, List<GreekToken> tokens, int start, int end) {
  return SourceSpan(source, tokens[start].start, tokens[end - 1].end);
}

ParsedField<String> _result(
  Iterable<ParsedCandidate<String>> candidates, {
  bool needsReview = false,
}) {
  final values = candidates.toList(growable: false);

  if (values.isEmpty) {
    return const MissingField<String>();
  }

  if (values.length == 1 && !needsReview) {
    return FoundField<String>(values.single);
  }

  return AmbiguousField<String>(values);
}
