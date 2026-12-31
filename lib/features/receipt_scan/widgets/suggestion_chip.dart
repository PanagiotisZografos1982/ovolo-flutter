import 'package:material_ui/material_ui.dart';

import '../../../core/theme/ovolo_colors.dart';
import '../../../core/theme/ovolo_typography.dart';
import '../../dashboard/dashboard_data.dart' show categoryLabel;

/// A read-only hint suggesting a category based on previous entries.
class SuggestionChip extends StatelessWidget {
  const SuggestionChip({
    super.key,
    required this.categoryId,
    required this.count,
  });

  final String categoryId;
  final int count;

  static const _radius = BorderRadius.all(Radius.circular(16));

  static String _countLabel(int count) => count == 1
      ? 'από 1 προηγούμενη καταχώρηση'
      : 'από $count προηγούμενες καταχωρήσεις';

  @override
  Widget build(BuildContext context) {
    final name = categoryLabel(categoryId);
    final caption = _countLabel(count);
    // Merged so that screen readers announce the chip as one element.
    return MergeSemantics(
      child: Semantics(
        label: 'Πρόταση κατηγορίας: $name, $caption',
        excludeSemantics: true,
        child: DecoratedBox(
          decoration: const BoxDecoration(
            color: OvoloColors.primaryTint,
            borderRadius: _radius,
          ),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  style: OvoloTypography.body.copyWith(
                    color: OvoloColors.primary,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  caption,
                  style: OvoloTypography.caption.copyWith(
                    color: OvoloColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
