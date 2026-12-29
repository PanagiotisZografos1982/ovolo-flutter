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
    await db.transaction(DatabaseSchema.createBudgets);
  });

  const row = <String, Object?>{
    'id': 'budget-1',
    'year': 2026,
    'month': 1,
    'category_id': null,
    'monthly_limit_cents': 12345,
  };

  Future<void> reject(Map<String, Object?> changes) async {
    await expectLater(
      db.insert('budgets', {...row, ...changes}),
      throwsA(isA<DatabaseException>()),
    );
  }

  for (final field in ['id', 'category_id']) {
    test('rejects a BLOB containing valid text in $field', () async {
      final value = field == 'category_id' ? 'coffee' : 'budget-1';
      final bytes = utf8.encode(value);
      expect(
        (await db.rawQuery('SELECT typeof(?)', [bytes])).single.values.single,
        'blob',
      );
      await reject({field: bytes});
    });
  }

  test('budgets has the expected types, nullability and primary key', () async {
    final columns = await db.rawQuery('PRAGMA table_info(budgets)');
    expect(
      {for (final c in columns) c['name']: (c['type'], c['notnull'], c['pk'])},
      {
        'id': ('TEXT', 1, 1),
        'year': ('INTEGER', 1, 0),
        'month': ('INTEGER', 1, 0),
        'category_id': ('TEXT', 0, 0),
        'monthly_limit_cents': ('INTEGER', 1, 0),
      },
    );
  });

  test('both monthly indexes are partial and unique', () async {
    final indexes = await db.rawQuery('PRAGMA index_list(budgets)');
    for (final name in [
      'ux_budgets_total_month',
      'ux_budgets_category_month',
    ]) {
      final index = indexes.singleWhere((i) => i['name'] == name);
      expect(index['unique'], 1);
      expect(index['partial'], 1);
      final columns = await db.rawQuery('PRAGMA index_info($name)');
      expect(
        columns.map((c) => c['name']),
        name == 'ux_budgets_total_month'
            ? ['year', 'month']
            : ['year', 'month', 'category_id'],
      );
    }
  });

  test('no budgets are seeded', () async {
    expect(await db.query('budgets'), isEmpty);
  });

  for (final category in [null, 'food', 'uncategorized']) {
    test(
      'preserves a monthly budget for ${category ?? "all expenses"}',
      () async {
        final data = {...row, 'category_id': category};
        await db.insert('budgets', data);
        expect((await db.query('budgets')).single, data);
      },
    );
  }

  test('preserves an explicit zero limit', () async {
    await db.insert('budgets', {...row, 'monthly_limit_cents': 0});
    expect((await db.query('budgets')).single['monthly_limit_cents'], 0);
  });

  for (final category in [null, 'coffee']) {
    test(
      'duplicate ${category ?? "total"} budget cannot replace the original',
      () async {
        final original = {...row, 'category_id': category};
        await db.insert('budgets', original);
        await reject({
          'id': 'budget-2',
          'category_id': category,
          'monthly_limit_cents': 999,
        });
        expect(await db.query('budgets'), [original]);
      },
    );
  }

  test('a total and distinct categories coexist in the same month', () async {
    await db.insert('budgets', row);
    for (final category in ['food', 'coffee', 'uncategorized']) {
      await db.insert('budgets', {
        ...row,
        'id': category,
        'category_id': category,
      });
    }
    expect(await db.query('budgets'), hasLength(4));
  });

  for (final period in [
    {'month': 12},
    {'year': 2027},
  ]) {
    test(
      'total and category scopes can recur in a different ${period.keys.single}',
      () async {
        for (final category in [null, 'food']) {
          final data = {
            ...row,
            'id': 'first-$category',
            'category_id': category,
          };
          await db.insert('budgets', data);
          await db.insert('budgets', {
            ...data,
            ...period,
            'id': 'second-$category',
          });
        }
        expect(await db.query('budgets'), hasLength(4));
      },
    );
  }

  test('duplicate primary key cannot replace a different month', () async {
    await db.insert('budgets', row);
    await reject({'month': 2});
    expect(await db.query('budgets'), [row]);
  });

  test('rejects blank IDs', () async {
    for (final value in ['', ' ', '\t\n', '\u00a0']) {
      await reject({'id': value});
    }
  });

  test('accepts year one and rejects invalid years', () async {
    for (final year in [0, -1, 1.5, 'invalid']) {
      await reject({'year': year});
    }
    await db.insert('budgets', {...row, 'year': 1});
  });

  test('rejects invalid months', () async {
    for (final month in [-1, 0, 13, 1.5, 'invalid']) {
      await reject({'month': month});
    }
  });

  test('rejects negative, fractional and nonnumeric cents', () async {
    for (final value in [-1, 0.5, 'invalid']) {
      await reject({'monthly_limit_cents': value});
    }
  });

  test('rejects blank or padded category IDs without trimming', () async {
    for (final value in [
      '',
      ' ',
      '\t',
      ' food',
      'food ',
      '\nfood',
      'food\u00a0',
    ]) {
      await reject({'category_id': value});
    }
  });
}
