import 'package:sqflite/sqflite.dart';

import '../models/place_rule.dart';
import 'place_rule_mapper.dart';

/// Uses a caller-owned connection for saved place rules.
final class PlaceRuleRepository {
  PlaceRuleRepository(this._database);

  final Database _database;

  Future<void> insert(PlaceRule rule) async {
    await _database.insert(
      'place_rules',
      PlaceRuleMapper.toMap(rule),
      conflictAlgorithm: ConflictAlgorithm.abort,
    );
  }

  Future<PlaceRule?> getById(String id) async {
    final rows = await _database.query(
      'place_rules',
      where: 'id = ?',
      whereArgs: [id],
      limit: 1,
    );
    return rows.isEmpty ? null : PlaceRuleMapper.fromMap(rows.single);
  }

  Future<List<PlaceRule>> getAll() => _query();

  Future<List<PlaceRule>> getEnabled() => _query('is_enabled = ?', [1]);

  Future<bool> update(PlaceRule rule) async {
    final row = PlaceRuleMapper.toMap(rule)..remove('id');
    final count = await _database.update(
      'place_rules',
      row,
      where: 'id = ?',
      whereArgs: [rule.id],
      conflictAlgorithm: ConflictAlgorithm.abort,
    );
    return count == 1;
  }

  Future<bool> deleteById(String id) async {
    final count = await _database.delete(
      'place_rules',
      where: 'id = ?',
      whereArgs: [id],
    );
    return count == 1;
  }

  Future<List<PlaceRule>> _query([String? where, List<Object?>? args]) async {
    final rows = await _database.query(
      'place_rules',
      where: where,
      whereArgs: args,
      orderBy: 'place_label ASC, id ASC',
    );
    return rows.map(PlaceRuleMapper.fromMap).toList();
  }
}
