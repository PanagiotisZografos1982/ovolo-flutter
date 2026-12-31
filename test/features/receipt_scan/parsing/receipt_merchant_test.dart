import 'package:flutter_test/flutter_test.dart';
import 'package:ovolo/features/receipt_scan/parsing/receipt_merchant.dart';
import 'package:ovolo/features/receipt_scan/parsing/receipt_text.dart';

void main() {
  /// Each "/" with spaces around it stands for a line break.
  String? merchantOf(String source) =>
      findReceiptMerchant(parseReceiptLines(source.replaceAll(' / ', '\n')));

  void testCases(Map<String, (String, String?)> cases) {
    for (final MapEntry(key: description, value: (input, name))
        in cases.entries) {
      test(description, () {
        expect(merchantOf(input), name);
      });
    }
  }

  group('findReceiptMerchant with OCR output', () {
    testCases({
      'keeps the company form of the name': (
        'ΥΠΕΡΑΓΟΡΑ ΘΑΛΑΣΣΑ Α.Ε. / Λ.. ΚΗΦΙΣΙΑΣ 120, ΜΑΡΟΥΣΙ / '
            'Α.Φ.Μ. 000000000',
        'ΥΠΕΡΑΓΟΡΑ ΘΑΛΑΣΣΑ Α.Ε.',
      ),
      'removes accents and uppercases': (
        'ΆΡΤΟΠΟΙΕΙΟ ο ΣΤΑΧΥΣ',
        'ΑΡΤΟΠΟΙΕΙΟ Ο ΣΤΑΧΥΣ',
      ),
    });
  });

  group('findReceiptMerchant chooses the line', () {
    testCases({
      'keeps a Latin name in Latin': ('COFFEE LAB / ΑΘΗΝΑ', 'COFFEE LAB'),
      'skips garbage': ('~| 1l .; -- / ΤΟ ΣΤΕΚΙ', 'ΤΟ ΣΤΕΚΙ'),
      'skips a company form on its own': ('Α.Ε. / ΤΟ ΣΤΕΚΙ', 'ΤΟ ΣΤΕΚΙ'),
      'does not take a word for a keyword inside it': (
        'ΔΟΥΚΑΣ / ΑΘΗΝΑ',
        'ΔΟΥΚΑΣ',
      ),
      'no name when only an avenue address is readable': (
        '~| 1l .; / Λ.. ΚΗΦΙΣΙΑΣ 120, ΜΑΡΟΥΣΙ / ΑΦΜ 000000000',
        null,
      ),
      'skips an avenue address': ('Λ. ΚΗΦΙΣΙΑΣ 120 / ΤΟ ΣΤΕΚΙ', 'ΤΟ ΣΤΕΚΙ'),
      'keeps a name with the initial Λ.': (
        'Λ. ΠΑΠΑΔΟΠΟΥΛΟΣ & ΣΙΑ / ΑΘΗΝΑ',
        'Λ. ΠΑΠΑΔΟΠΟΥΛΟΣ & ΣΙΑ',
      ),
      'keeps a name that starts with Λ': ('ΛΑΜΔΑ / ΑΘΗΝΑ', 'ΛΑΜΔΑ'),
      'takes the fifth line': ('1 / 2 / 3 / 4 / ΤΟ ΣΤΕΚΙ', 'ΤΟ ΣΤΕΚΙ'),
      'not the sixth line': ('1 / 2 / 3 / 4 / 5 / ΤΟ ΣΤΕΚΙ', null),
      'no name-like line': ('ΑΒ / 12345 ΑΒΓ', null),
      'empty text': ('', null),
    });
  });

  group('findReceiptMerchant skips the line', () {
    const lines = [
      'ΔΟΥ ΑΜΑΡΟΥΣΙΟΥ',
      'Δ.Ο.Υ. ΧΑΛΑΝΔΡΙΟΥ',
      'ΤΗΛ. 2100000000 ΚΕΝΤΡΟ ΕΞΥΠΗΡΕΤΗΣΗΣ',
      'Τ.Κ. 15124 ΜΑΡΟΥΣΙ',
      'ΟΔΟΣ ΑΘΗΝΑΣ',
      'ΛΕΩΦΟΡΟΣ ΚΗΦΙΣΙΑΣ',
      'ΑΠΟΔΕΙΞΗ',
      'ΝΟΜΙΜΗ ΑΠΟΔΕΙΞΗ',
      'ΛΙΑΝΙΚΗΣ ΠΩΛΗΣΗΣ',
      'Καλώς ήρθατε',
      'Ο.Ε.',
      'Ε.Ε.',
      'Ι.Κ.Ε.',
      'ΙΚΕ',
      'ΕΠΕ',
    ];
    for (final line in lines) {
      test(line, () {
        expect(merchantOf('$line / ΤΟ ΣΤΕΚΙ'), 'ΤΟ ΣΤΕΚΙ');
      });
    }
  });

  group('findReceiptMerchant stops at', () {
    const lines = [
      'ΑΦΜ 000000000',
      'Α.Φ.Μ.: 000000000',
      'ΗΜΕΡ. 31/12/2026',
      '31-12-26',
      'ΚΑΦΕΣ 2,50',
      'ΣΥΝΟΛΟ 1Ο,ΟΟ',
    ];
    for (final line in lines) {
      test(line, () {
        expect(merchantOf('$line / ΤΟ ΣΤΕΚΙ'), isNull);
      });
    }
  });

  group('findReceiptMerchant removes stray symbols', () {
    testCases({
      'around the name': ('** ΤΟ ΣΤΕΚΙ **', 'ΤΟ ΣΤΕΚΙ'),
      'but keeps the dots of the company form': (
        '- ΘΑΛΑΣΣΑ Α.Ε. |',
        'ΘΑΛΑΣΣΑ Α.Ε.',
      ),
      'and a last dot that is not of an abbreviation': (
        'ΤΟ ΣΤΕΚΙ.',
        'ΤΟ ΣΤΕΚΙ',
      ),
    });
  });
}
