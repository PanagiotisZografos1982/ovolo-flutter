import '../../../core/models/expense_category.dart';
import 'notification_candidate.dart';

/// Immutable, privacy-safe notification text payload prepared for display.
///
/// Must contain only supportive, generic or category-scoped wording without
/// coordinates, private place labels, merchant names, or invented balances.
final class NotificationMessage {
  /// Creates a validated notification message.
  ///
  /// Errors name only the invalid parameter without disclosing values.
  NotificationMessage({
    required this.title,
    required this.body,
    required this.trigger,
    this.categoryId,
  }) {
    if (title.trim().isEmpty) {
      throw ArgumentError('Must not be blank', 'title');
    }
    if (body.trim().isEmpty) {
      throw ArgumentError('Must not be blank', 'body');
    }
    if (categoryId != null && !ExpenseCategoryCatalog.containsId(categoryId!)) {
      throw ArgumentError('Unknown expense category', 'categoryId');
    }
  }

  /// Non-blank notification title.
  final String title;

  /// Non-blank notification body.
  final String body;

  /// Supported trigger for which this message was generated.
  final ContextualNotificationTrigger trigger;

  /// Optional validated category ID used to tailor the message, or `null` when
  /// the generic privacy-safe fallback was selected.
  final String? categoryId;

  /// Whether this message uses the generic privacy-safe fallback.
  bool get isGeneric => categoryId == null;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is NotificationMessage &&
          other.title == title &&
          other.body == body &&
          other.trigger == trigger &&
          other.categoryId == categoryId;

  @override
  int get hashCode => Object.hash(title, body, trigger, categoryId);

  @override
  String toString() =>
      'NotificationMessage(trigger: ${trigger.name}, '
      'categoryId: $categoryId)';
}
