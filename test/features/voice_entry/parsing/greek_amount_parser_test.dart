import 'package:flutter_test/flutter_test.dart';
import 'package:ovolo/features/voice_entry/parsing/greek_amount_parser.dart';
import 'package:ovolo/features/voice_entry/parsing/parsed_field.dart';

void main() {
  List<(int, String)> values(List<ParsedCandidate<int>> candidates) => [
    for (final candidate in candidates) (candidate.value, candidate.span.text),
  ];

  void expectFound(String source, int cents, [String? text]) {
    final field = parseGreekAmount(source);
    expect(field, isA<FoundField<int>>(), reason: source);
    final candidate = (field as FoundField<int>).candidate;
    expect(
      (candidate.value, candidate.span.text),
      (cents, text ?? source),
      reason: source,
    );
  }

  void expectMissing(String source) {
    expect(parseGreekAmount(source), isA<MissingField<int>>(), reason: source);
  }

  void expectAmbiguous(String source, List<(int, String)> candidates) {
    final field = parseGreekAmount(source);
    expect(field, isA<AmbiguousField<int>>(), reason: source);
    expect(
      values((field as AmbiguousField<int>).candidates),
      candidates,
      reason: source,
    );
  }

  void expectInvalid(
    String source, [
    List<String>? spans,
    List<(int, String)> candidates = const [],
  ]) {
    final field = parseGreekAmount(source);
    expect(field, isA<InvalidField<int>>(), reason: source);
    final invalid = field as InvalidField<int>;
    expect(
      [for (final span in invalid.invalidSpans) span.text],
      spans ?? [source],
      reason: source,
    );
    expect(values(invalid.candidates), candidates, reason: source);
  }

  test('reads integer amounts with the currency on either side', () {
    for (final source in ['5 ευρώ', '5ευρώ', '5€', '5 €', '€5', '€ 5']) {
      expectFound(source, 500);
    }
    expectFound('ΠΕΝΤΕ ΕΥΡΩ', 500);
    expectFound('πέντε ευρω\u0301', 500);
  });

  test('reads one or two decimals exactly', () {
    for (final (source, cents) in [
      ('3,50 €', 350),
      ('3.50 ευρώ', 350),
      ('€3.50', 350),
      ('3,5 ευρώ', 350),
      ('3,05€', 305),
      ('0,01 €', 1),
      ('0,29 €', 29),
      ('1,10 €', 110),
      ('19,99 €', 1999),
    ]) {
      expectFound(source, cents);
    }
  });

  test('reads Greek number words', () {
    for (final (source, cents) in [
      ('ένα ευρώ', 100),
      ('είκοσι πέντε ευρώ', 2500),
      ('χίλια διακόσια ευρώ', 120000),
      ('δύο χιλιάδες τριακόσια ευρώ', 230000),
    ]) {
      expectFound(source, cents);
    }
  });

  test('combines euros and cents', () {
    for (final (source, cents) in [
      ('δώδεκα ευρώ και πενήντα λεπτά', 1250),
      ('δώδεκα ευρώ πενήντα λεπτά', 1250),
      ('12 ευρώ και 5 λεπτά', 1205),
      ('12€ και ενενήντα εννέα λεπτά', 1299),
      ('€12 και 50 λεπτά', 1250),
      ('2 ευρώ και 50 σεντ', 250),
      ('ένα ευρώ και ένα λεπτό', 101),
      ('0 ευρώ και 50 λεπτά', 50),
    ]) {
      expectFound(source, cents);
    }
  });

  test('reads half-number expressions once', () {
    for (final (source, cents) in [
      ('οκτώμισι ευρώ', 850),
      ('δυόμισι €', 250),
      ('μισό ευρώ', 50),
      ('πέντε και μισό ευρώ', 550),
      ('πέντε ευρώ και μισό', 550),
      ('5€ και μισό', 550),
    ]) {
      expectFound(source, cents);
    }
    expectFound('πέντε ευρώ και μισό για καφέ', 550, 'πέντε ευρώ και μισό');
    expectFound('δύο καφέδες και μισό ευρώ', 50, 'μισό ευρώ');
  });

  test('rejects incompatible fractions', () {
    for (final source in [
      'οκτώμισι ευρώ και μισό',
      'οκτώμισι και μισό ευρώ',
      'οκτώμισι ευρώ και πενήντα λεπτά',
      'μισό ευρώ και είκοσι λεπτά',
      'πέντε και μισό ευρώ και μισό',
      'πέντε και μισό ευρώ και είκοσι λεπτά',
      'πέντε ευρώ και μισό και είκοσι λεπτά',
      'πέντε ευρώ και είκοσι λεπτά και μισό',
      'πέντε ευρώ και είκοσι λεπτά και δέκα λεπτά',
      '3,50 ευρώ και μισό',
      '3,50 και μισό ευρώ',
      '3,50 ευρώ και 20 λεπτά',
      'πέντε μισό ευρώ',
      'πέντε ευρώ και δυόμισι λεπτά',
      'πέντε ευρώ και εκατό λεπτά',
      'πέντε ευρώ και 3,5 λεπτά',
    ]) {
      expectInvalid(source);
    }
  });

  test('reads standalone cents directly after a payment word', () {
    for (final (source, cents, text) in [
      ('πλήρωσα πενήντα λεπτά', 50, 'πενήντα λεπτά'),
      ('Πλήρωσα μόνο 50 λεπτά.', 50, '50 λεπτά'),
      ('το νερό κόστισε 99 λεπτά', 99, '99 λεπτά'),
      ('νερό 50 σεντ', 50, '50 σεντ'),
    ]) {
      expectFound(source, cents, text);
    }
    expectInvalid('πλήρωσα εκατό λεπτά', ['εκατό λεπτά']);
    expectInvalid('πλήρωσα μηδέν λεπτά', ['μηδέν λεπτά']);
    expectInvalid('πλήρωσα 20 με 50 λεπτά', ['20 με 50 λεπτά']);
  });

  test('does not read time expressions as money', () {
    for (final source in [
      'πριν πέντε λεπτά',
      'πριν από πέντε λεπτά',
      'περίμενα δέκα λεπτά',
      'περίμενα περίπου δέκα λεπτά',
      'περίμενα 5 με 10 λεπτά',
      'περίμενα εκατόν είκοσι λεπτά',
      'σε είκοσι λεπτά',
      'πλήρωσα σε είκοσι λεπτά',
      'μία ώρα και είκοσι λεπτά',
      'δέκα λεπτά αργότερα',
      'σε λίγα λεπτά',
    ]) {
      expectMissing(source);
    }
    expectFound('πριν πέντε λεπτά πλήρωσα 3 ευρώ', 300, '3 ευρώ');
    expectFound('περπάτησα 20 λεπτά και πλήρωσα 3 ευρώ', 300, '3 ευρώ');
  });

  test('does not add minutes to a euro amount', () {
    for (final time in [
      'δέκα λεπτά με τα πόδια',
      'δέκα λεπτά περπάτημα',
      'δέκα λεπτά δρόμος',
      'δέκα λεπτά αργότερα',
    ]) {
      expectAmbiguous('5 ευρώ και $time', [(500, '5 ευρώ')]);
      expectAmbiguous('5 ευρώ $time', [(500, '5 ευρώ')]);
    }
    expectFound('πλήρωσα 5 ευρώ και 10 λεπτά', 510, '5 ευρώ και 10 λεπτά');
    expectFound('5 ευρώ και 10 λεπτά με κάρτα', 510, '5 ευρώ και 10 λεπτά');
  });

  test('reports unclear standalone cents as ambiguous', () {
    expectAmbiguous('καφές πενήντα λεπτά', [(50, 'πενήντα λεπτά')]);
    expectAmbiguous('πλήρωσα 50 λεπτά μετά', [(50, '50 λεπτά')]);
    expectAmbiguous('διάβασα 20 λεπτά και πλήρωσα 3 ευρώ', [
      (20, '20 λεπτά'),
      (300, '3 ευρώ'),
    ]);
  });

  test('ignores quantities and dates beside an amount', () {
    for (final (source, cents, text) in [
      ('δύο καφέδες για πέντε ευρώ', 500, 'πέντε ευρώ'),
      ('στις 15 Μαρτίου πλήρωσα 20 ευρώ', 2000, '20 ευρώ'),
      ('πλήρωσα 20 ευρώ στις 15 Μαρτίου', 2000, '20 ευρώ'),
      ('2 νερά 3,50 €', 350, '3,50 €'),
      ('πέντε ευρώ δύο καφέδες', 500, 'πέντε ευρώ'),
      ('πέντε ευρώ και δύο καφέδες', 500, 'πέντε ευρώ'),
      ('πέντε ευρώ μισό κιλό φέτα', 500, 'πέντε ευρώ'),
      ('πέντε ευρώ με δύο καφέδες', 500, 'πέντε ευρώ'),
      ('πέντε ευρώ, 12 αυγά', 500, 'πέντε ευρώ'),
      ('πέντε ευρώ με κάρτα', 500, 'πέντε ευρώ'),
      ('ένα καφέ και 5 ευρώ', 500, '5 ευρώ'),
      ('Πήρα 2 καφέδες (5€).', 500, '5€'),
    ]) {
      expectFound(source, cents, text);
    }
  });

  test('asks about negated payments', () {
    for (final source in [
      'δεν πλήρωσα 5 ευρώ',
      'Δε πλήρωσα 5 ευρώ',
      'δεν έδωσα 5 ευρώ',
      'δεν πλήρωσα τον καφέ και το νερό 5 ευρώ',
      'δεν πλήρωσα, ευτυχώς, 5 ευρώ',
      '5 ευρώ δεν πλήρωσα',
      'όχι 5 ευρώ',
      'χωρίς να πληρώσω 5 ευρώ',
    ]) {
      expectAmbiguous(source, [(500, '5 ευρώ')]);
    }
    expectAmbiguous('δεν πλήρωσα 50 λεπτά', [(50, '50 λεπτά')]);
  });

  test('asks about refunds and incoming money', () {
    for (final source in [
      'μου επέστρεψαν 5 ευρώ',
      'μου έδωσαν 5 ευρώ',
      'η μαμά μου έδωσε 5 ευρώ',
      'πήρα πίσω 5 ευρώ',
      'πήρα πίσω μόνο 5 ευρώ',
      'πήρα 5 ευρώ πίσω',
      '5 ευρώ μου επέστρεψαν',
      'πήρα ρέστα 5 ευρώ',
    ]) {
      expectAmbiguous(source, [(500, '5 ευρώ')]);
    }
  });

  test('asks about unit prices', () {
    for (final source in [
      '5 ευρώ το κιλό',
      '5 ευρώ κιλό',
      '5 ευρώ/κιλό',
      '5 ευρώ ανά τεμάχιο',
      '5 ευρώ ο ένας',
      '5 ευρώ το ένα',
      '5 ευρώ το καθένα',
      '5 ευρώ κάθε καφές',
      'το κιλό 5 ευρώ',
      'κάθε καφές 5 ευρώ',
      'ντομάτες προς 5 ευρώ',
    ]) {
      expectAmbiguous(source, [(500, '5 ευρώ')]);
    }
  });

  test('context words elsewhere do not hide a clear payment', () {
    for (final source in [
      'δεν είχε ουρά και πλήρωσα 5 ευρώ',
      'Δεν είχε ουρά. Καφές 5 ευρώ',
      'δεν είχε ουρά, πήρα καφέ 5 ευρώ',
      'δεν είχα ψιλά αλλά πλήρωσα 5 ευρώ',
      'πλήρωσα 5 ευρώ και δεν πήρα απόδειξη',
      'καφές χωρίς ζάχαρη 5 ευρώ',
      'έδωσα 5 ευρώ για ένα κιλό ντομάτες',
      'ένα κιλό ντομάτες 5 ευρώ',
      'πλήρωσα 5 ευρώ το πρωί',
      '5 ευρώ ένα καφέ',
      'χθες περίμενα 10 λεπτά για 2 καφέδες 5 ευρώ',
    ]) {
      expectFound(source, 500, '5 ευρώ');
    }
  });

  test('context never makes an invalid amount readable', () {
    expectInvalid('δεν πλήρωσα -5 ευρώ', ['-5 ευρώ']);
    expectInvalid('μου επέστρεψαν 1.500 ευρώ', ['1.500 ευρώ']);
    expectInvalid('3-5 ευρώ το κιλό', ['3-5 ευρώ']);
    // Without its accent, ή (or) cannot be told apart from the article η.
    expectInvalid('5 ευρώ η μία');
  });

  test('reads explicit Latin euro markers', () {
    for (final source in ['5 euro', '5 Euros', '5 EUR', '5EUR', 'πέντε euro']) {
      expectFound(source, 500);
    }
    expectFound('3,50 EUR', 350);
    expectFound('5 euro 5 cents', 505);
    expectFound('5 euro και 50 cent', 550);
    expectInvalid('-5 EUR');
    expectInvalid('1.500 EUR');
    expectInvalid('EUR 5');
    expectMissing('πήγα στο Euro Market');
  });

  test('rejects number suffixes before a currency', () {
    for (final source in [
      '5k ευρώ',
      '5 k ευρώ',
      '5k€',
      '5K EUR',
      '5χιλ. ευρώ',
      '5 χιλ ευρώ',
      '€5 χιλ',
    ]) {
      expectInvalid(source);
    }
  });

  test('a suffix is not skipped to read a later number', () {
    expectInvalid('5 k € 2 καφέδες', ['5 k €']);
    expectFound('ταινία 3D €5', 500, '€5');
  });

  test('reports other currencies as invalid beside euro candidates', () {
    for (final (source, invalid) in [
      ('5 ευρώ και 6 δολάρια', '6 δολάρια'),
      ('5 ευρώ και 12 δολάρια', '12 δολάρια'),
      ('5 ευρώ και \$6', '\$6'),
      ('5 ευρώ και 6\$', '6\$'),
      ('5 ευρώ και 2 λίρες', '2 λίρες'),
      ('5 ευρώ ή £6', '£6'),
      ('5 ευρώ, 6 USD', '6 USD'),
      ('5 ευρώ και -\$6', '-\$6'),
    ]) {
      expectInvalid(source, [invalid], [(500, '5 ευρώ')]);
    }
    expectInvalid('6 δολάρια και 5 ευρώ', ['6 δολάρια'], [(500, '5 ευρώ')]);
    expectInvalid('έξι δολάρια');
    expectInvalid('3-5 δολάρια');
    expectInvalid('\$5€', ['\$5', '€']);
    expectInvalid('€15 δολάρια', ['δολάρια'], [(1500, '€15')]);
    expectMissing('η λίρα ανέβηκε');
  });

  test('keeps multiple amounts as separate candidates', () {
    for (final (source, candidates) in [
      ('καφές 3€ και νερό 1€', [(300, '3€'), (100, '1€')]),
      (
        'δύο ευρώ το ένα, συνολικά οκτώ ευρώ',
        [(200, 'δύο ευρώ'), (800, 'οκτώ ευρώ')],
      ),
      ('πέντε ευρώ ή έξι ευρώ', [(500, 'πέντε ευρώ'), (600, 'έξι ευρώ')]),
      ('3 ευρώ έως 5 ευρώ', [(300, '3 ευρώ'), (500, '5 ευρώ')]),
      ('τρία ευρώ και μισό ευρώ', [(300, 'τρία ευρώ'), (50, 'μισό ευρώ')]),
      ('3€ και 3€', [(300, '3€'), (300, '3€')]),
      ('€3 €5', [(300, '€3'), (500, '€5')]),
      ('3€5€', [(300, '3€'), (500, '5€')]),
      ('3 ευρώ, 50 λεπτά', [(300, '3 ευρώ'), (50, '50 λεπτά')]),
    ]) {
      expectAmbiguous(source, candidates);
    }
  });

  test('reports a missing amount without currency evidence', () {
    for (final source in [
      '',
      ' \t\n',
      'καφές',
      'καφές 3,50',
      'δύο καφέδες',
      '-5',
      'πλήρωσα σε ευρώ',
      'λεπτά',
      '👍',
    ]) {
      expectMissing(source);
    }
  });

  test('rejects zero and negative amounts', () {
    for (final source in [
      '-5 ευρώ',
      '- 5 ευρώ',
      '-πέντε ευρώ',
      'μείον πέντε ευρώ',
      '\u22125€',
      '\u2013 5€',
      '-€5',
      '€-5',
      '-3,50 €',
      '+5 ευρώ',
      'μηδέν ευρώ',
      '0€',
      '0,00 €',
      '0 ευρώ και 0 λεπτά',
    ]) {
      expectInvalid(source);
    }
    expectInvalid('καφές μείον πέντε ευρώ', ['μείον πέντε ευρώ']);
  });

  test('rejects digit grouping and extra decimals', () {
    for (final source in [
      '1.500 ευρώ',
      '1,500 ευρώ',
      '1.234,50 ευρώ',
      '1 000 ευρώ',
      "1'500 ευρώ",
      '3,999 ευρώ',
      '€3.999',
      '3,500 €',
    ]) {
      expectInvalid(source);
    }
  });

  test('rejects ranges and calculations as a whole', () {
    for (final source in [
      '3-5 ευρώ',
      '3 - 5 ευρώ',
      '3\u20135€',
      '3 έως 5 ευρώ',
      '3 έως και 5 ευρώ',
      'τρία με πέντε ευρώ',
      '3 ή 5 ευρώ',
      'είκοσι και πέντε ευρώ',
      '3 ευρώ έως 5',
      '3 ευρώ ή 5',
      '3 ευρώ με 5',
      '3 ευρώ, 50',
      '€3-5',
      '€3 - 5',
      '2x5 ευρώ',
      '2 x 5 ευρώ',
      '5 ευρώ επί 2',
      '1/2 ευρώ',
      '5:30 ευρώ',
      '3, 5 ευρώ',
      'πέντε-έξι ευρώ',
    ]) {
      expectInvalid(source);
    }
  });

  test('does not read part of a malformed expression', () {
    for (final source in [
      '1e3 ευρώ',
      '€1e3',
      '€5k',
      'πέντε έξι ευρώ',
      'είκοσι τριάντα ευρώ',
      'τρία πενήντα ευρώ',
      'δυόμισι χιλιάδες ευρώ',
      '5½ ευρώ',
      'πέντε ευρώ πενήντα',
      'πέντε ευρώ και πενήντα',
      '5€50',
      '5-ευρώ',
      'πέντε-ευρώ',
      '€',
    ]) {
      expectInvalid(source);
    }
    expectInvalid('πέντε ευρώ και μισό κιλό', ['πέντε ευρώ και μισό']);
    // A second currency after a complete amount.
    expectInvalid('€5€', ['€'], [(500, '€5')]);
    expectInvalid('5€ ευρώ', ['ευρώ'], [(500, '5€')]);
    expectInvalid('€5 λεπτά', ['λεπτά'], [(500, '€5')]);
  });

  test('rejects malformed signed cents after euros', () {
    expectInvalid('5 ευρώ και -3 λεπτά');
    expectInvalid('5 ευρώ -3 λεπτά');
    for (final cents in ['- 3 λεπτά', 'μείον 3 λεπτά']) {
      expectInvalid('5 ευρώ και $cents', [cents], [(500, '5 ευρώ')]);
    }
  });

  test('a joined half replaces the number it was joined with', () {
    // The symbol reads the number after it, the word the number before it.
    expectFound('€πέντε και μισό', 550);
    expectFound('πέντε και μισό €', 550);
    expectAmbiguous('€5 και μισό και 5 και μισό €', [
      (550, '€5 και μισό'),
      (550, '5 και μισό €'),
    ]);
    for (final source in [
      '€πέντε και μισό και μισό',
      'πέντε και μισό και μισό ευρώ',
      'πέντε ευρώ και μισό και μισό',
      'πέντε μισό και μισό ευρώ',
      'μισό και μισό ευρώ',
      'μισό μισό ευρώ',
      'μισό ευρώ και μισό',
      '€3,50 και μισό',
    ]) {
      expectInvalid(source);
    }
  });

  test('checks the range boundaries', () {
    expectFound('999999 ευρώ', 99999900);
    expectFound('999999,99 €', 99999999);
    expectFound('999999 ευρώ και 99 λεπτά', 99999999);
    expectFound('πλήρωσα 1 λεπτό', 1, '1 λεπτό');
    for (final source in [
      '1000000 ευρώ',
      '1000000,00 €',
      '99999999999999999999999,50 €',
      'ένα εκατομμύριο ευρώ',
    ]) {
      expectInvalid(source);
    }
  });

  test('an invalid expression is reported beside a valid one', () {
    expectInvalid(
      'καφές 1.500 ευρώ και νερό 1€',
      ['1.500 ευρώ'],
      [(100, '1€')],
    );
    expectInvalid('νερό 1€, ψωμί -2€', ['-2€'], [(100, '1€')]);
    expectInvalid(
      '3-5 ευρώ ή μηδέν ευρώ ή 2 ευρώ',
      ['3-5 ευρώ', 'μηδέν ευρώ'],
      [(200, '2 ευρώ')],
    );
  });

  test('reports original UTF-16 offsets', () {
    const source = ' 👍 Πλήρωσα  Δω\u0301δεκα  ευρώ\tκαι 50 λεπτά!';
    final span = (parseGreekAmount(source) as FoundField<int>).candidate.span;
    expect((span.start, span.end), (13, 39));
    expect(span.text, 'Δω\u0301δεκα  ευρώ\tκαι 50 λεπτά');
    expect(source.substring(span.start, span.end), span.text);

    const mixed = '👍 μου επέστρεψαν 5€, και \$6';
    final invalid = parseGreekAmount(mixed) as InvalidField<int>;
    final (refund, dollars) = (
      invalid.candidates.single.span,
      invalid.invalidSpans.single,
    );
    expect((refund.start, refund.end, refund.text), (18, 20, '5€'));
    expect((dollars.start, dollars.end, dollars.text), (26, 28, '\$6'));

    final field = parseGreekAmount('3€ και 3€') as AmbiguousField<int>;
    expect(
      [for (final c in field.candidates) (c.span.start, c.span.end)],
      [(0, 2), (7, 9)],
    );
  });

  test('returns unmodifiable lists', () {
    final ambiguous = parseGreekAmount('3€ ή 5€') as AmbiguousField<int>;
    final invalid = parseGreekAmount('0€ ή 5€') as InvalidField<int>;
    expect(() => ambiguous.candidates.clear(), throwsUnsupportedError);
    expect(() => invalid.candidates.clear(), throwsUnsupportedError);
    expect(() => invalid.invalidSpans.clear(), throwsUnsupportedError);
  });

  test('is repeatable', () {
    for (var run = 0; run < 2; run++) {
      expectFound('καφές 3,50€', 350, '3,50€');
      expectAmbiguous('3€ ή 5€', [(300, '3€'), (500, '5€')]);
      expectInvalid('-5 ευρώ');
    }
  });
}
