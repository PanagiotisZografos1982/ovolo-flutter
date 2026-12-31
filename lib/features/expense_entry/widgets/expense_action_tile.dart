import 'package:material_ui/material_ui.dart';

import '../../../core/theme/ovolo_colors.dart';
import '../../../core/theme/ovolo_typography.dart';

/// A full-width action with an icon and a label.
///
/// The tile is disabled while [onTap] is null.
class ExpenseActionTile extends StatelessWidget {
  const ExpenseActionTile({
    super.key,
    required this.icon,
    required this.label,
    this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  static const _radius = BorderRadius.all(Radius.circular(16));

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    // Merged so that screen readers announce a single button.
    return MergeSemantics(
      child: Semantics(
        button: true,
        enabled: enabled,
        child: Material(
          color: OvoloColors.surface,
          shape: const RoundedRectangleBorder(
            borderRadius: _radius,
            side: BorderSide(color: OvoloColors.border),
          ),
          child: InkWell(
            onTap: onTap,
            borderRadius: _radius,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 12,
                ),
                child: Row(
                  children: [
                    Icon(
                      icon,
                      size: 24,
                      color: enabled
                          ? OvoloColors.primary
                          : OvoloColors.disabledText,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        label,
                        style: enabled
                            ? OvoloTypography.body
                            : OvoloTypography.body.copyWith(
                                color: OvoloColors.disabledText,
                              ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
