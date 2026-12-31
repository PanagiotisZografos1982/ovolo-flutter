import 'package:flutter_test/flutter_test.dart';

import 'package:ovolo/features/voice_entry/parsing/expense_category_matcher.dart';
import 'package:ovolo/features/voice_entry/parsing/parsed_field.dart';

void main() {
  ParsedCandidate<String> expectFound(String source, String categoryId) {
    final field = parseExpenseCategory(source);

    expect(field, isA<FoundField<String>>(), reason: source);

    final candidate = (field as FoundField<String>).candidate;

    expect(candidate.value, categoryId, reason: source);

    return candidate;
  }

  void expectMissing(String source) {
    expect(
      parseExpenseCategory(source),
      isA<MissingField<String>>(),
      reason: source,
    );
  }

  test('recognizes all four supported expense categories', () {
    for (final (source, category) in [
      ('Πλήρωσα 3 ευρώ για καφέ', 'coffee'),
      ('Πλήρωσα 20 ευρώ στο Lidl', 'supermarket'),
      ('Αγόρασα πίτσα για 12 ευρώ', 'food'),
      ('Έβαλα 40 ευρώ βενζίνη', 'transportation'),
    ]) {
      expectFound(source, category);
    }
  });

  test('handles Greek case accents and Unicode composition', () {
    for (final source in ['ΚΑΦΕΣ', 'Καφές', 'καφες', 'Καφε\u0301ς']) {
      expectFound(source, 'coffee');
    }

    expectFound('ΠΊΤΣΑ', 'food');
    expectFound('ΜΕΤΡΟ', 'transportation');
  });

  test('recognizes mixed Greek and Latin merchant names', () {
    expectFound('Καφές από Starbucks', 'coffee');
    expectFound('Πήγα στο Mikel', 'coffee');
    expectFound('Ψώνια στο LIDL', 'supermarket');
    expectFound('Πλήρωσα στον Σκλαβενίτη', 'supermarket');
    expectFound('Έδωσα 10 ευρώ στο Uber', 'transportation');
  });

  test('recognizes multiword and hyphenated expressions', () {
    for (final source in [
      'σούπερ μάρκετ',
      'σούπερ-μάρκετ',
      'σούπερ‐μάρκετ',
      'σούπερ‑μάρκετ',
      'σουπερμάρκετ',
      'super market',
      'super-market',
      'supermarket',
      'σούπερ \t\n μάρκετ',
    ]) {
      final candidate = expectFound(source, 'supermarket');
      expect(candidate.span.text, source);
    }
  });

  test('keeps the longest match at the same source position', () {
    final candidate = expectFound('Πήγα στο Mikel Coffee', 'coffee');

    expect(candidate.span.text, 'Mikel Coffee');
  });

  test('does not match substrings or skip punctuation', () {
    for (final source in [
      'καφετιέρα',
      'taximeter',
      'supermarketplace',
      'σούπερ, μάρκετ',
    ]) {
      expectMissing(source);
    }
  });

  test('unknown categories remain missing', () {
    for (final source in [
      '',
      ' \t\n',
      'Πλήρωσα 20 ευρώ',
      'Αγόρασα βιβλία',
      'Πήρα ρούχα',
      'Αγόρασα ψωμί και γάλα',
      'χωρίς κατηγορία',
      'uncategorized',
      '👍',
    ]) {
      expectMissing(source);
    }
  });

  test('deduplicates evidence for the same category', () {
    final candidate = expectFound('Καφές, εσπρέσο και φρέντο', 'coffee');

    expect(candidate.span.text, 'Καφές');
  });

  test('keeps conflicting categories in source order', () {
    final field = parseExpenseCategory('Πήρα καφέ από το σούπερ μάρκετ');

    expect(field, isA<AmbiguousField<String>>());

    final candidates = (field as AmbiguousField<String>).candidates;

    expect(
      [for (final candidate in candidates) candidate.value],
      ['coffee', 'supermarket'],
    );

    expect(
      [for (final candidate in candidates) candidate.span.text],
      ['καφέ', 'σούπερ μάρκετ'],
    );
  });

  test('preserves original text and UTF-16 offsets', () {
    const source = '👍  Καφε\u0301ς 3€';

    final candidate = expectFound(source, 'coffee');

    expect(candidate.span.start, 4);
    expect(candidate.span.end, 10);
    expect(candidate.span.text, 'Καφε\u0301ς');

    expect(
      source.substring(candidate.span.start, candidate.span.end),
      candidate.span.text,
    );
  });

  test('ambiguous candidates are immutable', () {
    final field = parseExpenseCategory(
      'Καφές και πίτσα και ταξί',
    ) as AmbiguousField<String>;

    expect(
      [for (final candidate in field.candidates) candidate.value],
      ['coffee', 'food', 'transportation'],
    );

    expect(() => field.candidates.clear(), throwsUnsupportedError);
  });

  test('produces deterministic results', () {
    for (var run = 0; run < 3; run++) {
      expectFound('Πλήρωσα 5 ευρώ για καφέ', 'coffee');

      final field = parseExpenseCategory(
        'Ταξί και πίτσα και ταξί',
      ) as AmbiguousField<String>;

      expect(
        [for (final candidate in field.candidates) candidate.value],
        ['transportation', 'food'],
      );
    }
  });
}
