import 'package:material_ui/material_ui.dart';

import '../../../core/theme/ovolo_colors.dart';
import '../../../core/theme/ovolo_typography.dart';
import '../domain/category_habit_summary.dart';
import '../insights/habits_greek_formatter.dart';
import 'habits_card_chrome.dart';

/// Displays the deterministically ordered M4 category distribution with safe
/// Greek labels, direct exact-ratio percentages, and native horizontal bars
/// backed by textual equivalents (provisional design).
class CategoryHabitsCard extends StatelessWidget {
  const CategoryHabitsCard({
    super.key,
    required this.categories,
    required this.totalSpentCents,
  });

  final List<CategoryHabitSummary> categories;
  final int totalSpentCents;

  @override
  Widget build(BuildContext context) {
    return HabitsCardContainer(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: const Text(
              'Κατανομή ανά κατηγορία',
              style: OvoloTypography.heading,
            ),
          ),
          const SizedBox(height: 12),
          if (categories.isEmpty)
            const HabitsNoticeBanner(
              icon: Icons.category_outlined,
              message:
                  'Δεν υπάρχουν καταγεγραμμένες κατηγορίες δαπανών για αυτή '
                  'την περίοδο.',
            )
          else ...[
            for (var i = 0; i < categories.length; i++) ...[
              if (i > 0) const SizedBox(height: 14),
              _CategoryHabitRow(
                category: categories[i],
                totalSpentCents: totalSpentCents,
              ),
            ],
            const SizedBox(height: 12),
            Text(
              'Τα ποσοστά στρογγυλοποιούνται ανεξάρτητα ανά κατηγορία.',
              style: OvoloTypography.caption.copyWith(
                color: OvoloColors.textSecondary,
              ),
              softWrap: true,
            ),
          ],
        ],
      ),
    );
  }
}

class _CategoryHabitRow extends StatelessWidget {
  const _CategoryHabitRow({
    required this.category,
    required this.totalSpentCents,
  });

  final CategoryHabitSummary category;
  final int totalSpentCents;

  @override
  Widget build(BuildContext context) {
    final label = HabitsGreekFormatter.safeCategoryLabel(category.categoryId);
    final amountText = HabitsGreekFormatter.formatEuroCents(
      category.spentCents,
    );
    final shareText = totalSpentCents > 0
        ? HabitsGreekFormatter.formatDirectRatioPercent(
            numerator: BigInt.from(category.spentCents),
            denominator: BigInt.from(totalSpentCents),
          )
        : HabitsGreekFormatter.formatBasisPointsMagnitudePercent(
            category.shareBasisPoints,
          );
    final countText = HabitsGreekFormatter.formatExpenseRecordCount(
      category.expenseCount,
    );
    final daysText = HabitsGreekFormatter.formatDistinctDaysCount(
      category.activeDaysCount,
    );
    final avgText = HabitsGreekFormatter.formatEuroCents(
      category.averagePerExpenseCents,
    );
    final barFraction = (category.shareBasisPoints / 10000).clamp(0.0, 1.0);

    return Semantics(
      container: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: OvoloTypography.body.copyWith(fontWeight: FontWeight.w600),
            softWrap: true,
          ),
          const SizedBox(height: 2),
          Text(
            '$amountText ($shareText)',
            style: OvoloTypography.body,
            softWrap: true,
          ),
          const SizedBox(height: 6),
          // Decorative bar excluded from semantics because exact textual
          // amount, percentage, count, and days are already announced once.
          ExcludeSemantics(
            child: LinearProgressIndicator(
              value: barFraction,
              color: OvoloColors.primary,
              backgroundColor: OvoloColors.border,
              minHeight: 8,
              trackGap: 0,
              stopIndicatorRadius: 0,
              borderRadius: BorderRadius.circular(999),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '$countText · $daysText · Μέσος όρος $avgText',
            style: OvoloTypography.caption.copyWith(
              color: OvoloColors.textSecondary,
            ),
            softWrap: true,
          ),
        ],
      ),
    );
  }
}
