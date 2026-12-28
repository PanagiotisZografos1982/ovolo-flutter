final class ExpenseCategory {
  const ExpenseCategory._({required this.id, required this.labelKey});

  final String id;
  final String labelKey;
}

final class ExpenseCategoryCatalog {
  ExpenseCategoryCatalog._();

  static const coffee = ExpenseCategory._(
    id: 'coffee',
    labelKey: 'categoryCoffee',
  );
  static const supermarket = ExpenseCategory._(
    id: 'supermarket',
    labelKey: 'categorySupermarket',
  );
  static const food = ExpenseCategory._(id: 'food', labelKey: 'categoryFood');
  static const transportation = ExpenseCategory._(
    id: 'transportation',
    labelKey: 'categoryTransportation',
  );
  static const uncategorized = ExpenseCategory._(
    id: 'uncategorized',
    labelKey: 'categoryUncategorized',
  );

  /// Initial display order. Persist IDs independently of list position.
  static const List<ExpenseCategory> all = [
    coffee,
    supermarket,
    food,
    transportation,
    uncategorized,
  ];

  /// Matches exact IDs only. Uncategorized requires explicit selection.
  static ExpenseCategory? findById(String id) {
    for (final category in all) {
      if (category.id == id) return category;
    }
    return null;
  }

  static bool containsId(String id) => findById(id) != null;
}
