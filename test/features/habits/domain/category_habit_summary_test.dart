import 'package:flutter_test/flutter_test.dart';
import 'package:ovolo/features/habits/domain/category_habit_summary.dart';

void main() {
  group('CategoryHabitSummary', () {
    test('derives isKnownCategory accurately from ExpenseCategoryCatalog', () {
      final known = CategoryHabitSummary(
        categoryId: 'coffee',
        spentCents: 900,
        expenseCount: 3,
        activeDaysCount: 2,
        averagePerExpenseCents: 300,
        shareBasisPoints: 5000,
      );
      expect(known.isKnownCategory, isTrue);

      final unknown = CategoryHabitSummary(
        categoryId: 'custom_legacy',
        spentCents: 900,
        expenseCount: 1,
        activeDaysCount: 1,
        averagePerExpenseCents: 900,
        shareBasisPoints: 5000,
      );
      expect(unknown.isKnownCategory, isFalse);
      expect(unknown.categoryId, 'custom_legacy');
    });

    test('compareDeterministic breaks ties by spent, count, days, then ID', () {
      final coffeeHighCount = CategoryHabitSummary(
        categoryId: 'coffee',
        spentCents: 1000,
        expenseCount: 4,
        activeDaysCount: 2,
        averagePerExpenseCents: 250,
        shareBasisPoints: 2500,
      );
      final foodHigherDays = CategoryHabitSummary(
        categoryId: 'food',
        spentCents: 1000,
        expenseCount: 2,
        activeDaysCount: 2,
        averagePerExpenseCents: 500,
        shareBasisPoints: 2500,
      );
      final supermarketLowerDays = CategoryHabitSummary(
        categoryId: 'supermarket',
        spentCents: 1000,
        expenseCount: 2,
        activeDaysCount: 1,
        averagePerExpenseCents: 500,
        shareBasisPoints: 2500,
      );
      final transportAlpha = CategoryHabitSummary(
        categoryId: 'transportation',
        spentCents: 1000,
        expenseCount: 2,
        activeDaysCount: 2,
        averagePerExpenseCents: 500,
        shareBasisPoints: 2500,
      );
      final topSpent = CategoryHabitSummary(
        categoryId: 'uncategorized',
        spentCents: 1500,
        expenseCount: 1,
        activeDaysCount: 1,
        averagePerExpenseCents: 1500,
        shareBasisPoints: 3750,
      );

      final items = [
        transportAlpha,
        supermarketLowerDays,
        foodHigherDays,
        coffeeHighCount,
        topSpent,
      ]..sort(CategoryHabitSummary.compareDeterministic);

      expect(items.map((c) => c.categoryId), [
        'uncategorized',
        'coffee',
        'food',
        'transportation',
        'supermarket',
      ]);
    });

    test('rejects blank IDs and invalid numeric bounds', () {
      expect(
        () => CategoryHabitSummary(
          categoryId: '   ',
          spentCents: 100,
          expenseCount: 1,
          activeDaysCount: 1,
          averagePerExpenseCents: 100,
          shareBasisPoints: 10000,
        ),
        throwsArgumentError,
      );
      expect(
        () => CategoryHabitSummary(
          categoryId: 'coffee',
          spentCents: 100,
          expenseCount: 0,
          activeDaysCount: 1,
          averagePerExpenseCents: 100,
          shareBasisPoints: 10000,
        ),
        throwsArgumentError,
      );
      expect(
        () => CategoryHabitSummary(
          categoryId: 'coffee',
          spentCents: 1,
          expenseCount: 2,
          activeDaysCount: 1,
          averagePerExpenseCents: 1,
          shareBasisPoints: 5000,
        ),
        throwsArgumentError,
      );
      expect(
        () => CategoryHabitSummary(
          categoryId: 'coffee',
          spentCents: 500,
          expenseCount: 2,
          activeDaysCount: 3,
          averagePerExpenseCents: 250,
          shareBasisPoints: 5000,
        ),
        throwsArgumentError,
      );
      expect(
        () => CategoryHabitSummary(
          categoryId: 'coffee',
          spentCents: 500,
          expenseCount: 2,
          activeDaysCount: 1,
          averagePerExpenseCents: 250,
          shareBasisPoints: 10001,
        ),
        throwsArgumentError,
      );
    });
  });
}
