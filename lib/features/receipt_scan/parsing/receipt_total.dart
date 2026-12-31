import 'receipt_text.dart';

const _payable = 'ΠΛΗΡΩΤΕΟ';
const _total = 'ΣΥΝΟΛΟ';

/// Words that mark a line as something other than the final total.
const _excluded = [
  'ΜΕΡΙΚΟ',
  'ΥΠΟΣΥΝΟΛΟ',
  'ΦΠΑ',
  'ΚΑΘΑΡΗ',
  'ΜΕΤΡΗΤΑ',
  'ΡΕΣΤΑ',
  'ΚΑΡΤΑ',
  'ΕΚΠΤΩΣΗ',
  'ΠΟΝΤΟΙ',
  'ΕΙΔΩΝ',
  'ΤΕΜΑΧΙΩΝ',
];

final _digit = RegExp('[0-9]');
final _separators = RegExp(r'[^\p{L}\p{N}]+', unicode: true);

/// An amount with exactly two decimals, where Ο and Θ may stand for 0.
final _amount = RegExp(
  // Not inside a word, a longer number, a date or a time.
  r'(?<![\p{L}\p{N}])(?<![0-9][.,] ?)(?<![0-9][/:])'
  // Not negative.
  r'(?<![-−–] ?)'
  // Not the end of "1 234,50", which could be 1234,50 or 234,50.
  r'(?<![0-9] (?=[0-9ΟΘ]{3}[.,]))'
  r'([0-9ΟΘ]{1,3}(?:\.[0-9ΟΘ]{3})+(?=,)|[0-9ΟΘ]+)[.,] ?([0-9ΟΘ]{2})'
  // Not more decimals, a date, a time, a percentage or a trailing minus.
  r'(?![0-9ΟΘ]|[.,/:][0-9]| ?%|[-−–])',
  unicode: true,
);

/// Finds the receipt total in euro cents.
///
/// Returns null when there is no readable total line or when equally important
/// lines disagree. Never falls back to another amount of the receipt.
int? findReceiptTotal(List<ReceiptLine> lines) {
  for (final keyword in const [_payable, _total]) {
    var found = false;
    final amounts = <int>{};
    for (final (index, line) in lines.indexed) {
      if (!_isTotalLine(line, keyword)) continue;
      found = true;
      // Digits on the line may be its own misread amount, so do not look further.
      final next = index + 1 < lines.length && !line.matchText.contains(_digit)
          ? lines[index + 1]
          : null;
      final cents =
          _lastAmount(line) ?? (next == null ? null : _onlyAmount(next));
      if (cents != null) amounts.add(cents);
    }
    // An unreadable payable amount may differ from the total, so stop here.
    if (found) return amounts.length == 1 ? amounts.single : null;
  }
  return null;
}

bool _isTotalLine(ReceiptLine line, String keyword) {
  final words = line.matchText.split(_separators);
  if (!words.any((word) => _isSimilar(word, keyword))) return false;
  // Joined words also cover spellings such as "Φ.Π.Α.".
  final joined = words.join();
  return !_excluded.any(
    (excluded) =>
        joined.contains(excluded) ||
        words.any((word) => _isSimilar(word, excluded)),
  );
}

/// Whether the words are equal or differ in a single misread letter.
bool _isSimilar(String word, String expected) {
  if (word.length != expected.length) return false;
  var differences = 0;
  for (var i = 0; i < word.length; i++) {
    if (word[i] != expected[i]) differences++;
  }
  return differences <= 1;
}

int? _lastAmount(ReceiptLine line) =>
    _amount.allMatches(line.matchText).map(_toCents).nonNulls.lastOrNull;

/// The amount of a line that contains nothing else.
int? _onlyAmount(ReceiptLine line) {
  final match = _amount.firstMatch(line.matchText);
  if (match == null || match.group(0) != line.matchText) return null;
  return _toCents(match);
}

/// Returns null for zero, for a match without a real digit and for an amount
/// too large to store.
int? _toCents(RegExpMatch match) {
  final source = '${match.group(1)}${match.group(2)}'.replaceAll('.', '');
  if (!source.contains(RegExp('[0-9]'))) return null;
  final cents = int.tryParse(source.replaceAll(RegExp('[ΟΘ]'), '0'));
  return cents == 0 ? null : cents;
}
