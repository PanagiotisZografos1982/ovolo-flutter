import '../../../core/models/expense_category.dart';
import '../../geofencing/domain/geofence_event.dart';
import '../domain/notification_candidate.dart';
import '../domain/notification_message.dart';

/// Pure, deterministic Greek message engine for contextual mindful-spending
/// notifications.
///
/// Prefers generic, privacy-safe messages by default
/// ([useCategoryVariation] = `false`). When [useCategoryVariation] is enabled,
/// verified categories from [ExpenseCategoryCatalog] (`coffee`, `supermarket`,
/// `food`, `transportation`) receive gentle category-scoped wording without
/// ever disclosing place labels, coordinates, merchants, balances, or assumed
/// purchases.
///
/// Missing, blank, `uncategorized`, or unknown category inputs always fall
/// back safely to the generic message for the requested trigger.
final class ContextualMessageEngine {
  /// Creates a deterministic message engine with no side effects.
  const ContextualMessageEngine({this.useCategoryVariation = false});

  /// Whether verified non-generic categories produce category-scoped wording.
  ///
  /// Defaults to `false` so generic privacy-safe messaging is preferred unless
  /// explicitly opted in.
  final bool useCategoryVariation;

  /// Builds a privacy-safe Greek [NotificationMessage] for a supported
  /// [trigger] and optional [categoryId].
  ///
  /// Unknown, blank, `null`, or `uncategorized` values safely fall back to the
  /// generic message (`categoryId == null`).
  NotificationMessage build({
    required ContextualNotificationTrigger trigger,
    String? categoryId,
  }) {
    final resolvedCategory = _resolveTailoredCategory(categoryId);
    final copy = _selectCopy(trigger: trigger, category: resolvedCategory);
    return NotificationMessage(
      title: copy.title,
      body: copy.body,
      trigger: trigger,
      categoryId: resolvedCategory?.id,
    );
  }

  /// Builds a [NotificationMessage] from a validated [NotificationCandidate].
  NotificationMessage buildForCandidate(NotificationCandidate candidate) =>
      build(trigger: candidate.trigger, categoryId: candidate.categoryId);

  /// Builds a [NotificationMessage] from a [GeofenceEventType], rejecting
  /// unsupported triggers (`presentAtStart`, `exited`) with a sanitized
  /// [ArgumentError].
  NotificationMessage buildForGeofenceEventType({
    required GeofenceEventType eventType,
    String? categoryId,
  }) {
    final trigger = ContextualNotificationTrigger.tryFromGeofenceEventType(
      eventType,
    );
    if (trigger == null) {
      throw ArgumentError('Unsupported geofence event type', 'eventType');
    }
    return build(trigger: trigger, categoryId: categoryId);
  }

  ExpenseCategory? _resolveTailoredCategory(String? categoryId) {
    if (!useCategoryVariation || categoryId == null) {
      return null;
    }
    final category = ExpenseCategoryCatalog.findById(categoryId);
    if (category == null || category == ExpenseCategoryCatalog.uncategorized) {
      return null;
    }
    return category;
  }

  ({String title, String body}) _selectCopy({
    required ContextualNotificationTrigger trigger,
    required ExpenseCategory? category,
  }) {
    if (category == null) {
      return switch (trigger) {
        ContextualNotificationTrigger.entered => (
          title: 'Μια στιγμή πριν από την αγορά',
          body:
              'Σκέψου αν η επόμενη αγορά σου ταιριάζει στους οικονομικούς σου στόχους.',
        ),
        ContextualNotificationTrigger.dwelled => (
          title: 'Μικρή παύση συνειδητής επιλογής',
          body:
              'Πριν αποφασίσεις μια αγορά, αξίζει μια σύντομη σκέψη για το τι έχει πραγματικά σημασία για εσένα.',
        ),
      };
    }

    if (category == ExpenseCategoryCatalog.coffee) {
      return switch (trigger) {
        ContextualNotificationTrigger.entered => (
          title: 'Μια στιγμή για τις μικρές συνήθειες',
          body:
              'Οι μικρές καθημερινές επιλογές για καφέ προστίθενται ήσυχα. Επίλεξε με συνειδητότητα.',
        ),
        ContextualNotificationTrigger.dwelled => (
          title: 'Συνειδητή επιλογή για καφέ',
          body:
              'Αν σκέφτεσαι κάποια αγορά για καφέ, κράτησε ένα λεπτό για να δεις αν ταιριάζει στο πλάνο σου.',
        ),
      };
    }

    if (category == ExpenseCategoryCatalog.supermarket) {
      return switch (trigger) {
        ContextualNotificationTrigger.entered => (
          title: 'Ήρεμη οργάνωση πριν τις αγορές',
          body:
              'Μια σύντομη ματιά στη λίστα σου βοηθά να μείνεις στα απαραίτητα για το σούπερ-μάρκετ.',
        ),
        ContextualNotificationTrigger.dwelled => (
          title: 'Μικρός έλεγχος για το σούπερ-μάρκετ',
          body:
              'Επιβεβαίωσε με ηρεμία ποιες επιλογές σούπερ-μάρκετ ανταποκρίνονται στις ανάγκες σου.',
        ),
      };
    }

    if (category == ExpenseCategoryCatalog.food) {
      return switch (trigger) {
        ContextualNotificationTrigger.entered => (
          title: 'Μια συνειδητή στιγμή για φαγητό',
          body:
              'Σκέψου με ηρεμία αν μια επιλογή φαγητού ταιριάζει στις καθημερινές σου προτεραιότητες.',
        ),
        ContextualNotificationTrigger.dwelled => (
          title: 'Σύντομη παύση για φαγητό',
          body:
              'Πριν αποφασίσεις μια αγορά φαγητού, δώσε λίγο χρόνο για να διαλέξεις ό,τι σου ταιριάζει καλύτερα.',
        ),
      };
    }

    if (category == ExpenseCategoryCatalog.transportation) {
      return switch (trigger) {
        ContextualNotificationTrigger.entered => (
          title: 'Συνειδητή επιλογή μετακίνησης',
          body:
              'Αφιέρωσε μια στιγμή για να δεις αν η επόμενη δαπάνη μετακίνησης εξυπηρετεί το πλάνο σου.',
        ),
        ContextualNotificationTrigger.dwelled => (
          title: 'Μικρή παύση για μετακινήσεις',
          body:
              'Σκέψου ήρεμα αν υπάρχει μια επιλογή μετακίνησης που ταιριάζει καλύτερα στους στόχους σου.',
        ),
      };
    }

    // Defensive fallback if ExpenseCategoryCatalog ever adds new categories.
    return _selectCopy(trigger: trigger, category: null);
  }
}
