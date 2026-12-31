import 'dart:convert';

const _latinLookalikes = 'ABEZHIKMNOPTYX';
const _greekLookalikes = 'ΑΒΕΖΗΙΚΜΝΟΡΤΥΧ';

final _whitespace = RegExp(r'\s+');

/// One non-empty line of recognized receipt text.
final class ReceiptLine {
  factory ReceiptLine(String source) => ReceiptLine._(cleanReceiptText(source));

  ReceiptLine._(this.text) : matchText = _toGreekLookalikes(text);

  /// Cleaned text for display. Latin letters are kept.
  final String text;

  /// [text] with Latin capitals that look Greek replaced by the Greek ones.
  ///
  /// Only for comparisons, because it also changes real Latin words.
  final String matchText;
}

/// Splits recognized text into cleaned lines, in order and without blank ones.
List<ReceiptLine> parseReceiptLines(String source) => [
  for (final line in const LineSplitter().convert(source))
    if (cleanReceiptText(line).isNotEmpty) ReceiptLine(line),
];

/// Uppercases text, removes Greek accents and collapses whitespace.
String cleanReceiptText(String source) {
  final buffer = StringBuffer();
  for (final rune in source.runes) {
    buffer.write(_withoutAccent(rune) ?? String.fromCharCode(rune));
  }
  return buffer
      .toString()
      .toUpperCase()
      // Not every platform maps the final sigma.
      .replaceAll('ς', 'Σ')
      .replaceAll(_whitespace, ' ')
      .trim();
}

/// The plain Greek capital for an accented letter, or an empty string for a
/// standalone accent. Returns null when the character has no Greek accent.
String? _withoutAccent(int rune) => switch (rune) {
  // Combining marks and the standalone tonos.
  >= 0x0300 && <= 0x036F || 0x0384 || 0x0385 => '',
  // Modern Greek.
  0x0386 || 0x03AC => 'Α',
  0x0388 || 0x03AD => 'Ε',
  0x0389 || 0x03AE => 'Η',
  0x038A || 0x0390 || 0x03AA || 0x03AF || 0x03CA => 'Ι',
  0x038C || 0x03CC => 'Ο',
  0x038E || 0x03AB || 0x03B0 || 0x03CB || 0x03CD => 'Υ',
  0x038F || 0x03CE => 'Ω',
  // Polytonic Greek. The block groups its characters by base letter.
  >= 0x1F00 && <= 0x1F0F ||
  0x1F70 ||
  0x1F71 ||
  >= 0x1F80 && <= 0x1F8F ||
  >= 0x1FB0 && <= 0x1FBC => 'Α',
  >= 0x1F10 && <= 0x1F1F || 0x1F72 || 0x1F73 || 0x1FC8 || 0x1FC9 => 'Ε',
  >= 0x1F20 && <= 0x1F2F ||
  0x1F74 ||
  0x1F75 ||
  >= 0x1F90 && <= 0x1F9F ||
  >= 0x1FC2 && <= 0x1FC7 ||
  >= 0x1FCA && <= 0x1FCC => 'Η',
  >= 0x1F30 && <= 0x1F3F || 0x1F76 || 0x1F77 || >= 0x1FD0 && <= 0x1FDB => 'Ι',
  >= 0x1F40 && <= 0x1F4F || 0x1F78 || 0x1F79 || 0x1FF8 || 0x1FF9 => 'Ο',
  0x1FE4 || 0x1FE5 || 0x1FEC => 'Ρ',
  >= 0x1F50 && <= 0x1F5F || 0x1F7A || 0x1F7B || >= 0x1FE0 && <= 0x1FEB => 'Υ',
  >= 0x1F60 && <= 0x1F6F ||
  0x1F7C ||
  0x1F7D ||
  >= 0x1FA0 && <= 0x1FAF ||
  >= 0x1FF2 && <= 0x1FF7 ||
  >= 0x1FFA && <= 0x1FFC => 'Ω',
  // What is left in the block are standalone accents.
  >= 0x1F00 && <= 0x1FFF => '',
  _ => null,
};

String _toGreekLookalikes(String text) {
  final buffer = StringBuffer();
  for (final rune in text.runes) {
    final character = String.fromCharCode(rune);
    final index = _latinLookalikes.indexOf(character);
    buffer.write(index < 0 ? character : _greekLookalikes[index]);
  }
  return buffer.toString();
}
