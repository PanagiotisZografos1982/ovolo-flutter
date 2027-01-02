import 'package:material_ui/material_ui.dart';

import '../../../core/theme/ovolo_colors.dart';
import '../../../core/theme/ovolo_typography.dart';
import '../domain/habit_comparison.dart';
import '../insights/habits_greek_formatter.dart';
import 'habits_card_chrome.dart';

/// Displays the M6 equal-duration comparison against the previous comparable
/// window using neutral visual styling (provisional design).
///
/// Computes displayed whole percentages directly once from exact integer cents
/// via [HabitsGreekFormatter.formatDirectRatioPercent] to avoid double rounding,
/// distinguishes unavailable states from zero change, and never implies actual
/// savings or improved self-control from lower recorded spending.
class HabitComparisonSection extends StatelessWidget {
  const HabitComparisonSection({super.key, required this.comparison});

  final HabitComparison comparison;

  @override
  Widget build(BuildContext context) {
    return HabitsCardContainer(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: const Text(
              'Σύγκριση με προηγούμενο διάστημα',
              style: OvoloTypography.heading,
            ),
          ),
          const SizedBox(height: 12),
          ..._buildBody(),
        ],
      ),
    );
  }

  List<Widget> _buildBody() {
    switch (comparison.status) {
      case HabitComparisonStatus.available:
        return _buildAvailable();
      case HabitComparisonStatus.insufficientElapsedDays:
        return [
          const HabitsNoticeBanner(
            icon: Icons.calendar_today_outlined,
            message:
                'Δεν έχουν περάσει ακόμη αρκετές ημέρες στον τρέχοντα μήνα για '
                'συγκρίσιμη εικόνα με τον προηγούμενο μήνα.',
          ),
          ..._buildWindowDetails(),
        ];
      case HabitComparisonStatus.missingCurrentData:
        return [
          const HabitsNoticeBanner(
            icon: Icons.info_outline,
            message:
                'Δεν υπάρχουν καταγεγραμμένες δαπάνες στο συγκρίσιμο τρέχον '
                'διάστημα για σύγκριση.',
          ),
          ..._buildWindowDetails(),
        ];
      case HabitComparisonStatus.missingPreviousData:
        final prevRange = HabitsGreekFormatter.formatDateRange(
          comparison.previousWindow!,
        );
        return [
          HabitsNoticeBanner(
            icon: Icons.info_outline,
            message:
                'Δεν υπάρχουν καταγεγραμμένες δαπάνες στο αντίστοιχο '
                'προηγούμενο διάστημα ($prevRange) για σύγκριση. Η απουσία '
                'καταγραφών δεν αποδεικνύει μηδενικές δαπάνες.',
          ),
          ..._buildWindowDetails(),
        ];
      case HabitComparisonStatus.periodOutOfRange:
        return const [
          HabitsNoticeBanner(
            icon: Icons.info_outline,
            message:
                'Δεν υπάρχει διαθέσιμο προηγούμενο διάστημα για σύγκριση σε '
                'αυτή την ημερομηνία.',
          ),
        ];
      case HabitComparisonStatus.unrepresentable:
        return [
          const HabitsNoticeBanner(
            icon: Icons.info_outline,
            message:
                'Η ποσοστιαία μεταβολή δεν μπορεί να απεικονιστεί με ασφάλεια '
                'για αυτά τα ποσά.',
          ),
          ..._buildWindowDetails(),
          const SizedBox(height: 12),
          HabitsMetricTile(
            label: 'Τρέχον συγκρίσιμο διάστημα',
            value: HabitsGreekFormatter.formatEuroCents(
              comparison.currentSpentCents!,
            ),
            supportingNote: HabitsGreekFormatter.formatExpenseRecordCount(
              comparison.currentExpenseCount!,
            ),
          ),
          const SizedBox(height: 8),
          HabitsMetricTile(
            label: 'Προηγούμενο συγκρίσιμο διάστημα',
            value: HabitsGreekFormatter.formatEuroCents(
              comparison.previousSpentCents!,
            ),
            supportingNote: HabitsGreekFormatter.formatExpenseRecordCount(
              comparison.previousExpenseCount!,
            ),
          ),
        ];
    }
  }

  List<Widget> _buildAvailable() {
    final deltaCents = comparison.deltaCents!;
    final previousSpent = comparison.previousSpentCents!;
    final directPercent = HabitsGreekFormatter.formatDirectRatioPercent(
      numerator: BigInt.from(deltaCents),
      denominator: BigInt.from(previousSpent),
      includeSign: true,
    );
    final signedDeltaEuro = HabitsGreekFormatter.formatSignedEuroDeltaCents(
      deltaCents,
    );

    final (IconData icon, String headline) = deltaCents == 0
        ? (
            Icons.drag_handle,
            'Καμία μεταβολή στο σύνολο (0 € · 0%)',
          )
        : deltaCents > 0
        ? (
            Icons.north_east,
            'Αύξηση καταγεγραμμένων δαπανών: $signedDeltaEuro ($directPercent)',
          )
        : (
            Icons.south_east,
            'Μείωση καταγεγραμμένων δαπανών: $signedDeltaEuro ($directPercent)',
          );

    return [
      // Neutral visual styling for both increases and decreases (never failure/success).
      HabitsNoticeBanner(
        icon: icon,
        message: headline,
        backgroundColor: OvoloColors.background,
        borderColor: OvoloColors.border,
        foregroundColor: OvoloColors.textPrimary,
      ),
      const SizedBox(height: 12),
      HabitsMetricTile(
        label:
            'Τρέχον συγκρίσιμο διάστημα (${HabitsGreekFormatter.formatDateRange(comparison.currentWindow!)})',
        value: HabitsGreekFormatter.formatEuroCents(
          comparison.currentSpentCents!,
        ),
        supportingNote: HabitsGreekFormatter.formatExpenseRecordCount(
          comparison.currentExpenseCount!,
        ),
      ),
      const SizedBox(height: 8),
      HabitsMetricTile(
        label:
            'Προηγούμενο συγκρίσιμο διάστημα (${HabitsGreekFormatter.formatDateRange(comparison.previousWindow!)})',
        value: HabitsGreekFormatter.formatEuroCents(
          comparison.previousSpentCents!,
        ),
        supportingNote: HabitsGreekFormatter.formatExpenseRecordCount(
          comparison.previousExpenseCount!,
        ),
      ),
      if (comparison.isTruncatedForEqualDuration) ...[
        const SizedBox(height: 12),
        Text(
          'Λόγω διαφορετικής διάρκειας μηνών, συγκρίνονται ισόχρονα διαστήματα '
          '${comparison.comparableDays} ημερών, ενώ η σύνοψη παραπάνω αφορά '
          'ολόκληρη την επιλεγμένη περίοδο.',
          key: const ValueKey('habits_truncated_comparison_note'),
          style: OvoloTypography.caption.copyWith(
            color: OvoloColors.textSecondary,
          ),
          softWrap: true,
        ),
      ],
    ];
  }

  List<Widget> _buildWindowDetails() {
    if (comparison.currentWindow == null || comparison.previousWindow == null) {
      return const [];
    }
    final currentRange = HabitsGreekFormatter.formatDateRange(
      comparison.currentWindow!,
    );
    final previousRange = HabitsGreekFormatter.formatDateRange(
      comparison.previousWindow!,
    );
    return [
      const SizedBox(height: 8),
      Text(
        'Συγκρίσιμα διαστήματα: $currentRange έναντι $previousRange.',
        style: OvoloTypography.caption.copyWith(
          color: OvoloColors.textSecondary,
        ),
        softWrap: true,
      ),
    ];
  }
}
