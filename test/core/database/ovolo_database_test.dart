import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ovolo/core/database/ovolo_database.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

const records = <String, Map<String, Object?>>{
  'expenses': {
    'id': 'e1',
    'amount_cents': 125,
    'merchant': 'Cafe',
    'category_id': 'coffee',
    'expense_date': '2026-12-28',
    'entry_method': 'manual',
    'latitude': null,
    'longitude': null,
    'created_at_us': 100,
    'updated_at_us': 100,
  },
  'budgets': {
    'id': 'b1',
    'year': 2026,
    'month': 12,
    'category_id': null,
    'monthly_limit_cents': 0,
  },
  'place_rules': {
    'id': 'p1',
    'place_label': 'Cafe',
    'latitude': 0.0,
    'longitude': 0.0,
    'radius_meters': 12.5,
    'category_id': 'coffee',
    'is_enabled': 0,
  },
};

void main() {
  sqfliteFfiInit();

  Future<OvoloDatabase> open([String path = inMemoryDatabasePath]) async {
    final owner = await OvoloDatabase.open(
      factory: databaseFactoryFfi,
      path: path,
    );
    addTearDown(() async {
      if (owner.database.isOpen) await owner.close();
    });
    return owner;
  }

  Future<String> temporaryDirectory() async {
    final dir = await Directory.systemTemp.createTemp('ovolo_test_');
    addTearDown(() async {
      await dir.delete(recursive: true);
    });
    return dir.path;
  }

  Future<String> temporaryPath() async =>
      p.join(await temporaryDirectory(), 'explicit.db');

  Future<Database> raw(String path) async {
    final db = await databaseFactoryFfi.openDatabase(
      path,
      options: OpenDatabaseOptions(singleInstance: false),
    );
    addTearDown(() async {
      if (db.isOpen) await db.close();
    });
    return db;
  }

  Future<void> insertRecords(Database db) async {
    for (final entry in records.entries) {
      await db.insert(entry.key, entry.value);
    }
  }

  Future<void> checkRecords(Database db) async {
    for (final entry in records.entries) {
      expect(await db.query(entry.key), [entry.value]);
    }
  }

  test('opens a private version 1 database and closes it explicitly', () async {
    final owner = await open();
    expect(owner.database.isOpen, isTrue);
    expect(await owner.database.getVersion(), 1);
    await owner.close();
    expect(owner.database.isOpen, isFalse);
  });

  test(
    'default path uses the factory directory and persists ovolo.db',
    () async {
      final directory = await temporaryDirectory();
      final factory = databaseFactoryFfi.sandbox(path: directory);
      final expectedPath = p.join(directory, 'ovolo.db');

      final first = await OvoloDatabase.open(factory: factory);
      try {
        expect(first.database.isOpen, isTrue);
        expect(first.database.path, expectedPath);
        await insertRecords(first.database);
      } finally {
        await first.close();
      }

      expect(await File(expectedPath).exists(), isTrue);
      final reopened = await OvoloDatabase.open(factory: factory);
      try {
        expect(reopened.database.path, expectedPath);
        await checkRecords(reopened.database);
      } finally {
        await reopened.close();
      }
    },
  );

  test('foreign keys are enabled', () async {
    final db = (await open()).database;
    expect((await db.rawQuery('PRAGMA foreign_keys')).single.values.single, 1);
  });

  test('creates all three empty application tables', () async {
    final db = (await open()).database;
    for (final table in records.keys) {
      expect(await db.query(table), isEmpty);
    }
  });

  test('creates both expense indexes', () async {
    final db = (await open()).database;
    final indexes = await db.rawQuery('PRAGMA index_list(expenses)');
    expect(
      indexes.map((i) => i['name']),
      containsAll(['idx_expenses_date', 'idx_expenses_category_date']),
    );
  });

  test('creates both partial unique budget indexes', () async {
    final db = (await open()).database;
    final indexes = await db.rawQuery('PRAGMA index_list(budgets)');
    expect(
      indexes
          .where((i) => i['unique'] == 1 && i['partial'] == 1)
          .map((i) => i['name']),
      unorderedEquals(['ux_budgets_total_month', 'ux_budgets_category_month']),
    );
  });

  test(
    'accepts valid records in all tables and isolates memory connections',
    () async {
      final first = (await open()).database;
      await insertRecords(first);
      final second = (await open()).database;
      expect(await second.query('expenses'), isEmpty);
      await checkRecords(first);
    },
  );

  test(
    'uses the explicit file and reopens version 1 without recreating tables',
    () async {
      final path = await temporaryPath();
      final first = await open(path);
      await insertRecords(first.database);
      await first.close();
      expect(await File(path).exists(), isTrue);
      final reopened = (await open(path)).database;
      expect(await reopened.getVersion(), 1);
      expect(
        (await reopened.rawQuery('PRAGMA foreign_keys')).single.values.single,
        1,
      );
      await checkRecords(reopened);
    },
  );

  for (final version in [0, 2]) {
    test(
      'rejects existing schema version $version without changing data',
      () async {
        final path = await temporaryPath();
        final original = await raw(path);
        await original.execute('CREATE TABLE saved (value TEXT)');
        await original.insert('saved', {'value': 'keep'});
        await original.setVersion(version);
        await original.close();
        await expectLater(open(path), throwsUnsupportedError);
        expect(await File(path).exists(), isTrue);
        final preserved = await raw(path);
        expect(await preserved.getVersion(), version);
        expect(await preserved.query('saved'), [
          {'value': 'keep'},
        ]);
        expect(
          await preserved.rawQuery(
            "SELECT name FROM sqlite_master WHERE type = 'table'",
          ),
          [
            {'name': 'saved'},
          ],
        );
      },
    );
  }

  test(
    'creation failure propagates and rolls back schema and version',
    () async {
      final path = await temporaryPath();
      final factory = _FailingFactory();
      await expectLater(
        OvoloDatabase.open(factory: factory, path: path),
        throwsA(same(factory.failure)),
      );
      final db = await raw(path);
      expect(await db.getVersion(), 0);
      expect(
        await db.rawQuery(
          "SELECT name FROM sqlite_master WHERE type IN ('table', 'index')",
        ),
        isEmpty,
      );
      await db.close();
      final retry = await open(path);
      expect(await retry.database.getVersion(), 1);
    },
  );
}

/// Injects a failure after the real creation callback, before SQLite commits.
class _FailingFactory extends Fake implements DatabaseFactory {
  final failure = StateError('Simulated initialization failure');

  @override
  Future<Database> openDatabase(String path, {OpenDatabaseOptions? options}) {
    final original = options!;
    return databaseFactoryFfi.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: original.version,
        singleInstance: original.singleInstance,
        onConfigure: original.onConfigure,
        onCreate: (db, version) async {
          await original.onCreate!(db, version);
          throw failure;
        },
      ),
    );
  }
}
