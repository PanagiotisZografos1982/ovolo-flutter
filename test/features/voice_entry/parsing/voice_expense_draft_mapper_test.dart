import 'package:ovolo/core/models/expense_entry_method.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:ovolo/features/voice_entry/parsing/parsed_field.dart';
import 'package:ovolo/features/voice_entry/parsing/voice_expense_parser.dart';
import 'package:ovolo/features/voice_entry/parsing/voice_expense_draft_mapper.dart';

void main() {
  final reference = DateTime(2026, 12, 31);

  VoiceExpenseParseResult parse(String source) {
    return parseVoiceExpense(source, referenceDate: reference);
  }

  test('maps all clear fields into an expense draft', () {
    final result = parse('Χθες πλήρωσα τρία ευρώ για καφέ στα Starbucks');

    final draft = toVoiceExpenseDraft(result);

    expect(draft.entryMethod, ExpenseEntryMethod.voice);
    expect(draft.amountCents, 300);
    expect(draft.categoryId, 'coffee');
    expect(draft.date, DateTime(2026, 12, 30));
    expect(draft.merchant, 'Starbucks');
    expect(draft.latitude, isNull);
    expect(draft.longitude, isNull);
  });

  test('an empty transcript creates an incomplete voice draft', () {
    final draft = toVoiceExpenseDraft(parse(''));

    expect(draft.entryMethod, ExpenseEntryMethod.voice);
    expect(draft.amountCents, isNull);
    expect(draft.categoryId, isNull);
    expect(draft.date, isNull);
    expect(draft.merchant, isNull);
    expect(draft.latitude, isNull);
    expect(draft.longitude, isNull);
  });

  test('does not use the purchase description as a merchant', () {
    final result = parse('Πλήρωσα 3 ευρώ για καφέ');

    final draft = toVoiceExpenseDraft(result);

    expect(draft.amountCents, 300);
    expect(draft.categoryId, 'coffee');
    expect(draft.merchant, isNull);
    expect(draft.date, isNull);

    final description = result.description as FoundField<String>;

    expect(description.candidate.value, 'καφέ');
  });

  test('does not select or sum ambiguous amounts', () {
    for (final source in ['3 ευρώ ή 5 ευρώ', '3 ευρώ και 3 ευρώ']) {
      final result = parse(source);

      expect(result.amountCents, isA<AmbiguousField<int>>());

      final draft = toVoiceExpenseDraft(result);

      expect(draft.amountCents, isNull);

      final field = result.amountCents as AmbiguousField<int>;

      expect(field.candidates.length, 2);
    }
  });

  test('does not use readable candidates from invalid amounts', () {
    final result = parse('καφές 1.500 ευρώ και νερό 1€');

    expect(result.amountCents, isA<InvalidField<int>>());

    final draft = toVoiceExpenseDraft(result);

    expect(draft.amountCents, isNull);
    expect(draft.categoryId, 'coffee');

    final invalid = result.amountCents as InvalidField<int>;

    expect(invalid.candidates.single.value, 100);
    expect(invalid.invalidSpans.single.text, '1.500 ευρώ');
  });

  test('does not automatically select a conflicting category', () {
    final result = parse('Πλήρωσα 3 ευρώ για καφέ από Lidl');

    expect(result.category, isA<AmbiguousField<String>>());

    final draft = toVoiceExpenseDraft(result);

    expect(draft.amountCents, 300);
    expect(draft.categoryId, isNull);
    expect(draft.merchant, 'Lidl');
  });

  test('does not supply ambiguous or future dates', () {
    for (final source in [
      'χθες ή σήμερα πλήρωσα 3 ευρώ',
      'αύριο πλήρωσα 3 ευρώ',
    ]) {
      final result = parse(source);

      expect(result.date, isA<AmbiguousField<DateTime>>());

      final draft = toVoiceExpenseDraft(result);

      expect(draft.date, isNull);
      expect(draft.amountCents, 300);
    }
  });

  test('does not use valid candidates from invalid dates', () {
    final result = parse('χθες ή 31 Φεβρουαρίου πλήρωσα 3 ευρώ');

    expect(result.date, isA<InvalidField<DateTime>>());

    final draft = toVoiceExpenseDraft(result);

    expect(draft.date, isNull);
    expect(draft.amountCents, 300);

    final invalid = result.date as InvalidField<DateTime>;

    expect(invalid.candidates.single.value, DateTime(2026, 12, 30));
  });

  test('unclear merchants remain unset', () {
    for (final source in [
      'Πήγα στα Lidl και στα Starbucks',
      'Πλήρωσα στο κατάστημα Μικρή Αγορά',
    ]) {
      final result = parse(source);

      expect(result.merchant, isA<AmbiguousField<String>>());

      final draft = toVoiceExpenseDraft(result);

      expect(draft.merchant, isNull);
    }
  });

  test('preserves the original result across repeated mapping', () {
    const source = '  Χθες πλήρωσα 3,50€ για Καφέ στα Starbucks  ';

    final result = parse(source);

    for (var run = 0; run < 3; run++) {
      final draft = toVoiceExpenseDraft(result);

      expect(draft.entryMethod, ExpenseEntryMethod.voice);
      expect(draft.amountCents, 350);
      expect(draft.categoryId, 'coffee');
      expect(draft.merchant, 'Starbucks');
      expect(draft.date, DateTime(2026, 12, 30));
      expect(result.transcript, source);

      final description = result.description as FoundField<String>;

      expect(description.candidate.value, 'Καφέ');
      expect(description.candidate.span.text, 'Καφέ');
    }
  });
}
