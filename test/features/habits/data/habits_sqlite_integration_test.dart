import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ovolo/core/app/app_dependencies.dart';
import 'package:ovolo/core/database/ovolo_database.dart';
import 'package:ovolo/core/models/budget.dart';
import 'package:ovolo/core/models/expense.dart';
import 'package:ovolo/core/models/expense_draft.dart';
import 'package:ovolo/core/models/expense_entry_method.dart';
import 'package:ovolo/core/models/place_rule.dart';
import 'package:ovolo/features/habits/data/habits_data_exception.dart';
import 'package:ovolo/features/habits/data/habits_expense_source.dart';
import 'package:ovolo/features/habits/data/habits_snapshot_loader.dart';
import 'package:ovolo/features/habits/domain/behavioral_insight.dart';
import 'package:ovolo/features/habits/domain/habit_comparison.dart';
import 'package:ovolo/features/habits/domain/habits_period.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Expense _expense({
  required String id,
  required int cents,
  required String category,
  required DateTime date,
  String merchant = 'Καφέ Αγορά',
  ExpenseEntryMethod entryMethod = ExpenseEntryMethod.manual,
  double? latitude,
  double? longitude,
  int createdMinute = 0,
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
  createdAt: DateTime.utc(2026, 1, 1, 0, createdMinute),
  updatedAt: DateTime.utc(2026, 1, 1, 0, createdMinute),
);

