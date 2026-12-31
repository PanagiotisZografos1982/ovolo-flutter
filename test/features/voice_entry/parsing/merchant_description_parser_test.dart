import 'package:flutter_test/flutter_test.dart';

import 'package:ovolo/features/voice_entry/parsing/merchant_description_parser.dart';
import 'package:ovolo/features/voice_entry/parsing/parsed_field.dart';

void main() {
  ParsedCandidate<String> expectFound(
    ParsedField<String> field,
    String expected,
  ) {
    expect(field, isA<FoundField<String>>());

    final candidate = (field as FoundField<String>).candidate;

    expect(candidate.value, expected);
    expect(candidate.span.text, expected);

    return candidate;
  }

  List<String> ambiguousValues(ParsedField<String> field) {
    expect(field, isA<AmbiguousField<String>>());

    return [
      for (final candidate in (field as AmbiguousField<String>).candidates)
        candidate.value,
    ];
  }

  group('parseMerchant', () {
    test('recognizes known Greek and Latin merchants', () {
      for (final (source, expected) in [
        ('Πήρα καφέ από Starbucks', 'Starbucks'),
        ('Ψώνια στο Lidl', 'Lidl'),
        ('Πλήρωσα στον Σκλαβενίτη', 'Σκλαβενίτη'),
        ('Έδωσα 40 ευρώ στην ΕΚΟ', 'ΕΚΟ'),
        ('Πήρα βιβλία από το Public', 'Public'),
        ('Πλήρωσα τη ΔΕΗ', 'ΔΕΗ'),
      ]) {
        expectFound(parseMerchant(source), expected);
      }
    });

    test('matches complete multiword names', () {
      expectFound(parseMerchant('Καφές από Mikel Coffee'), 'Mikel Coffee');

      expectFound(parseMerchant('Πήγα στο ΑΒ Βασιλόπουλο'), 'ΑΒ Βασιλόπουλο');
    });

    test('preserves original spelling and case', () {
      expectFound(parseMerchant('Πήγα στο LIDL'), 'LIDL');

      expectFound(parseMerchant('Πήγα στον ΣΚΛΑΒΕΝΙΤΗ'), 'ΣΚΛΑΒΕΝΙΤΗ');
    });

    test('does not invent a merchant', () {
      for (final source in [
        '',
        ' \t\n',
        'Πλήρωσα 3 ευρώ για καφέ',
        'Αγόρασα ψωμί',
        'Πήγα στο σπίτι',
        'Πλήρωσα στο σούπερ μάρκετ',
        'StarbucksExtra',
      ]) {
        expect(
          parseMerchant(source),
          isA<MissingField<String>>(),
          reason: source,
        );
      }
    });

    test('deduplicates merchant identities', () {
      expectFound(parseMerchant('Mikel και Mikel Coffee'), 'Mikel');

      expectFound(parseMerchant('Σκλαβενίτης και Σκλαβενίτη'), 'Σκλαβενίτης');
    });

    test('keeps different merchants ambiguous', () {
      expect(
        ambiguousValues(parseMerchant('Πήγα στα Lidl και στα Starbucks')),
        ['Lidl', 'Starbucks'],
      );
    });

    test('unknown explicit store names require review', () {
      expect(
        ambiguousValues(
          parseMerchant('Πλήρωσα στο κατάστημα Μικρή Αγορά 20 ευρώ'),
        ),
        ['Μικρή Αγορά'],
      );

      expectFound(parseMerchant('Πήγα στο κατάστημα Lidl'), 'Lidl');

      expect(
        parseMerchant('Πλήρωσα στο κατάστημα'),
        isA<MissingField<String>>(),
      );
    });

    test('preserves merchant UTF-16 offsets', () {
      const source = '👍  Πήγα στο Mikel Coffee';

      final candidate = expectFound(parseMerchant(source), 'Mikel Coffee');

      expect(candidate.span.start, source.indexOf('Mikel'));
      expect(candidate.span.end, source.length);

      expect(
        source.substring(candidate.span.start, candidate.span.end),
        candidate.value,
      );
    });
  });

  group('parseExpenseDescription', () {
    test('recognizes explicit purchase purposes', () {
      for (final (source, expected) in [
        ('Πλήρωσα 3 ευρώ για καφέ', 'καφέ'),
        ('Έδωσα 40 ευρώ για βενζίνη', 'βενζίνη'),
        ('Πλήρωσα 12 ευρώ για πίτσα', 'πίτσα'),
        ('Πλήρωσα για ψωμί και γάλα', 'ψωμί και γάλα'),
      ]) {
        expectFound(parseExpenseDescription(source), expected);
      }
    });

    test('recognizes direct purchase phrases', () {
      expectFound(parseExpenseDescription('Αγόρασα δύο βιβλία'), 'δύο βιβλία');

      expectFound(parseExpenseDescription('Πήρα 2 καφέδες'), '2 καφέδες');

      expectFound(parseExpenseDescription('Παρήγγειλα πίτσα'), 'πίτσα');
    });

    test('stops before merchant and location phrases', () {
      for (final (source, expected) in [
        ('Πήρα καφέ από Starbucks', 'καφέ'),
        ('Αγόρασα ψωμί και γάλα από Lidl', 'ψωμί και γάλα'),
        ('Πλήρωσα 3 ευρώ για καφέ στα Starbucks', 'καφέ'),
        ('Πήρα πίτσα στο εστιατόριο', 'πίτσα'),
      ]) {
        expectFound(parseExpenseDescription(source), expected);
      }
    });

    test('does not include monetary amounts or dates', () {
      expectFound(
        parseExpenseDescription('Αγόρασα δύο καφέδες 5€'),
        'δύο καφέδες',
      );

      expectFound(
        parseExpenseDescription('Αγόρασα βιβλία για 20 ευρώ'),
        'βιβλία',
      );

      expectFound(parseExpenseDescription('Πήρα καφέ χθες'), 'καφέ');

      expectFound(
        parseExpenseDescription('Αγόρασα βιβλία στις 5 Μαΐου'),
        'βιβλία',
      );
    });

    test('missing descriptions remain missing', () {
      for (final source in [
        '',
        'Πλήρωσα 20 ευρώ',
        'Πήγα στα Lidl',
        'Αγόρασα',
        'Πλήρωσα για 3,50 ευρώ',
        'Πλήρωσα για 5 ευρώ',
        'Πλήρωσα για 5 Μαΐου',
        'Πλήρωσα για να φύγω',
        'Πήρα πίσω 5 ευρώ',
        '👍',
      ]) {
        expect(
          parseExpenseDescription(source),
          isA<MissingField<String>>(),
          reason: source,
        );
      }
    });

    test('separate descriptions remain ambiguous', () {
      expect(
        ambiguousValues(
          parseExpenseDescription('Πλήρωσα για καφέ και για νερό'),
        ),
        ['καφέ', 'νερό'],
      );
    });

    test('repeated descriptions are deduplicated', () {
      expectFound(
        parseExpenseDescription('Πήρα καφέ, πλήρωσα για Καφέ'),
        'καφέ',
      );
    });

    test('preserves description source offsets', () {
      const source = '👍  Πλήρωσα για Καφε\u0301';

      final candidate = expectFound(
        parseExpenseDescription(source),
        'Καφε\u0301',
      );

      expect(candidate.span.start, source.indexOf('Καφε'));

      expect(candidate.span.end, source.length);

      expect(
        source.substring(candidate.span.start, candidate.span.end),
        candidate.value,
      );
    });

    test('merchant and description remain independent', () {
      const source = 'Χθες πλήρωσα τρία ευρώ για καφέ στα Starbucks';

      expectFound(parseMerchant(source), 'Starbucks');

      expectFound(parseExpenseDescription(source), 'καφέ');
    });

    test('results are deterministic and immutable', () {
      for (var run = 0; run < 3; run++) {
        expectFound(parseExpenseDescription('Αγόρασα βιβλία'), 'βιβλία');

        final field = parseExpenseDescription(
          'Πλήρωσα για καφέ και για νερό',
        ) as AmbiguousField<String>;

        expect([for (final c in field.candidates) c.value], ['καφέ', 'νερό']);

        expect(() => field.candidates.clear(), throwsUnsupportedError);
      }
    });
  });
}
