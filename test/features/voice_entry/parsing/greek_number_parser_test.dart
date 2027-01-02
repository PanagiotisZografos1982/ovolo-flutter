import 'package:flutter_test/flutter_test.dart';
import 'package:ovolo/features/voice_entry/parsing/greek_number_parser.dart';
import 'package:ovolo/features/voice_entry/parsing/greek_text.dart';

void main() {
  GreekNumberResult parse(String source, [int position = 0]) =>
      parseGreekNumber(tokenizeGreekText(source), position);

  /// Expects all of [source] to be one valid number.
  void expectNumber(String source, int whole, {bool hasHalf = false}) {
    final result = parse(source);
    expect(result, isA<GreekNumber>(), reason: source);
    final number = result as GreekNumber;
    expect((number.whole, number.hasHalf), (whole, hasHalf), reason: source);
    expect(number.endToken, tokenizeGreekText(source).length, reason: source);
  }

  /// Expects all of [source] to be one unsupported expression.
  void expectUnsupported(String source) {
    final result = parse(source);
    expect(result, isA<UnsupportedGreekNumber>(), reason: source);
    expect(
      (result as UnsupportedGreekNumber).endToken,
      tokenizeGreekText(source).length,
      reason: source,
    );
  }

  /// Scans as documented, returning source text and value, or null value.
  List<(String, num?)> scan(String source) {
    final tokens = tokenizeGreekText(source);
    final found = <(String, num?)>[];
    var position = 0;
    while (position < tokens.length) {
      final result = parseGreekNumber(tokens, position);
      switch (result) {
        case NoGreekNumber():
          position++;
        case GreekNumberSpan(:final start, :final end, :final endToken):
          expect(endToken, greaterThan(position));
          position = endToken;
          found.add((
            source.substring(start, end),
            result is GreekNumber
                ? result.whole + (result.hasHalf ? 0.5 : 0)
                : null,
          ));
      }
    }
    return found;
  }

  group('single words', () {
    for (final (group, words) in [
      (
        'zero and units',
        {
          'μηδέν': 0,
          'ένα': 1,
          'δύο': 2,
          'τρία': 3,
          'τέσσερα': 4,
          'πέντε': 5,
          'έξι': 6,
          'επτά': 7,
          'οκτώ': 8,
          'εννέα': 9,
        },
      ),
      (
        'ten to nineteen',
        {
          'δέκα': 10,
          'έντεκα': 11,
          'δώδεκα': 12,
          'δεκατρία': 13,
          'δεκατέσσερα': 14,
          'δεκαπέντε': 15,
          'δεκαέξι': 16,
          'δεκαεπτά': 17,
          'δεκαοκτώ': 18,
          'δεκαεννέα': 19,
        },
      ),
      (
        'tens',
        {
          'είκοσι': 20,
          'τριάντα': 30,
          'σαράντα': 40,
          'πενήντα': 50,
          'εξήντα': 60,
          'εβδομήντα': 70,
          'ογδόντα': 80,
          'ενενήντα': 90,
        },
      ),
      (
        'hundreds and one thousand',
        {
          'εκατό': 100,
          'διακόσια': 200,
          'τριακόσια': 300,
          'τετρακόσια': 400,
          'πεντακόσια': 500,
          'εξακόσια': 600,
          'επτακόσια': 700,
          'οκτακόσια': 800,
          'εννιακόσια': 900,
          'χίλια': 1000,
        },
      ),
      (
        'unit variants',
        {
          'ένας': 1,
          'έναν': 1,
          'ενός': 1,
          'μία': 1,
          'μια': 1,
          'μιας': 1,
          'δυο': 2,
          'τρεις': 3,
          'τριών': 3,
          'τέσσερις': 4,
          'τέσσερεις': 4,
          'τεσσάρων': 4,
          'εφτά': 7,
          'οχτώ': 8,
          'εννιά': 9,
        },
      ),
      (
        'teen variants',
        {
          'ένδεκα': 11,
          'δεκατρείς': 13,
          'δεκατριών': 13,
          'δεκατέσσερις': 14,
          'δεκατεσσάρων': 14,
          'δεκάξι': 16,
          'δεκαεφτά': 17,
          'δεκαοχτώ': 18,
          'δεκαεννιά': 19,
        },
      ),
      (
        'hundred and thousand variants',
        {
          'εκατόν': 100,
          'διακόσιοι': 200,
          'διακόσιες': 200,
          'διακόσιους': 200,
          'διακοσίων': 200,
          'τρακόσια': 300,
          'εφτακόσιες': 700,
          'οχτακόσιοι': 800,
          'εννεακόσια': 900,
          'χίλιοι': 1000,
          'χίλιες': 1000,
          'χίλιους': 1000,
          'χιλίων': 1000,
        },
      ),
      (
        'tens and units joined in one word',
        {'εικοσιένα': 21, 'εικοσιπέντε': 25, 'ενενηνταεννιά': 99},
      ),
    ]) {
      test('recognizes $group', () {
        words.forEach(expectNumber);
      });
    }

    test('ignores case, accents and Unicode composition', () {
      for (final source in ['ΠΕΝΤΕ', 'Πέντε', 'πεντε', 'πε\u0301ντε']) {
        expectNumber(source, 5);
      }
    });
  });

  test('recognizes compound numbers', () {
    for (final (source, value) in [
      ('είκοσι πέντε', 25),
      ('είκοσι μία', 21),
      ('εκατόν δέκα', 110),
      ('εκατό πέντε', 105),
      ('εκατόν εικοσιπέντε', 125),
      ('διακόσια σαράντα πέντε', 245),
      ('τριακόσια δεκαέξι', 316),
      ('χίλια ένα', 1001),
      ('χίλια εννιακόσια ογδόντα τέσσερα', 1984),
      ('μία χιλιάδα', 1000),
      ('μιας χιλιάδας', 1000),
      ('δύο χιλιάδες', 2000),
      ('δύο χιλιάδες τριακόσια', 2300),
      ('δώδεκα χιλιάδες πέντε', 12005),
      ('είκοσι μία χιλιάδες', 21000),
      ('εκατό χιλιάδες', 100000),
      ('είκοσι \t\n πέντε', 25),
    ]) {
      expectNumber(source, value);
    }
  });

  test('recognizes half-numbers exactly', () {
    for (final (sources, whole) in [
      (['ενάμισι', 'ενάμιση', 'ενάμισης', 'ενάμισυ', 'μιάμιση'], 1),
      (['δυόμισι', 'δυόμισυ', 'δυόμιση'], 2),
      (['τρεισήμισι', 'τρεισήμισυ'], 3),
      (['τεσσερισήμισι', 'τεσσεράμισι'], 4),
      (['πεντέμισι'], 5),
      (['εξίμισι'], 6),
      (['εφτάμισι', 'επτάμισι'], 7),
      (['οκτώμισι', 'οχτώμισι'], 8),
      (['εννιάμισι'], 9),
      (['δεκάμισι'], 10),
      (['εντεκάμισι'], 11),
      (['δωδεκάμισι'], 12),
    ]) {
      for (final source in sources) {
        expectNumber(source, whole, hasHalf: true);
      }
    }
  });

  test('recognizes plain digits', () {
    for (final (source, value) in [
      ('0', 0),
      ('7', 7),
      ('25', 25),
      ('007', 7),
      ('999999', 999999),
    ]) {
      expectNumber(source, value);
    }
  });

  test('accepts the largest word number and rejects larger values', () {
    expectNumber(
      'εννιακόσιες ενενήντα εννέα χιλιάδες εννιακόσια ενενήντα εννέα',
      999999,
    );
    for (final source in [
      '1000000',
      '99999999999999999999999999',
      'χίλιες χιλιάδες',
      'ένα εκατομμύριο',
      'δύο εκατομμύρια',
      '2 εκατομμύρια',
      'τρία δισεκατομμύρια',
    ]) {
      expectUnsupported(source);
    }
  });

  test('reports malformed sequences whole, without adding them up', () {
    for (final source in [
      'είκοσι τριάντα',
      'πέντε έξι',
      'εκατό διακόσια',
      'πέντε είκοσι',
      'δέκα πέντε',
      'είκοσι δέκα',
      'εικοσιπέντε έξι',
      'είκοσι μηδέν',
      'μηδέν πέντε',
      'τρία πενήντα',
      'χιλιάδες',
      'πέντε χιλιάδα',
      'μία χιλιάδες',
      'δύο χίλια',
      'χίλια χίλια',
      'δύο χιλιάδες τρεις χιλιάδες',
      'δυόμισι χιλιάδες',
      'είκοσι δυόμισι',
    ]) {
      expectUnsupported(source);
    }
  });

  test('reports unsupported numeric notation', () {
    for (final source in [
      '3,50',
      '3.50',
      '1.234',
      '1.234,50',
      '-5',
      '+5',
      '\u22125',
      ',50',
      '.5',
      '-3,50',
      '1 000',
      '5 6',
      '5 ½',
      '5 χιλιάδες',
      'είκοσι 5',
      '٣',
    ]) {
      expectUnsupported(source);
    }
  });

  test('a detached sign or closing punctuation is not part of a number', () {
    expect(scan('καφές - 5'), [('5', 5)]);
    expect(scan('Πήρα 5, μετά 6.'), [('5', 5), ('6', 6)]);
    expect(parse('-'), isA<NoGreekNumber>());
    expect(parse(', καφές'), isA<NoGreekNumber>());
  });

  test('finds separate numbers within one sentence', () {
    for (final (source, expected) in [
      ('δύο καφέδες πέντε ευρώ', [('δύο', 2), ('πέντε', 5)]),
      ('είκοσι, πέντε', [('είκοσι', 20), ('πέντε', 5)]),
      ('είκοσι και πέντε', [('είκοσι', 20), ('πέντε', 5)]),
      ('τρία ευρώ και πενήντα λεπτά', [('τρία', 3), ('πενήντα', 50)]),
      ('δυόμισι ευρώ ή 3€', [('δυόμισι', 2.5), ('3', 3)]),
      ('πέντε έξι ευρώ και δέκα', [('πέντε έξι', null), ('δέκα', 10)]),
      ('2 νερά 3,50 €', [('2', 2), ('3,50', null)]),
      ('5-6', [('5', 5), ('-6', null)]),
    ]) {
      expect(scan(source), expected, reason: source);
    }
  });

  test('stops before currency, words and punctuation', () {
    for (final source in [
      'είκοσι πέντε ευρώ',
      'είκοσι πέντε€',
      'είκοσι πέντε λεπτά',
      'είκοσι πέντε καφέδες',
      'είκοσι πέντε Coffee',
      'είκοσι πέντε.',
      'είκοσι πέντε και',
      'είκοσι πέντε 👍',
    ]) {
      final number = parse(source) as GreekNumber;
      expect(
        (number.whole, number.startToken, number.endToken),
        (25, 0, 2),
        reason: source,
      );
    }
    expect((parse('5ευρώ') as GreekNumber).endToken, 1);
  });

  test('reports token ranges and offsets in the original source', () {
    const source = ' 👍 Πλήρωσα  Εκατο\u0301ν \t δέκα€';
    final tokens = tokenizeGreekText(source);
    final number = parseGreekNumber(tokens, 2) as GreekNumber;
    expect(number.whole, 110);
    expect((number.startToken, number.endToken), (2, 4));
    expect((number.start, number.end), (13, 27));
    expect(source.substring(number.start, number.end), 'Εκατο\u0301ν \t δέκα');

    final unsupported =
        parse('καφές πέντε έξι ευρώ', 1) as UnsupportedGreekNumber;
    expect((unsupported.startToken, unsupported.endToken), (1, 3));
    expect((unsupported.start, unsupported.end), (6, 15));
  });

  test('reads only from the requested position', () {
    expect((parse('είκοσι πέντε', 1) as GreekNumber).whole, 5);
    expect(parse('καφές πέντε'), isA<NoGreekNumber>());
  });

  test('returns no number for nonnumeric tokens and invalid positions', () {
    for (final source in [
      'καφές',
      'ευρώ',
      '€',
      'και',
      'μισό',
      'εκατοστά',
      'δεκάρικο',
      'πεντε-έξι',
      'Coffee',
      '👍',
    ]) {
      expect(parse(source), isA<NoGreekNumber>(), reason: source);
    }
    expect(parseGreekNumber(const [], 0), isA<NoGreekNumber>());
    for (final position in [-1, 1, 99]) {
      expect(parse('πέντε', position), isA<NoGreekNumber>());
    }
  });

  test('articles are number candidates', () {
    expect(scan('ένα καφέ και μια τυρόπιτα'), [('ένα', 1), ('μια', 1)]);
  });

  test('is repeatable and leaves the tokens unchanged', () {
    const source = 'καφές είκοσι πέντε ευρώ';
    final tokens = tokenizeGreekText(source).toList();
    final before = List.of(tokens);
    for (var run = 0; run < 2; run++) {
      final number = parseGreekNumber(tokens, 1) as GreekNumber;
      expect((number.whole, number.hasHalf), (25, false));
      expect((number.startToken, number.endToken), (1, 3));
    }
    expect(tokens, orderedEquals(before));
  });
}
