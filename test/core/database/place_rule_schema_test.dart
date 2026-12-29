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
    await db.transaction(DatabaseSchema.createPlaceRules);
  });

  const row = <String, Object?>{
    'id': 'place-1',
    'place_label': 'Central Market',
    'latitude': 38.0,
    'longitude': 23.0,
    'radius_meters': 75.0,
    'category_id': null,
    'is_enabled': 1,
  };

  Future<void> reject(Map<String, Object?> changes) async {
    await expectLater(
      db.insert('place_rules', {...row, ...changes}),
      throwsA(isA<DatabaseException>()),
    );
  }

  Future<void> roundTrip(Map<String, Object?> changes) async {
    final data = {...row, ...changes};
    await db.insert('place_rules', data);
    expect((await db.query('place_rules')).single, data);
  }

  test(
    'columns, nullability, primary key and defaults match the contract',
    () async {
      final columns = await db.rawQuery('PRAGMA table_info(place_rules)');
      expect(
        {
          for (final c in columns)
            c['name']: (c['type'], c['notnull'], c['pk']),
        },
        {
          'id': ('TEXT', 1, 1),
          'place_label': ('TEXT', 1, 0),
          'latitude': ('REAL', 1, 0),
          'longitude': ('REAL', 1, 0),
          'radius_meters': ('REAL', 1, 0),
          'category_id': ('TEXT', 0, 0),
          'is_enabled': ('INTEGER', 1, 0),
        },
      );
      expect(columns.map((c) => c['dflt_value']), everyElement(isNull));
    },
  );

  test('no place rules are seeded', () async {
    expect(await db.query('place_rules'), isEmpty);
  });

  for (final flag in [0, 1]) {
    test('preserves is_enabled = $flag and a null category', () async {
      await roundTrip({'is_enabled': flag});
    });
  }

  for (final (lat, lon) in [(0.0, 0.0), (-90.0, -180.0), (90.0, 180.0)]) {
    test('preserves coordinates ($lat, $lon)', () async {
      await roundTrip({'latitude': lat, 'longitude': lon});
    });
  }

  test('rejects latitude outside the inclusive bounds', () async {
    for (final value in [-90.01, 90.01]) {
      await reject({'latitude': value});
    }
  });

  test('rejects longitude outside the inclusive bounds', () async {
    for (final value in [-180.01, 180.01]) {
      await reject({'longitude': value});
    }
  });

  for (final field in ['latitude', 'longitude', 'radius_meters']) {
    test('rejects missing, nonnumeric or nonfinite $field', () async {
      for (final value in [
        null,
        'invalid',
        double.nan,
        double.infinity,
        double.negativeInfinity,
      ]) {
        await reject({field: value});
      }
    });
  }

  test('rejects nonpositive radii even for disabled rules', () async {
    for (final radius in [0.0, -0.5]) {
      await reject({'radius_meters': radius, 'is_enabled': 0});
    }
  });

  for (final radius in [0.125, double.maxFinite]) {
    test('preserves finite radius $radius', () async {
      await roundTrip({'radius_meters': radius});
    });
  }

  for (final category in ['uncategorized', 'coffee']) {
    test('preserves explicit $category association', () async {
      await roundTrip({'category_id': category});
    });
  }

  test('rejects blank and padded category IDs', () async {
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

  for (final field in ['id', 'place_label']) {
    test('rejects blank or null $field', () async {
      for (final value in [null, '', '  ', '\t\n', '\u00a0']) {
        await reject({field: value});
      }
    });
  }

  test('rejects invalid enabled flags', () async {
    for (final value in [2, -1, 0.5, 'true', 'false', '', null]) {
      await reject({'is_enabled': value});
    }
  });

  test('requires an explicit enabled flag', () async {
    final missing = {...row}..remove('is_enabled');
    await expectLater(
      db.insert('place_rules', missing),
      throwsA(isA<DatabaseException>()),
    );
  });

  test('duplicate primary key leaves the original rule unchanged', () async {
    await db.insert('place_rules', row);
    await reject({'place_label': 'Duplicate', 'is_enabled': 0});
    expect(await db.query('place_rules'), [row]);
  });
}
