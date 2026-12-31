import '../../core/models/expense.dart';
import '../../core/models/expense_category.dart';
import 'parsing/receipt_text.dart';

final _dotsAndSpaces = RegExp(r'[.\s]+');

/// A category for a receipt, based on earlier expenses from the same merchant.
final class ReceiptCategorySuggestion {
  const ReceiptCategorySuggestion({
    required this.categoryId,
    required this.count,
  });

  final String categoryId;

  /// How many earlier expenses from the merchant have this category.
  final int count;
}

/// Suggests the most frequent category of [expenses] from the same [merchant].
///
/// Uncategorized expenses and unknown category IDs are ignored. Returns null
/// when nothing matches or when the first place is a tie.
ReceiptCategorySuggestion? suggestReceiptCategory(
  String? merchant,
  List<Expense> expenses,
) {
  if (merchant == null) return null;
  final key = _merchantKey(merchant);
  if (key.isEmpty) return null;

  final counts = <String, int>{};
  for (final expense in expenses) {
    final id = expense.categoryId;
    if (id == ExpenseCategoryCatalog.uncategorized.id) continue;
    if (!ExpenseCategoryCatalog.containsId(id)) continue;
    if (_merchantKey(expense.merchant) != key) continue;
    counts[id] = (counts[id] ?? 0) + 1;
  }
  if (counts.isEmpty) return null;

  final ranked = counts.entries.toList()
    ..sort((a, b) => b.value.compareTo(a.value));
  final best = ranked.first;
  if (ranked.length > 1 && ranked[1].value == best.value) return null;
  return ReceiptCategorySuggestion(categoryId: best.key, count: best.value);
}

/// The name without case, accents, Latin lookalikes, dots and spaces.
String _merchantKey(String merchant) =>
    ReceiptLine(merchant).matchText.replaceAll(_dotsAndSpaces, '');
