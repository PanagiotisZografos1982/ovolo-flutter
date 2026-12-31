import 'package:flutter_test/flutter_test.dart';
import 'package:ovolo/features/voice_entry/parsing/greek_text.dart';

void main() {
  List<String> texts(String source) => [
    for (final token in tokenizeGreekText(source)) token.text,
  ];

  group('normalizeGreekText', () {
    for (final (description, input, expected) in [
      ('uppercase Greek', 'ΚΑΦΕΣ ΚΑΙ ΝΕΡΟ', 'καφεσ και νερο'),
      ('accented uppercase Greek', 'ΆΈΉΊΌΎΏ', 'αεηιουω'),
      ('lowercase Greek', 'νερο', 'νερο'),
      ('accented lowercase Greek', 'άέήίόύώ', 'αεηιουω'),
      ('final sigma', 'καφές φόρος', 'καφεσ φοροσ'),
      ('mixed Greek and Latin', 'Καφές από Starbucks', 'καφεσ απο starbucks'),
      ('Latin accents', 'Café Ñ', 'café ñ'),
      ('euro symbol', '3€ ή 3 €', '3€ η 3 €'),
      ('decimal comma and dot', '3,50 1.234,50 2.5', '3,50 1.234,50 2.5'),
      ('hyphens', 'Σούπερ-Μάρκετ Coca-Cola', 'σουπερ-μαρκετ coca-cola'),
      (
        'other punctuation',
        "«Goody's» & Σία; (5/6)!",
        "«goody's» & σια; (5/6)!",
      ),
      ('whitespace runs', ' \t καφές \n\r\n  νερό\u00a0\u0085', 'καφεσ νερο'),
      ('empty input', '', ''),
      ('whitespace-only input', ' \t\n\u00a0\u0085', ''),
      (
        'emoji and other scripts',
        'Καφές ☕️ 👨‍👩‍👧 漢字',
        'καφεσ ☕️ 👨‍👩‍👧 漢字',
      ),
    ]) {
      test('handles $description', () {
        expect(normalizeGreekText(input), expected);
      });
    }

    test('decomposed vowels match their precomposed forms', () {
      for (final (decomposed, precomposed, expected) in [
        ('α\u0301', 'ά', 'α'),
        ('ε\u0301', 'έ', 'ε'),
        ('η\u0301', 'ή', 'η'),
        ('ι\u0301', 'ί', 'ι'),
        ('ο\u0301', 'ό', 'ο'),
        ('υ\u0301', 'ύ', 'υ'),
        ('ω\u0301', 'ώ', 'ω'),
        ('Ω\u0301', 'Ώ', 'ω'),
        ('ι\u0308', 'ϊ', 'ϊ'),
        ('Υ\u0308', 'Ϋ', 'ϋ'),
        ('ι\u0308\u0301', 'ΐ', 'ϊ'),
        ('υ\u0344', 'ΰ', 'ϋ'),
        ('ϊ\u0301', 'ΐ', 'ϊ'),
        ('ί\u0308', 'ΐ', 'ϊ'),
      ]) {
        expect(normalizeGreekText(decomposed), expected);
        expect(normalizeGreekText(precomposed), expected);
      }
    });

    test('keeps combining marks that are not Greek accents', () {
      expect(normalizeGreekText('Cafe\u0301'), 'cafe\u0301');
      expect(normalizeGreekText('α\u0308\u0301'), 'α\u0308');
    });

    test('diaeresis keeps distinct words apart in either case', () {
      expect(normalizeGreekText('παϊδάκια'), 'παϊδακια');
      expect(normalizeGreekText('ΠΑΪΔΑΚΙΑ'), 'παϊδακια');
      expect(normalizeGreekText('παιδάκια'), 'παιδακια');
      expect(normalizeGreekText('Μαΐου'), 'μαϊου');
    });

    test('is idempotent', () {
      for (final input in [
        '',
        ' \t\n',
        '  ΚΑΦΈΣ \n από   Café  3,50€ ',
        'παϊδάκια ΐ ΰ Ϊ Ϋ',
        'ι\u0308\u0301 υ\u0344 α\u0308\u0301 ι\u0301\u0301',
        'ά\u0301 ί\u0308 ς\u0301',
        'İstanbul Straße',
        '☕️ 👨‍👩‍👧 漢字 ᾶ',
      ]) {
        final once = normalizeGreekText(input);
        expect(normalizeGreekText(once), once, reason: input);
      }
    });
  });

  group('tokenizeGreekText', () {
    for (final (description, input, expected) in [
      ('empty input', '', <String>[]),
      ('whitespace-only input', ' \t\n\u00a0\u0085', <String>[]),
      ('words', 'Καφές\t από\nΓρηγόρης', ['Καφές', 'από', 'Γρηγόρης']),
      ('attached euro symbols', '3,50€ €2.5', ['3,50', '€', '€', '2.5']),
      ('attached Greek currency', '5ευρώ', ['5', 'ευρώ']),
      ('grouped decimals', '1.234,50', ['1.234,50']),
      ('sentence punctuation', 'καφές, 3,50.', ['καφές', ',', '3,50', '.']),
      ('a leading sign', '-5', ['-', '5']),
      ('date separators', '5/6', ['5', '/', '6']),
      (
        'inner hyphens and apostrophes',
        "σούπερ-μάρκετ Coca-Cola Goody's απ’όλα",
        ['σούπερ-μάρκετ', 'Coca-Cola', "Goody's", 'απ’όλα'],
      ),
      ('separated hyphens', 'καφές - νερό-', ['καφές', '-', 'νερό', '-']),
      ('mixed scripts', 'ΑΒ Vassilopoulos', ['ΑΒ', 'Vassilopoulos']),
      ('emoji and other scripts', 'νερό👍 漢字', ['νερό', '👍', '漢字']),
      ('decomposed accents', 'καφε\u0301ς', ['καφε\u0301ς']),
    ]) {
      test('splits $description', () {
        expect(texts(input), expected);
      });
    }

    test('reports UTF-16 offsets into the untrimmed source', () {
      final tokens = tokenizeGreekText('  👍 Καφε\u0301ς  3€');
      expect(
        [for (final t in tokens) (t.text, t.normalized, t.start, t.end)],
        [
          ('👍', '👍', 2, 4),
          ('Καφε\u0301ς', 'καφεσ', 5, 11),
          ('3', '3', 13, 14),
          ('€', '€', 14, 15),
        ],
      );
    });

    test('spans reproduce the source and omit only whitespace', () {
      const source =
          ' «Goody\'s» & Σία:\t1.234,50€ 👨‍👩‍👧 ☕️\u00a0παϊδάκια-- ';
      var position = 0;
      for (final token in tokenizeGreekText(source)) {
        expect(source.substring(token.start, token.end), token.text);
        expect(source.substring(position, token.start).trim(), isEmpty);
        expect(token.normalized, normalizeGreekText(token.text));
        expect(token.end, greaterThan(token.start));
        position = token.end;
      }
      expect(source.substring(position).trim(), isEmpty);
    });

    test('offsets recover an original multiword phrase', () {
      const source = 'καφές από  Mikel  Coffee 3€';
      final tokens = tokenizeGreekText(source);
      expect(source.substring(tokens[2].start, tokens[3].end), 'Mikel  Coffee');
    });

    test('returns an unmodifiable list', () {
      expect(() => tokenizeGreekText('καφές').clear(), throwsUnsupportedError);
    });
  });
}
