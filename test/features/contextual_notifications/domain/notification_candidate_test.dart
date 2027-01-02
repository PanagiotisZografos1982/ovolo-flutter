import 'package:flutter_test/flutter_test.dart';
import 'package:ovolo/core/models/expense_category.dart';
import 'package:ovolo/features/contextual_notifications/domain/notification_candidate.dart';
import 'package:ovolo/features/geofencing/domain/geofence_event.dart';

void main() {
  group('ContextualNotificationTrigger', () {
    test('maps entered and dwelled and rejects presentAtStart and exited', () {
      expect(
        ContextualNotificationTrigger.tryFromGeofenceEventType(
          GeofenceEventType.entered,
        ),
        ContextualNotificationTrigger.entered,
      );
      expect(
        ContextualNotificationTrigger.tryFromGeofenceEventType(
          GeofenceEventType.dwelled,
        ),
        ContextualNotificationTrigger.dwelled,
      );
      expect(
        ContextualNotificationTrigger.tryFromGeofenceEventType(
          GeofenceEventType.presentAtStart,
        ),
        isNull,
      );
      expect(
        ContextualNotificationTrigger.tryFromGeofenceEventType(
          GeofenceEventType.exited,
        ),
        isNull,
      );
    });
  });

  group('NotificationCandidate', () {
    test('constructs with valid fields, normalizes UTC, and preserves exact ruleId', () {
      final localTime = DateTime(2027, 1, 1, 12, 30);
      final candidate = NotificationCandidate(
        ruleId: ' rule-1 ',
        trigger: ContextualNotificationTrigger.entered,
        occurredAt: localTime,
        categoryId: ExpenseCategoryCatalog.coffee.id,
      );

      expect(candidate.ruleId, ' rule-1 ');
      expect(candidate.trigger, ContextualNotificationTrigger.entered);
      expect(candidate.occurredAt.isUtc, isTrue);
      expect(candidate.occurredAt, localTime.toUtc());
      expect(candidate.categoryId, 'coffee');
    });

    test('accepts every official expense category ID and null', () {
      final now = DateTime.utc(2027, 1, 1, 10);
      final generic = NotificationCandidate(
        ruleId: 'rule-generic',
        trigger: ContextualNotificationTrigger.dwelled,
        occurredAt: now,
      );
      expect(generic.categoryId, isNull);

      for (final category in ExpenseCategoryCatalog.all) {
        final candidate = NotificationCandidate(
          ruleId: 'rule-${category.id}',
          trigger: ContextualNotificationTrigger.entered,
          occurredAt: now,
          categoryId: category.id,
        );
        expect(candidate.categoryId, category.id);
      }
    });

    test('rejects blank ruleId with sanitized ArgumentError', () {
      for (final blank in ['', '   ', '\t\n']) {
        expect(
          () => NotificationCandidate(
            ruleId: blank,
            trigger: ContextualNotificationTrigger.entered,
            occurredAt: DateTime.utc(2027, 1, 1),
          ),
          throwsA(
            isA<ArgumentError>()
                .having((e) => e.name, 'name', 'ruleId')
                .having((e) => e.invalidValue, 'invalidValue', isNull),
          ),
        );
      }
    });

    test('rejects unknown or blank categoryId with sanitized ArgumentError', () {
      for (final invalid in ['', '  ', 'COFFEE', 'shopping', 'coffee ']) {
        expect(
          () => NotificationCandidate(
            ruleId: 'rule-1',
            trigger: ContextualNotificationTrigger.entered,
            occurredAt: DateTime.utc(2027, 1, 1),
            categoryId: invalid,
          ),
          throwsA(
            isA<ArgumentError>()
                .having((e) => e.name, 'name', 'categoryId')
                .having((e) => e.invalidValue, 'invalidValue', isNull)
                .having((e) => e.toString(), 'toString', isNot(contains('shopping'))),
          ),
        );
      }
    });

    test('tryFromGeofenceEvent and fromGeofenceEvent accept entered and dwelled only', () {
      final occurredAt = DateTime.utc(2027, 1, 1, 9, 0);
      final entered = GeofenceEvent(
        ruleId: 'r-enter',
        type: GeofenceEventType.entered,
        occurredAt: occurredAt,
      );
      final dwelled = GeofenceEvent(
        ruleId: 'r-dwell',
        type: GeofenceEventType.dwelled,
        occurredAt: occurredAt,
      );
      final present = GeofenceEvent(
        ruleId: 'r-present',
        type: GeofenceEventType.presentAtStart,
        occurredAt: occurredAt,
      );
      final exited = GeofenceEvent(
        ruleId: 'r-exit',
        type: GeofenceEventType.exited,
        occurredAt: occurredAt,
      );

      final enterCandidate = NotificationCandidate.tryFromGeofenceEvent(
        entered,
        categoryId: 'supermarket',
      );
      expect(enterCandidate, isNotNull);
      expect(enterCandidate!.trigger, ContextualNotificationTrigger.entered);
      expect(enterCandidate.categoryId, 'supermarket');

      final dwellCandidate = NotificationCandidate.fromGeofenceEvent(dwelled);
      expect(dwellCandidate.trigger, ContextualNotificationTrigger.dwelled);
      expect(dwellCandidate.categoryId, isNull);

      expect(NotificationCandidate.tryFromGeofenceEvent(present), isNull);
      expect(NotificationCandidate.tryFromGeofenceEvent(exited), isNull);
      expect(
        () => NotificationCandidate.fromGeofenceEvent(present),
        throwsA(isA<ArgumentError>().having((e) => e.name, 'name', 'event')),
      );
      expect(
        () => NotificationCandidate.fromGeofenceEvent(exited),
        throwsA(isA<ArgumentError>().having((e) => e.name, 'name', 'event')),
      );
    });

    test('comparePriority orders entered before dwelled then lexicographical ruleId', () {
      final now = DateTime.utc(2027, 1, 1);
      final candidates = [
        NotificationCandidate(
          ruleId: 'rule-a',
          trigger: ContextualNotificationTrigger.dwelled,
          occurredAt: now,
        ),
        NotificationCandidate(
          ruleId: 'rule-b',
          trigger: ContextualNotificationTrigger.entered,
          occurredAt: now,
        ),
        NotificationCandidate(
          ruleId: 'rule-a',
          trigger: ContextualNotificationTrigger.entered,
          occurredAt: now,
        ),
        NotificationCandidate(
          ruleId: 'rule-c',
          trigger: ContextualNotificationTrigger.dwelled,
          occurredAt: now,
        ),
      ]..sort(NotificationCandidate.comparePriority);

      expect(
        candidates.map((c) => (c.trigger, c.ruleId)).toList(),
        [
          (ContextualNotificationTrigger.entered, 'rule-a'),
          (ContextualNotificationTrigger.entered, 'rule-b'),
          (ContextualNotificationTrigger.dwelled, 'rule-a'),
          (ContextualNotificationTrigger.dwelled, 'rule-c'),
        ],
      );
    });

    test('supports value equality and does not leak ruleId in toString', () {
      final t = DateTime.utc(2027, 1, 1, 8);
      final a = NotificationCandidate(
        ruleId: 'secret-home-cafe-id',
        trigger: ContextualNotificationTrigger.entered,
        occurredAt: t,
        categoryId: 'coffee',
      );
      final b = NotificationCandidate(
        ruleId: 'secret-home-cafe-id',
        trigger: ContextualNotificationTrigger.entered,
        occurredAt: t,
        categoryId: 'coffee',
      );

      expect(a, equals(b));
      expect(a.hashCode, equals(b.hashCode));
      expect(a.toString(), isNot(contains('secret-home-cafe-id')));
    });
  });
}
