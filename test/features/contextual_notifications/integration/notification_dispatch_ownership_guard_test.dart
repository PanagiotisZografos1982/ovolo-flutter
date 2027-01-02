import 'package:flutter_test/flutter_test.dart';
import 'package:ovolo/features/contextual_notifications/integration/notification_dispatch_ownership_guard.dart';

void main() {
  group('NotificationDispatchOwnershipGuard', () {
    test('enforces exclusive ownership with idempotent single release', () {
      final guard = NotificationDispatchOwnershipGuard();
      expect(guard.hasUnresolvedDispatch, isFalse);

      final release1 = guard.tryAcquire();
      expect(release1, isNotNull);
      expect(guard.hasUnresolvedDispatch, isTrue);

      // Second acquisition while held is rejected
      expect(guard.tryAcquire(), isNull);

      // Releasing once clears ownership; duplicate release is a safe no-op
      release1!();
      expect(guard.hasUnresolvedDispatch, isFalse);

      final release2 = guard.tryAcquire();
      expect(release2, isNotNull);
      expect(guard.hasUnresolvedDispatch, isTrue);

      // Stale release1 must NOT release release2's ownership
      release1();
      expect(guard.hasUnresolvedDispatch, isTrue);

      release2!();
      expect(guard.hasUnresolvedDispatch, isFalse);
    });
  });
}
