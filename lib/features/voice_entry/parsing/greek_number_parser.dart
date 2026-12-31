/// Recognizes Greek cardinal numbers in tokens from `tokenizeGreekText`.
///
/// Only the numeric value is recognized. Whether it is an amount, a date, a
/// quantity or the article ένα/μια is for later components to decide.
library;

import 'greek_text.dart';

// All keys are in the normalized form of GreekToken.normalized: lowercase,
// without tonos, and with σ in place of final sigma.

const _zero = 'μηδεν';

const _ones = {
  'ενα': 1,
  'ενασ': 1,
  'εναν': 1,
  'ενοσ': 1,
  'μια': 1,
  'μιασ': 1,
  'δυο': 2,
  'τρια': 3,
  'τρεισ': 3,
  'τριων': 3,
  'τεσσερα': 4,
  'τεσσερισ': 4,
  'τεσσερεισ': 4,
  'τεσσαρων': 4,
  'πεντε': 5,
  'εξι': 6,
  'επτα': 7,
  'εφτα': 7,
  'οκτω': 8,
  'οχτω': 8,
  'εννεα': 9,
  'εννια': 9,
};

const _tenToNineteen = {
  'δεκα': 10,
  'εντεκα': 11,
  'ενδεκα': 11,
  'δωδεκα': 12,
  'δεκατρια': 13,
  'δεκατρεισ': 13,
  'δεκατριων': 13,
  'δεκατεσσερα': 14,
  'δεκατεσσερισ': 14,
  'δεκατεσσερεισ': 14,
  'δεκατεσσαρων': 14,
  'δεκαπεντε': 15,
  'δεκαεξι': 16,
  'δεκαξι': 16,
  'δεκαεπτα': 17,
  'δεκαεφτα': 17,
  'δεκαοκτω': 18,
  'δεκαοχτω': 18,
  'δεκαεννεα': 19,
  'δεκαεννια': 19,
};

const _tens = {
  'εικοσι': 20,
  'τριαντα': 30,
  'σαραντα': 40,
  'πενηντα': 50,
  'εξηντα': 60,
  'εβδομηντα': 70,
  'ογδοντα': 80,
  'ενενηντα': 90,
};

// Tens and units written as one word, such as εικοσιπέντε.
final _joinedTens = {
  for (final ten in _tens.entries)
    for (final one in _ones.entries)
      '${ten.key}${one.key}': ten.value + one.value,
};

const _hundredStems = {
  'διακοσ': 200,
  'τριακοσ': 300,
  'τρακοσ': 300,
  'τετρακοσ': 400,
  'πεντακοσ': 500,
  'εξακοσ': 600,
  'επτακοσ': 700,
  'εφτακοσ': 700,
  'οκτακοσ': 800,
  'οχτακοσ': 800,
  'εννιακοσ': 900,
  'εννεακοσ': 900,
};

final _hundreds = {
  'εκατο': 100,
  'εκατον': 100,
  for (final stem in _hundredStems.entries)
    for (final ending in ['ια', 'ιεσ', 'ιοι', 'ιουσ', 'ιων'])
      '${stem.key}$ending': stem.value,
};

// χίλια stands alone for 1000. χιλιάδες needs a count before it.
const _oneThousand = {'χιλια', 'χιλιεσ', 'χιλιοι', 'χιλιουσ', 'χιλιων'};
const _singularThousand = {'χιλιαδα', 'χιλιαδασ'};
const _pluralThousands = {'χιλιαδεσ', 'χιλιαδων'};

// Whole part of each half-number, such as δυόμισι for two and a half.
const _halfStems = {
  'ενα': 1,
  'μια': 1,
  'δυο': 2,
  'τρεισ': 3,
  'τεσσερα': 4,
  'τεσσερισ': 4,
  'πεντε': 5,
  'εξι': 6,
  'επτα': 7,
  'εφτα': 7,
  'οκτω': 8,
  'οχτω': 8,
  'εννια': 9,
  'δεκα': 10,
  'εντεκα': 11,
  'δωδεκα': 12,
};

