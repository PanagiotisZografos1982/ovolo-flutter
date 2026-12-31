import 'package:flutter_test/flutter_test.dart';
import 'package:ovolo/features/receipt_scan/parsing/receipt_text.dart';
import 'package:ovolo/features/receipt_scan/parsing/receipt_total.dart';

void main() {
  /// Each "/" with spaces around it stands for a line break.
  int? totalOf(String source) =>
      findReceiptTotal(parseReceiptLines(source.replaceAll(' / ', '\n')));

  void testCases(Map<String, (String, int?)> cases) {
    for (final MapEntry(key: description, value: (input, cents))
        in cases.entries) {
      test(description, () {
        expect(totalOf(input), cents);
      });
    }
  }

  group('findReceiptTotal with real OCR output', () {
    testCases({
      'ignores the subtotal, discount, card and VAT': (
        'ΜΕΡΙΚΟ ΣΥΝΟΛΟ 24,14 / ΕΚΠΤΩΣΗ -1,20 / ΣΥΝΟΛΟ ΕΥΡΩ 22,94 / '
            'ΚΑΡΤΑ νΊ5Α 22,94 / ΦΠΑ 135 ΚΑΘ. 20,30 2,64',
        2294,
      ),
      'accepts a space after the comma': (
        'ΣΥΝΟΛΟ 5, 20 / ΜΕΤΡΗΤΑ 10,00 / ΡΕΣΤΑ 4,80 / νΠΑ 13 0, 60',
        520,
      ),
      'does not add a missing comma': ('ΣΥΝΟΛΟ 526 / ΜΕΤΡΗΤΑ 10,00', null),
      'does not use the cash amount': ('ΣΥΝΟΛΟ / ΜΕΤΡΗΤΑ 10,00', null),
      'does not guess when amounts are apart from labels': (
        '24,14 / -1,20 / 22,94 / ΜΕΡΙΚΟ ΣΥΝΟΛΟ / ΕΚΠΤΩΣΗ / ΣΥΝΟΛΟ ΕΥΡΩ / ΚΑΡΤΑ',
        null,
      ),
    });
  });

  group('findReceiptTotal chooses the line', () {
    testCases({
      'payable before total': ('ΣΥΝΟΛΟ 24,14 / ΠΛΗΡΩΤΕΟ 22,94', 2294),
      'payable before a later total': ('ΠΛΗΡΩΤΕΟ 22,94 / ΣΥΝΟΛΟ 24,14', 2294),
      'no total when payable is unreadable': (
        'ΣΥΝΟΛΟ 24,14 / ΠΛΗΡΩΤΕΟ 2294',
        null,
      ),
      'equal totals': ('ΣΥΝΟΛΟ 5,20 / ΣΥΝΟΛΟ ΕΥΡΩ 5,20', 520),
      'different totals': ('ΣΥΝΟΛΟ 5,20 / ΣΥΝΟΛΟ 6,20', null),
      'different payable amounts': (
        'ΠΛΗΡΩΤΕΟ 5,20 / ΠΛΗΡΩΤΕΟ 6,20 / ΣΥΝΟΛΟ 5,20',
        null,
      ),
      'no total line': ('ΓΑΛΑ 1,20 / ΑΡΤΟΣ 2,00', null),
      'empty text': ('', null),
      'accents and lowercase': ('Πληρωτέο ποσό 5,20', 520),
      'Latin lookalikes': ('ΣYNOΛO 5,20', 520),
      'one misread letter': ('ΣΥΝ0ΛΟ 5,20', 520),
      'one misread payable letter': ('ΠΛΗΡΩΤΕ0 5,20', 520),
      'two misread letters': ('ΣΥΝ0Λ0 5,20', null),
    });
  });

  group('findReceiptTotal excludes a total line with', () {
    const words = [
      'ΜΕΡΙΚΟ',
      'ΦΠΑ',
      'Φ.Π.Α.',
      'Φ. Π. Α.',
      'ΚΑΘΑΡΗ',
      'ΜΕΤΡΗΤΑ',
      'ΡΕΣΤΑ',
      'ΚΑΡΤΑ',
      'ΕΚΠΤΩΣΗ',
      'ΠΟΝΤΟΙ',
      'ΕΙΔΩΝ',
      'ΤΕΜΑΧΙΩΝ',
      // Misread letters.
      'νΠΑ',
      'ΜΕΡΙΚ0',
    ];
    for (final word in words) {
      test(word, () {
        expect(totalOf('ΣΥΝΟΛΟ $word 5,20'), isNull);
      });
    }

    test('ΥΠΟΣΥΝΟΛΟ', () {
      expect(totalOf('ΥΠΟΣΥΝΟΛΟ 5,20'), isNull);
      expect(totalOf('ΥΠΟ-ΣΥΝΟΛΟ 5,20'), isNull);
    });
  });

  group('findReceiptTotal reads the next line', () {
    testCases({
      'when it is only an amount': ('ΣΥΝΟΛΟ ΕΥΡΩ / 22,94', 2294),
      'but not when it has other text': ('ΣΥΝΟΛΟ / ΓΑΛΑ 1,20', null),
      'but not when it has two amounts': ('ΣΥΝΟΛΟ / 1,20 2,40', null),
      'but not when it is negative': ('ΣΥΝΟΛΟ / -1,20', null),
      'but not the one after it': ('ΣΥΝΟΛΟ / ΕΥΡΩ / 22,94', null),
      'but not when the line has an amount without a comma': (
        'ΣΥΝΟΛΟ 526 / 10,00',
        null,
      ),
      'but not when the line has a split amount': (
        'ΣΥΝΟΛΟ 24 14 / 10,00',
        null,
      ),
      'but not when the line has an amount': ('ΣΥΝΟΛΟ 5,20 / 22,94', 520),
    });
  });

  group('findReceiptTotal reads the amount', () {
    const cases = {
      '5,20': 520,
      '5.20': 520,
      '5, 20': 520,
      '0,05': 5,
      '1.234,50': 123450,
      '1.234.567,89': 123456789,
      '1234,50': 123450,
      'θ,60': 60,
      '1Ο,ΟΟ': 1000,
      '1O,5O': 1050,
      '3,00 5,20': 520,
      '13 0, 60': 60,
      '€5,20': 520,
      '5,20€': 520,
      '5,20 ΕΥΡΩ': 520,
      '...5,20': 520,
      ': 5,20': 520,
      '. 5,20': 520,
      '5,20 13,00%': 520,
      '5,20 0,00': 520,
      '92233720368547758,07': 9223372036854775807,
    };
    for (final MapEntry(key: amount, value: cents) in cases.entries) {
      test('"$amount" as $cents cents', () {
        expect(totalOf('ΣΥΝΟΛΟ $amount'), cents);
      });
    }
  });

  group('findReceiptTotal rejects the amount', () {
    const amounts = [
      '526',
      '2294',
      '24 14',
      '5,2',
      '5,201',
      ',20',
      '0,00',
      'Ο,ΘΟ',
      '-5,20',
      '- 5,20',
      '−5,20',
      '5,20-',
      '13,00%',
      '1.234.50',
      '1. 234,50',
      '1 234,50',
      '31.12.2026',
      '31.12.26',
      '12.30:45',
      'Α5,20',
      '92233720368547758,08',
      '99999999999999999999999999999999,99',
    ];
    for (final amount in amounts) {
      test('"$amount"', () {
        expect(totalOf('ΣΥΝΟΛΟ $amount'), isNull);
      });
    }
  });
}
