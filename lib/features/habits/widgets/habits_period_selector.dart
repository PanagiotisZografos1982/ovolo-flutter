import 'package:material_ui/material_ui.dart';

import '../../../core/theme/ovolo_colors.dart';
import '../../../core/theme/ovolo_typography.dart';
import '../domain/habits_period.dart';
import '../insights/habits_greek_formatter.dart';
import 'habits_card_chrome.dart';

/// Accessible Greek period selector, explicit refresh control, and resolved
/// date-range caption for A8 Habits (provisional design).
///
/// Stateless and strictly driven by controller state so period selection never
/// diverges from [HabitsController] and stale ranges are never displayed under
/// a newly selected period.
class HabitsPeriodSelector extends StatelessWidget {
  const HabitsPeriodSelector({
    super.key,
    required this.selectedPeriodKind,
    required this.resolvedPeriod,
    required this.canSelectPeriod,
    required this.canRefresh,
    required this.onPeriodSelected,
    required this.onRefresh,
  });

  /// Currently selected period kind owned by the controller.
  final HabitsPeriodKind selectedPeriodKind;

  /// Resolved period matching [selectedPeriodKind], or `null` while resolving
  /// a newly selected period or on error.
  final HabitsPeriod? resolvedPeriod;

  /// Whether period buttons are currently interactive.
  final bool canSelectPeriod;

  /// Whether the explicit refresh button is currently interactive.
  final bool canRefresh;

  /// Called when the user selects a period kind.
  final ValueChanged<HabitsPeriodKind> onPeriodSelected;

  /// Called when the user requests an explicit refresh.
  final VoidCallback onRefresh;

  /// User-facing Greek label for [kind].
  static String labelFor(HabitsPeriodKind kind) => switch (kind) {
    HabitsPeriodKind.currentMonth => 'Τρέχων μήνας',
    HabitsPeriodKind.last30Days => '30 ημέρες',
    HabitsPeriodKind.last7Days => '7 ημέρες',
  };

  @override
  Widget build(BuildContext context) {
    // Only display resolvedRange when it belongs to the currently selected kind.
    final matchingPeriod =
        resolvedPeriod != null && resolvedPeriod!.kind == selectedPeriodKind
        ? resolvedPeriod
        : null;

    return HabitsCardContainer(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: const Text('Χρονική περίοδος', style: OvoloTypography.heading),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final kind in HabitsPeriodKind.values)
                _PeriodChoiceChip(
                  key: ValueKey('habits_period_${kind.name}'),
                  label: labelFor(kind),
                  selected: kind == selectedPeriodKind,
                  onPressed: canSelectPeriod
                      ? () => onPeriodSelected(kind)
                      : null,
                ),
            ],
          ),
          if (matchingPeriod != null) ...[
            const SizedBox(height: 12),
            Text(
              'Διάστημα: ${HabitsGreekFormatter.formatDateRange(matchingPeriod.selectedRange)} '
              '(${matchingPeriod.selectedRange.dayCount} '
              '${matchingPeriod.selectedRange.dayCount == 1 ? 'ημέρα' : 'ημέρες'})',
              key: const ValueKey('habits_selected_range_label'),
              style: OvoloTypography.caption.copyWith(
                color: OvoloColors.textSecondary,
              ),
              softWrap: true,
            ),
          ],
          const SizedBox(height: 12),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: HabitsActionButton(
              key: const ValueKey('habits_refresh_button'),
              label: 'Ανανέωση',
              variant: HabitsActionVariant.secondary,
              leadingIcon: Icons.refresh,
              onPressed: canRefresh ? onRefresh : null,
            ),
          ),
        ],
      ),
    );
  }
}

class _PeriodChoiceChip extends StatelessWidget {
  const _PeriodChoiceChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onPressed,
  });

  final String label;
  final bool selected;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    final background = !enabled
        ? OvoloColors.disabledBackground
        : selected
        ? OvoloColors.primary
        : OvoloColors.background;
    final foreground = !enabled
        ? OvoloColors.disabledText
        : selected
        ? OvoloColors.onPrimary
        : OvoloColors.textPrimary;
    final border = !enabled
        ? OvoloColors.border
        : selected
        ? OvoloColors.primary
        : OvoloColors.border;

    return Semantics(
      selected: selected,
      child: TextButton(
        onPressed: onPressed,
        style: ButtonStyle(
          textStyle: const WidgetStatePropertyAll(OvoloTypography.body),
          backgroundColor: WidgetStatePropertyAll(background),
          foregroundColor: WidgetStatePropertyAll(foreground),
          side: WidgetStatePropertyAll(BorderSide(color: border, width: 1)),
          shape: const WidgetStatePropertyAll(
            RoundedRectangleBorder(
              borderRadius: BorderRadius.all(Radius.circular(12)),
            ),
          ),
          minimumSize: const WidgetStatePropertyAll(Size(48, 48)),
          padding: const WidgetStatePropertyAll(
            EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          ),
          elevation: const WidgetStatePropertyAll(0),
          shadowColor: const WidgetStatePropertyAll(Colors.transparent),
          splashFactory: NoSplash.splashFactory,
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (selected) ...[
              const ExcludeSemantics(child: Icon(Icons.check, size: 18)),
              const SizedBox(width: 6),
            ],
            Flexible(child: Text(label, softWrap: true)),
          ],
        ),
      ),
    );
  }
}
