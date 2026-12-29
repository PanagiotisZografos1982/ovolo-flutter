import 'package:flutter_test/flutter_test.dart';
import 'package:ovolo/core/database/expense_mapper.dart';
import 'package:ovolo/core/database/expense_repository.dart';
import 'package:ovolo/core/database/ovolo_database.dart';
import 'package:ovolo/core/models/expense.dart';
import 'package:ovolo/core/models/expense_draft.dart';
import 'package:ovolo/core/models/expense_entry_method.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  late Database db;
  late ExpenseRepository repository;

  setUp(() async {
    final owner = await OvoloDatabase.open(
      factory: databaseFactoryFfi,
      path: inMemoryDatabasePath,
    );
    addTearDown(owner.close);
    db = owner.database;
    repository = ExpenseRepository(db);
  });

  Expense expense({
    String id = 'exp-1',
    ExpenseEntryMethod method = ExpenseEntryMethod.manual,
    String category = 'coffee',
    int cents = 9007199254740993,
    double? latitude,
    double? longitude,
    DateTime? day,
    DateTime? created,
  }) => Expense.fromDraft(
    id: id,
    draft: ExpenseDraft(
      entryMethod: method,
      merchant: '  Καφές στην πλατεία  ',
      categoryId: category,
      amountCents: cents,
      date: day ?? DateTime.utc(2024, 2, 29, 23, 59),
      latitude: latitude,
      longitude: longitude,
    ),
    createdAt:
        created ??
        DateTime.fromMicrosecondsSinceEpoch(1709200000000123, isUtc: true),
    updatedAt:
        created ??
        DateTime.fromMicrosecondsSinceEpoch(1709200000000124, isUtc: true),
  );

  for (final (method, stored) in [
    (ExpenseEntryMethod.manual, 'manual'),
    (ExpenseEntryMethod.camera, 'camera'),
    (ExpenseEntryMethod.voice, 'voice'),
  ]) {
    test('inserts one $stored row and retrieves every field', () async {
      final original = expense(method: method);
      await repository.insert(original);
      expect((await db.query('expenses')).single, {
        'id': 'exp-1',
        'amount_cents': 9007199254740993,
        'merchant': '  Καφές στην πλατεία  ',
        'category_id': 'coffee',
        'expense_date': '2024-02-29',
        'entry_method': stored,
        'latitude': null,
        'longitude': null,
        'created_at_us': 1709200000000123,
        'updated_at_us': 1709200000000124,
      });
      final result = (await repository.getById(original.id))!;
      expect(result.id, original.id);
      expect(result.amountCents, original.amountCents);
      expect(result.merchant, original.merchant);
      expect(result.categoryId, original.categoryId);
      expect(result.date, DateTime(2024, 2, 29));
      expect(result.entryMethod, method);
      expect(result.latitude, isNull);
      expect(result.longitude, isNull);
      expect(result.createdAt, original.createdAt);
      expect(result.updatedAt, original.updatedAt);
    });
  }

  for (final (lat, lon) in [(0.0, 0.0), (37.98, 23.72)]) {
    test('preserves GPS ($lat, $lon) and explicit uncategorized', () async {
      final original = expense(
        latitude: lat,
        longitude: lon,
        category: 'uncategorized',
      );
      await repository.insert(original);
      final result = (await repository.getById(original.id))!;
      expect(result.latitude, lat);
      expect(result.longitude, lon);
      expect(result.categoryId, 'uncategorized');
    });
  }

  test('matches literal IDs and returns null for missing IDs', () async {
    await repository.insert(expense());
    const quoted = "receipt's ? 1";
    expect(await repository.getById(quoted), isNull);
    await repository.insert(expense(id: quoted, cents: 5));
    expect((await repository.getById(quoted))?.amountCents, 5);
    expect(await repository.getById('unknown'), isNull);
  });

  test(
    'duplicate ID propagates a database error and preserves the original',
    () async {
      final original = expense();
      await repository.insert(original);
      await expectLater(
        repository.insert(expense(cents: 1)),
        throwsA(isA<DatabaseException>()),
      );
      expect(await db.query('expenses'), [ExpenseMapper.toMap(original)]);
    },
  );

  test(
    'mapper rejects unknown and inexact categories before writing',
    () async {
      final original = expense();
      await repository.insert(original);
      for (final category in ['travel', 'Coffee', ' coffee ']) {
        await expectLater(
          repository.insert(expense(id: 'bad', category: category)),
          throwsFormatException,
        );
      }
      expect(await db.query('expenses'), [ExpenseMapper.toMap(original)]);
    },
  );

  test('propagates a mapping error for an unknown stored category', () async {
    // SQLite permits nonblank category IDs outside the fixed Dart catalog.
    await db.insert('expenses', {
      ...ExpenseMapper.toMap(expense()),
      'category_id': 'unknown',
    });
    await expectLater(repository.getById('exp-1'), throwsFormatException);
  });

  test(
    'two repositories share the connection and leave it open for the caller',
    () async {
      final other = ExpenseRepository(db);
      await repository.insert(expense());
      expect((await other.getById('exp-1'))?.id, 'exp-1');
      await other.insert(expense(id: 'exp-2'));
      expect((await repository.getById('exp-2'))?.id, 'exp-2');
      expect(db.isOpen, isTrue);
      expect(await db.query('expenses'), hasLength(2));
    },
  );

  test('updates only the matching ID with the supplied values', () async {
    final original = expense(id: "cafe's ?", latitude: 38, longitude: 23);
    final other = expense();
    await repository.insert(original);
    await repository.insert(other);
    final edited = original.copyWith(
      merchant: 'Bakery',
      categoryId: 'food',
      amountCents: 520,
      date: DateTime(2025, 1, 1),
      latitude: () => null,
      longitude: () => null,
      updatedAt: DateTime.utc(2025, 1, 2),
    );
    expect(await repository.update(edited), isTrue);
    expect(
      ExpenseMapper.toMap((await repository.getById(original.id))!),
      ExpenseMapper.toMap(edited),
    );
    expect(
      ExpenseMapper.toMap((await repository.getById(other.id))!),
      ExpenseMapper.toMap(other),
    );
  });

  test('rejects a changed createdAt even when updatedAt is valid', () async {
    final original = expense();
    await repository.insert(original);
    final replacement = expense(created: original.updatedAt, cents: 100);
    await expectLater(
      repository.update(replacement),
      throwsA(
        isA<StateError>().having(
          (e) => e.message,
          'message',
          contains('createdAt'),
        ),
      ),
    );
    expect(await db.query('expenses'), [ExpenseMapper.toMap(original)]);
  });

  test('rejects changing the original Camera entry to Manual', () async {
    final original = expense(method: ExpenseEntryMethod.camera);
    await repository.insert(original);
    await expectLater(
      repository.update(expense(cents: 100)),
      throwsA(
        isA<StateError>().having(
          (e) => e.message,
          'message',
          contains('entryMethod'),
        ),
      ),
    );
    expect(await db.query('expenses'), [ExpenseMapper.toMap(original)]);
  });

  test(
    'a second repository cannot overwrite a newer edit with a stale snapshot',
    () async {
      final other = ExpenseRepository(db);
      final original = expense();
      await repository.insert(original);
      final snapshot = (await other.getById(original.id))!;
      final newer = original.copyWith(
        amountCents: 750,
        updatedAt: original.updatedAt.add(const Duration(microseconds: 1)),
      );
      expect(await repository.update(newer), isTrue);
      final stale = snapshot.copyWith(
        merchant: 'Older edit',
        updatedAt: snapshot.updatedAt,
      );
      await expectLater(
        other.update(stale),
        throwsA(
          isA<StateError>().having(
            (e) => e.message,
            'message',
            contains('Stale'),
          ),
        ),
      );
      expect(await db.query('expenses'), [ExpenseMapper.toMap(newer)]);
    },
  );

  test(
    'equal updatedAt allows a change while preserving creation metadata',
    () async {
      final original = expense(method: ExpenseEntryMethod.voice);
      await repository.insert(original);
      final edited = original.copyWith(
        amountCents: 225,
        updatedAt: original.updatedAt,
      );
      expect(await repository.update(edited), isTrue);
      expect(await db.query('expenses'), [
        {...ExpenseMapper.toMap(original), 'amount_cents': 225},
      ]);
    },
  );

  test('adds GPS to an expense with no prior location', () async {
    final original = expense();
    await repository.insert(original);
    final located = original.copyWith(
      latitude: () => 0.0,
      longitude: () => 23.72,
      updatedAt: original.updatedAt.add(const Duration(seconds: 1)),
    );
    expect(await repository.update(located), isTrue);
    expect(await db.query('expenses'), [ExpenseMapper.toMap(located)]);
  });

  test('an unchanged existing expense returns true', () async {
    final original = expense();
    await repository.insert(original);
    expect(await repository.update(original), isTrue);
    expect(await db.query('expenses'), [ExpenseMapper.toMap(original)]);
  });

  test('updating a missing ID returns false without inserting', () async {
    expect(await repository.update(expense()), isFalse);
    expect(await db.query('expenses'), isEmpty);
  });

  test('rejected update leaves the original intact', () async {
    final original = expense();
    await repository.insert(original);
    await expectLater(
      repository.update(expense(category: 'travel', cents: 1)),
      throwsFormatException,
    );
    expect(await db.query('expenses'), [ExpenseMapper.toMap(original)]);
  });

  test(
    'deletes only the matching expense and preserves budgets and places',
    () async {
      const id = "cafe's ?";
      await repository.insert(expense(id: id));
      final other = expense();
      await repository.insert(other);
      const budget = {
        'id': id,
        'year': 2024,
        'month': 2,
        'category_id': 'coffee',
        'monthly_limit_cents': 500,
      };
      const place = {
        'id': id,
        'place_label': 'Cafe',
        'latitude': 0.0,
        'longitude': 0.0,
        'radius_meters': 10.0,
        'category_id': 'coffee',
        'is_enabled': 1,
      };
      await db.insert('budgets', budget);
      await db.insert('place_rules', place);
      expect(await repository.deleteById(id), isTrue);
      expect(await repository.getById(id), isNull);
      expect(await db.query('expenses'), [ExpenseMapper.toMap(other)]);
      expect(await db.query('budgets'), [budget]);
      expect(await db.query('place_rules'), [place]);
    },
  );

  test('deleting a missing ID returns false', () async {
    await repository.insert(expense());
    expect(await repository.deleteById('unknown'), isFalse);
    expect(await repository.getById('exp-1'), isNotNull);
  });

  test('empty database returns empty lists', () async {
    expect(await repository.getAll(), isEmpty);
    expect(await repository.getByMonth(2024, 2), isEmpty);
    expect(await repository.getByCategory('coffee'), isEmpty);
  });

  Iterable<String> ids(List<Expense> rows) => rows.map((row) => row.id);

  test('all three lists sort by day, creation time and ascending ID', () async {
    final early = DateTime.utc(2024, 3, 1);
    final lateTime = early.add(const Duration(microseconds: 1));
    await repository.insert(expense(id: 'b', created: early));
    await repository.insert(expense(id: 'a', created: early));
    await repository.insert(expense(id: 'z', created: lateTime));
    await repository.insert(
      expense(id: 'older', day: DateTime(2024, 2, 1), created: lateTime),
    );
    const expected = ['z', 'a', 'b', 'older'];
    expect(ids(await repository.getAll()), expected);
    expect(ids(await repository.getByMonth(2024, 2)), expected);
    expect(ids(await repository.getByCategory('coffee')), expected);
  });

  test('listing preserves Greek text and every entry method', () async {
    for (final method in ExpenseEntryMethod.values) {
      await repository.insert(expense(id: method.name, method: method));
    }
    final rows = await repository.getAll();
    expect(
      rows.map((e) => e.entryMethod),
      unorderedEquals(ExpenseEntryMethod.values),
    );
    for (final row in rows) {
      expect(row.id, row.entryMethod.name);
      expect(row.merchant, '  Καφές στην πλατεία  ');
    }
  });

  test(
    'February includes both endpoints and excludes other months and years',
    () async {
      for (final day in [
        DateTime(2023, 2, 1),
        DateTime(2024, 1, 31),
        DateTime(2024, 2, 1),
        DateTime(2024, 2, 29),
        DateTime(2024, 3, 1),
      ]) {
        await repository.insert(
          expense(id: day.toIso8601String().substring(0, 10), day: day),
        );
      }
      expect(ids(await repository.getByMonth(2024, 2)), [
        '2024-02-29',
        '2024-02-01',
      ]);
      expect(await repository.getByMonth(2024, 4), isEmpty);
    },
  );

  test('December and January have disjoint bounds', () async {
    await repository.insert(expense(id: 'dec', day: DateTime(2024, 12, 31)));
    await repository.insert(expense(id: 'jan', day: DateTime(2025, 1, 1)));
    expect(ids(await repository.getByMonth(2024, 12)), ['dec']);
    expect(ids(await repository.getByMonth(2025, 1)), ['jan']);
  });

  test('month queries cover both ends of the supported year range', () async {
    await repository.insert(expense(id: 'first', day: DateTime(1, 1, 1)));
    await repository.insert(expense(id: 'nov', day: DateTime(9999, 11, 30)));
    await repository.insert(expense(id: 'dec', day: DateTime(9999, 12, 1)));
    await repository.insert(expense(id: 'last', day: DateTime(9999, 12, 31)));
    expect(ids(await repository.getByMonth(1, 1)), ['first']);
    expect(ids(await repository.getByMonth(9999, 12)), ['last', 'dec']);
  });

  test('invalid months and years throw range errors', () async {
    for (final (year, month) in [
      (0, 1),
      (10000, 1),
      (2024, 0),
      (2024, -1),
      (2024, 13),
    ]) {
      await expectLater(repository.getByMonth(year, month), throwsRangeError);
    }
  });

  test('category filter selects only exact matches across months', () async {
    await repository.insert(expense(id: 'a'));
    await repository.insert(expense(id: 'b', category: 'food'));
    await repository.insert(expense(id: 'c', day: DateTime(2025, 1, 1)));
    expect(ids(await repository.getByCategory('coffee')), ['c', 'a']);
    expect(await repository.getByCategory('uncategorized'), isEmpty);
  });

  test('unknown and inexact category filters fail', () async {
    for (final id in ['travel', 'Coffee', ' coffee ', '']) {
      await expectLater(repository.getByCategory(id), throwsArgumentError);
    }
  });

  test('every list propagates errors from malformed matching rows', () async {
    await repository.insert(expense());
    await db.insert('expenses', {
      ...ExpenseMapper.toMap(expense(id: 'bad')),
      'created_at_us': -8640000000000000001,
    });
    await expectLater(repository.getAll(), throwsFormatException);
    await expectLater(repository.getByMonth(2024, 2), throwsFormatException);
    await expectLater(
      repository.getByCategory('coffee'),
      throwsFormatException,
    );
  });
}
