import '../calculations/habits_calculation_result.dart';
import '../domain/behavioral_insight.dart';
import '../domain/habits_snapshot.dart';
import 'behavioral_insight_evaluator.dart';
import 'habits_greek_formatter.dart';

/// Pure-Dart presenter that renders [EligibleInsightCandidate] records into
/// supportive, neutral, non-judgmental Greek [BehavioralInsight] models.
///
/// Separates Greek wording and formatting from behavioral eligibility logic.
final class GreekBehavioralInsightPresenter {
  const GreekBehavioralInsightPresenter();

  /// Renders [candidate] into a Greek [BehavioralInsight] bound to exact evidence.
  BehavioralInsight present(EligibleInsightCandidate candidate) {
    final evidence = candidate.evidence;
    final (observation, suggestion) = switch (candidate.type) {
      BehavioralInsightType.periodSpendingIncrease => _presentIncrease(
        candidate,
      ),
      BehavioralInsightType.periodSpendingDecrease => _presentDecrease(
        candidate,
      ),
      BehavioralInsightType.smallRecurringSpending => _presentSmallRecurring(
        evidence,
      ),
      BehavioralInsightType.categoryConcentration =>
        _presentCategoryConcentration(candidate),
      BehavioralInsightType.recurringMerchant => _presentRecurringMerchant(
        evidence,
      ),
    };

    return BehavioralInsight(
      type: candidate.type,
      priority: candidate.priority,
      observation: observation,
      suggestion: suggestion,
      evidence: evidence,
    );
  }

  String _formatCandidateWholePercent(EligibleInsightCandidate candidate) {
    final direct = candidate.displayWholePercent;
    if (direct != null) {
      return '$direct%';
    }
    return HabitsGreekFormatter.formatBasisPointsMagnitudePercent(
      candidate.evidence.percentageBasisPoints!,
    );
  }

  (String, String) _presentIncrease(EligibleInsightCandidate candidate) {
    final evidence = candidate.evidence;
    final percent = _formatCandidateWholePercent(candidate);
    final deltaEuro = HabitsGreekFormatter.formatEuroMagnitudeCents(
      evidence.deltaCents!,
    );
    final previousRange = HabitsGreekFormatter.formatDateRange(
      evidence.comparisonPreviousRange!,
    );
    final currentScope = candidate.isTruncatedComparison
        ? 'του συγκρίσιμου διαστήματος (${HabitsGreekFormatter.formatDateRange(evidence.periodRange)})'
        : 'του συγκρίσιμου διαστήματος';
    final percentPhrase = candidate.isApproximatePercentage
        ? 'περίπου $percent'
        : percent;

    final observation =
        'Με βάση τις καταγεγραμμένες δαπάνες σου, το σύνολο $currentScope '
        'είναι αυξημένο κατά $percentPhrase ($deltaEuro) σε σχέση με το '
        'αντίστοιχο προηγούμενο διάστημα ($previousRange).';
    const suggestion =
        'Αν θέλεις, εξέτασε τις καταγραφές των δύο περιόδων για να κατανοήσεις '
        'καλύτερα τη διαφορά.';
    return (observation, suggestion);
  }

  (String, String) _presentDecrease(EligibleInsightCandidate candidate) {
    final evidence = candidate.evidence;
    final percent = _formatCandidateWholePercent(candidate);
    final deltaEuro = HabitsGreekFormatter.formatEuroMagnitudeCents(
      evidence.deltaCents!,
    );
    final previousRange = HabitsGreekFormatter.formatDateRange(
      evidence.comparisonPreviousRange!,
    );
    final currentScope = candidate.isTruncatedComparison
        ? 'του συγκρίσιμου διαστήματος (${HabitsGreekFormatter.formatDateRange(evidence.periodRange)})'
        : 'του συγκρίσιμου διαστήματος';
    final percentPhrase = candidate.isApproximatePercentage
        ? 'περίπου $percent'
        : percent;

    final observation =
        'Με βάση τις καταγεγραμμένες δαπάνες σου, το σύνολο $currentScope '
        'είναι μειωμένο κατά $percentPhrase ($deltaEuro) σε σχέση με το '
        'αντίστοιχο προηγούμενο διάστημα ($previousRange).';
    const suggestion =
        'Αν θέλεις, έλεγξε αν οι καταγραφές των δύο περιόδων είναι συγκρίσιμες '
        'και εξέτασε τις διαφορές τους.';
    return (observation, suggestion);
  }

