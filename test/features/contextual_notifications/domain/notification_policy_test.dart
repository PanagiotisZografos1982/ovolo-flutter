import 'package:flutter_test/flutter_test.dart';
import 'package:ovolo/features/contextual_notifications/domain/notification_policy.dart';

void main() {
  group('ContextualNotificationPolicy', () {
    test('uses approved A7.2 defaults', () {
      final policy = ContextualNotificationPolicy();

      expect(policy.globalCooldown, const Duration(minutes: 5));
      expect(policy.ruleCooldown, const Duration(minutes: 30));
      expect(policy.rollingWindow, const Duration(minutes: 60));
      expect(policy.maxAttemptsPerWindow, 3);
      expect(policy.maxTrackedRules, 128);
      expect(policy.capabilityFreshness, const Duration(seconds: 60));
    });

    test('accepts minimal positive boundary values', () {
      final policy = ContextualNotificationPolicy(
        globalCooldown: const Duration(microseconds: 1),
        ruleCooldown: const Duration(microseconds: 1),
        rollingWindow: const Duration(microseconds: 1),
        maxAttemptsPerWindow: 1,
        maxTrackedRules: 1,
        capabilityFreshness: const Duration(microseconds: 1),
      );

      expect(policy.maxAttemptsPerWindow, 1);
      expect(policy.maxTrackedRules, 1);
    });

    test('rejects zero or negative durations with sanitized ArgumentError', () {
      for (final invalid in [Duration.zero, const Duration(seconds: -1)]) {
        expect(
          () => ContextualNotificationPolicy(globalCooldown: invalid),
          throwsA(
            isA<ArgumentError>()
                .having((e) => e.name, 'name', 'globalCooldown')
                .having((e) => e.invalidValue, 'invalidValue', isNull),
          ),
        );
        expect(
          () => ContextualNotificationPolicy(ruleCooldown: invalid),
          throwsA(
            isA<ArgumentError>()
                .having((e) => e.name, 'name', 'ruleCooldown')
                .having((e) => e.invalidValue, 'invalidValue', isNull),
          ),
        );
        expect(
          () => ContextualNotificationPolicy(rollingWindow: invalid),
          throwsA(
            isA<ArgumentError>()
                .having((e) => e.name, 'name', 'rollingWindow')
                .having((e) => e.invalidValue, 'invalidValue', isNull),
          ),
        );
        expect(
          () => ContextualNotificationPolicy(capabilityFreshness: invalid),
          throwsA(
            isA<ArgumentError>()
                .having((e) => e.name, 'name', 'capabilityFreshness')
                .having((e) => e.invalidValue, 'invalidValue', isNull),
          ),
        );
      }
    });

    test('rejects non-positive attempt and tracked-rule bounds', () {
      for (final invalid in [0, -1, -10]) {
        expect(
          () => ContextualNotificationPolicy(maxAttemptsPerWindow: invalid),
          throwsA(
            isA<ArgumentError>()
                .having((e) => e.name, 'name', 'maxAttemptsPerWindow')
                .having((e) => e.invalidValue, 'invalidValue', isNull),
          ),
        );
        expect(
          () => ContextualNotificationPolicy(maxTrackedRules: invalid),
          throwsA(
            isA<ArgumentError>()
                .having((e) => e.name, 'name', 'maxTrackedRules')
                .having((e) => e.invalidValue, 'invalidValue', isNull),
          ),
        );
      }
    });

    test('supports value equality and hashCode', () {
      final a = ContextualNotificationPolicy();
      final b = ContextualNotificationPolicy();
      final c = ContextualNotificationPolicy(
        globalCooldown: const Duration(minutes: 10),
      );

      expect(a, equals(b));
      expect(a.hashCode, equals(b.hashCode));
      expect(a, isNot(equals(c)));
    });
  });
}
