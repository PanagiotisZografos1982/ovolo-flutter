import 'package:flutter_test/flutter_test.dart';

import 'package:ovolo/features/voice_entry/parsing/greek_date_parser.dart';
import 'package:ovolo/features/voice_entry/parsing/parsed_field.dart';

void main() {
  final reference = DateTime(2026, 12, 31, 16, 57);

  ParsedField<DateTime> parse(String source, [DateTime? now]) {
    return parseGreekDate(source, referenceDate: now ?? reference);
  }

  ParsedCandidate<DateTime> expectFound(
    String source,
    DateTime expected, [
    DateTime? now,
  ]) {
    final field = parse(source, now);

    expect(field, isA<FoundField<DateTime>>(), reason: source);

    final candidate = (field as FoundField<DateTime>).candidate;

    expect(candidate.value, expected, reason: source);
    expect(candidate.value.hour, 0);
    expect(candidate.value.minute, 0);
    expect(candidate.value.second, 0);

    return candidate;
  }

  void expectMissing(String source) {
    expect(parse(source), isA<MissingField<DateTime>>(), reason: source);
  }

  void expectInvalid(String source) {
    expect(parse(source), isA<InvalidField<DateTime>>(), reason: source);
  }

  test('recognizes relative Greek dates', () {
    expectFound('σήμερα', DateTime(2026, 12, 31));
    expectFound('χθες', DateTime(2026, 12, 30));
    expectFound('χτες', DateTime(2026, 12, 30));
    expectFound('εχθές', DateTime(2026, 12, 30));
    expectFound('προχθές', DateTime(2026, 12, 29));
    expectFound('προχτές', DateTime(2026, 12, 29));
  });

  test('handles month and year boundaries', () {
    expectFound('χθες', DateTime(2025, 12, 31), DateTime(2026, 1, 1));

    expectFound('προχθές', DateTime(2026, 2, 27), DateTime(2026, 3, 1));

    expectFound('χθες', DateTime(2024, 2, 29), DateTime(2024, 3, 1));
  });

  test('uses calendar arithmetic across clock changes', () {
    expectFound('χθες', DateTime(2026, 3, 29), DateTime(2026, 3, 30));

    expectFound('χθες', DateTime(2026, 10, 25), DateTime(2026, 10, 26));
  });

  test('does not convert reference date timezones', () {
    expectFound(
      'σήμερα',
      DateTime(2026, 12, 31),
      DateTime.utc(2026, 12, 31, 23, 59),
    );
  });

  test('recognizes all twelve Greek months', () {
    const months = [
      'Ιανουαρίου',
      'Φεβρουαρίου',
      'Μαρτίου',
      'Απριλίου',
      'Μαΐου',
      'Ιουνίου',
      'Ιουλίου',
      'Αυγούστου',
      'Σεπτεμβρίου',
      'Οκτωβρίου',
      'Νοεμβρίου',
      'Δεκεμβρίου',
    ];

    for (var month = 1; month <= 12; month++) {
      expectFound('στις 5 ${months[month - 1]}', DateTime(2026, month, 5));
    }
  });

  test('recognizes Greek spoken day numbers', () {
    expectFound('πέντε Μαΐου', DateTime(2026, 5, 5));
    expectFound('δεκαπέντε Μαρτίου', DateTime(2026, 3, 15));
    expectFound('είκοσι πέντε Μαρτίου', DateTime(2026, 3, 25));
    expectFound('μία Ιουνίου', DateTime(2026, 6, 1));
  });

  test('handles capitalization accents and month variants', () {
    for (final source in [
      '5 ΜΑΪΟΥ',
      '5 ΜΑΙΟΥ',
      '5 Μαΐου',
      '5 Μαι\u0308\u0301ου',
      '5 Μάη',
    ]) {
      expectFound(source, DateTime(2026, 5, 5));
    }

    expectFound('5 Γενάρη', DateTime(2026, 1, 5));
  });

  test('recognizes an explicitly supplied year', () {
    expectFound('5 Μαΐου 2025', DateTime(2025, 5, 5));

    expectFound('πέντε Μαΐου του 2025', DateTime(2025, 5, 5));

    expectFound('29 Φεβρουαρίου 2024', DateTime(2024, 2, 29));
  });

  test('recognizes numeric dates with a full year', () {
    expectFound('20/12/2026', DateTime(2026, 12, 20));
    expectFound('05 / 06 / 2025', DateTime(2025, 6, 5));
    expectFound('στις 5/6/2026', DateTime(2026, 6, 5));
  });

  test('short numeric dates need a cue or clarification', () {
    expectFound('στις 5/6', DateTime(2026, 6, 5));

    final field = parse('5/6') as AmbiguousField<DateTime>;

    expect(field.candidates.single.value, DateTime(2026, 6, 5));
    expect(field.candidates.single.span.text, '5/6');
  });

  test('rejects impossible and malformed dates', () {
    for (final source in [
      '31 Φεβρουαρίου',
      '29 Φεβρουαρίου 2025',
      '31 Απριλίου',
      '0 Μαΐου',
      '32 Μαΐου',
      'δυόμισι Μαΐου',
      'πέντε έξι Μαΐου',
      '31/2/2026',
      '5/13/2026',
      '0/12/2026',
      '5/6/26',
      '5/6/2026/7',
      '5/6/',
      '5 Μαΐου 26',
      '5 Μαΐου 0000',
    ]) {
      expectInvalid(source);
    }
  });

  test('future dates require clarification', () {
    for (final source in ['αύριο', 'μεθαύριο', '5 Ιανουαρίου 2027']) {
      final field = parse(source);

      expect(field, isA<AmbiguousField<DateTime>>());

      final candidate = (field as AmbiguousField<DateTime>).candidates.single;

      expect(candidate.value.isAfter(reference), isTrue);
    }
  });

  test('future yearless dates keep alternative years', () {
    final field =
        parse('20 Μαΐου', DateTime(2026, 4, 1)) as AmbiguousField<DateTime>;

    expect(
      [for (final candidate in field.candidates) candidate.value],
      [DateTime(2026, 5, 20), DateTime(2025, 5, 20)],
    );
  });

  test('preserves multiple dates and deduplicates equal dates', () {
    final field = parse('χθες ή σήμερα') as AmbiguousField<DateTime>;

    expect(
      [for (final candidate in field.candidates) candidate.value],
      [DateTime(2026, 12, 30), DateTime(2026, 12, 31)],
    );

    expectFound('σήμερα, 31 Δεκεμβρίου', DateTime(2026, 12, 31));
  });

  test('does not confidently resolve date ranges', () {
    for (final source in [
      '5 έως 6 Μαΐου',
      '5 έως και 6 Μαΐου',
      '5 και 6 Μαΐου',
    ]) {
      expect(parse(source), isA<AmbiguousField<DateTime>>(), reason: source);
    }
  });

  test('retains invalid evidence alongside a valid date', () {
    final field = parse('χθες ή 31 Φεβρουαρίου') as InvalidField<DateTime>;

    expect(field.candidates.single.value, DateTime(2026, 12, 30));
    expect(field.invalidSpans.single.text, '31 Φεβρουαρίου');
  });

  test('does not confuse quantities and amounts with dates', () {
    expectFound('στις 15 Μαρτίου πλήρωσα 20 ευρώ', DateTime(2026, 3, 15));

    expectFound('5 Μαΐου 20 ευρώ', DateTime(2026, 5, 5));

    expectFound(
      'χθες αγόρασα τρεις καφέδες για 12,50 ευρώ',
      DateTime(2026, 12, 30),
    );

    expectMissing('αγόρασα δύο καφέδες για πέντε ευρώ');
    expectMissing('1/2 ευρώ');
    expectMissing('πριν πέντε λεπτά');
    expectMissing('πλήρωσα 3.50 ευρώ');
  });

  test('missing dates remain missing', () {
    for (final source in [
      '',
      ' \t\n',
      'Πήρα καφέ',
      'Πλήρωσα 20 ευρώ',
      'ενοίκιο Ιανουαρίου',
      '👍',
    ]) {
      expectMissing(source);
    }
  });

  test('retains exact UTF-16 source offsets', () {
    const source = '👍  Πλήρωσα στις 5 Μαΐου 20 ευρώ';

    final candidate = expectFound(source, DateTime(2026, 5, 5));

    final start = source.indexOf('5 Μαΐου');

    expect(candidate.span.start, start);
    expect(candidate.span.end, start + '5 Μαΐου'.length);
    expect(candidate.span.text, '5 Μαΐου');

    expect(
      source.substring(candidate.span.start, candidate.span.end),
      candidate.span.text,
    );
  });

  test('is deterministic and returns immutable candidates', () {
    for (var run = 0; run < 3; run++) {
      expectFound('χθες', DateTime(2026, 12, 30));

      final field = parse('χθες ή σήμερα') as AmbiguousField<DateTime>;

      expect(field.candidates.length, 2);

      expect(() => field.candidates.clear(), throwsUnsupportedError);
    }
  });
}
