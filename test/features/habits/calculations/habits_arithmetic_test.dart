import 'package:flutter_test/flutter_test.dart';
import 'package:ovolo/features/habits/calculations/habits_arithmetic.dart';

void main() {
  group('HabitsArithmetic', () {
    test('roundHalfUpNonNegative rounds exact halves upward without floating drift', () {
      expect(
        HabitsArithmetic.roundHalfUpNonNegativeBig(
          BigInt.zero,
          BigInt.from(7),
        ),
        BigInt.zero,
      );
      expect(
        HabitsArithmetic.roundHalfUpNonNegativeBig(
          BigInt.from(1),
          BigInt.from(2),
        ),
        BigInt.one,
      );
      expect(
        HabitsArithmetic.roundHalfUpNonNegativeBig(
          BigInt.from(5),
          BigInt.from(2),
        ),
        BigInt.from(3),
      );
      expect(
        HabitsArithmetic.roundHalfUpNonNegativeBig(
          BigInt.from(1000),
          BigInt.from(3),
        ),
        BigInt.from(333),
      );
      expect(
        HabitsArithmetic.roundHalfUpNonNegativeBig(
          BigInt.from(2000),
          BigInt.from(3),
        ),
        BigInt.from(667),
      );
    });

    test('tryRoundHalfUpSignedInt rounds symmetrically and returns null on overflow', () {
      expect(
        HabitsArithmetic.tryRoundHalfUpSignedInt(
          BigInt.from(-5),
          BigInt.from(2),
        ),
        -3,
      );
      expect(
        HabitsArithmetic.tryRoundHalfUpSignedInt(
          BigInt.from(5),
          BigInt.from(2),
        ),
        3,
      );
      expect(
        HabitsArithmetic.tryRoundHalfUpSignedInt(
          BigInt.from(HabitsArithmetic.maxInt64) * BigInt.from(2),
          BigInt.one,
        ),
        isNull,
      );
    });

    test('requireRepresentableInt enforces 64-bit bounds with sanitized exception', () {
      expect(
        HabitsArithmetic.requireRepresentableInt(
          BigInt.from(HabitsArithmetic.maxInt64),
          metric: 'total',
        ),
        HabitsArithmetic.maxInt64,
      );
      expect(
        () => HabitsArithmetic.requireRepresentableInt(
          BigInt.from(HabitsArithmetic.maxInt64) + BigInt.one,
          metric: 'total',
        ),
        throwsA(
          isA<HabitsCalculationException>().having(
            (e) => e.kind,
            'kind',
            HabitsCalculationFailureKind.unrepresentableMonetaryTotal,
          ),
        ),
      );
    });

    test('shareBasisPoints rounds independently and handles large BigInt inputs', () {
      // Three equal shares round to 3333 each (sum = 9999 != 10000).
      final third = HabitsArithmetic.shareBasisPoints(
        BigInt.from(100),
        BigInt.from(300),
      );
      expect(third, 3333);
      expect(third * 3, 9999);

      // Six equal shares round to 1667 each (sum = 10002 != 10000).
      final sixth = HabitsArithmetic.shareBasisPoints(
        BigInt.from(100),
        BigInt.from(600),
      );
      expect(sixth, 1667);
      expect(sixth * 6, 10002);

      // Max int64 numerator/denominator does not overflow when multiplied by 10000.
      final maxBig = BigInt.from(HabitsArithmetic.maxInt64);
      expect(HabitsArithmetic.shareBasisPoints(maxBig, maxBig), 10000);
    });

    test('tryChangeBasisPoints preserves unclamped positive changes and detects overflow', () {
      // +250% increase is never clamped to 100%.
      expect(
        HabitsArithmetic.tryChangeBasisPoints(
          BigInt.from(2500),
          BigInt.from(1000),
        ),
        25000,
      );
      // -50% decrease.
      expect(
        HabitsArithmetic.tryChangeBasisPoints(
          BigInt.from(-500),
          BigInt.from(1000),
        ),
        -5000,
      );
      // Overflow when delta * 10000 / 1 > maxInt64.
      expect(
        HabitsArithmetic.tryChangeBasisPoints(
          BigInt.from(HabitsArithmetic.maxInt64) - BigInt.one,
          BigInt.one,
        ),
        isNull,
      );
    });

    test('exact unrounded ratio predicates reject rounded-up boundary values', () {
      // 49996 / 100000 rounds to 5000 bps (50.00%), but exact ratio is < 50%.
      expect(
        HabitsArithmetic.shareBasisPoints(
          BigInt.from(49996),
          BigInt.from(100000),
        ),
        5000,
      );
      expect(
        HabitsArithmetic.meetsExactPercentageAtLeast(
          numerator: BigInt.from(49996),
          denominator: BigInt.from(100000),
          percentThreshold: 50,
        ),
        isFalse,
      );
      expect(
        HabitsArithmetic.meetsExactPercentageAtLeast(
          numerator: BigInt.from(50000),
          denominator: BigInt.from(100000),
          percentThreshold: 50,
        ),
        isTrue,
      );

      // 19996 / 100000 rounds to 2000 bps (20.00%), but exact change is < 20%.
      expect(
        HabitsArithmetic.tryChangeBasisPoints(
          BigInt.from(19996),
          BigInt.from(100000),
        ),
        2000,
      );
      expect(
        HabitsArithmetic.meetsExactRelativeChangeAtLeast(
          delta: BigInt.from(19996),
          previousTotal: BigInt.from(100000),
          percentThreshold: 20,
        ),
        isFalse,
      );
      expect(
        HabitsArithmetic.meetsExactRelativeChangeAtLeast(
          delta: BigInt.from(-20000),
          previousTotal: BigInt.from(100000),
          percentThreshold: 20,
        ),
        isTrue,
      );

      // Near-int64 cross-multiplication remains overflow-safe.
      final halfMax = BigInt.from(HabitsArithmetic.maxInt64) ~/ BigInt.two;
      expect(
        HabitsArithmetic.meetsExactPercentageAtLeast(
          numerator: halfMax,
          denominator: BigInt.from(HabitsArithmetic.maxInt64),
          percentThreshold: 50,
        ),
        isFalse,
      );
    });
  });
}
