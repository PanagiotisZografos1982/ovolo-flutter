import 'package:material_ui/material_ui.dart';

import '../../../core/theme/ovolo_colors.dart';
import '../../../core/theme/ovolo_typography.dart';
import '../domain/behavioral_insight.dart';
import 'habits_card_chrome.dart';

/// Displays a single evidence-backed [BehavioralInsight], clearly separating
/// factual observation from optional non-judgmental suggestion (provisional).
class BehavioralInsightCard extends StatelessWidget {
  const BehavioralInsightCard({super.key, required this.insight});

  final BehavioralInsight insight;

  IconData get _icon => switch (insight.type) {
    BehavioralInsightType.periodSpendingIncrease => Icons.north_east,
    BehavioralInsightType.periodSpendingDecrease => Icons.south_east,
    BehavioralInsightType.smallRecurringSpending => Icons.repeat,
    BehavioralInsightType.categoryConcentration => Icons.donut_large_outlined,
    BehavioralInsightType.recurringMerchant => Icons.storefront_outlined,
  };

  String get _title => switch (insight.type) {
    BehavioralInsightType.periodSpendingIncrease =>
      'Μεταβολή καταγεγραμμένων δαπανών',
    BehavioralInsightType.periodSpendingDecrease =>
      'Μεταβολή καταγεγραμμένων δαπανών',
    BehavioralInsightType.smallRecurringSpending =>
      'Επαναλαμβανόμενες μικρές δαπάνες',
    BehavioralInsightType.categoryConcentration => 'Συγκέντρωση ανά κατηγορία',
    BehavioralInsightType.recurringMerchant =>
      'Επαναλαμβανόμενη ονομασία εμπόρου',
  };

  @override
  Widget build(BuildContext context) {
    return Semantics(
      container: true,
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: OvoloColors.background,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: OvoloColors.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: ExcludeSemantics(
                    child: Icon(_icon, size: 20, color: OvoloColors.primary),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _title,
                    style: OvoloTypography.body.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                    softWrap: true,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'Παρατήρηση',
              style: OvoloTypography.caption.copyWith(
                color: OvoloColors.textSecondary,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              insight.observation,
              style: OvoloTypography.body,
              softWrap: true,
            ),
            const SizedBox(height: 8),
            Text(
              'Πρόταση',
              style: OvoloTypography.caption.copyWith(
                color: OvoloColors.textSecondary,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              insight.suggestion,
              style: OvoloTypography.body.copyWith(
                color: OvoloColors.textSecondary,
              ),
              softWrap: true,
            ),
          ],
        ),
      ),
    );
  }
}

/// Renders the behavioral insights section for all four
/// [HabitsInsightAvailability] states without re-evaluating domain rules or
/// hardcoding policy thresholds (provisional design).
class BehavioralInsightsSection extends StatelessWidget {
  const BehavioralInsightsSection({
    super.key,
    required this.availability,
    required this.insights,
  });

  final HabitsInsightAvailability availability;
  final List<BehavioralInsight> insights;

  @override
  Widget build(BuildContext context) {
    return HabitsCardContainer(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: const Text(
              'Συμπεριφορικές παρατηρήσεις',
              style: OvoloTypography.heading,
            ),
          ),
          const SizedBox(height: 12),
          ...switch (availability) {
            HabitsInsightAvailability.empty => const [
              HabitsNoticeBanner(
                icon: Icons.info_outline,
                message:
                    'Δεν υπάρχουν καταγεγραμμένες δαπάνες σε αυτή την περίοδο '
                    'για εμφάνιση παρατηρήσεων.',
              ),
            ],
            HabitsInsightAvailability.insufficientData => const [
              HabitsNoticeBanner(
                icon: Icons.hourglass_bottom_outlined,
                message:
                    'Δεν υπάρχουν ακόμη αρκετές καταγεγραμμένες δαπάνες ή '
                    'διαφορετικές ημέρες καταγραφής σε αυτή την περίοδο για να '
                    'προκύψουν αξιόπιστες παρατηρήσεις.',
              ),
            ],
            HabitsInsightAvailability.noNotablePatterns => const [
              HabitsNoticeBanner(
                icon: Icons.insights_outlined,
                message:
                    'Με βάση τις καταγεγραμμένες δαπάνες της περιόδου, δεν '
                    'προέκυψε κάποια αξιοσημείωτη παρατήρηση με τα τρέχοντα '
                    'κριτήρια.',
              ),
            ],
            HabitsInsightAvailability.available => [
              for (var i = 0; i < insights.length; i++) ...[
                if (i > 0) const SizedBox(height: 12),
                BehavioralInsightCard(insight: insights[i]),
              ],
            ],
          },
        ],
      ),
    );
  }
}