// The endings sound the same, so a transcript may contain any of them. Stems
// ending in σ take a linking η, as in τρεισήμισι.
final _halves = {
  for (final stem in _halfStems.entries)
    for (final ending in ['μισι', 'μιση', 'μισησ', 'μισυ'])
      '${stem.key}${stem.key.endsWith('σ') ? 'η' : ''}$ending': stem.value,
};

// Known but out of range. Listed so δύο εκατομμύρια is never read as two.
const _aboveRange = {
  'εκατομμυριο',
  'εκατομμυρια',
  'εκατομμυριου',
  'εκατομμυριων',
  'δισεκατομμυριο',
  'δισεκατομμυρια',
  'δισεκατομμυριου',
  'δισεκατομμυριων',
};

final _numberWords = {
  _zero,
  ..._ones.keys,
  ..._tenToNineteen.keys,
  ..._tens.keys,
  ..._joinedTens.keys,
  ..._hundreds.keys,
  ..._oneThousand,
  ..._singularThousand,
  ..._pluralThousands,
  ..._halves.keys,
  ..._aboveRange,
};

const _maxWhole = 999999;

final _plainDigits = RegExp(r'^[0-9]+$');

// Any numeric character, so that 3,50 and ½ are reported as unsupported.
final _numericStart = RegExp(r'^\p{N}', unicode: true);

const _signs = {'-', '+', '\u2212'};
const _decimalSeparators = {'.', ','};

/// The outcome of [parseGreekNumber].
sealed class GreekNumberResult {
  const GreekNumberResult();
}

/// There is no number at the requested position.
final class NoGreekNumber extends GreekNumberResult {
  const NoGreekNumber();
}

/// Number tokens were found, whether or not they form a supported number.
sealed class GreekNumberSpan extends GreekNumberResult {
  const GreekNumberSpan._({
    required this.startToken,
    required this.endToken,
    required this.start,
    required this.end,
  });

  /// Index of the first consumed token.
  final int startToken;

  /// Index just after the last consumed token.
  final int endToken;

  /// UTF-16 offset of the first consumed token in the original source.
  final int start;

  /// UTF-16 offset just after the last consumed token in the original source.
  final int end;
}

/// A valid number with the exact value [whole], plus one half if [hasHalf].
final class GreekNumber extends GreekNumberSpan {
  const GreekNumber._({
    required this.whole,
    required this.hasHalf,
    required super.startToken,
    required super.endToken,
    required super.start,
    required super.end,
  }) : super._();

  /// From 0 to 999999.
  final int whole;

  /// True for words such as δυόμισι, where [whole] is 2.
  final bool hasHalf;
}

/// Number tokens that are malformed, out of range or not supported here.
///
/// The span covers the whole expression, so a caller can report it or continue
/// after it without reading part of it as a different number.
final class UnsupportedGreekNumber extends GreekNumberSpan {
  const UnsupportedGreekNumber._({
    required super.startToken,
    required super.endToken,
    required super.start,
    required super.end,
  }) : super._();
}

