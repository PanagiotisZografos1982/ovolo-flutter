import 'receipt_text.dart';

/// The same limit as the date field of the expense form.
final _firstDate = DateTime(2000);

/// Ο or Θ, possibly repeated, with a digit on both sides.
final _misreadZeros = RegExp('(?<=[0-9])[ΟΘ]+(?=[0-9])');

/// Day, month and year, with the same separator in both places.
final _date = RegExp(
  // Not inside a word or a longer number.
  r'(?<![\p{L}\p{N}])(?<![0-9][-./,:])'
  r'([0-9]{1,2})([-./])([0-9]{1,2})\2([0-9]{4}|[0-9]{2})'
  // Not followed by more of a number, including a misread zero.
  r'(?![\p{N}ΟΘ]|[-./,:][0-9])',
  unicode: true,
);

final _digit = RegExp('[0-9]');

final _label = RegExp(
  r'(?<!\p{L})(?:ΗΜ/ΝΙΑ|ΗΜΕΡΟΜΗΝΙΑ|ΗΜΕΡ(?!\p{L}))',
  unicode: true,
);

/// Finds the receipt date, as a local day without time.
///
/// Only existing days from 2000 up to [today] count. Dates on a labelled line
/// come first. Returns null when there is none, when equally important ones
/// disagree or when a labelled line has digits but no labelled date is valid.
DateTime? findReceiptDate(List<ReceiptLine> lines, {required DateTime today}) {
  final lastDate = DateTime(today.year, today.month, today.day);
  final labelled = <DateTime>{};
  final all = <DateTime>{};
  var unreadLabel = false;
  for (final line in lines) {
    final dates = _datesOf(line, lastDate);
    all.addAll(dates);
    if (_label.hasMatch(line.matchText)) {
      labelled.addAll(dates);
      unreadLabel |= line.matchText.contains(_digit);
    }
  }
  // Its digits may be the receipt date, so another date would be a guess.
  if (labelled.isEmpty && unreadLabel) return null;
  final candidates = labelled.isNotEmpty ? labelled : all;
  return candidates.length == 1 ? candidates.single : null;
}

Iterable<DateTime> _datesOf(ReceiptLine line, DateTime lastDate) {
  final text = line.matchText.replaceAllMapped(
    _misreadZeros,
    (match) => '0' * match.group(0)!.length,
  );
  return _date
      .allMatches(text)
      .map((match) => _toDate(match, lastDate))
      .nonNulls;
}

/// Returns null for a day that does not exist or is outside the limits.
DateTime? _toDate(RegExpMatch match, DateTime lastDate) {
  final day = int.parse(match.group(1)!);
  final month = int.parse(match.group(3)!);
  final yearText = match.group(4)!;
  final year = int.parse(yearText) + (yearText.length == 2 ? 2000 : 0);
  final date = DateTime(year, month, day);
  // DateTime rolls an impossible day over, such as 31/02 into March.
  if (date.month != month || date.day != day) return null;
  if (date.isBefore(_firstDate) || date.isAfter(lastDate)) return null;
  return date;
}
