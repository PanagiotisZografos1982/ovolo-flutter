import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:ovolo/core/models/expense.dart';
import 'package:ovolo/core/models/expense_draft.dart';
import 'package:ovolo/core/models/expense_entry_method.dart';
import 'package:ovolo/features/habits/calculations/habits_arithmetic.dart';
import 'package:ovolo/features/habits/data/habits_data_exception.dart';
import 'package:ovolo/features/habits/data/habits_expense_source.dart';
import 'package:ovolo/features/habits/data/habits_snapshot_loader.dart';
import 'package:ovolo/features/habits/domain/behavioral_insight.dart';
import 'package:ovolo/features/habits/domain/habits_period.dart';

Expense _exp({
  required String id,
  required int cents,
  required String category,
  required DateTime date,
  String merchant = 'Καφέ Αγορά',
  ExpenseEntryMethod entryMethod = ExpenseEntryMethod.manual,
  double? latitude,
  double? longitude,
}) => Expense.fromDraft(
  draft: ExpenseDraft(
    entryMethod: entryMethod,
    amountCents: cents,
    merchant: merchant,
    categoryId: category,
    date: date,
    latitude: latitude,
    longitude: longitude,
  ),
  id: id,
  createdAt: DateTime.utc(2026, 4, 1, 10, 0),
  updatedAt: DateTime.utc(2026, 4, 1, 10, 5),
);

void main() {
  group('RepositoryHabitsExpenseSource', () {
    test('loads populated and empty snapshots with single read, immutability, and full field preservation', () async {
      final original = _exp(
        id: 'exp-1',
        cents: 350,
        category: 'coffee',
        date: DateTime(2026, 4, 5),
        merchant: 'Μικρό Καφέ',
        entryMethod: ExpenseEntryMethod.voice,
        latitude: 37.9838,
        longitude: 23.7275,
      );
      final backing = <Expense>[original];
      var reads = 0;

      final source = RepositoryHabitsExpenseSource.fromReader(() async {
        reads++;
        return backing;
      });

      final first = await source.loadAllExpenses();
      expect(reads, 1);
      expect(first, hasLength(1));
      expect(identical(first.single, original), isTrue);
      expect(first.single.id, 'exp-1');
      expect(first.single.amountCents, 350);
      expect(first.single.merchant, 'Μικρό Καφέ');
      expect(first.single.categoryId, 'coffee');
      expect(first.single.date, DateTime(2026, 4, 5));
      expect(first.single.entryMethod, ExpenseEntryMethod.voice);
      expect(first.single.latitude, 37.9838);
      expect(first.single.longitude, 23.7275);
      expect(first.single.createdAt, DateTime.utc(2026, 4, 1, 10, 0));
      expect(first.single.updatedAt, DateTime.utc(2026, 4, 1, 10, 5));

      // Returned list is unmodifiable, and mutating caller list does not affect earlier snapshot.
      expect(() => first.add(original), throwsUnsupportedError);
      backing.clear();
      expect(first, hasLength(1));

      // Subsequent load performs a fresh read and returns empty immutable list.
      final second = await source.loadAllExpenses();
      expect(reads, 2);
      expect(second, isEmpty);
      expect(() => second.add(original), throwsUnsupportedError);
    });

    test('maps repository, malformed-data, and calculation failures into sanitized exceptions without empty fallback', () async {
      final readFailureSource = RepositoryHabitsExpenseSource.fromReader(() async {
        throw StateError(
          'SQLite error at /Users/secret/ovolo.db for Μυστικό Καφέ id=exp-99',
        );
      });

      await expectLater(
        readFailureSource.loadAllExpenses(),
        throwsA(
          isA<HabitsDataException>()
              .having((e) => e.kind, 'kind', HabitsDataFailureKind.readFailed)
              .having(
                (e) => e.toString(),
                'sanitized',
                allOf(
                  isNot(contains('/Users/secret')),
                  isNot(contains('ovolo.db')),
                  isNot(contains('Μυστικό Καφέ')),
                  isNot(contains('exp-99')),
                ),
              ),
        ),
      );

      final malformedSource = RepositoryHabitsExpenseSource.fromReader(() async {
        throw const FormatException('Unknown category_id: secret_raw_category');
      });
      await expectLater(
        malformedSource.loadAllExpenses(),
        throwsA(
          isA<HabitsDataException>()
              .having(
                (e) => e.kind,
                'kind',
                HabitsDataFailureKind.invalidPersistedData,
              )
              .having(
                (e) => e.toString(),
                'sanitized',
                isNot(contains('secret_raw_category')),
              ),
        ),
      );

      // Duplicate expense ID surfaced cleanly as calculationFailed via HabitsSnapshotLoader.
      final period = HabitsPeriod.resolve(
        kind: HabitsPeriodKind.last7Days,
        referenceDate: DateTime(2026, 4, 10),
      );
      final dupLoader = HabitsSnapshotLoader(
        expenseSource: RepositoryHabitsExpenseSource.fromReader(
          () async => [
            _exp(id: 'dup', cents: 200, category: 'coffee', date: DateTime(2026, 4, 5)),
            _exp(id: 'dup', cents: 300, category: 'food', date: DateTime(2026, 4, 6)),
          ],
        ),
      );
      await expectLater(
        dupLoader.loadSnapshot(period: period),
        throwsA(
          isA<HabitsDataException>()
              .having(
                (e) => e.kind,
                'kind',
                HabitsDataFailureKind.calculationFailed,
              )
              .having(
                (e) => e.calculationFailureKind,
                'calculationFailureKind',
                HabitsCalculationFailureKind.duplicateExpenseId,
              ),
        ),
      );
    });

    test('supports independent overlapping snapshot loads without shared mutable cache', () async {
      final firstCompleter = Completer<List<Expense>>();
      final secondCompleter = Completer<List<Expense>>();
      var calls = 0;

      final loader = HabitsSnapshotLoader(
        expenseSource: RepositoryHabitsExpenseSource.fromReader(() {
          calls++;
          return calls == 1 ? firstCompleter.future : secondCompleter.future;
        }),
      );

      final period = HabitsPeriod.resolve(
        kind: HabitsPeriodKind.last7Days,
        referenceDate: DateTime(2026, 4, 10),
      );

      final futureA = loader.loadSnapshot(period: period);
      final futureB = loader.loadSnapshot(period: period);
      expect(calls, 2);

      // Resolve second request before first with distinct datasets.
      secondCompleter.complete([
        _exp(id: 'b1', cents: 500, category: 'food', date: DateTime(2026, 4, 9)),
      ]);
      final snapB = await futureB;
      expect(snapB.summary.totalSpentCents, 500);
      expect(snapB.insightAvailability, HabitsInsightAvailability.insufficientData);

      firstCompleter.complete(const []);
      final snapA = await futureA;
      expect(snapA.isEmpty, isTrue);
      expect(snapA.insightAvailability, HabitsInsightAvailability.empty);
    });
  });
}
