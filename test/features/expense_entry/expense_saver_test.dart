import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:ovolo/core/app/app_dependencies.dart';
import 'package:ovolo/core/models/expense.dart';
import 'package:ovolo/core/models/expense_draft.dart';
import 'package:ovolo/core/models/expense_entry_method.dart';
import 'package:ovolo/features/expense_entry/expense_saver.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();

  final coffee = ExpenseDraft(
    entryMethod: ExpenseEntryMethod.manual,
    amountCents: 570,
    merchant: 'Καφενείο',
    categoryId: 'coffee',
    date: DateTime(2026, 12, 31),
  );

  test('stores a 5,70 coffee that can be read back', () async {
    final deps = await AppDependencies.open(
      factory: databaseFactoryFfi,
      path: inMemoryDatabasePath,
    );
    addTearDown(deps.close);

    final saved = await ExpenseSaver(insert: deps.expenses.insert).save(coffee);

    final stored = (await deps.expenses.getAll()).single;
    expect(stored.id, saved.id);
    expect(stored.amountCents, 570);
    expect(stored.merchant, 'Καφενείο');
    expect(stored.categoryId, 'coffee');
    expect(stored.date, DateTime(2026, 12, 31));
    expect(stored.entryMethod, ExpenseEntryMethod.manual);
    expect(stored.createdAt, saved.createdAt);
    expect(stored.updatedAt, saved.updatedAt);
  });

  test('uses one UTC moment for both timestamps', () async {
    final local = DateTime(2026, 12, 31, 18, 30);
    var reads = 0;
    final saved = await ExpenseSaver(
      insert: (_) async {},
      now: () => local.add(Duration(seconds: reads++)),
    ).save(coffee);

    expect(saved.createdAt.isUtc, isTrue);
    expect(saved.createdAt, local.toUtc());
    expect(saved.updatedAt, saved.createdAt);
  });

  test('gives every expense a different 128-bit hex id', () async {
    final saver = ExpenseSaver(insert: (_) async {});
    final ids = {for (var i = 0; i < 100; i++) (await saver.save(coffee)).id};

    expect(ids, hasLength(100));
    expect(ids, everyElement(matches(RegExp(r'^[0-9a-f]{32}$'))));
  });

  test('a second call while saving stores nothing more', () async {
    final inserted = <Expense>[];
    final gate = Completer<void>();
    final saver = ExpenseSaver(
      insert: (expense) {
        inserted.add(expense);
        return gate.future;
      },
    );

    final first = saver.save(coffee);
    final second = saver.save(coffee);
    expect(second, same(first));
    gate.complete();
    await first;
    expect(inserted, hasLength(1));

    // A finished save does not block the next expense.
    await saver.save(coffee);
    expect(inserted, hasLength(2));
  });

  test('passes on a storage error and allows a retry', () async {
    final error = StateError('disk full');
    final inserted = <Expense>[];
    var fail = true;
    final saver = ExpenseSaver(
      insert: (expense) async {
        if (fail) throw error;
        inserted.add(expense);
      },
    );

    await expectLater(saver.save(coffee), throwsA(same(error)));
    fail = false;
    final saved = await saver.save(coffee);
    expect(inserted, [same(saved)]);
  });

  test('an invalid draft fails the future without storing', () async {
    final inserted = <Expense>[];
    final saver = ExpenseSaver(
      insert: (expense) async => inserted.add(expense),
    );

    // Not wrapped in a closure, so a synchronous throw would fail the test.
    final result = saver.save(coffee.copyWith(amountCents: () => null));
    await expectLater(result, throwsArgumentError);
    expect(inserted, isEmpty);

    await saver.save(coffee);
    expect(inserted, hasLength(1));
  });
}
