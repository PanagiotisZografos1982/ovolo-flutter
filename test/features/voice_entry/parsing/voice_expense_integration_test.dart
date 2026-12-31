import 'package:flutter_test/flutter_test.dart';

import 'package:ovolo/core/models/expense_draft.dart';
import 'package:ovolo/core/models/expense_entry_method.dart';
import 'package:ovolo/features/voice_entry/parsing/parsed_field.dart';
import 'package:ovolo/features/voice_entry/parsing/voice_expense_draft_mapper.dart';
import 'package:ovolo/features/voice_entry/parsing/voice_expense_parser.dart';

void main() {
  final reference = DateTime(2026, 12, 31);

  VoiceExpenseParseResult parse(String source) {
    return parseVoiceExpense(source, referenceDate: reference);
  }

  ExpenseDraft draftFrom(String source) {
    return toVoiceExpenseDraft(parse(source));
  }

  void expectVoiceDraft(ExpenseDraft draft) {
    expect(draft.entryMethod, ExpenseEntryMethod.voice);
    expect(draft.latitude, isNull);
    expect(draft.longitude, isNull);
  }

  test('complete coffee purchase passes draft validation', () {
    final draft = draftFrom(
      'Χθες πλήρωσα τρία ευρώ και πενήντα λεπτά '
      'για καφέ στα Starbucks',
    );

    expectVoiceDraft(draft);

    expect(draft.amountCents, 350);
    expect(draft.categoryId, 'coffee');
    expect(draft.merchant, 'Starbucks');
    expect(draft.date, DateTime(2026, 12, 30));

    expect(draft.validate(), isEmpty);
  });

  test('complete supermarket purchase passes validation', () {
    final draft = draftFrom(
      'Αγόρασα ψωμί και γάλα από Lidl '
      'για δέκα ευρώ στις 5 Μαΐου',
    );

    expectVoiceDraft(draft);

    expect(draft.amountCents, 1000);
    expect(draft.categoryId, 'supermarket');
    expect(draft.merchant, 'Lidl');
    expect(draft.date, DateTime(2026, 5, 5));

    expect(draft.validate(), isEmpty);
  });

  test('complete fuel purchase passes validation', () {
    final draft = draftFrom('Σήμερα έδωσα σαράντα ευρώ για βενζίνη στην ΕΚΟ');

    expectVoiceDraft(draft);

    expect(draft.amountCents, 4000);
    expect(draft.categoryId, 'transportation');
    expect(draft.merchant, 'ΕΚΟ');
    expect(draft.date, DateTime(2026, 12, 31));

    expect(draft.validate(), isEmpty);
  });

  test('missing fields cannot produce a complete draft', () {
    final draft = draftFrom('Πλήρωσα 5 ευρώ');

    expectVoiceDraft(draft);

    expect(draft.amountCents, 500);
    expect(draft.categoryId, isNull);
    expect(draft.merchant, isNull);
    expect(draft.date, isNull);

    expect(draft.validate(), isNotEmpty);
  });

  test('conflicting categories require an explicit choice', () {
    final result = parse('Χθες πλήρωσα 3 ευρώ για καφέ από Lidl');

    expect(result.category, isA<AmbiguousField<String>>());

    final draft = toVoiceExpenseDraft(result);

    expect(draft.amountCents, 300);
    expect(draft.merchant, 'Lidl');
    expect(draft.date, DateTime(2026, 12, 30));
    expect(draft.categoryId, isNull);

    expect(draft.validate(), isNotEmpty);

    final reviewed = draft.copyWith(categoryId: () => 'coffee');

    expect(reviewed.validate(), isEmpty);
    expect(reviewed.entryMethod, ExpenseEntryMethod.voice);

    // The original draft remains unchanged.
    expect(draft.categoryId, isNull);
  });

  test('invalid amount cannot be replaced by another candidate', () {
    final result = parse(
      'Χθες πλήρωσα 1.500 ευρώ για καφέ '
      'στα Starbucks και νερό 1€',
    );

    expect(result.amountCents, isA<InvalidField<int>>());

    final field = result.amountCents as InvalidField<int>;

    expect(field.invalidSpans.single.text, '1.500 ευρώ');
    expect(field.candidates.single.value, 100);

    final draft = toVoiceExpenseDraft(result);

    expect(draft.amountCents, isNull);
    expect(draft.categoryId, 'coffee');
    expect(draft.merchant, 'Starbucks');

    expect(draft.validate(), isNotEmpty);
  });

  test('future dates require user clarification', () {
    final result = parse('Αύριο πλήρωσα 3 ευρώ για καφέ στα Starbucks');

    expect(result.date, isA<AmbiguousField<DateTime>>());

    final draft = toVoiceExpenseDraft(result);

    expect(draft.amountCents, 300);
    expect(draft.categoryId, 'coffee');
    expect(draft.merchant, 'Starbucks');
    expect(draft.date, isNull);

    expect(draft.validate(), isNotEmpty);
  });

  test('negated payments are not prefilled as expenses', () {
    final result = parse('Χθες δεν πλήρωσα 5 ευρώ για καφέ στα Starbucks');

    expect(result.amountCents, isA<AmbiguousField<int>>());

    final draft = toVoiceExpenseDraft(result);

    expect(draft.amountCents, isNull);
    expect(draft.validate(), isNotEmpty);
  });

  test('unknown merchant suggestions require explicit review', () {
    final result = parse(
      'Χθες πλήρωσα 3 ευρώ για καφέ '
      'στο κατάστημα Μικρή Αγορά',
    );

    expect(result.merchant, isA<AmbiguousField<String>>());

    final merchant = result.merchant as AmbiguousField<String>;

    expect(merchant.candidates.single.value, 'Μικρή Αγορά');

    final draft = toVoiceExpenseDraft(result);

    expect(draft.amountCents, 300);
    expect(draft.categoryId, 'coffee');
    expect(draft.merchant, isNull);

    expect(draft.validate(), isNotEmpty);
  });

  test('user can explicitly complete missing draft fields', () {
    final result = parse('Πλήρωσα 15 ευρώ για βιβλία');

    final original = toVoiceExpenseDraft(result);

    expect(original.amountCents, 1500);
    expect(original.categoryId, isNull);
    expect(original.merchant, isNull);
    expect(original.date, isNull);
    expect(original.validate(), isNotEmpty);

    final reviewed = original.copyWith(
      merchant: () => 'Βιβλιοπωλείο',
      categoryId: () => 'uncategorized',
      date: () => reference,
    );

    expectVoiceDraft(reviewed);

    expect(reviewed.amountCents, 1500);
    expect(reviewed.categoryId, 'uncategorized');
    expect(reviewed.merchant, 'Βιβλιοπωλείο');
    expect(reviewed.date, reference);

    expect(reviewed.validate(), isEmpty);

    expect(original.merchant, isNull);
    expect(original.categoryId, isNull);
    expect(original.date, isNull);

    expect(
      (result.description as FoundField<String>).candidate.value,
      'βιβλία',
    );
  });
}
