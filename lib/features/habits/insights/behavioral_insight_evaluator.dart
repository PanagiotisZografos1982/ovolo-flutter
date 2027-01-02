import '../../../core/models/expense_category.dart';
import '../calculations/habits_arithmetic.dart';
import '../calculations/habits_calculation_result.dart';
import '../domain/behavioral_insight.dart';
import '../domain/habit_comparison.dart';
import '../domain/habits_policy.dart';

/// Immutable, presentation-independent candidate emitted by rule evaluation
/// before Greek wording is attached.
final class EligibleInsightCandidate {
  /// Creates an eligible insight candidate bound to exact [evidence].
  const EligibleInsightCandidate({
    required this.type,
    required this.priority,
    required this.evidence,
    this.isTruncatedComparison = false,
    this.isApproximatePercentage = false,
    this.displayWholePercent,
  });

  /// Rule identifier.
  final BehavioralInsightType type;

  /// Deterministic display priority (lower displays first).
  final int priority;

  /// Exact traceable evidence matching underlying calculated metrics.
  final InsightEvidence evidence;

  /// Whether this comparison candidate originated from a truncated unequal-month
  /// comparison window (so presentation includes exact current & previous ranges).
  final bool isTruncatedComparison;

  /// Whether the displayed whole percentage differs from the exact underlying
  /// unrounded ratio (`(numerator * 100) % denominator != 0`).
  final bool isApproximatePercentage;

  /// Whole percentage rounded directly once from exact integer numerator and
  /// denominator (`roundHalfUp(numerator * 100, denominator)`), avoiding double
  /// rounding via basis points. Non-null for percentage-bearing insights
  /// (Rules 1, 2, and 4).
  final BigInt? displayWholePercent;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is EligibleInsightCandidate &&
          other.type == type &&
          other.priority == priority &&
          other.evidence == evidence &&
          other.isTruncatedComparison == isTruncatedComparison &&
          other.isApproximatePercentage == isApproximatePercentage &&
          other.displayWholePercent == displayWholePercent;

  @override
  int get hashCode => Object.hash(
    type,
    priority,
    evidence,
    isTruncatedComparison,
    isApproximatePercentage,
    displayWholePercent,
  );
}

/// Immutable result of behavioral rule evaluation before presentation.
final class BehavioralEvaluationResult {
  /// Creates a validated evaluation result.
  BehavioralEvaluationResult({
    required this.availability,
    required List<EligibleInsightCandidate> candidates,
  }) : candidates = List.unmodifiable(candidates);

  /// Resolved availability state for the selected period.
  final HabitsInsightAvailability availability;

  /// Priority-ordered, bounded eligible candidates (empty unless `available`).
  final List<EligibleInsightCandidate> candidates;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is BehavioralEvaluationResult &&
          other.availability == availability &&
          _listEquals(other.candidates, candidates);

  @override
  int get hashCode => Object.hash(availability, Object.hashAll(candidates));

