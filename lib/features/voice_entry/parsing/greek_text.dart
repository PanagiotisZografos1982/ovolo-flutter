/// Greek text normalization and tokenization for matching spoken expenses.
///
/// Normalized text is only for comparisons. Use the original text, through the
/// token offsets, for anything shown to the user or stored.
library;

const _withoutTonos = {
  'ά': 'α',
  'έ': 'ε',
  'ή': 'η',
  'ί': 'ι',
  'ό': 'ο',
  'ύ': 'υ',
  'ώ': 'ω',
  'ΐ': 'ϊ',
  'ΰ': 'ϋ',
};

final _precomposedTonos = RegExp('[${_withoutTonos.keys.join()}]');

// U+0301 is the tonos, U+0308 the diaeresis and U+0344 both together.
final _combiningMarks = RegExp('([αεηιουωϊϋ])([\u0301\u0308\u0344]+)');

// Dart's trim() also treats U+0085 as whitespace, unlike \s.
final _whitespace = RegExp(r'[\s\u0085]+');

// Alternatives in order: a number with inner separators, a word with inner
// hyphens or apostrophes, or any other single visible character. Unicode
// letter classes are required because \w and \b only recognize ASCII letters.
final _token = RegExp(
  r'\p{Nd}+(?:[.,]\p{Nd}+)*'
  r"|\p{L}[\p{L}\p{M}]*(?:[-\u2010\u2011'\u2019]\p{L}[\p{L}\p{M}]*)*"
  r'|[^\s\u0085]\p{M}*',
  unicode: true,
);

/// A piece of the source text and its form for matching.
final class GreekToken {
  const GreekToken._({
    required this.text,
    required this.normalized,
    required this.start,
    required this.end,
  });

  /// The exact source text, equal to `source.substring(start, end)`.
  final String text;

  /// The result of [normalizeGreekText] for [text].
  final String normalized;

  /// Offset of the first UTF-16 code unit in the original source.
  final int start;

  /// Offset just after the last UTF-16 code unit in the original source.
  final int end;
}

/// Returns [source] in a consistent form for matching.
///
/// Lowercases, removes the Greek tonos, replaces final sigma (ς) with σ,
/// collapses each whitespace run to one space and trims. Precomposed and
/// decomposed Greek vowels give the same result. Everything else is kept,
/// including digits, punctuation, currency symbols, emoji and Latin accents.
///
/// The diaeresis is kept, as ϊ or ϋ, because it can change the meaning:
/// παϊδάκια (lamb chops) stays distinct from παιδάκια (small children).
/// Removing the tonos does merge pairs such as ή (or) and η (the). Compare the
/// original text where that difference matters.
///
/// Normalizing an already normalized string returns it unchanged.
String normalizeGreekText(String source) => source
    .toLowerCase()
    .replaceAll('ς', 'σ')
    .replaceAllMapped(_precomposedTonos, (match) => _withoutTonos[match[0]]!)
    .replaceAllMapped(_combiningMarks, _composeVowel)
    .replaceAll(_whitespace, ' ')
    .trim();

String _composeVowel(Match match) {
  final vowel = match[1]!;
  final marks = match[2]!;
  final hasDiaeresis = marks.contains('\u0308') || marks.contains('\u0344');
  if (!hasDiaeresis) return vowel;
  return switch (vowel) {
    'ι' || 'ϊ' => 'ϊ',
    'υ' || 'ϋ' => 'ϋ',
    // Not a Greek spelling. Keep the mark rather than drop input.
    _ => '$vowel\u0308',
  };
}

/// Splits [source] into tokens in source order, without changing the source.
///
/// A token is one of:
/// * a number with its inner dots and commas, such as `1.234,50`
/// * a word with its inner hyphens and apostrophes, such as `σούπερ-μάρκετ`
/// * any other single character with its combining marks, such as `€`
///
/// Letters and digits are separate tokens, so `5ευρώ` gives `5` and `ευρώ`.
/// Only whitespace is left out. Numbers are not interpreted or validated.
///
/// Offsets are half-open `[start, end)` ranges of Dart UTF-16 code units in
/// [source], not in the normalized text. An emoji can therefore span two or
/// more offsets. To recover the original phrase between two tokens, use
/// `source.substring(first.start, last.end)`.
List<GreekToken> tokenizeGreekText(String source) => List.unmodifiable([
  for (final match in _token.allMatches(source))
    GreekToken._(
      text: match[0]!,
      normalized: normalizeGreekText(match[0]!),
      start: match.start,
      end: match.end,
    ),
]);