void main() {
  sqfliteFfiInit();

  Future<(AppDependencies, Directory, String)> openIsolatedDeps(
    String label,
  ) async {
    final dir = await Directory.systemTemp.createTemp('ovolo_habits_$label');
    final dbPath = p.join(dir.path, 'ovolo_test.db');
    final deps = await AppDependencies.open(
      factory: databaseFactoryFfi,
      path: dbPath,
    );
    addTearDown(() async {
      await deps.close();
      if (dir.existsSync()) {
        dir.deleteSync(recursive: true);
      }
    });
    return (deps, dir, dbPath);
  }

  group('Habits SQLite FFI Integration (Production Schema)', () {
    test('handles empty production database and preserves schema version and tables unchanged', () async {
      final (deps, _, dbPath) = await openIsolatedDeps('empty');
      final loader = HabitsSnapshotLoader(
        expenseSource: RepositoryHabitsExpenseSource.fromDependencies(deps),
      );
      final period = HabitsPeriod.resolve(
        kind: HabitsPeriodKind.currentMonth,
        referenceDate: DateTime(2026, 4, 15),
      );

      final snapshot = await loader.loadSnapshot(period: period);
      expect(snapshot.isEmpty, isTrue);
      expect(snapshot.summary.recordedExpenseCount, 0);
      expect(snapshot.summary.periodCalendarDays, 15);
      expect(snapshot.categories, isEmpty);
      expect(snapshot.smallRecurring.expenseCount, 0);
      expect(snapshot.recurringMerchants, isEmpty);
      expect(snapshot.comparison.status, HabitComparisonStatus.missingCurrentData);
      expect(snapshot.insightAvailability, HabitsInsightAvailability.empty);
      expect(snapshot.insights, isEmpty);
      expect(snapshot.excludedFutureExpenseCount, 0);

      // Verify exact schema tables and version remain completely untouched.
      final verifyDb = await databaseFactoryFfi.openDatabase(dbPath);
      addTearDown(verifyDb.close);
      final tables = await verifyDb.rawQuery('''
        SELECT name FROM sqlite_master
        WHERE type = 'table' AND name NOT GLOB 'sqlite_*' AND name <> 'android_metadata'
        ORDER BY name
      ''');
      expect(
        tables.map((row) => row['name']).toList(),
        ['budgets', 'expenses', 'place_rules'],
      );
      final versionRows = await verifyDb.rawQuery('PRAGMA user_version');
      expect(versionRows.single['user_version'], OvoloDatabase.schemaVersion);
    });

    test('computes M1–M7, insights, boundaries, unequal months, future exclusions, and entry-method neutrality on real SQLite data', () async {
      final (deps, _, _) = await openIsolatedDeps('full_e2e');

      // Seed budgets and place rules to confirm A8 never mutates them.
      final budget = Budget(
        id: 'b-total-2026-03',
        year: 2026,
        month: 3,
        categoryId: null,
        monthlyLimitCents: 20000,
      );
      final placeRule = PlaceRule(
        id: 'pr-1',
        placeLabel: 'Κεντρική Καφετέρια',
        latitude: 37.9838,
        longitude: 23.7275,
        radiusMeters: 150,
        categoryId: 'coffee',
        isEnabled: true,
      );
      await deps.budgets.insert(budget);
      await deps.placeRules.insert(placeRule);

      // Previous comparable window (Feb 1..28, 2026): 3 expenses, 3000c.
      // Plus Jan 31 (immediately outside previous start) -> excluded.
      final fixtures = <Expense>[
        _expense(
          id: 'out_prev',
          cents: 9999,
          category: 'food',
          merchant: 'Παλιό',
          date: DateTime(2026, 1, 31),
        ),
        _expense(
          id: 'p1',
          cents: 1000,
          category: 'food',
          merchant: 'Ταβέρνα',
          date: DateTime(2026, 2, 1), // inclusive previous start
          entryMethod: ExpenseEntryMethod.manual,
        ),
        _expense(
          id: 'p2',
          cents: 1000,
          category: 'supermarket',
          merchant: 'Μάρκετ',
          date: DateTime(2026, 2, 14),
          entryMethod: ExpenseEntryMethod.camera,
        ),
        _expense(
          id: 'p3',
          cents: 1000,
          category: 'coffee',
          merchant: 'Φούρνος',
          date: DateTime(2026, 2, 28), // inclusive previous end
          entryMethod: ExpenseEntryMethod.voice,
          latitude: 37.9838,
          longitude: 23.7275,
        ),
        // Comparable current window (Mar 1..28): 5 expenses across 4 days, 4200c (+40%, +12 €).
        _expense(
          id: 'c1',
          cents: 300,
          category: 'coffee',
          merchant: 'Φούρνος',
          date: DateTime(2026, 3, 1), // inclusive current start
          entryMethod: ExpenseEntryMethod.voice,
          latitude: 37.9838,
          longitude: 23.7275,
        ),
        _expense(
          id: 'c2',
          cents: 300,
          category: 'coffee',
          merchant: 'ΦΟΥΡΝΟΣ',
          date: DateTime(2026, 3, 8),
          entryMethod: ExpenseEntryMethod.camera,
        ),
        _expense(
          id: 'c3',
          cents: 400,
          category: 'coffee',
          merchant: 'Φούρνος',
          date: DateTime(2026, 3, 18),
          entryMethod: ExpenseEntryMethod.manual,
        ),
        _expense(
          id: 'c4',
          cents: 3200,
          category: 'supermarket',
          merchant: 'Μάρκετ',
          date: DateTime(2026, 3, 28), // inclusive comparable current end
        ),
        // Truncated days (Mar 29..31): included in M1–M5 & M7, excluded from M6 comparison!
        _expense(
          id: 't1',
          cents: 500,
          category: 'coffee',
          merchant: 'Φούρνος',
          date: DateTime(2026, 3, 31), // inclusive selected end
        ),
        // Future expense (Apr 1): excluded everywhere, counted in excludedFutureExpenseCount.
        _expense(
          id: 'f1',
          cents: 5000,
          category: 'transportation',
          merchant: 'Μελλοντικό',
          date: DateTime(2026, 4, 1),
        ),
      ];
      for (final e in fixtures) {
        await deps.expenses.insert(e);
      }

      final loader = HabitsSnapshotLoader(
        expenseSource: RepositoryHabitsExpenseSource.fromDependencies(deps),
      );
      final march31 = HabitsPeriod.resolve(
        kind: HabitsPeriodKind.currentMonth,
        referenceDate: DateTime(2026, 3, 31),
      );

      final snapshot = await loader.loadSnapshot(period: march31);

      // M1–M3 over full Mar 1..31: 4200 + 500 = 4700c, 5 records, 5 active days.
      expect(snapshot.summary.totalSpentCents, 4700);
      expect(snapshot.summary.recordedExpenseCount, 5);
      expect(snapshot.summary.activeDaysCount, 5);
      expect(snapshot.summary.periodCalendarDays, 31);
      expect(snapshot.summary.averagePerExpenseCents, 940);
      expect(snapshot.summary.averagePerActiveDayCents, 940);
      expect(snapshot.summary.averagePerCalendarDayCents, 152);

      // M4 categories: supermarket 3200c (6809 bps), coffee 1500c (3191 bps).
      expect(snapshot.categories.map((c) => c.categoryId), [
        'supermarket',
        'coffee',
      ]);

      // M5 small recurring: 4 coffee records <= 1000c across 4 days, 1500c -> qualifies.
      expect(snapshot.smallRecurring.expenseCount, 4);
      expect(snapshot.smallRecurring.distinctDaysCount, 4);
      expect(snapshot.smallRecurring.totalSpentCents, 1500);
      expect(snapshot.smallRecurring.qualifiesAsRecurringPattern, isTrue);

      // M6 truncated comparison (Mar 1..28 = 4200c vs Feb 1..28 = 3000c -> +1200c, exact +40%).
      expect(snapshot.comparison.status, HabitComparisonStatus.available);
      expect(snapshot.comparison.isTruncatedForEqualDuration, isTrue);
      expect(snapshot.comparison.deltaCents, 1200);
      expect(snapshot.comparison.changeBasisPoints, 4000);

      // M7 merchant recurrence: Φούρνος (4 records, 4 days, 1500c).
      expect(snapshot.recurringMerchants.single.displayName, 'Φούρνος');
      expect(snapshot.recurringMerchants.single.expenseCount, 4);
      expect(snapshot.excludedFutureExpenseCount, 1);

      // Insights: Increase (exact +40% truncated), SmallRecurring, CategoryConcentration (supermarket 68% approximate).
      // Rule 4 requires >= 2 entries in top category (supermarket has only 1), so Rule 4 is suppressed and Rule 5 (Φούρνος) is #3!
      expect(snapshot.insightAvailability, HabitsInsightAvailability.available);
      expect(snapshot.insights.map((i) => i.type), [
        BehavioralInsightType.periodSpendingIncrease,
        BehavioralInsightType.smallRecurringSpending,
        BehavioralInsightType.recurringMerchant,
      ]);
      expect(snapshot.insights[0].observation, contains('αυξημένο κατά 40% (12 €)'));
      expect(snapshot.insights[0].observation, contains('1/3/2026 – 28/3/2026'));
      expect(snapshot.insights[0].observation, contains('1/2/2026 – 28/2/2026'));
      // No entry-method or GPS inference leaked into insights.
      for (final insight in snapshot.insights) {
        expect(insight.observation, isNot(contains('GPS')));
        expect(insight.observation, isNot(contains('φων')));
        expect(insight.observation, isNot(contains('κάμερ')));
      }

      // Caller-owned database remains usable and zero mutations occurred across all 3 tables.
      expect((await deps.expenses.getAll()).length, fixtures.length);
      expect((await deps.budgets.getByMonth(2026, 3)).single.monthlyLimitCents, 20000);
      expect((await deps.placeRules.getAll()).single.placeLabel, 'Κεντρική Καφετέρια');
    });

    test('reflects committed insert, update, and delete on subsequent reloads', () async {
      final (deps, _, _) = await openIsolatedDeps('mutations');
      final loader = HabitsSnapshotLoader(
        expenseSource: RepositoryHabitsExpenseSource.fromDependencies(deps),
      );
      final period = HabitsPeriod.resolve(
        kind: HabitsPeriodKind.last7Days,
        referenceDate: DateTime(2026, 4, 10),
      );

      expect((await loader.loadSnapshot(period: period)).isEmpty, isTrue);

      // 1. Insert -> reload reflects new record.
      final inserted = _expense(
        id: 'm1',
        cents: 450,
        category: 'coffee',
        merchant: 'Καφέ Αγορά',
        date: DateTime(2026, 4, 8),
      );
      await deps.expenses.insert(inserted);
      final afterInsert = await loader.loadSnapshot(period: period);
      expect(afterInsert.summary.totalSpentCents, 450);
      expect(afterInsert.summary.recordedExpenseCount, 1);

      // 2. Update -> reload reflects edited amount & category.
      final updated = inserted.copyWith(
        amountCents: 1250,
        categoryId: 'food',
        updatedAt: DateTime.utc(2026, 4, 8, 12),
      );
      expect(await deps.expenses.update(updated), isTrue);
      final afterUpdate = await loader.loadSnapshot(period: period);
      expect(afterUpdate.summary.totalSpentCents, 1250);
      expect(afterUpdate.categories.single.categoryId, 'food');

      // 3. Delete -> reload returns empty state.
      expect(await deps.expenses.deleteById('m1'), isTrue);
      final afterDelete = await loader.loadSnapshot(period: period);
      expect(afterDelete.isEmpty, isTrue);
      expect(afterDelete.insightAvailability, HabitsInsightAvailability.empty);
    });

    test('maps closed database to sanitized readFailed and unknown persisted category to invalidPersistedData', () async {
      // Closed database test.
      final closedDir = await Directory.systemTemp.createTemp('ovolo_habits_closed_');
      final closedPath = p.join(closedDir.path, 'closed.db');
      addTearDown(() {
        if (closedDir.existsSync()) closedDir.deleteSync(recursive: true);
      });
      final closedDeps = await AppDependencies.open(
        factory: databaseFactoryFfi,
        path: closedPath,
      );
      final closedLoader = HabitsSnapshotLoader(
        expenseSource: RepositoryHabitsExpenseSource.fromDependencies(closedDeps),
      );
      await closedDeps.close();

      final period = HabitsPeriod.resolve(
        kind: HabitsPeriodKind.last7Days,
        referenceDate: DateTime(2026, 4, 10),
      );
      await expectLater(
        closedLoader.loadSnapshot(period: period),
        throwsA(
          isA<HabitsDataException>()
              .having((e) => e.kind, 'kind', HabitsDataFailureKind.readFailed)
              .having(
                (e) => e.toString(),
                'sanitized',
                allOf(
                  isNot(contains(closedPath)),
                  isNot(contains('closed.db')),
                ),
              ),
        ),
      );

      // Invalid persisted category on untouched production schema.
      // Production CHECK allows any non-blank text category_id; ExpenseMapper rejects unknown IDs with FormatException.
      final (malformedDeps, _, malformedPath) = await openIsolatedDeps('malformed');
      final rawDb = await databaseFactoryFfi.openDatabase(malformedPath);
      addTearDown(rawDb.close);
      await rawDb.rawInsert('''
        INSERT INTO expenses (
          id, amount_cents, merchant, category_id, expense_date,
          entry_method, latitude, longitude, created_at_us, updated_at_us
        ) VALUES (
          'bad-1', 500, 'Μυστικό Κατάστημα', 'legacy_unknown_category',
          '2026-04-08', 'manual', NULL, NULL, 1775606400000000, 1775606400000000
        )
      ''');

      final malformedLoader = HabitsSnapshotLoader(
        expenseSource: RepositoryHabitsExpenseSource.fromDependencies(malformedDeps),
      );
      await expectLater(
        malformedLoader.loadSnapshot(period: period),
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
                allOf(
                  isNot(contains('legacy_unknown_category')),
                  isNot(contains('Μυστικό Κατάστημα')),
                  isNot(contains(malformedPath)),
                ),
              ),
        ),
      );
    });

    test('computes deterministic exact results on a persisted 185-row integration dataset', () async {
      final (deps, _, _) = await openIsolatedDeps('large_185');
      final ref = DateTime(2026, 4, 30);
      final period = HabitsPeriod.resolve(
        kind: HabitsPeriodKind.last30Days,
        referenceDate: ref,
      );

      var seq = 0;
      // Previous 30 days (Mar 2..Mar 31): 90 rows, 3000c/day -> 90,000c.
      for (var offset = 59; offset >= 30; offset--) {
        final day = DateTime(ref.year, ref.month, ref.day - offset);
        await deps.expenses.insert(_expense(id: 'e${seq++}', cents: 500, category: 'coffee', merchant: 'Καφέ Κέντρο', date: day));
        await deps.expenses.insert(_expense(id: 'e${seq++}', cents: 1000, category: 'food', merchant: 'Φούρνος Πλατείας', date: day));
        await deps.expenses.insert(_expense(id: 'e${seq++}', cents: 1500, category: 'supermarket', merchant: 'Σούπερ Μάρκετ', date: day));
      }
      // Current 30 days (Apr 1..Apr 30): 90 rows, 3600c/day -> 108,000c (exact +20%).
      for (var offset = 29; offset >= 0; offset--) {
        final day = DateTime(ref.year, ref.month, ref.day - offset);
        await deps.expenses.insert(_expense(id: 'e${seq++}', cents: 300, category: 'coffee', merchant: 'Καφέ Κέντρο', date: day));
        await deps.expenses.insert(_expense(id: 'e${seq++}', cents: 700, category: 'transportation', merchant: 'Μετρό', date: day));
        await deps.expenses.insert(_expense(id: 'e${seq++}', cents: 2600, category: 'supermarket', merchant: 'Σούπερ Μάρκετ', date: day));
      }
      // 5 future rows.
      for (var i = 1; i <= 5; i++) {
        await deps.expenses.insert(_expense(id: 'fut_$i', cents: 1000, category: 'food', merchant: 'Μελλοντικό', date: DateTime(2026, 5, i)));
      }

      final loader = HabitsSnapshotLoader(
        expenseSource: RepositoryHabitsExpenseSource.fromDependencies(deps),
      );
      final snapshot = await loader.loadSnapshot(period: period);

      expect(snapshot.summary.recordedExpenseCount, 90);
      expect(snapshot.summary.activeDaysCount, 30);
      expect(snapshot.summary.totalSpentCents, 108000);
      expect(snapshot.summary.averagePerExpenseCents, 1200);
      expect(snapshot.comparison.status, HabitComparisonStatus.available);
      expect(snapshot.comparison.deltaCents, 18000);
      expect(snapshot.comparison.changeBasisPoints, 2000);
      expect(snapshot.excludedFutureExpenseCount, 5);
      // supermarket = 78,000 / 108,000 = 72.222...% (approximate 72%).
      expect(snapshot.insights.map((i) => i.type), [
        BehavioralInsightType.periodSpendingIncrease,
        BehavioralInsightType.smallRecurringSpending,
        BehavioralInsightType.categoryConcentration,
      ]);
      expect(snapshot.insights[0].observation, contains('αυξημένο κατά 20% (180 €)'));
      expect(snapshot.insights[2].observation, contains('περίπου το 72%'));
    });
  });
}
