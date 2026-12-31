import 'greek_number_parser.dart';
import 'greek_text.dart';
import 'parsed_field.dart';

const _relativeDays = <String, int>{
  'σημερα': 0,
  'χθεσ': -1,
  'χτεσ': -1,
  'εχθεσ': -1,
  'προχθεσ': -2,
  'προχτεσ': -2,
  'αυριο': 1,
  'μεθαυριο': 2,
};

const _monthAliases = <int, List<String>>{
  1: ['Ιανουάριος', 'Ιανουαρίου', 'Ιανουάριο', 'Γενάρης', 'Γενάρη'],
  2: ['Φεβρουάριος', 'Φεβρουαρίου', 'Φεβρουάριο', 'Φλεβάρης', 'Φλεβάρη'],
  3: ['Μάρτιος', 'Μαρτίου', 'Μάρτιο', 'Μάρτης', 'Μάρτη'],
  4: ['Απρίλιος', 'Απριλίου', 'Απρίλιο', 'Απρίλης', 'Απρίλη'],
  5: ['Μάιος', 'Μαΐου', 'Μάιο', 'Μαϊο', 'Μαιου', 'Μάης', 'Μάη'],
  6: ['Ιούνιος', 'Ιουνίου', 'Ιούνιο', 'Ιούνης', 'Ιούνη'],
  7: ['Ιούλιος', 'Ιουλίου', 'Ιούλιο', 'Ιούλης', 'Ιούλη'],
  8: ['Αύγουστος', 'Αυγούστου', 'Αύγουστο'],
  9: ['Σεπτέμβριος', 'Σεπτεμβρίου', 'Σεπτέμβριο', 'Σεπτέμβρης', 'Σεπτέμβρη'],
  10: ['Οκτώβριος', 'Οκτωβρίου', 'Οκτώβριο', 'Οκτώβρης', 'Οκτώβρη'],
  11: ['Νοέμβριος', 'Νοεμβρίου', 'Νοέμβριο', 'Νοέμβρης', 'Νοέμβρη'],
  12: ['Δεκέμβριος', 'Δεκεμβρίου', 'Δεκέμβριο', 'Δεκέμβρης', 'Δεκέμβρη'],
};

final _months = <String, int>{
  for (final entry in _monthAliases.entries)
    for (final alias in entry.value) normalizeGreekText(alias): entry.key,
};

final _digits = RegExp(r'^[0-9]+$');

const _dateCues = {'στισ', 'την', 'τη', 'ημερομηνια'};

const _currencyMarkers = {
  '€',
  'ευρω',
  'eur',
  'euro',
  'euros',
  'λεπτο',
  'λεπτα',
  'σεντ',
  'cent',
  'cents',
};

const _rangeConnectors = {
  '-',
  '\u2013',
  '\u2014',
  '\u2212',
  'εωσ',
  'ωσ',
  'μεχρι',
  'η',
  'και',
};

const _closingPunctuation = {'.', ',', ';', '?', '!', '…', ')'};

