import 'dart:math';

import '../../core/models/expense.dart';
import '../../core/models/expense_draft.dart';

/// Confirms a draft as a new expense and stores it once.
final class ExpenseSaver {
  ExpenseSaver({
    required this._insert,
    DateTime Function()? now,
    String Function()? newId,
  }) : _now = now ?? DateTime.now,
       _newId = newId ?? _randomId;

  final Future<void> Function(Expense) _insert;
  final DateTime Function() _now;
  final String Function() _newId;
  Future<Expense>? _saving;

  /// Calls made while a save is running return that save and ignore [draft].
  ///
  /// The future fails with [ArgumentError] for an invalid draft, or with the
  /// original error when storing fails.
  Future<Expense> save(ExpenseDraft draft) =>
      // whenComplete runs after the assignment, even if _store fails at once.
      _saving ??= _store(draft).whenComplete(() {
        _saving = null;
      });

  Future<Expense> _store(ExpenseDraft draft) async {
    final timestamp = _now().toUtc();
    final expense = Expense.fromDraft(
      draft: draft,
      id: _newId(),
      createdAt: timestamp,
      updatedAt: timestamp,
    );
    await _insert(expense);
    return expense;
  }

  /// 128 random bits as 32 hex digits.
  static String _randomId() {
    final random = Random.secure();
    return [
      for (var i = 0; i < 16; i++)
        random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ].join();
  }
}