  static bool _listEquals<T>(List<T> a, List<T> b) {
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

/// Pure-Dart behavioral eligibility and rule evaluator.
///
/// Consumes [HabitsCalculationResult] and its associated [HabitsPolicy] without
/// recalculating expenses or reconstructing ratios from rounded basis points.
/// All thresholds are transparent product heuristics, not scientifically
/// validated financial-behavior classifications.
final class BehavioralInsightEvaluator {
  const BehavioralInsightEvaluator();

  /// Evaluates the global evidence gate and the five approved behavioral rules
  /// in deterministic priority order, bounded to `policy.maxDisplayedInsights`.
  BehavioralEvaluationResult evaluate(HabitsCalculationResult calculation) {
    final policy = calculation.policy;
    final summary = calculation.summary;

    if (summary.isEmpty) {
      return BehavioralEvaluationResult(
        availability: HabitsInsightAvailability.empty,
        candidates: const [],
      );
    }

    if (summary.recordedExpenseCount < policy.minInsightExpenseCount ||
        summary.activeDaysCount < policy.minInsightActiveDays) {
      return BehavioralEvaluationResult(
        availability: HabitsInsightAvailability.insufficientData,
        candidates: const [],
      );
    }

    final candidates = <EligibleInsightCandidate>[];

    // Rules 1 & 2 (mutually exclusive): comparable period increase / decrease.
    final comparisonCandidate = _evaluateComparisonRule(calculation, policy);
    if (comparisonCandidate != null) {
      candidates.add(comparisonCandidate);
    }

    // Rule 3: recurring low-value expenses.
    final smallCandidate = _evaluateSmallRecurringRule(calculation, policy);
    if (smallCandidate != null) {
      candidates.add(smallCandidate);
    }

    // Rule 4: known, categorized concentration (>= 50% exact share).
    final categoryCandidate = _evaluateCategoryConcentrationRule(
      calculation,
      policy,
    );
    if (categoryCandidate != null) {
      candidates.add(categoryCandidate);
    }

    // Rule 5: repeated recorded merchant names (from uncapped eligibility).
    final merchantCandidate = _evaluateRecurringMerchantRule(
      calculation,
      policy,
    );
    if (merchantCandidate != null) {
      candidates.add(merchantCandidate);
    }

    if (candidates.isEmpty) {
      return BehavioralEvaluationResult(
        availability: HabitsInsightAvailability.noNotablePatterns,
        candidates: const [],
      );
    }

    final bounded = candidates.length <= policy.maxDisplayedInsights
        ? candidates
        : candidates.sublist(0, policy.maxDisplayedInsights);

    return BehavioralEvaluationResult(
      availability: HabitsInsightAvailability.available,
      candidates: bounded,
    );
  }

  EligibleInsightCandidate? _evaluateComparisonRule(
    HabitsCalculationResult calculation,
    HabitsPolicy policy,
  ) {
    final comparison = calculation.comparison;
    if (comparison.status != HabitComparisonStatus.available) {
      return null;
    }

    final currentCount = comparison.currentExpenseCount!;
    final previousCount = comparison.previousExpenseCount!;
    if (currentCount < policy.minComparisonExpenseCountPerPeriod ||
        previousCount < policy.minComparisonExpenseCountPerPeriod) {
      return null;
    }

    // Use comparable-window active days, never full-month active days.
    if (calculation.comparableCurrentActiveDaysCount <
        policy.minInsightActiveDays) {
      return null;
    }

    final deltaBig = BigInt.from(comparison.deltaCents!);
    final minDeltaBig = BigInt.from(policy.minComparisonDeltaCents);
    if (deltaBig.abs() < minDeltaBig) {
      return null;
    }

    final previousSpentBig = BigInt.from(comparison.previousSpentCents!);
    if (!HabitsArithmetic.meetsExactRelativeChangeAtLeast(
      delta: deltaBig,
      previousTotal: previousSpentBig,
      percentThreshold: policy.minComparisonChangePercent,
    )) {
      return null;
    }

    final isIncrease = deltaBig > BigInt.zero;
    final type = isIncrease
        ? BehavioralInsightType.periodSpendingIncrease
        : BehavioralInsightType.periodSpendingDecrease;
    final scaledAbsDelta = deltaBig.abs() * BigInt.from(100);
    final isApproximate = scaledAbsDelta % previousSpentBig != BigInt.zero;
    final directWholePercent = HabitsArithmetic.roundHalfUpNonNegativeBig(
      scaledAbsDelta,
      previousSpentBig,
    );

    return EligibleInsightCandidate(
      type: type,
      priority: type.defaultPriority,
      isTruncatedComparison: comparison.isTruncatedForEqualDuration,
      isApproximatePercentage: isApproximate,
      displayWholePercent: directWholePercent,
      evidence: InsightEvidence(
        periodRange: comparison.currentWindow!,
        comparisonPreviousRange: comparison.previousWindow!,
        expenseCount: currentCount,
        distinctDaysCount: calculation.comparableCurrentActiveDaysCount,
        amountCents: comparison.currentSpentCents!,
        comparisonPreviousAmountCents: comparison.previousSpentCents!,
        comparisonPreviousExpenseCount: previousCount,
        deltaCents: comparison.deltaCents!,
        percentageBasisPoints: comparison.changeBasisPoints!,
      ),
    );
  }

  EligibleInsightCandidate? _evaluateSmallRecurringRule(
    HabitsCalculationResult calculation,
    HabitsPolicy policy,
  ) {
    final small = calculation.smallRecurring;
    if (!small.qualifiesAsRecurringPattern) {
      return null;
    }

    // Cross-check policy thresholds directly for consistency with custom policies.
    final minCount = policy.minSmallRecurringCountFor(calculation.period.kind);
    final minTotalBig = BigInt.from(
      policy.minSmallRecurringTotalCentsFor(calculation.period.kind),
    );
    if (small.expenseCount < minCount ||
        small.distinctDaysCount < policy.minSmallRecurringDistinctDays ||
        BigInt.from(small.totalSpentCents) < minTotalBig) {
      return null;
    }

    const type = BehavioralInsightType.smallRecurringSpending;
    return EligibleInsightCandidate(
      type: type,
      priority: type.defaultPriority,
      evidence: InsightEvidence(
        periodRange: calculation.period.selectedRange,
        expenseCount: small.expenseCount,
        distinctDaysCount: small.distinctDaysCount,
        amountCents: small.totalSpentCents,
        thresholdCents: small.thresholdCents,
        percentageBasisPoints: small.shareOfTotalSpentBasisPoints,
        categoryId: small.isDominantCategoryKnown
            ? small.dominantCategoryId
            : null,
      ),
    );
  }

  EligibleInsightCandidate? _evaluateCategoryConcentrationRule(
    HabitsCalculationResult calculation,
    HabitsPolicy policy,
  ) {
    // Requires at least two distinct recorded category IDs.
    if (calculation.categories.length < 2) {
      return null;
    }

    // Inspect only the actual highest-ranked category; never promote #2.
    final top = calculation.categories.first;
    if (!top.isKnownCategory) {
      return null;
    }
    if (top.categoryId == ExpenseCategoryCatalog.uncategorized.id) {
      return null;
    }
    if (top.expenseCount < policy.minCategoryConcentrationExpenseCount) {
      return null;
    }

    // Exact unrounded ratio check (never relies on rounded shareBasisPoints).
    if (!HabitsArithmetic.meetsExactPercentageAtLeast(
      numerator: BigInt.from(top.spentCents),
      denominator: BigInt.from(calculation.summary.totalSpentCents),
      percentThreshold: policy.minCategoryConcentrationPercent,
    )) {
      return null;
    }

    final scaledTopSpent = BigInt.from(top.spentCents) * BigInt.from(100);
    final totalBig = BigInt.from(calculation.summary.totalSpentCents);
    final isApproximate = scaledTopSpent % totalBig != BigInt.zero;
    final directWholePercent = HabitsArithmetic.roundHalfUpNonNegativeBig(
      scaledTopSpent,
      totalBig,
    );

    const type = BehavioralInsightType.categoryConcentration;
    return EligibleInsightCandidate(
      type: type,
      priority: type.defaultPriority,
      isApproximatePercentage: isApproximate,
      displayWholePercent: directWholePercent,
      evidence: InsightEvidence(
        periodRange: calculation.period.selectedRange,
        expenseCount: top.expenseCount,
        distinctDaysCount: top.activeDaysCount,
        amountCents: top.spentCents,
        categoryId: top.categoryId,
        percentageBasisPoints: top.shareBasisPoints,
      ),
    );
  }

  EligibleInsightCandidate? _evaluateRecurringMerchantRule(
    HabitsCalculationResult calculation,
    HabitsPolicy policy,
  ) {
    final merchant = calculation.topInsightEligibleMerchant;
    if (merchant == null) {
      return null;
    }
    if (merchant.expenseCount < policy.minRecurringMerchantInsightExpenseCount ||
        merchant.activeDaysCount <
            policy.minRecurringMerchantInsightActiveDays) {
      return null;
    }

    const type = BehavioralInsightType.recurringMerchant;
    return EligibleInsightCandidate(
      type: type,
      priority: type.defaultPriority,
      evidence: InsightEvidence(
        periodRange: calculation.period.selectedRange,
        expenseCount: merchant.expenseCount,
        distinctDaysCount: merchant.activeDaysCount,
        amountCents: merchant.totalSpentCents,
        merchantDisplayName: merchant.displayName,
      ),
    );
  }
}
