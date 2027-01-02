import 'package:flutter_test/flutter_test.dart';
import 'package:ovolo/features/contextual_notifications/domain/notification_capability.dart';

void main() {
  group('NotificationCapabilitySnapshot', () {
    test('unknown snapshot fails closed', () {
      const snapshot = NotificationCapabilitySnapshot.unknown();

      expect(snapshot.status, NotificationCapabilityStatus.unknown);
      expect(snapshot.checkedAt, isNull);
      expect(
        snapshot.isFreshAt(
          now: Duration.zero,
          maxAge: const Duration(seconds: 60),
        ),
        isFalse,
      );
      expect(
        snapshot.isReadyAt(
          now: const Duration(seconds: 1),
          maxAge: const Duration(seconds: 60),
        ),
        isFalse,
      );
    });

    test('ready status requires a nonnegative checkedAt timestamp', () {
      expect(
        () => NotificationCapabilitySnapshot(
          status: NotificationCapabilityStatus.ready,
        ),
        throwsA(isA<ArgumentError>().having((e) => e.name, 'name', 'checkedAt')),
      );
      expect(
        () => NotificationCapabilitySnapshot(
          status: NotificationCapabilityStatus.ready,
          checkedAt: const Duration(microseconds: -1),
        ),
        throwsA(isA<ArgumentError>().having((e) => e.name, 'name', 'checkedAt')),
      );

      final readyAtZero = NotificationCapabilitySnapshot(
        status: NotificationCapabilityStatus.ready,
        checkedAt: Duration.zero,
      );
      expect(readyAtZero.checkedAt, Duration.zero);
    });

    test('enforces exact freshness boundaries and fails closed on clock regression', () {
      final ready = NotificationCapabilitySnapshot(
        status: NotificationCapabilityStatus.ready,
        checkedAt: const Duration(seconds: 100),
      );
      const maxAge = Duration(seconds: 60);

      // Exact check instant (age 0) -> ready
      expect(
        ready.isReadyAt(now: const Duration(seconds: 100), maxAge: maxAge),
        isTrue,
      );
      // Exact maxAge boundary (age == 60s) -> still fresh and ready
      expect(
        ready.isReadyAt(now: const Duration(seconds: 160), maxAge: maxAge),
        isTrue,
      );
      // 1 microsecond past maxAge -> stale -> fails closed
      expect(
        ready.isFreshAt(
          now: const Duration(seconds: 160, microseconds: 1),
          maxAge: maxAge,
        ),
        isFalse,
      );
      expect(
        ready.isReadyAt(
          now: const Duration(seconds: 160, microseconds: 1),
          maxAge: maxAge,
        ),
        isFalse,
      );
      // Clock regression (now < checkedAt) -> fails closed
      expect(
        ready.isFreshAt(
          now: const Duration(seconds: 99, milliseconds: 999),
          maxAge: maxAge,
        ),
        isFalse,
      );
      expect(
        ready.isReadyAt(
          now: const Duration(seconds: 99),
          maxAge: maxAge,
        ),
        isFalse,
      );
    });

    test('non-ready statuses are never ready even when freshly inspected', () {
      for (final status in NotificationCapabilityStatus.values) {
        if (status == NotificationCapabilityStatus.ready) {
          continue;
        }
        final snapshot = NotificationCapabilitySnapshot(
          status: status,
          checkedAt: const Duration(seconds: 10),
        );
        expect(
          snapshot.isFreshAt(
            now: const Duration(seconds: 10),
            maxAge: const Duration(seconds: 60),
          ),
          isTrue,
        );
        expect(
          snapshot.isReadyAt(
            now: const Duration(seconds: 10),
            maxAge: const Duration(seconds: 60),
          ),
          isFalse,
        );
      }
    });

    test('rejects invalid arguments to isFreshAt and isReadyAt', () {
      final ready = NotificationCapabilitySnapshot(
        status: NotificationCapabilityStatus.ready,
        checkedAt: const Duration(seconds: 10),
      );

      expect(
        () => ready.isFreshAt(
          now: const Duration(seconds: -1),
          maxAge: const Duration(seconds: 60),
        ),
        throwsA(isA<ArgumentError>().having((e) => e.name, 'name', 'now')),
      );
      expect(
        () => ready.isReadyAt(
          now: const Duration(seconds: 10),
          maxAge: Duration.zero,
        ),
        throwsA(isA<ArgumentError>().having((e) => e.name, 'name', 'maxAge')),
      );
      expect(
        () => ready.isFreshAt(
          now: const Duration(seconds: 10),
          maxAge: const Duration(seconds: -5),
        ),
        throwsA(isA<ArgumentError>().having((e) => e.name, 'name', 'maxAge')),
      );
    });

    test('supports equality and hashCode', () {
      final a = NotificationCapabilitySnapshot(
        status: NotificationCapabilityStatus.channelBlocked,
        checkedAt: const Duration(seconds: 12),
      );
      final b = NotificationCapabilitySnapshot(
        status: NotificationCapabilityStatus.channelBlocked,
        checkedAt: const Duration(seconds: 12),
      );
      expect(a, equals(b));
      expect(a.hashCode, equals(b.hashCode));
    });
  });
}
