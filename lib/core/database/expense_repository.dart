import 'package:sqflite/sqflite.dart';

import '../models/expense.dart';
import '../models/expense_category.dart';
import 'expense_mapper.dart';

/// Uses a caller-owned connection for confirmed expenses.
final class ExpenseRepository {
  ExpenseRepository(this._database);

  final Database _database;

  Future<void> insert(Expense expense) async {
    final row = ExpenseMapper.toMap(expense);
    await _database.insert(
      'expenses',
      row,
      conflictAlgorithm: ConflictAlgorithm.abort,
    );
  }

  Future<Expense?> getById(String id) async {
    final rows = await _database.query(
      'expenses',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return rows.isEmpty ? null : ExpenseMapper.fromMap(rows.single);
  }

  /// Returns false only for a missing ID. Rejects changed creation metadata
  /// and timestamps older than the persisted edit with a StateError.
  Future<bool> update(Expense expense) async {
    final row = ExpenseMapper.toMap(expense);
    return _database.transaction((txn) async {
      final rows = await txn.query(
        'expenses',
        columns: ['created_at_us', 'entry_method', 'updated_at_us'],
        where: 'id = ?',
        whereArgs: [expense.id],
      );
      if (rows.isEmpty) return false;

      final stored = rows.single;
      if (row['created_at_us'] != stored['created_at_us']) {
        throw StateError('Cannot change expense createdAt');
      }
      if (row['entry_method'] != stored['entry_method']) {
        throw StateError('Cannot change expense entryMethod');
      }
      final previousUpdate = stored['updated_at_us'] as int;
      if (expense.updatedAt.microsecondsSinceEpoch < previousUpdate) {
        throw StateError(
          'Stale expense update: updatedAt precedes the stored timestamp',
        );
      }

      final count = await txn.update(
        'expenses',
        {
          'amount_cents': row['amount_cents'],
          'merchant': row['merchant'],
          'category_id': row['category_id'],
          'expense_date': row['expense_date'],
          'latitude': row['latitude'],
          'longitude': row['longitude'],
          'updated_at_us': row['updated_at_us'],
        },
        where: 'id = ? AND updated_at_us = ?',
        whereArgs: [expense.id, previousUpdate],
      );
      if (count != 1) {
        throw StateError('Expense changed during update');
      }
      return true;
    });
  }

  Future<bool> deleteById(String id) async {
    final count = await _database.delete(
      'expenses',
      where: 'id = ?',
      whereArgs: [id],
    );
    return count == 1;
  }

  Future<List<Expense>> getAll() => _query();

  Future<List<Expense>> getByMonth(int year, int month) async {
    RangeError.checkValueInInterval(year, 1, 9999, 'year');
    RangeError.checkValueInInterval(month, 1, 12, 'month');

    String firstDay(int y, int m) =>
        '${y.toString().padLeft(4, '0')}-${m.toString().padLeft(2, '0')}-01';

    final start = firstDay(year, month);
    // The final supported month has no four-digit next year.
    if (year == 9999 && month == 12) {
      return _query('expense_date BETWEEN ? AND ?', [start, '9999-12-31']);
    }
    final end = month == 12 ? firstDay(year + 1, 1) : firstDay(year, month + 1);
    return _query('expense_date >= ? AND expense_date < ?', [start, end]);
  }

  Future<List<Expense>> getByCategory(String categoryId) async {
    if (!ExpenseCategoryCatalog.containsId(categoryId)) {
      throw ArgumentError.value(
        categoryId,
        'categoryId',
        'Unknown expense category',
      );
    }
    return _query('category_id = ?', [categoryId]);
  }

  Future<List<Expense>> _query([String? where, List<Object?>? args]) async {
    final rows = await _database.query(
      'expenses',
      where: where,
      whereArgs: args,
      orderBy: 'expense_date DESC, created_at_us DESC, id ASC',
    );
    return rows.map(ExpenseMapper.fromMap).toList();
  }
}
