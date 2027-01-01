import 'package:flutter_test/flutter_test.dart';
import 'package:ovolo/core/models/expense_category.dart';
import 'package:ovolo/features/contextual_notifications/domain/notification_candidate.dart';
import 'package:ovolo/features/contextual_notifications/domain/notification_message.dart';
import 'package:ovolo/features/contextual_notifications/messaging/contextual_message_engine.dart';
import 'package:ovolo/features/geofencing/domain/geofence_event.dart';

void main() {
  const defaultEngine = ContextualMessageEngine();
  const categoryAwareEngine = ContextualMessageEngine(
    useCategoryVariation: true,
  );

  final greekCharPattern = RegExp(r'[\u0370-\u03FF\u1F00-\u1FFF]');
  final forbiddenTerms = <String>[
    // No assumed purchases, guilt, urgency, offers, balances, or place leaks.
    '€',
    'ευρώ',
    'υπόλοιπο',
    'όριο',
    'υπέρβαση',
    'προσφορά',
    'έκπτωση',
    'επείγον',
    'βιάσου',
    'τώρα αμέσως',
    'σπατάλη',
    'λάθος',
    'ντροπή',
    'αγόρασες',
    'ξόδεψες',
    'τοποθεσία',
    'κατάστημα',
    'μαγαζί',
    'εδώ',
    'GPS',
    'lat',
    'lon',
  ];

  void expectPrivacySafeGreek(NotificationMessage message) {
    expect(message.title.trim(), isNotEmpty);
    expect(message.body.trim(), isNotEmpty);
    expect(greekCharPattern.hasMatch(message.title), isTrue);
    expect(greekCharPattern.hasMatch(message.body), isTrue);

    final combinedLower = '${message.title} ${message.body}'.toLowerCase();
    for (final term in forbiddenTerms) {
      expect(
        combinedLower,
        isNot(contains(term.toLowerCase())),
        reason: 'Unexpected term "$term" in message: $combinedLower',
      );
    }
    // No digits (prevents accidental coordinates, amounts, or percentages).
    expect(RegExp(r'\d').hasMatch(combinedLower), isFalse);
  }

  group('ContextualMessageEngine — generic default', () {
    test('prefers generic privacy-safe messages by default even with categoryId', () {
      expect(defaultEngine.useCategoryVariation, isFalse);

      for (final trigger in ContextualNotificationTrigger.values) {
        final generic = defaultEngine.build(trigger: trigger);
        expect(generic.isGeneric, isTrue);
        expect(generic.categoryId, isNull);
        expect(generic.trigger, trigger);
        expectPrivacySafeGreek(generic);

        for (final category in ExpenseCategoryCatalog.all) {
          final withCategory = defaultEngine.build(
            trigger: trigger,
            categoryId: category.id,
          );
          expect(withCategory, equals(generic));
          expect(withCategory.isGeneric, isTrue);
        }
      }
    });

    test('produces distinct supportive Greek copy for entered and dwelled', () {
      final entered = defaultEngine.build(
        trigger: ContextualNotificationTrigger.entered,
      );
      final dwelled = defaultEngine.build(
        trigger: ContextualNotificationTrigger.dwelled,
      );

      expect(entered.title, 'Μια στιγμή πριν από την αγορά');
      expect(
        entered.body,
        'Σκέψου αν η επόμενη αγορά σου ταιριάζει στους οικονομικούς σου στόχους.',
      );
      expect(dwelled.title, isNot(equals(entered.title)));
      expect(dwelled.body, isNot(equals(entered.body)));
      expectPrivacySafeGreek(entered);
      expectPrivacySafeGreek(dwelled);
    });

    test('is strictly deterministic across repeated invocations', () {
      final first = defaultEngine.build(
        trigger: ContextualNotificationTrigger.entered,
      );
      for (var i = 0; i < 10; i++) {
        expect(
          defaultEngine.build(trigger: ContextualNotificationTrigger.entered),
          equals(first),
        );
      }
    });
  });

  group('ContextualMessageEngine — category-aware variation and fallbacks', () {
    test('provides distinct privacy-safe Greek messages for supported categories', () {
      const tailoredCategories = [
        ExpenseCategoryCatalog.coffee,
        ExpenseCategoryCatalog.supermarket,
        ExpenseCategoryCatalog.food,
        ExpenseCategoryCatalog.transportation,
      ];

      final genericEntered = categoryAwareEngine.build(
        trigger: ContextualNotificationTrigger.entered,
      );
      final genericDwelled = categoryAwareEngine.build(
        trigger: ContextualNotificationTrigger.dwelled,
      );

      final seenTitles = <String>{genericEntered.title, genericDwelled.title};
      final seenBodies = <String>{genericEntered.body, genericDwelled.body};

      for (final category in tailoredCategories) {
        final entered = categoryAwareEngine.build(
          trigger: ContextualNotificationTrigger.entered,
          categoryId: category.id,
        );
        final dwelled = categoryAwareEngine.build(
          trigger: ContextualNotificationTrigger.dwelled,
          categoryId: category.id,
        );

        expect(entered.isGeneric, isFalse);
        expect(entered.categoryId, category.id);
        expect(dwelled.isGeneric, isFalse);
        expect(dwelled.categoryId, category.id);
        expect(entered.title, isNot(equals(dwelled.title)));
        expect(entered.body, isNot(equals(dwelled.body)));
        expectPrivacySafeGreek(entered);
        expectPrivacySafeGreek(dwelled);

        expect(seenTitles.add(entered.title), isTrue);
        expect(seenTitles.add(dwelled.title), isTrue);
        expect(seenBodies.add(entered.body), isTrue);
        expect(seenBodies.add(dwelled.body), isTrue);
      }
    });

    test('falls back safely to generic for uncategorized, null, blank, and unknown categories', () {
      for (final trigger in ContextualNotificationTrigger.values) {
        final generic = categoryAwareEngine.build(trigger: trigger);
        for (final fallbackInput in [
          null,
          ExpenseCategoryCatalog.uncategorized.id,
          '',
          '   ',
          'COFFEE',
          'coffee ',
          'shopping',
          'My Private Cafe',
        ]) {
          final result = categoryAwareEngine.build(
            trigger: trigger,
            categoryId: fallbackInput,
          );
          expect(result, equals(generic));
          expect(result.isGeneric, isTrue);
          expect(result.categoryId, isNull);
          expect(result.title, isNot(contains('My Private Cafe')));
          expect(result.body, isNot(contains('My Private Cafe')));
        }
      }
    });
  });

  group('ContextualMessageEngine — candidate & geofence event entry points', () {
    test('buildForCandidate maps trigger and category without leaking ruleId', () {
      final candidate = NotificationCandidate(
        ruleId: 'Private Corner Bakery 37.9838,23.7275',
        trigger: ContextualNotificationTrigger.dwelled,
        occurredAt: DateTime.utc(2027, 1, 1, 11, 0),
        categoryId: ExpenseCategoryCatalog.coffee.id,
      );

      final genericResult = defaultEngine.buildForCandidate(candidate);
      expect(genericResult.isGeneric, isTrue);
      expect(genericResult.trigger, ContextualNotificationTrigger.dwelled);
      expect(genericResult.title, isNot(contains('Bakery')));
      expect(genericResult.body, isNot(contains('37.9838')));

      final tailoredResult = categoryAwareEngine.buildForCandidate(candidate);
      expect(tailoredResult.isGeneric, isFalse);
      expect(tailoredResult.categoryId, 'coffee');
      expect(tailoredResult.trigger, ContextualNotificationTrigger.dwelled);
      expect(tailoredResult.title, isNot(contains('Bakery')));
      expect(tailoredResult.body, isNot(contains('37.9838')));
    });

    test('buildForGeofenceEventType accepts entered/dwelled and rejects presentAtStart/exited', () {
      final entered = categoryAwareEngine.buildForGeofenceEventType(
        eventType: GeofenceEventType.entered,
        categoryId: ExpenseCategoryCatalog.supermarket.id,
      );
      expect(entered.trigger, ContextualNotificationTrigger.entered);
      expect(entered.categoryId, 'supermarket');

      final dwelled = defaultEngine.buildForGeofenceEventType(
        eventType: GeofenceEventType.dwelled,
      );
      expect(dwelled.trigger, ContextualNotificationTrigger.dwelled);
      expect(dwelled.isGeneric, isTrue);

      for (final unsupported in [
        GeofenceEventType.presentAtStart,
        GeofenceEventType.exited,
      ]) {
        expect(
          () => defaultEngine.buildForGeofenceEventType(eventType: unsupported),
          throwsA(
            isA<ArgumentError>()
                .having((e) => e.name, 'name', 'eventType')
                .having((e) => e.invalidValue, 'invalidValue', isNull),
          ),
        );
      }
    });
  });
}
