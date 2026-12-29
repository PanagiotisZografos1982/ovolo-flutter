import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ovolo/core/database/ovolo_database.dart';
import 'package:ovolo/core/database/place_rule_mapper.dart';
import 'package:ovolo/core/database/place_rule_repository.dart';
import 'package:ovolo/core/models/place_rule.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  late Database db;
  late PlaceRuleRepository repository;

  setUp(() async {
    final owner = await OvoloDatabase.open(
      factory: databaseFactoryFfi,
      path: inMemoryDatabasePath,
    );
    addTearDown(owner.close);
    db = owner.database;
    repository = PlaceRuleRepository(db);
  });

  PlaceRule rule(
    String id, {
    String label = 'Πλατεία',
    bool enabled = true,
    String? category,
  }) => PlaceRule(
    id: id,
    placeLabel: label,
    latitude: 0,
    longitude: 180,
    radiusMeters: 12.5,
    categoryId: category,
    isEnabled: enabled,
  );

  test('inserts and retrieves every field with literal IDs', () async {
    final original = rule("  ' OR 1=1 --  ", category: 'coffee');
    await repository.insert(original);
    expect(
      (await db.query('place_rules')).single,
      PlaceRuleMapper.toMap(original),
    );
    final restored = (await repository.getById(original.id))!;
    expect(PlaceRuleMapper.toMap(restored), PlaceRuleMapper.toMap(original));
    expect(await repository.getById(original.id.trim()), isNull);
  });

  test('empty queries and missing IDs', () async {
    expect(await repository.getAll(), isEmpty);
    expect(await repository.getEnabled(), isEmpty);
    expect(await repository.getById('missing'), isNull);
    expect(await repository.update(rule('missing')), isFalse);
    expect(await repository.deleteById('missing'), isFalse);
    expect(await repository.getAll(), isEmpty);
  });

  test('orders by label then ID and filters enabled rules', () async {
    await repository.insert(rule('z', label: 'Alpha'));
    await repository.insert(rule('b', label: 'Beta'));
    await repository.insert(rule('a', label: 'Alpha'));
    await repository.insert(rule('disabled', label: 'Alpha', enabled: false));
    expect((await repository.getAll()).map((r) => r.id), [
      'a',
      'disabled',
      'z',
      'b',
    ]);
    expect((await repository.getEnabled()).map((r) => r.id), ['a', 'z', 'b']);
  });

  test('updates every editable field and preserves other rules', () async {
    final original = rule('target', category: 'coffee');
    final other = rule('other');
    await repository.insert(original);
    await repository.insert(other);
    final edited = original.copyWith(
      placeLabel: 'Updated',
      latitude: -90,
      longitude: 0,
      radiusMeters: 0.125,
      categoryId: () => null,
      isEnabled: false,
    );
    expect(await repository.update(edited), isTrue);
    expect(await repository.update(edited), isTrue);
    expect(await db.query('place_rules', orderBy: 'id'), [
      PlaceRuleMapper.toMap(other),
      PlaceRuleMapper.toMap(edited),
    ]);
    expect((await repository.getEnabled()).map((r) => r.id), ['other']);
    expect(
      await repository.update(
        edited.copyWith(isEnabled: true, categoryId: () => 'food'),
      ),
      isTrue,
    );
    expect((await repository.getById('target'))!.categoryId, 'food');
    expect(
      (await repository.getEnabled()).map((r) => r.id),
      contains('target'),
    );
  });

  test('duplicate ID aborts and preserves original', () async {
    final original = rule('same');
    await repository.insert(original);
    await expectLater(
      repository.insert(rule('same', enabled: false)),
      throwsA(isA<DatabaseException>()),
    );
    expect(await db.query('place_rules'), [PlaceRuleMapper.toMap(original)]);
  });

  test('deletes only the matching literal ID', () async {
    final other = rule('other');
    final target = rule("' OR 1=1 --");
    await repository.insert(other);
    await repository.insert(target);
    expect(await repository.deleteById(target.id), isTrue);
    expect(await repository.getById(target.id), isNull);
    expect(await repository.deleteById(target.id), isFalse);
    expect(await db.query('place_rules'), [PlaceRuleMapper.toMap(other)]);
  });

  test('invalid model edits fail before writing', () async {
    final original = rule('target');
    await repository.insert(original);
    expect(() => original.copyWith(radiusMeters: 0), throwsArgumentError);
    expect(() => original.copyWith(latitude: double.nan), throwsArgumentError);
    expect(
      () => original.copyWith(categoryId: () => 'unknown'),
      throwsArgumentError,
    );
    expect(await db.query('place_rules'), [PlaceRuleMapper.toMap(original)]);
  });

  test('malformed stored categories propagate through every read', () async {
    final row = PlaceRuleMapper.toMap(rule('invalid'));
    await db.insert('place_rules', {...row, 'category_id': 'unknown'});
    await expectLater(repository.getById('invalid'), throwsFormatException);
    await expectLater(repository.getAll(), throwsFormatException);
    await expectLater(repository.getEnabled(), throwsFormatException);
  });

  test('CRUD preserves expenses and budgets with the same ID', () async {
    const expense = {
      'id': 'shared',
      'amount_cents': 100,
      'merchant': 'Coffee',
      'category_id': 'coffee',
      'expense_date': '2026-05-01',
      'entry_method': 'manual',
      'latitude': null,
      'longitude': null,
      'created_at_us': 1,
      'updated_at_us': 1,
    };
    const budget = {
      'id': 'shared',
      'year': 2026,
      'month': 5,
      'category_id': null,
      'monthly_limit_cents': 1000,
    };
    await db.insert('expenses', expense);
    await db.insert('budgets', budget);
    final original = rule('shared');
    await repository.insert(original);
    expect(
      await repository.update(original.copyWith(isEnabled: false)),
      isTrue,
    );
    expect(await repository.deleteById(original.id), isTrue);
    expect(await db.query('expenses'), [expense]);
    expect(await db.query('budgets'), [budget]);
    expect(db.isOpen, isTrue);
  });

  test('persists edits across closing and reopening a file database', () async {
    final directory = await Directory.systemTemp.createTemp(
      'ovolo_place_rule_',
    );
    addTearDown(() => directory.delete(recursive: true));
    final path = p.join(directory.path, 'ovolo.db');
    final original = rule('persisted');
    final edited = original.copyWith(placeLabel: 'New label', isEnabled: false);
    final first = await OvoloDatabase.open(
      factory: databaseFactoryFfi,
      path: path,
    );
    try {
      final writer = PlaceRuleRepository(first.database);
      await writer.insert(original);
      expect(await writer.update(edited), isTrue);
    } finally {
      await first.close();
    }
    final second = await OvoloDatabase.open(
      factory: databaseFactoryFfi,
      path: path,
    );
    addTearDown(second.close);
    final restored = (await PlaceRuleRepository(second.database)
        .getById(original.id))!;
    expect(PlaceRuleMapper.toMap(restored), PlaceRuleMapper.toMap(edited));
  });
}
