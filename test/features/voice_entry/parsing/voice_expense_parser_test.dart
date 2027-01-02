import 'package:flutter_test/flutter_test.dart';

import 'package:ovolo/features/voice_entry/parsing/parsed_field.dart';
import 'package:ovolo/features/voice_entry/parsing/voice_expense_parser.dart';

void main() {
  final reference = DateTime(2026, 12, 31, 16, 57);

  VoiceExpenseParseResult parse(String source, [DateTime? now]) {
    return parseVoiceExpense(source, referenceDate: now ?? reference);
  }

  ParsedCandidate<T> found<T>(ParsedField<T> field) {
    expect(field, isA<FoundField<T>>());

    return (field as FoundField<T>).candidate;
  }

  List<T> ambiguousValues<T>(ParsedField<T> field) {
    expect(field, isA<AmbiguousField<T>>());

    return [
      for (final candidate in (field as AmbiguousField<T>).candidates)
        candidate.value,
    ];
  }

  test('combines all five fields from a complete transcript', () {
    const source = 'Χθες πλήρωσα τρία ευρώ για καφέ στα Starbucks.';

    final result = parse(source);

    expect(result.transcript, source);
    expect(found(result.amountCents).value, 300);
    expect(found(result.category).value, 'coffee');
    expect(found(result.date).value, DateTime(2026, 12, 30));
    expect(found(result.merchant).value, 'Starbucks');
    expect(found(result.description).value, 'καφέ');
  });

  test('combines supermarket purchase details', () {
    final result = parse(
      'Αγόρασα ψωμί και γάλα από Lidl '
      'για δέκα ευρώ στις 5 Μαΐου',
    );

    expect(found(result.amountCents).value, 1000);
    expect(found(result.category).value, 'supermarket');
    expect(found(result.date).value, DateTime(2026, 5, 5));
    expect(found(result.merchant).value, 'Lidl');
    expect(found(result.description).value, 'ψωμί και γάλα');
  });

  test('does not supply missing fields automatically', () {
    final result = parse('Πλήρωσα 20 ευρώ');

    expect(found(result.amountCents).value, 2000);
    expect(result.category, isA<MissingField<String>>());
    expect(result.date, isA<MissingField<DateTime>>());
    expect(result.merchant, isA<MissingField<String>>());
    expect(result.description, isA<MissingField<String>>());
  });

  test('preserves useful descriptions without monetary evidence', () {
    final result = parse('Αγόρασα βιβλία');

    expect(result.amountCents, isA<MissingField<int>>());
    expect(result.category, isA<MissingField<String>>());
    expect(result.date, isA<MissingField<DateTime>>());
    expect(result.merchant, isA<MissingField<String>>());
    expect(found(result.description).value, 'βιβλία');
  });

  test('handles empty and whitespace-only transcripts', () {
    for (final source in ['', ' \t\n ']) {
      final result = parse(source);

      expect(result.transcript, source);
      expect(result.amountCents, isA<MissingField<int>>());
      expect(result.category, isA<MissingField<String>>());
      expect(result.date, isA<MissingField<DateTime>>());
      expect(result.merchant, isA<MissingField<String>>());
      expect(result.description, isA<MissingField<String>>());
    }
  });

  test('preserves multiple monetary candidates without summing', () {
    final result = parse('καφές 3€ και νερό 1€');

    expect(ambiguousValues(result.amountCents), [300, 100]);

    final field = result.amountCents as AmbiguousField<int>;

    expect([for (final c in field.candidates) c.span.text], ['3€', '1€']);
  });

  test('retains invalid monetary evidence and readable candidates', () {
    final result = parse('καφές 1.500 ευρώ και νερό 1€');

    expect(result.amountCents, isA<InvalidField<int>>());

    final field = result.amountCents as InvalidField<int>;

    expect(field.invalidSpans.single.text, '1.500 ευρώ');
    expect(field.candidates.single.value, 100);
    expect(found(result.category).value, 'coffee');
  });

  test('preserves conflicting category suggestions', () {
    final result = parse('Πλήρωσα 3 ευρώ για καφέ από Lidl');

    expect(found(result.amountCents).value, 300);

    expect(ambiguousValues(result.category), ['coffee', 'supermarket']);

    expect(found(result.merchant).value, 'Lidl');
    expect(found(result.description).value, 'καφέ');
  });

  test('preserves ambiguous and future dates', () {
    final multiple = parse(
      'χθες ή σήμερα πλήρωσα 3 ευρώ για καφέ στα Starbucks',
    );

    expect(ambiguousValues(multiple.date), [
      DateTime(2026, 12, 30),
      DateTime(2026, 12, 31),
    ]);

    expect(found(multiple.amountCents).value, 300);

    final future = parse('αύριο πλήρωσα 3 ευρώ');

    expect(ambiguousValues(future.date), [DateTime(2027, 1, 1)]);
  });

  test('preserves invalid dates alongside valid expense fields', () {
    final result = parse(
      'χθες ή 31 Φεβρουαρίου πλήρωσα 3 ευρώ '
      'για καφέ στα Starbucks',
    );

    expect(result.date, isA<InvalidField<DateTime>>());

    final date = result.date as InvalidField<DateTime>;

    expect(date.invalidSpans.single.text, '31 Φεβρουαρίου');
    expect(date.candidates.single.value, DateTime(2026, 12, 30));

    expect(found(result.amountCents).value, 300);
    expect(found(result.category).value, 'coffee');
    expect(found(result.merchant).value, 'Starbucks');
  });

  test('does not automatically choose a merchant', () {
    final multiple = parse('Πήγα στα Lidl και στα Starbucks');

    expect(ambiguousValues(multiple.merchant), ['Lidl', 'Starbucks']);

    final unknown = parse('Πλήρωσα 3 ευρώ για καφέ στο κατάστημα Μικρή Αγορά');

    expect(ambiguousValues(unknown.merchant), ['Μικρή Αγορά']);
  });

  test('preserves distinct purchase descriptions', () {
    final result = parse('Πλήρωσα 3 ευρώ για καφέ και για νερό');

    expect(ambiguousValues(result.description), ['καφέ', 'νερό']);

    expect(found(result.amountCents).value, 300);
  });

  test('preserves original transcript and source spans', () {
    const source = '  👍 Χθες πλήρωσα 3,50€ για Καφε\u0301 στα Starbucks.  ';

    final result = parse(source);

    expect(result.transcript, source);

    expect(found(result.amountCents).value, 350);
    expect(found(result.description).value, 'Καφε\u0301');

    final spans = [
      found(result.amountCents).span,
      found(result.category).span,
      found(result.date).span,
      found(result.merchant).span,
      found(result.description).span,
    ];

    expect(
      [for (final span in spans) span.text],
      ['3,50€', 'Καφε\u0301', 'Χθες', 'Starbucks', 'Καφε\u0301'],
    );

    for (final span in spans) {
      expect(source.substring(span.start, span.end), span.text);
    }
  });

  test('uses the supplied reference date deterministically', () {
    const source = 'Χθες πλήρωσα 3 ευρώ για καφέ';

    for (var run = 0; run < 3; run++) {
      final result = parse(source);

      expect(found(result.date).value, DateTime(2026, 12, 30));
      expect(found(result.amountCents).value, 300);
      expect(found(result.category).value, 'coffee');
    }

    final otherDate = parse(source, DateTime(2026, 1, 1));

    expect(found(otherDate.date).value, DateTime(2025, 12, 31));
  });
}
