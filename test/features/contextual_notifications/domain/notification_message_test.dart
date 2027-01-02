import 'package:flutter_test/flutter_test.dart';
import 'package:ovolo/core/models/expense_category.dart';
import 'package:ovolo/features/contextual_notifications/domain/notification_candidate.dart';
import 'package:ovolo/features/contextual_notifications/domain/notification_message.dart';

void main() {
  group('NotificationMessage', () {
    test('constructs generic and category-specific messages', () {
      final generic = NotificationMessage(
        title: 'Μια στιγμή πριν από την αγορά',
        body: 'Σκέψου αν η επόμενη αγορά σου ταιριάζει στους οικονομικούς σου στόχους.',
        trigger: ContextualNotificationTrigger.entered,
      );

      expect(generic.isGeneric, isTrue);
      expect(generic.categoryId, isNull);
      expect(generic.trigger, ContextualNotificationTrigger.entered);

      for (final category in ExpenseCategoryCatalog.all) {
        final tailored = NotificationMessage(
          title: 'Μικρή παύση',
          body: 'Επιβεβαίωσε αν η επιλογή σου είναι συνειδητή.',
          trigger: ContextualNotificationTrigger.dwelled,
          categoryId: category.id,
        );
        expect(tailored.isGeneric, isFalse);
        expect(tailored.categoryId, category.id);
      }
    });

    test('rejects blank title or body with sanitized ArgumentError', () {
      for (final blank in ['', '   ', '\n\t']) {
        expect(
          () => NotificationMessage(
            title: blank,
            body: 'Έγκυρο κείμενο',
            trigger: ContextualNotificationTrigger.entered,
          ),
          throwsA(
            isA<ArgumentError>()
                .having((e) => e.name, 'name', 'title')
                .having((e) => e.invalidValue, 'invalidValue', isNull),
          ),
        );
        expect(
          () => NotificationMessage(
            title: 'Έγκυρος τίτλος',
            body: blank,
            trigger: ContextualNotificationTrigger.entered,
          ),
          throwsA(
            isA<ArgumentError>()
                .having((e) => e.name, 'name', 'body')
                .having((e) => e.invalidValue, 'invalidValue', isNull),
          ),
        );
      }
    });

    test('rejects unknown categoryId with sanitized ArgumentError', () {
      expect(
        () => NotificationMessage(
          title: 'Τίτλος',
          body: 'Κείμενο',
          trigger: ContextualNotificationTrigger.entered,
          categoryId: 'unknown_cat',
        ),
        throwsA(
          isA<ArgumentError>()
              .having((e) => e.name, 'name', 'categoryId')
              .having((e) => e.invalidValue, 'invalidValue', isNull)
              .having((e) => e.toString(), 'toString', isNot(contains('unknown_cat'))),
        ),
      );
    });

    test('supports value equality and hashCode', () {
      final a = NotificationMessage(
        title: 'Τίτλος',
        body: 'Κείμενο',
        trigger: ContextualNotificationTrigger.entered,
        categoryId: 'food',
      );
      final b = NotificationMessage(
        title: 'Τίτλος',
        body: 'Κείμενο',
        trigger: ContextualNotificationTrigger.entered,
        categoryId: 'food',
      );
      final c = NotificationMessage(
        title: 'Τίτλος',
        body: 'Κείμενο',
        trigger: ContextualNotificationTrigger.dwelled,
        categoryId: 'food',
      );

      expect(a, equals(b));
      expect(a.hashCode, equals(b.hashCode));
      expect(a, isNot(equals(c)));
    });
  });
}
