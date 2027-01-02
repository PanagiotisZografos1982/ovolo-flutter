import 'package:material_ui/material_ui.dart';

import '../../../core/theme/ovolo_colors.dart';
import '../../../core/theme/ovolo_typography.dart';
import '../domain/spending_habit_summary.dart';
import '../insights/habits_greek_formatter.dart';
import 'habits_card_chrome.dart';

/// Displays factual M1–M3 spending habit metrics for the complete selected
/// period with explicit units and denominators (provisional design).
///
/// Never renders null averages as zero and clarifies that days without recorded
/// expenses do not prove zero real-world spending.
class HabitsSummaryCard extends StatelessWidget {
  const HabitsSummaryCard({super.key, required this.summary});

  final SpendingHabitSummary summary;

  @override
  Widget build(BuildContext context) {
    final activeDaysShare = HabitsGreekFormatter.formatDirectRatioPercent(
      numerator: BigInt.from(summary.activeDaysCount),
      denominator: BigInt.from(summary.periodCalendarDays),
    );
    final calendarDaysLabel = summary.periodCalendarDays == 1
        ? '1 ημέρα'
        : '${summary.periodCalendarDays} ημέρες';

    return HabitsCardContainer(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: const Text(
              'Σύνοψη καταγεγραμμένων δαπανών',
              style: OvoloTypography.heading,
            ),
          ),
          const SizedBox(height: 12),
          HabitsMetricTile(
            label: 'Σύνολο καταγεγραμμένων δαπανών',
            value: HabitsGreekFormatter.formatEuroCents(
              summary.totalSpentCents,
            ),
            supportingNote: HabitsGreekFormatter.formatExpenseRecordCount(
              summary.recordedExpenseCount,
            ),
            emphasizeValue: true,
          ),
          const SizedBox(height: 12),
          const Divider(height: 1, color: OvoloColors.border),
          const SizedBox(height: 12),
          HabitsMetricTile(
            label: 'Ημέρες με καταγραφές',
            value:
                '${summary.activeDaysCount} από ${summary.periodCalendarDays} '
                '${summary.periodCalendarDays == 1 ? 'ημέρα' : 'ημέρες'}',
            supportingNote: summary.isEmpty
                ? null
                : 'Ποσοστό ημερών με καταγραφές: $activeDaysShare',
          ),
          if (summary.averagePerExpenseCents != null) ...[
            const SizedBox(height: 12),
            HabitsMetricTile(
              label: 'Μέσος όρος ανά καταχώρηση',
              value: HabitsGreekFormatter.formatEuroCents(
                summary.averagePerExpenseCents!,
              ),
              supportingNote:
                  'Με βάση ${HabitsGreekFormatter.formatExpenseRecordCount(summary.recordedExpenseCount)}',
            ),
          ],
          if (summary.averagePerActiveDayCents != null) ...[
            const SizedBox(height: 12),
            HabitsMetricTile(
              label: 'Μέσος όρος ανά ημέρα με καταγραφές',
              value: HabitsGreekFormatter.formatEuroCents(
                summary.averagePerActiveDayCents!,
              ),
              supportingNote:
                  'Με βάση ${HabitsGreekFormatter.formatDistinctDaysCount(summary.activeDaysCount)}',
            ),
          ],
          if (summary.averagePerCalendarDayCents != null) ...[
            const SizedBox(height: 12),
            HabitsMetricTile(
              label: 'Μέσος όρος ανά ημερολογιακή ημέρα περιόδου',
              value: HabitsGreekFormatter.formatEuroCents(
                summary.averagePerCalendarDayCents!,
              ),
              supportingNote: 'Με παρονομαστή $calendarDaysLabel περιόδου',
            ),
          ],
          if (summary.averageExpensesPerActiveDayTenths != null) ...[
            const SizedBox(height: 12),
            HabitsMetricTile(
              label: 'Συχνότητα καταγραφών',
              value:
                  '${HabitsGreekFormatter.formatTenths(summary.averageExpensesPerActiveDayTenths!)} '
                  '${summary.averageExpensesPerActiveDayTenths == 10 ? 'καταχώρηση' : 'καταχωρήσεις'} '
                  'ανά ενεργή ημέρα',
            ),
          ],
          const SizedBox(height: 12),
          Text(
            'Οι ημέρες χωρίς καταχωρήσεις δεν αποδεικνύουν ότι δεν έγιναν πραγματικές δαπάνες.',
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
