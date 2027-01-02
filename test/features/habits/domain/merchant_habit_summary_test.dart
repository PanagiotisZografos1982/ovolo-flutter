import 'package:flutter_test/flutter_test.dart';
import 'package:ovolo/features/habits/domain/merchant_habit_summary.dart';

void main() {
  group('MerchantHabitSummary', () {
    test('constructs valid recurring merchant summary and omits name from toString', () {
      final merchant = MerchantHabitSummary(
        normalizedKey: 'καφε αγορα',
        displayName: 'Καφέ Αγορά',
        expenseCount: 3,
        activeDaysCount: 3,
        totalSpentCents: 800,
        averagePerExpenseCents: 267,
      );
      expect(merchant.displayName, 'Καφέ Αγορά');
      expect(merchant.toString(), isNot(contains('Καφέ')));
      expect(
        merchant,
        MerchantHabitSummary(
          normalizedKey: 'καφε αγορα',
          displayName: 'Καφέ Αγορά',
          expenseCount: 3,
          activeDaysCount: 3,
          totalSpentCents: 800,
          averagePerExpenseCents: 267,
        ),
      );
    });

    test('compareDeterministic breaks ties by count, spent, days, then key', () {
      final a = MerchantHabitSummary(
        normalizedKey: 'α-μαγαζι',
        displayName: 'Α-Μαγαζί',
        expenseCount: 3,
        activeDaysCount: 2,
        totalSpentCents: 900,
        averagePerExpenseCents: 300,
      );
      final b = MerchantHabitSummary(
        normalizedKey: 'β-μαγαζι',
        displayName: 'Β-Μαγαζί',
        expenseCount: 3,
        activeDaysCount: 3,
        totalSpentCents: 900,
        averagePerExpenseCents: 300,
      );
      final c = MerchantHabitSummary(
        normalizedKey: 'γ-μαγαζι',
        displayName: 'Γ-Μαγαζί',
        expenseCount: 3,
        activeDaysCount: 2,
        totalSpentCents: 1200,
        averagePerExpenseCents: 400,
      );
      final d = MerchantHabitSummary(
        normalizedKey: 'δ-μαγαζι',
        displayName: 'Δ-Μαγαζί',
        expenseCount: 4,
        activeDaysCount: 2,
        totalSpentCents: 500,
        averagePerExpenseCents: 125,
      );
      final e = MerchantHabitSummary(
        normalizedKey: 'α0-μαγαζι',
        displayName: 'Α0-Μαγαζί',
        expenseCount: 3,
        activeDaysCount: 2,
        totalSpentCents: 900,
        averagePerExpenseCents: 300,
      );

      final sorted = [e, a, b, c, d]
        ..sort(MerchantHabitSummary.compareDeterministic);

      expect(sorted.map((m) => m.normalizedKey), [
        'δ-μαγαζι',
        'γ-μαγαζι',
        'β-μαγαζι',
        'α-μαγαζι',
        'α0-μαγαζι',
      ]);
    });

    test('rejects blank names and impossible numeric bounds', () {
      expect(
        () => MerchantHabitSummary(
          normalizedKey: '',
          displayName: 'Καφέ',
          expenseCount: 2,
          activeDaysCount: 2,
          totalSpentCents: 500,
          averagePerExpenseCents: 250,
        ),
        throwsArgumentError,
      );
      expect(
        () => MerchantHabitSummary(
          normalizedKey: 'καφε',
          displayName: '   ',
          expenseCount: 2,
          activeDaysCount: 2,
          totalSpentCents: 500,
          averagePerExpenseCents: 250,
        ),
        throwsArgumentError,
      );
      expect(
        () => MerchantHabitSummary(
          normalizedKey: 'καφε',
          displayName: 'Καφέ',
          expenseCount: 2,
          activeDaysCount: 3,
          totalSpentCents: 500,
          averagePerExpenseCents: 250,
        ),
        throwsArgumentError,
      );
      expect(
        () => MerchantHabitSummary(
          normalizedKey: 'καφε',
          displayName: 'Καφέ',
          expenseCount: 3,
          activeDaysCount: 2,
          totalSpentCents: 2,
          averagePerExpenseCents: 1,
        ),
        throwsArgumentError,
      );
    });
  });
}
