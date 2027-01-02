/// Conservative, deterministic normalizer for grouping repeated recorded
/// merchant names without external Unicode dependencies.
///
/// Grouping transformations (applied only to the internal comparison key):
/// 1. Trim leading/trailing whitespace and collapse internal whitespace runs
///    to a single ASCII space.
/// 2. Convert characters to lowercase.
/// 3. Strip Greek acute accents (`ά->α`, `έ->ε`, `ή->η`, `ί->ι`, `ό->ο`,
///    `ύ->υ`, `ώ->ω`, `ΐ->ϊ`, `ΰ->ϋ`) and equivalent decomposed combining
///    acute marks (`U+0301`) attached to Greek vowels.
/// 4. Preserve Greek diaeresis (`ϊ`, `ϋ`) as distinct from plain `ι`, `υ`,
///    including canonicalizing decomposed `ι/υ + U+0308` (with or without
///    `U+0301`) to precomposed `ϊ`/`ϋ`.
/// 5. Normalize Greek final sigma (`ς -> σ`) so uppercase and mixed-case forms
///    (e.g. `'ΦΟΥΡΝΟΣ'` and `'Φούρνος'`) match conservatively.
///
/// Non-goals (strictly preserved to prevent false merging):
/// - Never strips punctuation (`'-'`, `'.'`, `'&'`, quotes, etc.).
/// - Never performs fuzzy matching, edit distance, or substring merging.
/// - Never strips Latin diacritics or polytonic Greek breathing marks; full
///   Unicode NFC/NFD normalization for arbitrary scripts is unavailable without
///   adding a dependency, so conservative non-merging is preferred.
final class MerchantNameNormalizer {
  MerchantNameNormalizer._();

  static final RegExp _whitespaceRuns = RegExp(r'\s+');

  static const int _combiningAcute = 0x0301;
  static const int _combiningDiaeresis = 0x0308;

  static const Map<int, int> _composedGreekMap = {
    0x03AC: 0x03B1, // ά -> α
    0x03AD: 0x03B5, // έ -> ε
    0x03AE: 0x03B7, // ή -> η
    0x03AF: 0x03B9, // ί -> ι
    0x03CC: 0x03BF, // ό -> ο
    0x03CD: 0x03C5, // ύ -> υ
    0x03CE: 0x03C9, // ώ -> ω
    0x0390: 0x03CA, // ΐ -> ϊ (preserves diaeresis)
    0x03B0: 0x03CB, // ΰ -> ϋ (preserves diaeresis)
    0x03C2: 0x03C3, // ς -> σ
  };

  static const Set<int> _greekLowerVowels = {
    0x03B1, // α
    0x03B5, // ε
    0x03B7, // η
    0x03B9, // ι
    0x03BF, // ο
    0x03C5, // υ
    0x03C9, // ω
    0x03CA, // ϊ
    0x03CB, // ϋ
  };

  /// Trims leading/trailing whitespace and collapses internal whitespace runs
  /// to a single space without changing case or characters.
  static String trimAndCollapseWhitespace(String raw) =>
      raw.trim().replaceAll(_whitespaceRuns, ' ');

  /// Produces the conservative grouping key for [rawMerchant].
  ///
  /// Returns an empty string when [rawMerchant] is blank.
  static String normalizeKey(String rawMerchant) {
    final collapsed = trimAndCollapseWhitespace(rawMerchant);
    if (collapsed.isEmpty) return '';

    final lowered = collapsed.toLowerCase();
    final runes = lowered.runes.toList(growable: false);
    final buffer = StringBuffer();

    var i = 0;
    while (i < runes.length) {
      final mapped = _composedGreekMap[runes[i]] ?? runes[i];
      if (!_greekLowerVowels.contains(mapped)) {
        buffer.writeCharCode(mapped);
        i++;
        continue;
      }

      // Inspect immediately following Greek acute (U+0301) / diaeresis (U+0308)
      // combining marks attached to this Greek vowel.
      var hasDiaeresis = mapped == 0x03CA || mapped == 0x03CB;
      var cursor = i + 1;
      while (cursor < runes.length) {
        final mark = runes[cursor];
        if (mark == _combiningAcute) {
          cursor++;
        } else if (mark == _combiningDiaeresis &&
            (mapped == 0x03B9 || mapped == 0x03C5)) {
          hasDiaeresis = true;
          cursor++;
        } else {
          break;
        }
      }

      if (mapped == 0x03B9 && hasDiaeresis) {
        buffer.writeCharCode(0x03CA); // ϊ
      } else if (mapped == 0x03C5 && hasDiaeresis) {
        buffer.writeCharCode(0x03CB); // ϋ
      } else {
        buffer.writeCharCode(mapped);
      }
      i = cursor;
    }

    return buffer.toString();
  }
}
