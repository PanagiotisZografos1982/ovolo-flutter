import 'package:flutter_test/flutter_test.dart';
import 'package:ovolo/features/receipt_scan/parsing/receipt_date.dart';
import 'package:ovolo/features/receipt_scan/parsing/receipt_text.dart';

void main() {
  final today = DateTime(2026, 12, 31);

  // Each "/" with spaces around it stands for a line break.
  DateTime? dateOf(String source, {DateTime? on}) => findReceiptDate(
    parseReceiptLines(source.replaceAll(' / ', '\n')),
    today: on ?? today,
  );

  void testCases(Map<String, (String, DateTime?)> cases) {
    for (final MapEntry(key: description, value: (input, date))
        in cases.entries) {
      test(description, () {
        expect(dateOf(input), date);
      });
    }
  }

  group('findReceiptDate with real OCR output', () {
    testCases({
      'reads a labelled date': (
        'ΗΜ/ΝΙΑ: 28/12/2026 ΩΡΑ: 09:14',
        DateTime(2026, 12, 28),
      ),
      'reads a date before the time and receipt number': (
        '30-12-2026 18:42 ΑΡ. Ο04512',
        DateTime(2026, 12, 30),
      ),
      'does not guess an unreadable date': ('ΗΜ/ΝΙΑ: «δ/12/202.', null),
    });
  });

  group('findReceiptDate reads the format', () {
    final date = DateTime(2026, 12, 5);
    final cases = [
      '05/12/2026',
      '05-12-2026',
      '05.12.2026',
      '5/12/2026',
      '05/12/26',
      '05-12-26',
      '05.12.26',
      '05/12/2Ο26',
      '05/12/2Θ26',
      '05/12/2O26', // Latin O.
      '05/12/2026.',
      'ΗΜ/ΝΙΑ:05/12/2026',
      '05/12/2026ΩΡΑ',
    ];
    for (final source in cases) {
      test('"$source"', () {
        expect(dateOf(source), date);
      });
    }
  });

  group('findReceiptDate rejects', () {
    const cases = [
      '05/12-2026',
      '05 12 2026',
      '05,12,2026',
      '05/12',
      '05/12/202',
      '05/12/20266',
      '05/12/20ΟΟ',
      'Ο5/12/2026',
      '105/12/2026',
      'Α05/12/26',
      'ΤΗΛ: 210-12-10-20',
      'ΤΗΛ: 21.05.12.34',
      'ΑΦΜ: 099012026',
      'ΣΥΝΟΛΟ 1.234,50',
      '12.05.12,50',
      '2026-12-05',
      '31/02/2026',
      '29/02/2026',
      '00/12/2026',
      '05/13/2026',
      '31/12/1999',
      '01/01/2027',
    ];
    for (final source in cases) {
      test('"$source"', () {
        expect(dateOf(source), isNull);
      });
    }
  });

  group('findReceiptDate accepts the limits', () {
    testCases({
      'the first day': ('01/01/2000', DateTime(2000)),
      'today': ('31/12/2026', DateTime(2026, 12, 31)),
      '29/02 in a leap year': ('29/02/2024', DateTime(2024, 2, 29)),
    });

    test('a today with time, returning a day without time', () {
      final date = dateOf('31/12/2026', on: DateTime(2026, 12, 31, 0, 5));

      expect(date, DateTime(2026, 12, 31));
    });
  });

  group('findReceiptDate chooses the date', () {
    testCases({
      'ΗΜ/ΝΙΑ before another date': (
        '01/12/2026 / ΗΜ/ΝΙΑ: 28/12/2026',
        DateTime(2026, 12, 28),
      ),
      'ΗΜΕΡΟΜΗΝΙΑ before another date': (
        'Ημερομηνία 28/12/2026 / 01/12/2026',
        DateTime(2026, 12, 28),
      ),
      'ΗΜΕΡ. before another date': (
        'ΗΜΕΡ. 28/12/2026 / 01/12/2026',
        DateTime(2026, 12, 28),
      ),
      'not ΗΜΕΡΩΝ as a label': (
        'ΑΛΛΑΓΕΣ ΗΜΕΡΩΝ 15 ΑΠΟ 28/12/2026 / 01/12/2026',
        null,
      ),
      'two different dates without a label': ('28/12/2026 / 01/12/2026', null),
      'two different labelled dates': (
        'ΗΜ/ΝΙΑ 28/12/2026 / ΗΜ/ΝΙΑ 01/12/2026',
        null,
      ),
      'the same date twice': ('28/12/2026 / 28-12-26', DateTime(2026, 12, 28)),
      'the valid date next to a future one': (
        '01/01/2027 / 28/12/2026',
        DateTime(2026, 12, 28),
      ),
      'no other date when the labelled one is unreadable': (
        'ΗΜ/ΝΙΑ: δ/12/202. / 01/03/2024',
        null,
      ),
      'no other date when the labelled one does not exist': (
        'ΗΜ/ΝΙΑ 31/02/2026 / 28/12/2026',
        null,
      ),
      'another date when the labelled line has no digits': (
        'ΗΜ/ΝΙΑ / 28/12/2026',
        DateTime(2026, 12, 28),
      ),
    });

    test('no date in an empty list', () {
      expect(findReceiptDate(const [], today: today), isNull);
    });
  });
}
