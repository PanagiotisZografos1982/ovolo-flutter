import '../../../core/models/expense_category.dart';
import 'habits_period.dart';

/// Approved behavioral insight rule identifiers in deterministic priority order.
enum BehavioralInsightType {
  /// Priority 1: Meaningful increase in recorded spending vs comparable previous period.
  periodSpendingIncrease,

  /// Priority 2: Meaningful decrease in recorded spending vs comparable previous period.
  periodSpendingDecrease,

  /// Priority 3: Frequent low-value recorded expenses across distinct days.
  smallRecurringSpending,

  /// Priority 4: High share of recorded spending concentrated in one known category.
  categoryConcentration,

  /// Priority 5: Frequently repeated recorded merchant name across distinct days.
  recurringMerchant;

  /// Default deterministic 1-based priority matching the approved A8.2 order.
  int get defaultPriority => index + 1;
}

/// Availability state of behavioral insights for a resolved snapshot.
enum HabitsInsightAvailability {
  /// Zero recorded expenses exist in the selected period.
  empty,

  /// Recorded expenses exist, but below the global evidence gate.
  insufficientData,

  /// Global evidence gate was met, but no insight rule crossed its threshold.
  /// This is a neutral observation, not proof of healthy or balanced spending.
  noNotablePatterns,

  /// One or more evidence-backed insights were emitted.
  available,
}

/// Immutable, traceable supporting data backing a single [BehavioralInsight].
///
/// Every value maps directly to calculated recorded-expense metrics. Carries no
/// GPS coordinates, entry methods, notification metadata, or fabricated values.
final class InsightEvidence {
  /// Creates validated traceable evidence for a behavioral insight.
  InsightEvidence({
    required this.periodRange,
    required this.expenseCount,
    required this.distinctDaysCount,
    required this.amountCents,
    this.comparisonPreviousRange,
    this.comparisonPreviousAmountCents,
    this.comparisonPreviousExpenseCount,
    this.deltaCents,
    this.percentageBasisPoints,
    this.thresholdCents,
    this.categoryId,
    this.merchantDisplayName,
  }) {
    if (expenseCount < 1) {
      throw ArgumentError.value(
        expenseCount,
        'expenseCount',
        'Must be at least 1',
      );
    }
    if (distinctDaysCount < 1 || distinctDaysCount > expenseCount) {
      throw ArgumentError.value(
        distinctDaysCount,
        'distinctDaysCount',
        'Must be between 1 and expenseCount',
      );
    }
    if (amountCents < expenseCount) {
      throw ArgumentError.value(
        amountCents,
        'amountCents',
        'Must be at least expenseCount',
      );
    }
    final hasComparisonRange = comparisonPreviousRange != null;
    final hasComparisonAmount = comparisonPreviousAmountCents != null;
    final hasComparisonCount = comparisonPreviousExpenseCount != null;
    final hasDelta = deltaCents != null;
    if (hasComparisonRange ||
        hasComparisonAmount ||
        hasComparisonCount ||
        hasDelta) {
      if (!hasComparisonRange ||
          !hasComparisonAmount ||
          !hasComparisonCount ||
          !hasDelta) {
        throw ArgumentError(
          'Comparison evidence fields must all be provided together',
        );
      }
      if (comparisonPreviousRange!.dayCount != periodRange.dayCount) {
        throw ArgumentError(
          'comparisonPreviousRange must match periodRange dayCount',
          'comparisonPreviousRange',
        );
      }
      if (!comparisonPreviousRange!.end.isBefore(periodRange.start)) {
        throw ArgumentError(
          'comparisonPreviousRange must precede periodRange',
          'comparisonPreviousRange',
        );
      }
      if (comparisonPreviousExpenseCount! < 1) {
        throw ArgumentError.value(
          comparisonPreviousExpenseCount,
          'comparisonPreviousExpenseCount',
          'Must be at least 1',
        );
      }
      if (comparisonPreviousAmountCents! < comparisonPreviousExpenseCount!) {
        throw ArgumentError.value(
          comparisonPreviousAmountCents,
          'comparisonPreviousAmountCents',
          'Must be at least comparisonPreviousExpenseCount',
        );
      }
      if (BigInt.from(amountCents) - BigInt.from(comparisonPreviousAmountCents!) !=
          BigInt.from(deltaCents!)) {
        throw ArgumentError(
          'deltaCents must equal amountCents - comparisonPreviousAmountCents',
          'deltaCents',
        );
      }
    }
    if (thresholdCents != null && thresholdCents! < 1) {
      throw ArgumentError.value(
        thresholdCents,
        'thresholdCents',
        'Must be at least 1 cent',
      );
    }
    if (categoryId != null && categoryId!.trim().isEmpty) {
      throw ArgumentError.value(categoryId, 'categoryId', 'Must not be blank');
    }
    if (merchantDisplayName != null && merchantDisplayName!.trim().isEmpty) {
      throw ArgumentError.value(
        merchantDisplayName,
        'merchantDisplayName',
        'Must not be blank',
      );
    }
  }

  /// Calendar window directly evaluated for this insight (the comparable
  /// current window for period-comparison insights, or the selected period).
  final HabitsDateRange periodRange;

  /// Comparable previous window for period-change insights, otherwise `null`.
  final HabitsDateRange? comparisonPreviousRange;

  /// Count of supporting recorded expenses in [periodRange].
  final int expenseCount;

  /// Distinct local calendar days of supporting recorded expenses.
  final int distinctDaysCount;

  /// Supporting recorded amount in integer euro cents.
  final int amountCents;

