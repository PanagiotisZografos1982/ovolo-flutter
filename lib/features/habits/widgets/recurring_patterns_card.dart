import 'package:material_ui/material_ui.dart';

import '../../../core/theme/ovolo_colors.dart';
import '../../../core/theme/ovolo_typography.dart';
import '../domain/merchant_habit_summary.dart';
import '../domain/small_recurring_pattern.dart';
import '../insights/habits_greek_formatter.dart';
import 'habits_card_chrome.dart';

/// Displays M5 recorded low-value expense metrics and M7 conservatively grouped
/// repeated recorded merchant names (provisional design).
///
/// Explicitly distinguishes recorded merchant names from physical store visits
/// and supports arbitrary long Greek merchant labels without clipping.
class RecurringPatternsCard extends StatelessWidget {
  const RecurringPatternsCard({
    super.key,
    required this.smallRecurring,
    required this.recurringMerchants,
  });

  final SmallRecurringPattern smallRecurring;
  final List<MerchantHabitSummary> recurringMerchants;

  @override
  Widget build(BuildContext context) {
    final thresholdText = HabitsGreekFormatter.formatEuroCents(
      smallRecurring.thresholdCents,
    );

    return HabitsCardContainer(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: const Text(
              'Επαναλαμβανόμενα μοτίβα',
              style: OvoloTypography.heading,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'Μικρές καταγεγραμμένες δαπάνες (έως $thresholdText)',
            style: OvoloTypography.body.copyWith(fontWeight: FontWeight.w600),
            softWrap: true,
          ),
          const SizedBox(height: 8),
          if (smallRecurring.expenseCount == 0)
            HabitsNoticeBanner(
              icon: Icons.repeat,
              message:
                  'Δεν καταγράφηκαν δαπάνες έως $thresholdText σε αυτή την '
                  'περίοδο.',
            )
          else ...[
            HabitsMetricTile(
              label: 'Συνολικό ποσό μικρών δαπανών',
              value: HabitsGreekFormatter.formatEuroCents(
                smallRecurring.totalSpentCents,
              ),
              supportingNote:
                  '${HabitsGreekFormatter.formatSmallExpenseCount(smallRecurring.expenseCount)} '
                  'σε ${HabitsGreekFormatter.formatDistinctDaysCount(smallRecurring.distinctDaysCount)}',
            ),
            if (smallRecurring.dominantCategoryId != null) ...[
              const SizedBox(height: 8),
              HabitsMetricTile(
                label: 'Πιο συχνή κατηγορία μικρών δαπανών',
                value: HabitsGreekFormatter.safeCategoryLabel(
                  smallRecurring.dominantCategoryId!,
                ),
              ),
            ],
            const SizedBox(height: 8),
            HabitsNoticeBanner(
              icon: smallRecurring.qualifiesAsRecurringPattern
                  ? Icons.repeat
                  : Icons.info_outline,
              message: smallRecurring.qualifiesAsRecurringPattern
                  ? 'Πληρούνται τα κριτήρια επαναλαμβανόμενου μοτίβου μικρών δαπανών για την περίοδο.'
                  : 'Καταγεγραμμένες μικρές δαπάνες (δεν πληρούν ακόμη τα κριτήρια επαναλαμβανόμενου μοτίβου).',
              backgroundColor: OvoloColors.background,
              borderColor: OvoloColors.border,
              foregroundColor: OvoloColors.textPrimary,
            ),
          ],
          const SizedBox(height: 16),
          const Divider(height: 1, color: OvoloColors.border),
          const SizedBox(height: 16),
          Text(
            'Επαναλαμβανόμενες ονομασίες εμπόρων',
            style: OvoloTypography.body.copyWith(fontWeight: FontWeight.w600),
            softWrap: true,
          ),
          const SizedBox(height: 4),
          Text(
            'Βασίζεται μόνο στις καταγεγραμμένες ονομασίες και δεν αποδεικνύει '
            'επισκέψεις στο ίδιο φυσικό κατάστημα.',
            style: OvoloTypography.caption.copyWith(
              color: OvoloColors.textSecondary,
            ),
            softWrap: true,
          ),
          const SizedBox(height: 8),
          if (recurringMerchants.isEmpty)
            const HabitsNoticeBanner(
              icon: Icons.storefront_outlined,
              message:
                  'Δεν εντοπίστηκαν επαναλαμβανόμενες ονομασίες εμπόρων σε '
                  'διαφορετικές ημέρες για αυτή την περίοδο.',
            )
          else
            for (var i = 0; i < recurringMerchants.length; i++) ...[
              if (i > 0) const SizedBox(height: 10),
              _MerchantHabitTile(merchant: recurringMerchants[i]),
            ],
        ],
      ),
    );
  }
}

class _MerchantHabitTile extends StatelessWidget {
  const _MerchantHabitTile({required this.merchant});

  final MerchantHabitSummary merchant;

  @override
  Widget build(BuildContext context) {
    final totalText = HabitsGreekFormatter.formatEuroCents(
      merchant.totalSpentCents,
    );
    final avgText = HabitsGreekFormatter.formatEuroCents(
      merchant.averagePerExpenseCents,
    );
    final countText = HabitsGreekFormatter.formatExpenseRecordCount(
      merchant.expenseCount,
    );
    final daysText = HabitsGreekFormatter.formatDistinctDaysCount(
      merchant.activeDaysCount,
    );

    return Semantics(
      container: true,
      child: Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: OvoloColors.background,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: OvoloColors.border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              merchant.displayName,
              style: OvoloTypography.body.copyWith(fontWeight: FontWeight.w600),
              softWrap: true,
            ),
            const SizedBox(height: 4),
            Text(
              '$totalText · $countText · $daysText',
              style: OvoloTypography.body,
              softWrap: true,
            ),
            const SizedBox(height: 2),
            Text(
              'Μέσος όρος: $avgText',
              style: OvoloTypography.caption.copyWith(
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
