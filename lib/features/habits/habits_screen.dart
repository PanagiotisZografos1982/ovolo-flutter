import 'package:material_ui/material_ui.dart';

import '../../core/theme/ovolo_colors.dart';
import '../../core/theme/ovolo_typography.dart';
import 'habits_controller.dart';
import 'widgets/behavioral_insights_section.dart';
import 'widgets/category_habits_card.dart';
import 'widgets/habit_comparison_section.dart';
import 'widgets/habits_card_chrome.dart';
import 'widgets/habits_period_selector.dart';
import 'widgets/habits_state_views.dart';
import 'widgets/habits_summary_card.dart';
import 'widgets/recurring_patterns_card.dart';

/// Body-level, scrollable Greek Habits & Behavioral Insights screen compatible
/// with Ovolo's `AppShell` (provisional design).
///
/// Renders an externally owned [HabitsController] via [ListenableBuilder] and
/// never triggers repository reads in `build()`, creates its own `Scaffold`/
/// `AppBar`, or disposes [controller].
class HabitsScreen extends StatelessWidget {
  const HabitsScreen({super.key, required this.controller});

  /// Externally owned controller supplying immutable [HabitsViewState] snapshots.
  final HabitsController controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final state = controller.state;
        return ListView(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
          children: [
            Semantics(
              header: true,
              child: const Text(
                'Συνήθειες & Παρατηρήσεις',
                style: OvoloTypography.title,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Μια ήρεμη εικόνα των καταγεγραμμένων δαπανών σου, εξ ολοκλήρου '
              'χωρίς σύνδεση στο διαδίκτυο.',
              style: OvoloTypography.body.copyWith(
                color: OvoloColors.textSecondary,
              ),
              softWrap: true,
            ),
            const SizedBox(height: 16),
            HabitsPeriodSelector(
              selectedPeriodKind: state.selectedPeriodKind,
              resolvedPeriod: state.resolvedPeriod,
              canSelectPeriod: controller.canSelectPeriod,
              canRefresh: controller.canRefresh,
              onPeriodSelected: controller.selectPeriod,
              onRefresh: controller.refresh,
            ),
            const SizedBox(height: 16),
            ..._buildStateContent(state),
          ],
        );
      },
    );
  }

  List<Widget> _buildStateContent(HabitsViewState state) {
    switch (state.status) {
      case HabitsControllerStatus.idle:
        return [
          HabitsCardContainer(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  state.statusMessage,
                  style: OvoloTypography.body,
                  softWrap: true,
                ),
                const SizedBox(height: 12),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: HabitsActionButton(
                    key: const ValueKey('habits_initial_load_button'),
                    label: 'Φόρτωση συνηθειών',
                    variant: HabitsActionVariant.primary,
                    onPressed: controller.canLoad ? controller.load : null,
                  ),
                ),
              ],
            ),
          ),
        ];

      case HabitsControllerStatus.loading:
        return [HabitsLoadingState(message: state.statusMessage)];

      case HabitsControllerStatus.error:
        return [
          HabitsErrorState(
            message: state.statusMessage,
            canRetry: controller.canRetry,
            onRetry: controller.retry,
          ),
        ];

      case HabitsControllerStatus.empty:
        final snapshot = state.snapshot!;
        return [
          const HabitsEmptyState(),
          if (snapshot.excludedFutureExpenseCount > 0) ...[
            const SizedBox(height: 12),
            HabitsFutureRecordsNotice(
              excludedCount: snapshot.excludedFutureExpenseCount,
            ),
          ],
        ];

      case HabitsControllerStatus.ready:
        final snapshot = state.snapshot!;
        return [
          if (snapshot.excludedFutureExpenseCount > 0) ...[
            HabitsFutureRecordsNotice(
              excludedCount: snapshot.excludedFutureExpenseCount,
            ),
            const SizedBox(height: 12),
          ],
          HabitsSummaryCard(summary: snapshot.summary),
          const SizedBox(height: 12),
          HabitComparisonSection(comparison: snapshot.comparison),
          const SizedBox(height: 12),
          BehavioralInsightsSection(
            availability: snapshot.insightAvailability,
            insights: snapshot.insights,
          ),
          const SizedBox(height: 12),
          CategoryHabitsCard(
            categories: snapshot.categories,
            totalSpentCents: snapshot.summary.totalSpentCents,
          ),
          const SizedBox(height: 12),
          RecurringPatternsCard(
            smallRecurring: snapshot.smallRecurring,
            recurringMerchants: snapshot.recurringMerchants,
          ),
        ];
    }
  }
}
