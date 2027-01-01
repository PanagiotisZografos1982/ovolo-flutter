import 'package:sqflite/sqflite.dart';

import '../database/budget_repository.dart';
import '../database/expense_repository.dart';
import '../database/ovolo_database.dart';
import '../database/place_rule_repository.dart';

/// Owns the application's shared database and repository instances.
final class AppDependencies {
  AppDependencies._(this._owner)
    : expenses = ExpenseRepository(_owner.database),
      budgets = BudgetRepository(_owner.database),
      placeRules = PlaceRuleRepository(_owner.database);

  final OvoloDatabase _owner;
  final ExpenseRepository expenses;
  final BudgetRepository budgets;
  final PlaceRuleRepository placeRules;
  Future<void>? _closing;

  static Future<AppDependencies> open({
    DatabaseFactory? factory,
    String? path,
  }) async {
    final owner = await OvoloDatabase.open(factory: factory, path: path);
    return AppDependencies._(owner);
  }

  /// Deletes every stored record, or nothing when any part fails.
  Future<void> deleteAllData() => _owner.database.transaction((txn) async {
    for (final table in const ['expenses', 'budgets', 'place_rules']) {
      await txn.delete(table);
    }
  });

  /// Call when all consumers have finished using the repositories.
  Future<void> close() => _closing ??= _owner.close();
}
