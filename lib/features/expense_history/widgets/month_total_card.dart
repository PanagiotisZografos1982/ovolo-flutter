import 'package:material_ui/material_ui.dart';

import '../../../core/theme/ovolo_colors.dart';
import '../../../core/theme/ovolo_typography.dart';
import '../../dashboard/dashboard_data.dart';

/// A monthly spending summary that becomes a button when [onTap] is set.
class MonthTotalCard extends StatelessWidget {
  const MonthTotalCard({
    super.key,
    required this.month,
    required this.totalCents,
    required this.count,
    this.onTap,
  });

  final DateTime month;
  final int totalCents;
  final int count;
  final VoidCallback? onTap;

  static const _radius = BorderRadius.all(Radius.circular(16));

  static String _countLabel(int count) => switch (count) {
    0 => 'Κανένα έξοδο',
    1 => '1 έξοδο',
    _ => '$count έξοδα',
  };

  @override
  Widget build(BuildContext context) {
    final caption = OvoloTypography.caption.copyWith(
      color: OvoloColors.textSecondary,
    );
    // Merged so that screen readers announce the card as one element.
    return MergeSemantics(
      child: Semantics(
        button: onTap != null,
        child: Material(
          color: OvoloColors.surface,
          shape: const RoundedRectangleBorder(borderRadius: _radius),
          child: InkWell(
            onTap: onTap,
            borderRadius: _radius,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Σύνολο · ${greekMonth(month)}', style: caption),
                        const SizedBox(height: 4),
                        Text(euro(totalCents), style: OvoloTypography.title),
                        const SizedBox(height: 4),
                        Text(_countLabel(count), style: caption),
                      ],
                    ),
                  ),
                  if (onTap != null) ...[
                    const SizedBox(width: 8),
                    const Icon(
                      Icons.chevron_right,
                      color: OvoloColors.textSecondary,
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
