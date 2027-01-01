import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ovolo/core/app/app_dependencies.dart';
import 'package:ovolo/core/models/budget.dart';
import 'package:ovolo/core/models/expense.dart';
import 'package:ovolo/core/models/expense_draft.dart';
import 'package:ovolo/core/models/expense_entry_method.dart';
import 'package:ovolo/core/models/place_rule.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();

  Future<AppDependencies> open([String path = inMemoryDatabasePath]) async {
    final dependencies = await AppDependencies.open(
      factory: databaseFactoryFfi,
      path: path,
    );
    addTearDown(dependencies.close);
    return dependencies;
  }

  Future<void> insertRecords(AppDependencies deps) async {
    final timestamp = DateTime.utc(2026, 5, 1);
    await deps.expenses.insert(
      Expense.fromDraft(
        draft: ExpenseDraft(
          entryMethod: ExpenseEntryMethod.manual,
          amountCents: 125,
          merchant: 'Cafe',
          categoryId: 'coffee',
          date: DateTime(2026, 5, 1),
        ),
        id: 'expense',
        createdAt: timestamp,
        updatedAt: timestamp,
      ),
    );
    await deps.budgets.insert(
      Budget(
        id: 'budget',
        year: 2026,
        month: 5,
        categoryId: null,
        monthlyLimitCents: 1000,
      ),
    );
    await deps.placeRules.insert(
      PlaceRule(
        id: 'place',
        placeLabel: 'Cafe',
        latitude: 0,
        longitude: 0,
        radiusMeters: 12.5,
        isEnabled: true,
      ),
    );
  }

  Future<void> checkRecords(AppDependencies deps) async {
    expect((await deps.expenses.getById('expense'))!.amountCents, 125);
    expect((await deps.budgets.getById('budget'))!.monthlyLimitCents, 1000);
    expect((await deps.placeRules.getById('place'))!.radiusMeters, 12.5);
  }

  test('initializes all repositories and retains their instances', () async {
    final deps = await open();
    final expenses = deps.expenses;
    final budgets = deps.budgets;
    final places = deps.placeRules;
    await insertRecords(deps);
    await checkRecords(deps);
    expect(deps.expenses, same(expenses));
    expect(deps.budgets, same(budgets));
    expect(deps.placeRules, same(places));
  });

  group('deleteAllData', () {
    Future<Database> openRaw(String path) async {
      final db = await databaseFactoryFfi.openDatabase(
        path,
        options: OpenDatabaseOptions(singleInstance: false),
      );
      addTearDown(db.close);
      return db;
    }

    Future<String> tempPath() async {
      final directory = await Directory.systemTemp.createTemp('ovolo_delete_');
      addTearDown(() => directory.delete(recursive: true));
      return p.join(directory.path, 'ovolo.db');
    }

    test('empties every table and the app can store again', () async {
      final path = await tempPath();
      final deps = await open(path);
      await insertRecords(deps);
      final raw = await openRaw(path);
      // Reads the real tables, so a new one cannot be forgotten here.
      final tables = await raw.rawQuery('''
        SELECT name FROM sqlite_master
        WHERE type = 'table' AND name NOT GLOB 'sqlite_*'
      ''');
      for (final table in tables) {
        expect(
          await raw.query('${table['name']}'),
          isNotEmpty,
          reason: '$table',
        );
      }

      await deps.deleteAllData();

      for (final table in tables) {
        expect(await raw.query('${table['name']}'), isEmpty, reason: '$table');
      }
      await insertRecords(deps);
      await checkRecords(deps);
      await raw.close();
      await deps.close();
    });

    test('keeps everything when one table fails', () async {
      final path = await tempPath();
      final deps = await open(path);
      await insertRecords(deps);
      final raw = await openRaw(path);
      await raw.execute('''
        CREATE TRIGGER block BEFORE DELETE ON place_rules
        BEGIN SELECT RAISE(ABORT, 'blocked'); END
      ''');

      await expectLater(
        deps.deleteAllData(),
        throwsA(isA<DatabaseException>()),
      );

      await checkRecords(deps);
      await raw.close();
      await deps.close();
    });
  });

  test('close is idempotent and closes all repository access', () async {
    final deps = await open();
    final closing = deps.close();
    expect(deps.close(), same(closing));
    await closing;
    await deps.close();
    await expectLater(
      deps.expenses.getAll(),
      throwsA(isA<DatabaseException>()),
    );
    await expectLater(
      deps.budgets.getByMonth(2026, 5),
      throwsA(isA<DatabaseException>()),
    );
    await expectLater(
      deps.placeRules.getAll(),
      throwsA(isA<DatabaseException>()),
    );
  });

  test('all three repositories persist across reopening', () async {
    final directory = await Directory.systemTemp.createTemp(
      'ovolo_dependencies_',
    );
    addTearDown(() => directory.delete(recursive: true));
    final path = p.join(directory.path, 'ovolo.db');
    final first = await open(path);
    await insertRecords(first);
    await first.close();
    final second = await open(path);
    await checkRecords(second);
  });
}
