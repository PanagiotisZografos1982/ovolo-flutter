import 'package:flutter_test/flutter_test.dart';
import 'package:ovolo/features/habits/calculations/merchant_name_normalizer.dart';

void main() {
  group('MerchantNameNormalizer', () {
    test('trims, collapses whitespace, lowercases, and normalizes Greek accents and final sigma', () {
      expect(
        MerchantNameNormalizer.normalizeKey('  Καφέ   Αγορά \t '),
        'καφε αγορα',
      );
      expect(
        MerchantNameNormalizer.normalizeKey('ΚΑΦΕ ΑΓΟΡΑ'),
        'καφε αγορα',
      );
      expect(
        MerchantNameNormalizer.normalizeKey('ΦΟΥΡΝΟΣ'),
        MerchantNameNormalizer.normalizeKey('Φούρνος'),
      );
      expect(
        MerchantNameNormalizer.normalizeKey('Φούρνος'),
        'φουρνοσ',
      );
      expect(MerchantNameNormalizer.normalizeKey('   \n\t  '), '');
    });

    test('preserves Greek diaeresis as distinct from ordinary vowels across composed and decomposed Unicode', () {
      // Composed ΐ (dialytika + tonos), composed ϊ, uppercase Ϊ, and decomposed NFD forms.
      final composedTonosDiaeresis = MerchantNameNormalizer.normalizeKey(
        'Μαΐου',
      );
      final composedDiaeresis = MerchantNameNormalizer.normalizeKey('Μαϊου');
      final uppercaseDiaeresis = MerchantNameNormalizer.normalizeKey('ΜΑΪΟΥ');
      final nfdDiaeresisThenAcute = MerchantNameNormalizer.normalizeKey(
        'Μα\u03B9\u0308\u0301ου',
      );
      final nfdAcuteThenDiaeresis = MerchantNameNormalizer.normalizeKey(
        'Μα\u03B9\u0301\u0308ου',
      );
      final plainIota = MerchantNameNormalizer.normalizeKey('Μαιου');
      final accentedPlainIota = MerchantNameNormalizer.normalizeKey('Μαίου');

      expect(composedTonosDiaeresis, 'μαϊου');
      expect(composedDiaeresis, 'μαϊου');
      expect(uppercaseDiaeresis, 'μαϊου');
      expect(nfdDiaeresisThenAcute, 'μαϊου');
      expect(nfdAcuteThenDiaeresis, 'μαϊου');
      expect(plainIota, 'μαιου');
      expect(accentedPlainIota, 'μαιου');
      expect(composedTonosDiaeresis, isNot(equals(plainIota)));
      expect(composedDiaeresis, isNot(equals(accentedPlainIota)));

      // Same preservation for upsilon diaeresis (ϋ / ΰ / Ϋ vs υ / ύ).
      expect(MerchantNameNormalizer.normalizeKey('Άϋλος'), 'αϋλοσ');
      expect(MerchantNameNormalizer.normalizeKey('Αΰλος'), 'αϋλοσ');
      expect(
        MerchantNameNormalizer.normalizeKey('Α\u03C5\u0308\u0301λος'),
        'αϋλοσ',
      );
      expect(MerchantNameNormalizer.normalizeKey('Αυλός'), 'αυλοσ');
      expect(
        MerchantNameNormalizer.normalizeKey('Άϋλος'),
        isNot(equals(MerchantNameNormalizer.normalizeKey('Αυλός'))),
      );

      // Decomposed Greek acute accent on ordinary vowels matches composed form.
      expect(
        MerchantNameNormalizer.normalizeKey('Καφε\u0301 Αγορα\u0301'),
        MerchantNameNormalizer.normalizeKey('Καφέ Αγορά'),
      );
    });

    test('preserves punctuation and never merges unrelated or substring names', () {
      expect(
        MerchantNameNormalizer.normalizeKey('Coffee-Lab'),
        isNot(equals(MerchantNameNormalizer.normalizeKey('Coffee Lab'))),
      );
      expect(
        MerchantNameNormalizer.normalizeKey('A.B.'),
        isNot(equals(MerchantNameNormalizer.normalizeKey('AB'))),
      );
      expect(
        MerchantNameNormalizer.normalizeKey('Μικρός Φούρνος'),
        isNot(equals(MerchantNameNormalizer.normalizeKey('Φούρνος Πλατείας'))),
      );
      expect(
        MerchantNameNormalizer.normalizeKey('Coffee Lab'),
        isNot(equals(MerchantNameNormalizer.normalizeKey('Coffee Island'))),
      );
      // Conservative non-merging for Latin diacritics without external Unicode lib.
      expect(
        MerchantNameNormalizer.normalizeKey('Café'),
        isNot(equals(MerchantNameNormalizer.normalizeKey('Cafe'))),
      );
      // Non-Greek diaeresis on alpha is not stripped.
      expect(
        MerchantNameNormalizer.normalizeKey('α\u0308'),
        isNot(equals(MerchantNameNormalizer.normalizeKey('α'))),
      );
    });
  });
}
