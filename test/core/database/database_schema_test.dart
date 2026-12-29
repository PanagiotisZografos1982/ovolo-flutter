import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ovolo/core/database/database_schema.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  late Database db;

  setUp(() async {
    db = await databaseFactoryFfi.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(singleInstance: false),
    );
    addTearDown(db.close);
    await db.transaction(DatabaseSchema.createExpenses);
  });

  const row = <String, Object?>{
    'id': 'expense-1',
    'amount_cents': 1299,
    'merchant': 'Καφές',
    'category_id': 'coffee',
    'expense_date': '2024-02-29',
    'entry_method': 'manual',
    'latitude': null,
    'longitude': null,
    'created_at_us': 1709200000000000,
    'updated_at_us': 1709200000000000,
  };

  Future<void> reject(Map<String, Object?> changes) async {
    await expectLater(
      db.insert('expenses', {...row, ...changes}),
      throwsA(isA<DatabaseException>()),
    );
  }

  for (final field in [
    'id',
    'merchant',
    'category_id',
    'expense_date',
    'entry_method',
  ]) {
    test('rejects a BLOB containing valid text in $field', () async {
      final value = row[field] as String;
      final bytes = utf8.encode(value);
      expect(
        (await db.rawQuery('SELECT typeof(?)', [bytes])).single.values.single,
        'blob',
      );
      await reject({field: bytes});
    });
  }

  test('creates only expenses with no initial data', () async {
    final tables = await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type = 'table' AND name NOT LIKE 'sqlite_%'",
    );
    expect(tables, [
      {'name': 'expenses'},
    ]);
    expect(await db.query('expenses'), isEmpty);
  });

  test(
    'columns, types, required fields and primary key match the contract',
    () async {
      final columns = await db.rawQuery('PRAGMA table_info(expenses)');
      expect(
        {
          for (final c in columns)
            c['name']: (c['type'], c['notnull'], c['pk']),
        },
        {
          'id': ('TEXT', 1, 1),
          'amount_cents': ('INTEGER', 1, 0),
          'merchant': ('TEXT', 1, 0),
          'category_id': ('TEXT', 1, 0),
          'expense_date': ('TEXT', 1, 0),
          'entry_method': ('TEXT', 1, 0),
          'latitude': ('REAL', 0, 0),
          'longitude': ('REAL', 0, 0),
          'created_at_us': ('INTEGER', 1, 0),
          'updated_at_us': ('INTEGER', 1, 0),
        },
      );
    },
  );

  test('indexes cover date and category followed by date', () async {
    final indexes = await db.rawQuery('PRAGMA index_list(expenses)');
    expect(
      indexes.map((i) => i['name']),
      containsAll(['idx_expenses_date', 'idx_expenses_category_date']),
    );
    for (final name in ['idx_expenses_date', 'idx_expenses_category_date']) {
      final columns = await db.rawQuery('PRAGMA index_info($name)');
      expect(
        columns.map((c) => c['name']),
        name == 'idx_expenses_date'
            ? ['expense_date']
            : ['category_id', 'expense_date'],
      );
    }
  });

  for (final method in ['manual', 'camera', 'voice']) {
    test('round trips a valid $method expense without GPS', () async {
      final data = {...row, 'entry_method': method};
      await db.insert('expenses', data);
      expect((await db.query('expenses')).single, data);
    });
  }

  test('rejects duplicate primary keys', () async {
    await db.insert('expenses', row);
    await reject({'merchant': 'Duplicate'});
    expect((await db.query('expenses')).single, row);
  });

  test('rejects blank IDs, merchants and categories', () async {
    for (final field in ['id', 'merchant', 'category_id']) {
      for (final blank in ['', ' ', '\t\n', '\u00a0']) {
        await reject({field: blank});
      }
    }
  });

  test('rejects nonpositive, fractional and nonnumeric cents', () async {
    for (final amount in [0, -1, 1.5, 'invalid']) {
      await reject({'amount_cents': amount});
    }
  });

  test('rejects unsupported entry methods', () async {
    for (final method in ['gps', 'Manual', '']) {
      await reject({'entry_method': method});
    }
  });

  test('requires a valid YYYY-MM-DD calendar date', () async {
    for (final date in [
      '2026-2-01',
      '2026-02-29',
      '2026-13-01',
      '2026-01-01T00:00:00Z',
    ]) {
      await reject({'expense_date': date});
    }
  });

  test('rejects either coordinate alone', () async {
    await reject({'latitude': 0.0});
    await reject({'longitude': 0.0});
  });

  test('preserves zero GPS and accepts inclusive boundaries', () async {
    for (final (lat, lon) in [(0.0, 0.0), (-90.0, -180.0), (90.0, 180.0)]) {
      await db.insert('expenses', {
        ...row,
        'id': 'point-$lat',
        'latitude': lat,
        'longitude': lon,
      });
    }
    final rows = await db.query('expenses', where: 'latitude = 0');
    expect(rows.single['longitude'], 0.0);
  });

  test('rejects out-of-range GPS coordinates', () async {
    for (final sign in [-1, 1]) {
      await reject({'latitude': sign * 90.1, 'longitude': 0.0});
      await reject({'latitude': 0.0, 'longitude': sign * 180.1});
    }
  });

  test('rejects reversed timestamps', () async {
    await reject({'created_at_us': 2, 'updated_at_us': 1});
  });

  test('requires integer microsecond timestamps', () async {
    await reject({'created_at_us': 1.5});
    await reject({'updated_at_us': 'later'});
  });
}