/// Reads the number that starts at index [position] of [tokens].
///
/// All directly consecutive number tokens are consumed together, and they must
/// form one number. Otherwise the whole run is an [UnsupportedGreekNumber]:
/// είκοσι τριάντα is neither added up nor cut short. Any other token ends the
/// run, including punctuation, currency and και.
///
/// Supported numbers are:
/// * plain digits, such as `25`
/// * `[count χιλιάδες | χίλια] [hundreds] [tens] [units]`, with each part
///   optional and gender agreement not checked
/// * a single half-number word, such as δυόμισι
///
/// Decimals, grouped digits, digits mixed with number words, and digits with an
/// attached leading sign or separator (`-5`, `,5`) are unsupported.
///
/// To scan a sentence, start at 0 and continue from [GreekNumberSpan.endToken],
/// or from the next token after [NoGreekNumber]. Only tokens from [position]
/// onwards are read, so starting inside a number reads only the rest of it.
/// A [position] outside [tokens] returns [NoGreekNumber].
GreekNumberResult parseGreekNumber(List<GreekToken> tokens, int position) {
  if (position < 0 || position >= tokens.length) return const NoGreekNumber();

  final hasPrefix = _isNumericPrefix(tokens, position);
  var end = hasPrefix ? position + 1 : position;
  while (end < tokens.length && _isNumberToken(tokens[end])) {
    end++;
  }
  if (end == position) return const NoGreekNumber();

  final value = hasPrefix
      ? null
      : _evaluate([
          for (final token in tokens.getRange(position, end)) token.normalized,
        ]);
  if (value == null) {
    return UnsupportedGreekNumber._(
      startToken: position,
      endToken: end,
      start: tokens[position].start,
      end: tokens[end - 1].end,
    );
  }
  return GreekNumber._(
    whole: value.whole,
    hasHalf: value.hasHalf,
    startToken: position,
    endToken: end,
    start: tokens[position].start,
    end: tokens[end - 1].end,
  );
}

bool _isNumberToken(GreekToken token) =>
    _numberWords.contains(token.normalized) ||
    _numericStart.hasMatch(token.normalized);

/// Whether a sign or decimal separator is attached to the digits after it.
bool _isNumericPrefix(List<GreekToken> tokens, int position) {
  final token = tokens[position];
  if (!_signs.contains(token.text) &&
      !_decimalSeparators.contains(token.text)) {
    return false;
  }
  if (position + 1 >= tokens.length) return false;
  final next = tokens[position + 1];
  return next.start == token.end && _numericStart.hasMatch(next.normalized);
}

({int whole, bool hasHalf})? _evaluate(List<String> words) {
  if (words.length == 1) {
    final word = words.single;
    if (word == _zero) return (whole: 0, hasHalf: false);
    if (_halves[word] case final whole?) return (whole: whole, hasHalf: true);
    if (_plainDigits.hasMatch(word)) {
      // Null when the digits do not fit in an int.
      final whole = int.tryParse(word);
      return whole == null || whole > _maxWhole
          ? null
          : (whole: whole, hasHalf: false);
    }
  }
  final whole = _cardinal(words);
  return whole == null ? null : (whole: whole, hasHalf: false);
}

/// The value of a complete cardinal from 1 to 999999, or null.
int? _cardinal(List<String> words) {
  final split = words.indexWhere(
    (word) =>
        _oneThousand.contains(word) ||
        _singularThousand.contains(word) ||
        _pluralThousands.contains(word),
  );
  if (split < 0) return _belowThousand(words);

  final before = words.sublist(0, split);
  final after = words.sublist(split + 1);
  final count = _belowThousand(before);
  final thousands = switch (words[split]) {
    final word when _oneThousand.contains(word) => before.isEmpty ? 1 : null,
    final word when _singularThousand.contains(word) => count == 1 ? 1 : null,
    _ => count != null && count > 1 ? count : null,
  };
  final rest = after.isEmpty ? 0 : _belowThousand(after);
  if (thousands == null || rest == null) return null;
  return thousands * 1000 + rest;
}

/// The value of a complete cardinal from 1 to 999, or null.
int? _belowThousand(List<String> words) {
  var next = 0;
  int take(Map<String, int> values) {
    final value = next < words.length ? values[words[next]] : null;
    if (value == null) return 0;
    next++;
    return value;
  }

  final hundreds = take(_hundreds);
  var remainder = take(_tenToNineteen);
  if (remainder == 0) remainder = take(_joinedTens);
  if (remainder == 0) remainder = take(_tens) + take(_ones);

  // Leftover words mean that the sequence is not a single number.
  final value = hundreds + remainder;
  return value == 0 || next != words.length ? null : value;
}