  /// Previous-period recorded amount in integer euro cents, if applicable.
  final int? comparisonPreviousAmountCents;

  /// Previous-period recorded expense count, if applicable.
  final int? comparisonPreviousExpenseCount;

  /// Signed euro-cent delta against previous period, if applicable.
  final int? deltaCents;

  /// Rounded display percentage in basis points (signed for period changes,
  /// `0..10000` for shares), if applicable.
  final int? percentageBasisPoints;

  /// Supporting monetary threshold in cents (e.g. `1000` for low-value pattern).
  final int? thresholdCents;

  /// Supporting category identifier, if applicable.
  final String? categoryId;

  /// Supporting original recorded merchant display name, if applicable.
  final String? merchantDisplayName;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is InsightEvidence &&
          other.periodRange == periodRange &&
          other.comparisonPreviousRange == comparisonPreviousRange &&
          other.expenseCount == expenseCount &&
          other.distinctDaysCount == distinctDaysCount &&
          other.amountCents == amountCents &&
          other.comparisonPreviousAmountCents ==
              comparisonPreviousAmountCents &&
          other.comparisonPreviousExpenseCount ==
              comparisonPreviousExpenseCount &&
          other.deltaCents == deltaCents &&
          other.percentageBasisPoints == percentageBasisPoints &&
          other.thresholdCents == thresholdCents &&
          other.categoryId == categoryId &&
          other.merchantDisplayName == merchantDisplayName;

  @override
  int get hashCode => Object.hash(
    periodRange,
    comparisonPreviousRange,
    expenseCount,
    distinctDaysCount,
    amountCents,
    comparisonPreviousAmountCents,
    comparisonPreviousExpenseCount,
    deltaCents,
    percentageBasisPoints,
    thresholdCents,
    categoryId,
    merchantDisplayName,
  );
}

/// Immutable explainable behavioral insight separating factual recorded-data
/// [observation] from supportive non-judgmental [suggestion].
final class BehavioralInsight {
  /// Creates a validated behavioral insight bound to its [evidence].
  BehavioralInsight({
    required this.type,
    required this.priority,
    required this.observation,
    required this.suggestion,
    required this.evidence,
  }) {
    if (priority < 1) {
      throw ArgumentError.value(priority, 'priority', 'Must be at least 1');
    }
    if (observation.trim().isEmpty) {
      throw ArgumentError.value(
        observation,
        'observation',
        'Must not be blank',
      );
    }
    if (suggestion.trim().isEmpty) {
      throw ArgumentError.value(suggestion, 'suggestion', 'Must not be blank');
    }

    // Type-specific evidence consistency guards.
    switch (type) {
      case BehavioralInsightType.periodSpendingIncrease:
        if (evidence.deltaCents == null ||
            evidence.deltaCents! <= 0 ||
            evidence.percentageBasisPoints == null ||
            evidence.percentageBasisPoints! < 0) {
          throw ArgumentError(
            'periodSpendingIncrease requires positive comparison delta evidence',
            'evidence',
          );
        }
      case BehavioralInsightType.periodSpendingDecrease:
        if (evidence.deltaCents == null ||
            evidence.deltaCents! >= 0 ||
            evidence.percentageBasisPoints == null ||
            evidence.percentageBasisPoints! > 0) {
          throw ArgumentError(
            'periodSpendingDecrease requires negative comparison delta evidence',
            'evidence',
          );
        }
      case BehavioralInsightType.smallRecurringSpending:
        if (evidence.thresholdCents == null ||
            evidence.percentageBasisPoints == null ||
            evidence.percentageBasisPoints! < 0 ||
            evidence.percentageBasisPoints! > 10000) {
          throw ArgumentError(
            'smallRecurringSpending requires thresholdCents and share basis points',
            'evidence',
          );
        }
      case BehavioralInsightType.categoryConcentration:
        if (evidence.categoryId == null ||
            !ExpenseCategoryCatalog.containsId(evidence.categoryId!) ||
            evidence.percentageBasisPoints == null ||
            evidence.percentageBasisPoints! < 0 ||
            evidence.percentageBasisPoints! > 10000) {
          throw ArgumentError(
            'categoryConcentration requires a known catalog categoryId and share basis points',
            'evidence',
          );
        }
      case BehavioralInsightType.recurringMerchant:
        if (evidence.merchantDisplayName == null) {
          throw ArgumentError(
            'recurringMerchant requires merchantDisplayName evidence',
            'evidence',
          );
        }
    }
  }

  /// Rule identifier for this insight.
  final BehavioralInsightType type;

  /// Deterministic display priority (lower number displays first).
  final int priority;

  /// Greek factual observation grounded strictly in recorded expenses.
  final String observation;

  /// Greek supportive, non-judgmental mindfulness suggestion.
  final String suggestion;

  /// Traceable supporting metrics backing this insight.
  final InsightEvidence evidence;

  /// Deterministic priority ordering: `priority ASC`, then `type.index ASC`.
  static int comparePriority(BehavioralInsight a, BehavioralInsight b) {
    final byPriority = a.priority.compareTo(b.priority);
    if (byPriority != 0) return byPriority;
    return a.type.index.compareTo(b.type.index);
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is BehavioralInsight &&
          other.type == type &&
          other.priority == priority &&
          other.observation == observation &&
          other.suggestion == suggestion &&
          other.evidence == evidence;

  @override
  int get hashCode =>
      Object.hash(type, priority, observation, suggestion, evidence);

  @override
  String toString() =>
      'BehavioralInsight(type: ${type.name}, priority: $priority)';
}
