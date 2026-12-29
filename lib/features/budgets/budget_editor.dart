import '../../core/database/budget_repository.dart';
import '../../core/models/budget.dart';

/// Blank input leaves a budget unchanged. Accept euros with a comma or dot
/// decimal separator and at most two fractional digits.
int? parseBudgetAmount(String input) {
  final value = input.trim();
  if (value.isEmpty) return null;
  final match = RegExp(r'^([0-9]+)(?:[,.]([0-9]{1,2}))?$').firstMatch(value);
  if (match == null || match.end != value.length) {
    throw const FormatException('Invalid euro amount');
  }
  final cents =
      BigInt.parse(match.group(1)!) * BigInt.from(100) +
      BigInt.parse((match.group(2) ?? '').padRight(2, '0'));
  if (cents > BigInt.from(9223372036854775807)) {
    throw const FormatException('Amount exceeds SQLite integer range');
  }
  return cents.toInt();
}

String formatBudgetAmount(int cents) {
  final remainder = cents % 100;
  return remainder == 0
      ? '${cents ~/ 100}'
      : '${cents ~/ 100},${remainder.toString().padLeft(2, '0')}';
}

/// Edits a single calendar month's limits through the shared repository.
final class BudgetEditor {
  const BudgetEditor(this.repository, this.month);

  final BudgetRepository repository;
  final DateTime month;

  Future<List<Budget>> load() => repository.getByMonth(month.year, month.month);

  /// Validates all requested changes before writing. Repository operations are
  /// individually atomic; a retry reloads existing identities before writing.
  Future<List<Budget>> save(Map<String?, int> changes) async {
    final existing = {
      for (final budget in await load()) budget.categoryId: budget,
    };
    final pending = <({Budget budget, bool insert})>[];
    for (final entry in changes.entries) {
      final stored = existing[entry.key];
      final next =
          stored?.copyWith(monthlyLimitCents: entry.value) ??
          Budget(
            id: 'budget:${month.year}:${month.month}:${entry.key ?? 'total'}',
            year: month.year,
            month: month.month,
            categoryId: entry.key,
            monthlyLimitCents: entry.value,
          );
      if (stored?.monthlyLimitCents != next.monthlyLimitCents) {
        pending.add((budget: next, insert: stored == null));
      }
    }

    for (final change in pending) {
      if (change.insert) {
        await repository.insert(change.budget);
      } else if (!await repository.update(change.budget)) {
        throw StateError('Budget disappeared during save');
      }
    }
    return load();
  }
}
