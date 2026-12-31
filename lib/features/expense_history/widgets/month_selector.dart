import 'package:material_ui/material_ui.dart';

import '../../../core/theme/ovolo_colors.dart';
import '../../../core/theme/ovolo_typography.dart';
import '../../dashboard/dashboard_data.dart';

/// A month stepper between January 2000 and [lastMonth].
class MonthSelector extends StatelessWidget {
  const MonthSelector({
    super.key,
    required this.month,
    required this.lastMonth,
    required this.onChanged,
  });

  final DateTime month;
  final DateTime lastMonth;
  final ValueChanged<DateTime> onChanged;

  static final DateTime _firstMonth = DateTime(2000);

  static bool _before(DateTime a, DateTime b) =>
      a.year < b.year || (a.year == b.year && a.month < b.month);

  @override
  Widget build(BuildContext context) {
    final canGoBack = _before(_firstMonth, month);
    final canGoForward = _before(month, lastMonth);
    return Row(
      children: [
        IconButton(
          tooltip: 'Προηγούμενος μήνας',
          onPressed: canGoBack
              ? () => onChanged(DateTime(month.year, month.month - 1))
              : null,
          icon: const Icon(Icons.chevron_left),
        ),
        Expanded(
          child: Center(
            child: DecoratedBox(
              decoration: const BoxDecoration(
                color: OvoloColors.primaryTint,
                borderRadius: BorderRadius.all(Radius.circular(999)),
              ),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                child: Text(
                  '${greekMonth(month)} ${month.year}',
                  textAlign: TextAlign.center,
                  style: OvoloTypography.body.copyWith(
                    color: OvoloColors.primary,
                  ),
                ),
              ),
            ),
          ),
        ),
        IconButton(
          tooltip: 'Επόμενος μήνας',
          onPressed: canGoForward
              ? () => onChanged(DateTime(month.year, month.month + 1))
              : null,
          icon: const Icon(Icons.chevron_right),
        ),
      ],
    );
  }
}
