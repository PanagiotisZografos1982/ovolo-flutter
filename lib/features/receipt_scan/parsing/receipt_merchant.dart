import 'receipt_text.dart';

/// How far from the top of the receipt the name is searched.
const _headerLines = 5;

/// A tax number, a date or an amount. The name never comes after these.
final _headerEnd = [
  // ΑΦΜ, also written as Α.Φ.Μ.
  RegExp(r'(?<!\p{L})Α\.? ?Φ\.? ?Μ(?!\p{L})', unicode: true),
  RegExp(
    r'(?<![0-9])[0-9]{1,2}([/.-])[0-9]{1,2}\1[0-9]{2}(?:[0-9]{2})?(?![0-9])',
  ),
  // Two decimals, where Ο and Θ may stand for 0.
  RegExp(r'[0-9][0-9ΟΘ]*[.,] ?[0-9ΟΘ]{2}(?![0-9ΟΘ])'),
];

/// Lines about the tax office, the address or the receipt itself.
final _notName = RegExp(
  r'(?<!\p{L})(?:'
  // Whole words, so that names such as "ΔΟΥΚΑΣ" are kept.
  r'(?:Δ\.? ?Ο\.? ?Υ|Τ\.? ?Κ|ΤΗΛ|ΟΔΟΣ|ΝΟΜΙΜΗ|ΛΙΑΝΙΚΗΣ|ΚΑΛΩΣ ΗΡΘΑΤΕ)(?!\p{L})'
  // Beginnings of words, for "ΛΕΩΦΟΡΟΣ" and "ΑΠΟΔΕΙΞΗΣ".
  r'|ΛΕΩΦ|ΑΠΟΔΕΙΞΗ)',
  unicode: true,
);

/// An avenue address such as "Λ. ΚΗΦΙΣΙΑΣ 120". Without a number, "Λ." may be
/// the initial of a name.
final _avenueAddress = RegExp(r'^Λ\.+.*[0-9]');

const _companyForms = {'ΑΕ', 'ΟΕ', 'ΕΕ', 'ΙΚΕ', 'ΕΠΕ'};

final _letter = RegExp(r'\p{L}', unicode: true);
final _nonLetters = RegExp(r'[^\p{L}]+', unicode: true);
final _letterOrDigit = RegExp(r'[\p{L}\p{N}]', unicode: true);
final _endsInAbbreviation = RegExp(r'\.\p{L}$', unicode: true);

/// Finds the merchant name at the top of the receipt.
///
/// The name is returned as recognized, without correcting its spelling.
/// Returns null when no line of the header looks like a name.
String? findReceiptMerchant(List<ReceiptLine> lines) {
  for (final line in lines.take(_headerLines)) {
    if (_headerEnd.any(line.matchText.contains)) return null;
    if (_notName.hasMatch(line.matchText)) continue;
    if (_avenueAddress.hasMatch(line.matchText)) continue;
    if (_companyForms.contains(line.matchText.replaceAll(_nonLetters, ''))) {
      continue;
    }
    if (_looksLikeName(line.text)) return _trimSymbols(line.text);
  }
  return null;
}

/// At least 3 letters, which are more than half of the non-blank characters.
bool _looksLikeName(String text) {
  final letters = _letter.allMatches(text).length;
  return letters >= 3 && letters * 2 > text.replaceAll(' ', '').runes.length;
}

/// Removes stray symbols around the name, but keeps the last dot of "Α.Ε.".
String _trimSymbols(String text) {
  final start = text.indexOf(_letterOrDigit);
  final end = text.lastIndexOf(_letterOrDigit) + 1;
  final name = text.substring(start, end);
  final dotted =
      text.startsWith('.', end) && _endsInAbbreviation.hasMatch(name);
  return dotted ? '$name.' : name;
}
