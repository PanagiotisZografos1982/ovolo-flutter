import 'package:flutter_test/flutter_test.dart';
import 'package:ovolo/features/expense_entry/expense_amount.dart';

void main() {
  group('parseExpenseAmount accepts', () {
    const cases = {
      '5,70': 570,
      '5.70': 570,
      '5,7': 570,
      '5': 500,
      '0,01': 1,
      '19,99': 1999,
      '1234,56': 123456,
      '  5,70  ': 570,
    };
    for (final MapEntry(key: input, value: cents) in cases.entries) {
      test('"$input" as $cents cents', () {
        expect(parseExpenseAmount(input), cents);
      });
    }
  });

  group('parseExpenseAmount rejects', () {
    const cases = {
      'empty input': '',
      'spaces only': '   ',
      'zero': '0',
      'zero with decimals': '0,00',
      'a negative amount': '-5,70',
      'three decimals': '5,701',
      'a missing whole part': ',70',
      'a missing decimal part': '5,',
      'two separators': '5,7,0',
      'a thousands separator': '1.234,56',
      'letters': 'abc',
      'a currency symbol': '5,70 €',
      'an amount too large to store': '99999999999999999999',
    };
    for (final MapEntry(key: description, value: input) in cases.entries) {
      test(description, () {
        expect(parseExpenseAmount(input), isNull);
      });
    }
  });
}
