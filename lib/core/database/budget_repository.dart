import 'package:sqflite/sqflite.dart';

import '../models/budget.dart';
import 'budget_mapper.dart';

/// Uses a caller-owned connection for monthly budgets.
final class BudgetRepository {
  BudgetRepository(this._database);

  final Database _database;

  Future<void> insert(Budget budget) async {
    await _database.insert(
      'budgets',
      BudgetMapper.toMap(budget),
      conflictAlgorithm: ConflictAlgorithm.abort,
    );
  }

  Future<Budget?> getById(String id) async {
    final rows = await _database.query(
      'budgets',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return rows.isEmpty ? null : BudgetMapper.fromMap(rows.single);
  }

  Future<bool> update(Budget budget) {
    return _database.transaction((txn) async {
      final row = BudgetMapper.toMap(budget);
      final rows = await txn.query(
        'budgets',
        where: 'id = ?',
        whereArgs: [budget.id],
      );
      if (rows.isEmpty) return false;

      final stored = BudgetMapper.fromMap(rows.single);
      if (stored.year != budget.year ||
          stored.month != budget.month ||
          stored.categoryId != budget.categoryId) {
        throw StateError('Cannot change budget year, month or categoryId');
      }

      final count = await txn.update(
        'budgets',
        {'monthly_limit_cents': row['monthly_limit_cents']},
        where: 'id = ?',
        whereArgs: [budget.id],
      );
      return count == 1;
    });
  }

  Future<bool> deleteById(String id) async {
    final count = await _database.delete(
      'budgets',
      where: 'id = ?',
      whereArgs: [id],
    );
    return count == 1;
  }

  Future<List<Budget>> getByMonth(int year, int month) async {
    if (year < 1) {
      throw RangeError.range(year, 1, null, 'year');
    }
    RangeError.checkValueInInterval(month, 1, 12, 'month');

    final rows = await _database.query(
      'budgets',
      where: 'year = ? AND month = ?',
      whereArgs: [year, month],
      orderBy: 'category_id IS NOT NULL ASC, category_id ASC, id ASC',
    );
    return rows.map(BudgetMapper.fromMap).toList();
  }
}
