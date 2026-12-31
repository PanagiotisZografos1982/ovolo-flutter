import 'package:flutter_test/flutter_test.dart';
import 'package:ovolo/features/receipt_scan/parsing/receipt_text.dart';

void main() {
  group('cleanReceiptText', () {
    const cases = {
      'uppercases and removes accents': ('Σύνολο ευρώ', 'ΣΥΝΟΛΟ ΕΥΡΩ'),
      'removes accents from capitals': ('ΆΈΉΊΌΎΏ', 'ΑΕΗΙΟΥΩ'),
      'removes dialytika': ('ϊϋΐΰΪΫ', 'ΙΥΙΥΙΥ'),
      'removes polytonic marks': ('Ἀἃᾶὲῆὶὸῥὺᾧ', 'ΑΑΑΕΗΙΟΡΥΩ'),
      'removes combining marks': ('Α\u0301ΡΤΟΣ', 'ΑΡΤΟΣ'),
      'removes standalone accents': ('\u0384Αρτος \u1FBFΑ', 'ΑΡΤΟΣ Α'),
      'converts the final sigma': ('φόρος', 'ΦΟΡΟΣ'),
      'collapses and trims whitespace': ('  α \t\u00A0 β\n', 'Α Β'),
      'keeps Latin letters': ('Visa ABC', 'VISA ABC'),
      'keeps digits and symbols': ('5, 20 €', '5, 20 €'),
      'accepts empty text': ('', ''),
    };
    for (final MapEntry(key: description, value: (input, expected))
        in cases.entries) {
      test(description, () {
        expect(cleanReceiptText(input), expected);
      });
    }
  });

  group('parseReceiptLines', () {
    test('keeps the order and skips blank lines', () {
      final lines = parseReceiptLines('Άρτος\r\n\n  \t\nγάλα 1,20\n\u0384\n');
      expect(lines.map((line) => line.text), ['ΑΡΤΟΣ', 'ΓΑΛΑ 1,20']);
    });

    test('returns no lines for empty text', () {
      expect(parseReceiptLines(''), isEmpty);
    });

    test('replaces Latin lookalikes only in the match text', () {
      const latin = 'ABEZHIKMNOPTYX';
      final line = parseReceiptLines('$latin VISA').single;
      expect(line.text, '$latin VISA');
      expect(line.matchText, 'ΑΒΕΖΗΙΚΜΝΟΡΤΥΧ VΙSΑ');
    });
  });
}