/// Extracts calendar dates from a Greek expense transcript.
///
/// The reference date is supplied explicitly to make parsing deterministic.
/// Its year, month and day are used without timezone conversion.
///
/// Supports relative days, Greek month names with numeric or spoken days,
/// and slash-separated numeric dates in day/month[/year] order.
///
/// A missing year uses the reference year. Future dates require review.
/// A future date without a year also offers the previous year's date,
/// when that calendar date exists.
///
/// A short numeric date without a date cue requires review.
///
/// Distinct dates remain ambiguous. Repeated identical dates are
/// deduplicated. Invalid expressions take precedence over valid ones.
///
/// No date is automatically supplied when the transcript mentions none.
/// This component does not perform persistence or automatic confirmation.
ParsedField<DateTime> parseGreekDate(
  String source, {
  required DateTime referenceDate,
}) {
  final today = DateTime(
    referenceDate.year,
    referenceDate.month,
    referenceDate.day,
  );

  final tokens = tokenizeGreekText(source);

  final candidates = <DateTime, ParsedCandidate<DateTime>>{};
  final invalidSpans = <SourceSpan>[];

  var needsReview = false;

  String? word(int index) {
    if (index < 0 || index >= tokens.length) {
      return null;
    }

    return tokens[index].normalized;
  }

  bool isDigits(int index) {
    return _digits.hasMatch(word(index) ?? '');
  }

  SourceSpan span(int start, int end) {
    return SourceSpan(source, tokens[start].start, tokens[end - 1].end);
  }

  void addCandidate(DateTime date, SourceSpan evidence) {
    candidates.putIfAbsent(date, () => ParsedCandidate(date, evidence));
  }

  void recordDate(
    int start,
    int end,
    int? day,
    int? month, {
    int? year,
    bool explicitYear = false,
    bool unclear = false,
  }) {
    final evidence = span(start, end);
    final selectedYear = explicitYear ? year : today.year;

    if (day == null || month == null || selectedYear == null) {
      invalidSpans.add(evidence);
      return;
    }

    final date = _checkedDate(selectedYear, month, day);

    if (date == null) {
      invalidSpans.add(evidence);
      return;
    }

    addCandidate(date, evidence);

    if (unclear || date.isAfter(today)) {
      needsReview = true;
    }

    if (!explicitYear && date.isAfter(today)) {
      final previous = _checkedDate(selectedYear - 1, month, day);

      if (previous != null) {
        addCandidate(previous, evidence);
      }
    }
  }

  bool hasRangePrefix(int position) {
    if (position < 2) {
      return false;
    }

    var connector = position - 1;

    if (word(connector) == 'και' &&
        _rangeConnectors.contains(word(connector - 1))) {
      connector--;
    }

    if (!_rangeConnectors.contains(word(connector))) {
      return false;
    }

    final previous = parseGreekNumber(tokens, connector - 1);

    return previous is GreekNumberSpan && previous.endToken == connector;
  }

  var position = 0;

  while (position < tokens.length) {
    // Relative calendar dates.
    final relative = _relativeDays[word(position)];

    if (relative != null) {
      final date = DateTime(today.year, today.month, today.day + relative);

      recordDate(
        position,
        position + 1,
        date.day,
        date.month,
        year: date.year,
        explicitYear: true,
      );

      position++;
      continue;
    }

    // Numeric dates: DD/MM or DD/MM/YYYY.
    if (isDigits(position) && word(position + 1) == '/') {
      final parts = <String>[tokens[position].text];

      var end = position + 1;
      var malformed = false;

      while (word(end) == '/') {
        end++;

        if (!isDigits(end)) {
          malformed = true;
          break;
        }

        parts.add(tokens[end].text);
        end++;
      }

      // A fraction or calculation next to currency is not a date.
      if (_currencyMarkers.contains(word(end))) {
        position = end;
        continue;
      }

      final hasDateCue = _dateCues.contains(word(position - 1));

      if (malformed ||
          parts.length < 2 ||
          parts.length > 3 ||
          (parts.length == 3 && parts[2].length != 4)) {
        invalidSpans.add(span(position, end));
      } else {
        recordDate(
          position,
          end,
          int.tryParse(parts[0]),
          int.tryParse(parts[1]),
          year: parts.length == 3 ? int.tryParse(parts[2]) : null,
          explicitYear: parts.length == 3,
          unclear:
              (parts.length == 2 && !hasDateCue) || hasRangePrefix(position),
        );
      }

      position = end;
      continue;
    }

    // Spoken or numeric day followed by a Greek month.
    final number = parseGreekNumber(tokens, position);

    if (number is GreekNumberSpan) {
      final month = _months[word(number.endToken)];

      if (month != null) {
        var end = number.endToken + 1;
        int? year;
        var explicitYear = false;

        // Supports "5 Μαΐου 2026" and "5 Μαΐου του 2026".
        final hasYearIntro = word(end) == 'του';
        final yearPosition = hasYearIntro ? end + 1 : end;

        if (isDigits(yearPosition) &&
            !_currencyMarkers.contains(word(yearPosition + 1))) {
          final yearText = tokens[yearPosition].text;
          final following = word(yearPosition + 1);

          if (yearText.length == 4 ||
              hasYearIntro ||
              following == null ||
              _closingPunctuation.contains(following)) {
            explicitYear = true;
            end = yearPosition + 1;

            if (yearText.length == 4) {
              year = int.tryParse(yearText);
            }
          }
        }

        final day = number is GreekNumber && !number.hasHalf
            ? number.whole
            : null;

        recordDate(
          position,
          end,
          day,
          month,
          year: year,
          explicitYear: explicitYear,
          unclear: hasRangePrefix(position),
        );

        position = end;
        continue;
      }

      position = number.endToken;
      continue;
    }

    position++;
  }

  if (invalidSpans.isNotEmpty) {
    return InvalidField<DateTime>(invalidSpans, candidates: candidates.values);
  }

  if (candidates.isEmpty) {
    return const MissingField<DateTime>();
  }

  if (candidates.length == 1 && !needsReview) {
    return FoundField<DateTime>(candidates.values.single);
  }

  return AmbiguousField<DateTime>(candidates.values);
}

/// DateTime normalizes impossible dates rather than rejecting them.
/// Verify every calendar field after construction.
DateTime? _checkedDate(int year, int month, int day) {
  if (year < 1 ||
      year > 9999 ||
      month < 1 ||
      month > 12 ||
      day < 1 ||
      day > 31) {
    return null;
  }

  final date = DateTime(year, month, day);

  if (date.year != year || date.month != month || date.day != day) {
    return null;
  }

  return date;
}
