import 'package:flutter_test/flutter_test.dart';
import 'package:ovolo/core/database/budget_repository.dart';
import 'package:ovolo/core/database/ovolo_database.dart';
import 'package:ovolo/core/models/budget.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  late Database db;
  late BudgetRepository repository;

  setUp(() async {
    final owner = await OvoloDatabase.open(
      factory: databaseFactoryFfi,
      path: inMemoryDatabasePath,
    );
    addTearDown(owner.close);
    db = owner.database;
    repository = BudgetRepository(db);
  });

  Budget budget(
    String id, {
    int year = 2026,
    int month = 5,
    String? category,
    int cents = 1234,
  }) => Budget(
    id: id,
    year: year,
    month: month,
    categoryId: category,
    monthlyLimitCents: cents,
  );

  for (final (category, cents) in [(null, 0), ('coffee', 9007199254740993)]) {
    test('round trips category $category with $cents cents', () async {
      const id = "  Μάιος ' ? / 7  ";
      await repository.insert(budget(id, category: category, cents: cents));
      expect((await db.query('budgets')).single, {
        'id': id,
        'year': 2026,
        'month': 5,
        'category_id': category,
        'monthly_limit_cents': cents,
      });
      final result = (await repository.getById(id))!;
      expect(result.id, id);
      expect(result.year, 2026);
      expect(result.month, 5);
      expect(result.categoryId, category);
      expect(result.monthlyLimitCents, cents);
      expect(await repository.getById(id.trim()), isNull);
    });
  }

  test('missing IDs are treated as literal values', () async {
    await repository.insert(budget('existing'));
    expect(await repository.getById("' OR 1=1 --"), isNull);
  });

  for (final (name, category, duplicate) in [
    ('primary key', null, budget('first', month: 6, cents: 99)),
    ('monthly total', null, budget('second', cents: 99)),
    ('monthly category', 'food', budget('second', category: 'food', cents: 99)),
  ]) {
    test('rejects duplicate $name and preserves all rows', () async {
      await repository.insert(budget('first', category: category));
      final before = await db.query('budgets');
      await expectLater(
        repository.insert(duplicate),
        throwsA(isA<DatabaseException>()),
      );
      expect(await db.query('budgets'), before);
    });
  }

  for (final (category, cents) in [(null, 0), ('food', 9007199254740993)]) {
    test(
      'updates only the limit for category $category and accepts a repeat',
      () async {
        final original = budget('target', category: category);
        await repository.insert(original);
        await repository.insert(budget('other', category: 'coffee'));
        final before = await db.query('budgets', orderBy: 'id');
        final edited = original.copyWith(monthlyLimitCents: cents);
        expect(await repository.update(edited), isTrue);
        expect(await db.query('budgets', orderBy: 'id'), [
          before.first,
          {...before.last, 'monthly_limit_cents': cents},
        ]);
        expect(await repository.update(edited), isTrue);
        expect((await repository.getById('target'))!.monthlyLimitCents, cents);
      },
    );
  }

  for (final (field, category, edited) in [
    ('year', null, budget('target', year: 2027, cents: 1)),
    ('month', null, budget('target', month: 6, cents: 1)),
    ('category', 'food', budget('target', category: 'coffee', cents: 1)),
    (
      'total to category',
      null,
      budget('target', category: 'uncategorized', cents: 1),
    ),
    ('category to total', 'food', budget('target', cents: 1)),
  ]) {
    test('rejects a change of $field without modifying stored rows', () async {
      await repository.insert(budget('target', category: category));
      await repository.insert(budget('other', month: 7));
      final before = await db.query('budgets', orderBy: 'id');
      await expectLater(repository.update(edited), throwsStateError);
      expect(await db.query('budgets', orderBy: 'id'), before);
    });
  }

  test(
    'updating a missing ID leaves an existing monthly total intact',
    () async {
      await repository.insert(budget('existing'));
      final before = await db.query('budgets');
      expect(await repository.update(budget('missing', cents: 0)), isFalse);
      expect(await db.query('budgets'), before);
    },
  );

  test('deletes only the literal ID and returns false when missing', () async {
    const id = "' OR 1=1 --";
    await repository.insert(budget('other'));
    final before = await db.query('budgets');
    await repository.insert(budget(id, category: 'food'));
    expect(await repository.deleteById(id), isTrue);
    expect(await repository.getById(id), isNull);
    expect(await repository.deleteById(id), isFalse);
    expect(await db.query('budgets'), before);
  });

  test('returns an empty list for a month without budgets', () async {
    await repository.insert(budget('other', month: 4));
    expect(await repository.getByMonth(2026, 5), isEmpty);
  });

  test(
    'orders the total first and categories by ID within the requested period',
    () async {
      await repository.insert(budget('a', category: 'uncategorized'));
      await repository.insert(budget('b', category: 'food'));
      await repository.insert(budget('z'));
      await repository.insert(budget('c', category: 'coffee'));
      await repository.insert(budget('previous', category: 'coffee', month: 4));
      await repository.insert(
        budget('other-year', category: 'coffee', year: 2025),
      );
      final results = await repository.getByMonth(2026, 5);
      expect(results.map((b) => b.id), ['z', 'c', 'b', 'a']);
      expect(results.map((b) => b.categoryId), [
        null,
        'coffee',
        'food',
        'uncategorized',
      ]);
    },
  );

  for (final (year, month) in [(1, 1), (10000, 12)]) {
    test('retrieves month $month in year $year', () async {
      await repository.insert(budget('boundary', year: year, month: month));
      expect((await repository.getByMonth(year, month)).single.id, 'boundary');
    });
  }

  for (final (year, month) in [
    (-1, 1),
    (0, 1),
    (2026, -1),
    (2026, 0),
    (2026, 13),
  ]) {
    test('rejects year $year and month $month', () async {
      await expectLater(repository.getByMonth(year, month), throwsRangeError);
    });
  }

  test('both queries propagate unknown stored category errors', () async {
    await repository.insert(budget('valid'));
    await db.insert('budgets', {
      'id': 'invalid',
      'year': 2026,
      'month': 5,
      'category_id': 'unknown',
      'monthly_limit_cents': 100,
    });
    await expectLater(repository.getById('invalid'), throwsFormatException);
    await expectLater(repository.getByMonth(2026, 5), throwsFormatException);
  });

  test('two repositories share the connection and leave it open', () async {
    final other = BudgetRepository(db);
    await repository.insert(budget('total'));
    expect((await other.getById('total'))!.isTotal, isTrue);
    await other.insert(budget('food', category: 'food'));
    expect(await repository.getByMonth(2026, 5), hasLength(2));
    expect(db.isOpen, isTrue);
    expect(await db.query('budgets'), hasLength(2));
  });
}