  (String, String) _presentSmallRecurring(InsightEvidence evidence) {
    final countText = HabitsGreekFormatter.formatSmallExpenseCount(
      evidence.expenseCount,
    );
    final thresholdText = HabitsGreekFormatter.formatEuroCents(
      evidence.thresholdCents!,
    );
    final daysText = HabitsGreekFormatter.formatDistinctDaysCount(
      evidence.distinctDaysCount,
    );
    final amountText = HabitsGreekFormatter.formatEuroCents(
      evidence.amountCents,
    );

    final observation =
        'Κατέγραψες $countText έως $thresholdText σε $daysText, συνολικής αξίας '
        '$amountText.';
    const suggestion =
        'Ίσως αξίζει να εξετάσεις τις μικρές καθημερινές δαπάνες σου, καθώς '
        'συσσωρεύονται σταδιακά μέσα στην περίοδο.';
    return (observation, suggestion);
  }

  (String, String) _presentCategoryConcentration(
    EligibleInsightCandidate candidate,
  ) {
    final evidence = candidate.evidence;
    final categoryName = HabitsGreekFormatter.safeCategoryLabel(
      evidence.categoryId!,
    );
    final shareText = _formatCandidateWholePercent(candidate);
    final sharePhrase = candidate.isApproximatePercentage
        ? 'περίπου το $shareText'
        : 'το $shareText';

    final observation =
        'Η κατηγορία «$categoryName» συγκεντρώνει $sharePhrase του συνολικού '
        'καταγεγραμμένου ποσού.';
    const suggestion =
        'Αν θέλεις, δες αν αυτή η κατανομή ταιριάζει με τις προτεραιότητές σου '
        'για την περίοδο.';
    return (observation, suggestion);
  }

  (String, String) _presentRecurringMerchant(InsightEvidence evidence) {
    final countText = HabitsGreekFormatter.formatExpenseRecordCount(
      evidence.expenseCount,
    );
    final daysText = HabitsGreekFormatter.formatDistinctDaysCount(
      evidence.distinctDaysCount,
    );

    final observation =
        'Η ονομασία εμπόρου «${evidence.merchantDisplayName!}» εμφανίζεται σε '
        '$countText σε $daysText.';
    const suggestion =
        'Η επίγνωση των επαναλαμβανόμενων καταχωρήσεων μπορεί να σε βοηθήσει να '
        'παρατηρήσεις πιο καθαρά τις συνήθειές σου.';
    return (observation, suggestion);
  }
}

/// Pure-Dart behavioral insights engine assembling the final immutable
/// [HabitsSnapshot] from an A8.4 [HabitsCalculationResult].
///
/// Preserves all calculated metrics untouched and never invents placeholder
/// insights or mutates caller collections.
final class BehavioralInsightsEngine {
  /// Creates an engine with default deterministic evaluator and Greek presenter.
  const BehavioralInsightsEngine({
    this.evaluator = const BehavioralInsightEvaluator(),
    this.presenter = const GreekBehavioralInsightPresenter(),
  });

  /// Rule eligibility and priority evaluator.
  final BehavioralInsightEvaluator evaluator;

  /// Greek observation and suggestion presenter.
  final GreekBehavioralInsightPresenter presenter;

  /// Evaluates behavioral insights over [calculation] and builds the final
  /// immutable [HabitsSnapshot].
  HabitsSnapshot buildSnapshot(HabitsCalculationResult calculation) {
    final evaluation = evaluator.evaluate(calculation);
    final insights = [
      for (final candidate in evaluation.candidates)
        presenter.present(candidate),
    ];

    return HabitsSnapshot(
      period: calculation.period,
      summary: calculation.summary,
      categories: calculation.categories,
      smallRecurring: calculation.smallRecurring,
      recurringMerchants: calculation.recurringMerchants,
      comparison: calculation.comparison,
      insightAvailability: evaluation.availability,
      insights: insights,
      excludedFutureExpenseCount: calculation.excludedFutureExpenseCount,
    );
  }
}
