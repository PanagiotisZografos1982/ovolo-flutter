import 'package:material_ui/material_ui.dart';

import '../../../core/models/place_rule.dart';
import '../../../core/theme/ovolo_colors.dart';
import '../../../core/theme/ovolo_typography.dart';
import '../../dashboard/dashboard_data.dart' show categoryLabel;

/// Displays one saved place rule.
///
/// The status describes the saved rule only. It does not indicate location
/// access or active monitoring.
class PlaceRuleCard extends StatelessWidget {
  const PlaceRuleCard({super.key, required this.rule});

  final PlaceRule rule;

  @override
  Widget build(BuildContext context) {
    final categoryId = rule.categoryId;
    final secondaryCaption = OvoloTypography.caption.copyWith(
      color: OvoloColors.textSecondary,
    );

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: OvoloColors.surface,
        border: Border.all(color: OvoloColors.border),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 40,
            height: 40,
            decoration: const BoxDecoration(
              color: OvoloColors.primaryTint,
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.location_on_outlined,
              size: 24,
              color: OvoloColors.primary,
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            // Screen readers announce the rule as one item, in visual order.
            child: MergeSemantics(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(rule.placeLabel, style: OvoloTypography.body),
                  const SizedBox(height: 4),
                  Text(
                    categoryId == null
                        ? 'Χωρίς συσχέτιση κατηγορίας'
                        : categoryLabel(categoryId),
                    style: secondaryCaption,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Ακτίνα: ${_formatMeters(rule.radiusMeters)}',
                    style: secondaryCaption,
                  ),
                  const SizedBox(height: 12),
                  _StatusBadge(isEnabled: rule.isEnabled),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({required this.isEnabled});

  final bool isEnabled;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: isEnabled
          ? OvoloColors.successBackground
          : OvoloColors.disabledBackground,
      borderRadius: BorderRadius.circular(999),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: Text(
        isEnabled ? 'Ενεργή' : 'Ανενεργή',
        style: OvoloTypography.caption.copyWith(
          // The disabledText token is too light to read on this background.
          color: isEnabled
              ? OvoloColors.successText
              : OvoloColors.textSecondary,
        ),
      ),
    ),
  );
}

/// Formats the stored value without rounding, using a decimal comma.
String _formatMeters(double meters) {
  final number = meters
      .toString()
      .replaceFirst(RegExp(r'\.0$'), '')
      .replaceFirst('.', ',');
  return '$number ${meters == 1 ? 'μέτρο' : 'μέτρα'}';
}
