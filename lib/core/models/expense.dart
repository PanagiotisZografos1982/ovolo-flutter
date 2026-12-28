import 'expense_draft.dart';
import 'expense_entry_method.dart';

/// A confirmed expense with caller-supplied identity and UTC timestamps.
final class Expense {
  Expense._({
    required ExpenseDraft draft,
    required this.id,
    required this.createdAt,
    required this.updatedAt,
  }) : amountCents = draft.amountCents!,
       merchant = draft.merchant!,
       categoryId = draft.categoryId!,
       date = draft.date!,
       entryMethod = draft.entryMethod,
       latitude = draft.latitude,
       longitude = draft.longitude;

  /// Throws [ArgumentError] if the draft or confirmation metadata is invalid.
  factory Expense.fromDraft({
    required ExpenseDraft draft,
    required String id,
    required DateTime createdAt,
    required DateTime updatedAt,
  }) {
    final issues = draft.validate();
    if (issues.isNotEmpty) {
      throw ArgumentError.value(issues, 'draft', 'Cannot confirm expense');
    }
    if (id.trim().isEmpty) {
      throw ArgumentError.value(id, 'id', 'Must not be blank');
    }
    if (!createdAt.isUtc) {
      throw ArgumentError.value(createdAt, 'createdAt', 'Must be UTC');
    }
    if (!updatedAt.isUtc || updatedAt.isBefore(createdAt)) {
      throw ArgumentError.value(
        updatedAt,
        'updatedAt',
        'Must be UTC and at or after creation',
      );
    }
    return Expense._(
      draft: draft,
      id: id,
      createdAt: createdAt,
      updatedAt: updatedAt,
    );
  }

  final String id;
  final int amountCents;
  final String merchant;
  final String categoryId;
  final DateTime date;
  final ExpenseEntryMethod entryMethod;
  final double? latitude;
  final double? longitude;
  final DateTime createdAt;
  final DateTime updatedAt;

  /// Omit both coordinate callbacks to keep GPS, or return null from both to clear it.
  Expense copyWith({
    required DateTime updatedAt,
    int? amountCents,
    String? merchant,
    String? categoryId,
    DateTime? date,
    double? Function()? latitude,
    double? Function()? longitude,
  }) => Expense.fromDraft(
    draft: ExpenseDraft(
      entryMethod: entryMethod,
      amountCents: amountCents ?? this.amountCents,
      merchant: merchant ?? this.merchant,
      categoryId: categoryId ?? this.categoryId,
      date: date ?? this.date,
      latitude: latitude == null ? this.latitude : latitude(),
      longitude: longitude == null ? this.longitude : longitude(),
    ),
    id: id,
    createdAt: createdAt,
    updatedAt: updatedAt,
  );
}
