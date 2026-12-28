import 'expense_entry_method.dart';

enum ExpenseValidationIssue {
  missingAmount,
  invalidAmount,
  missingMerchant,
  invalidMerchant,
  missingCategory,
  invalidCategory,
  missingDate,
  incompleteCoordinates,
  invalidLatitude,
  invalidLongitude,
}

/// Editable extraction results. Only confirmation requires a complete draft.
final class ExpenseDraft {
  ExpenseDraft({
    required this.entryMethod,
    this.amountCents,
    this.merchant,
    this.categoryId,
    DateTime? date,
    this.latitude,
    this.longitude,
  }) : date = date == null ? null : DateTime(date.year, date.month, date.day);

  final ExpenseEntryMethod entryMethod;

  /// Amount in euro cents.
  final int? amountCents;
  final String? merchant;
  final String? categoryId;

  /// Calendar day using the supplied year, month and day without zone conversion.
  final DateTime? date;
  final double? latitude;
  final double? longitude;

  bool get isComplete => validate().isEmpty;

  List<ExpenseValidationIssue> validate() {
    final amount = amountCents;
    final name = merchant;
    final category = categoryId;
    final lat = latitude;
    final lon = longitude;
    return [
      if (amount == null)
        ExpenseValidationIssue.missingAmount
      else if (amount <= 0)
        ExpenseValidationIssue.invalidAmount,
      if (name == null)
        ExpenseValidationIssue.missingMerchant
      else if (name.trim().isEmpty)
        ExpenseValidationIssue.invalidMerchant,
      if (category == null)
        ExpenseValidationIssue.missingCategory
      else if (category.trim().isEmpty)
        ExpenseValidationIssue.invalidCategory,
      if (date == null) ExpenseValidationIssue.missingDate,
      if ((lat == null) != (lon == null))
        ExpenseValidationIssue.incompleteCoordinates,
      if (lat != null && (!lat.isFinite || lat.abs() > 90))
        ExpenseValidationIssue.invalidLatitude,
      if (lon != null && (!lon.isFinite || lon.abs() > 180))
        ExpenseValidationIssue.invalidLongitude,
    ];
  }

  /// Omit a callback to preserve a value or return null to clear it.
  ExpenseDraft copyWith({
    int? Function()? amountCents,
    String? Function()? merchant,
    String? Function()? categoryId,
    DateTime? Function()? date,
    double? Function()? latitude,
    double? Function()? longitude,
  }) => ExpenseDraft(
    entryMethod: entryMethod,
    amountCents: amountCents == null ? this.amountCents : amountCents(),
    merchant: merchant == null ? this.merchant : merchant(),
    categoryId: categoryId == null ? this.categoryId : categoryId(),
    date: date == null ? this.date : date(),
    latitude: latitude == null ? this.latitude : latitude(),
    longitude: longitude == null ? this.longitude : longitude(),
  );
}
