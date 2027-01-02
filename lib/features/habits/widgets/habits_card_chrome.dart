import 'package:material_ui/material_ui.dart';

import '../../../core/theme/ovolo_colors.dart';
import '../../../core/theme/ovolo_typography.dart';

/// Visual variant for feature-local dynamic-height A8 action buttons.
enum HabitsActionVariant { primary, secondary, text }

/// Shared Ovolo-styled card container for A8 Habits sections (provisional design).
class HabitsCardContainer extends StatelessWidget {
  const HabitsCardContainer({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) => Container(
    padding: padding,
    decoration: BoxDecoration(
      color: OvoloColors.surface,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: OvoloColors.border),
    ),
    child: child,
  );
}

/// Accessible feature-local dynamic-height action button (`minHeight: 48dp`).
///
/// Used instead of shared `OvoloButton` (which enforces a fixed 48dp height) so
/// Greek labels wrap cleanly without clipping at 2.0x–3.0x text scales and
/// narrow widths (280dp–320dp), without modifying shared design-system files.
class HabitsActionButton extends StatelessWidget {
  const HabitsActionButton({
    super.key,
    required this.label,
    required this.variant,
    required this.onPressed,
    this.leadingIcon,
  });

  final String label;
  final HabitsActionVariant variant;
  final VoidCallback? onPressed;
  final IconData? leadingIcon;

  @override
  Widget build(BuildContext context) {
    final isPrimary = variant == HabitsActionVariant.primary;
    return TextButton(
      onPressed: onPressed,
      style: ButtonStyle(
        textStyle: const WidgetStatePropertyAll(OvoloTypography.body),
        backgroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) {
            return OvoloColors.disabledBackground;
          }
          if (states.contains(WidgetState.pressed)) {
            return isPrimary
                ? OvoloColors.primaryPressed
                : OvoloColors.primaryTint;
          }
          return isPrimary ? OvoloColors.primary : Colors.transparent;
        }),
        foregroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) {
            return OvoloColors.disabledText;
          }
          return isPrimary ? OvoloColors.onPrimary : OvoloColors.primary;
        }),
        side: WidgetStateProperty.resolveWith((states) {
          if (variant == HabitsActionVariant.secondary &&
              !states.contains(WidgetState.disabled)) {
            return const BorderSide(color: OvoloColors.primary, width: 1);
          }
          return BorderSide.none;
        }),
        shape: const WidgetStatePropertyAll(
          RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(16)),
          ),
        ),
        minimumSize: const WidgetStatePropertyAll(Size(48, 48)),
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        ),
        elevation: const WidgetStatePropertyAll(0),
        shadowColor: const WidgetStatePropertyAll(Colors.transparent),
        splashFactory: NoSplash.splashFactory,
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (leadingIcon != null) ...[
            ExcludeSemantics(child: Icon(leadingIcon, size: 20)),
            const SizedBox(width: 8),
          ],
          Flexible(
            child: Text(
              label,
              softWrap: true,
              textAlign: TextAlign.center,
            ),
          ),
        ],
      ),
    );
  }
}

/// Accessible stacked label-and-value metric block that scales cleanly to 3.0x
/// font scale on 280dp screens without horizontal crushing or text shrinking.
class HabitsMetricTile extends StatelessWidget {
  const HabitsMetricTile({
    super.key,
    required this.label,
    required this.value,
    this.supportingNote,
    this.emphasizeValue = false,
  });

  final String label;
  final String value;
  final String? supportingNote;
  final bool emphasizeValue;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: OvoloTypography.caption.copyWith(
            color: OvoloColors.textSecondary,
          ),
          softWrap: true,
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: emphasizeValue ? OvoloTypography.title : OvoloTypography.body,
          softWrap: true,
        ),
        if (supportingNote != null) ...[
          const SizedBox(height: 2),
          Text(
            supportingNote!,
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

/// Neutral accessible banner pairing an icon (`ExcludeSemantics`) with wrapped
/// Greek text so information never relies on color alone.
class HabitsNoticeBanner extends StatelessWidget {
  const HabitsNoticeBanner({
    super.key,
    required this.icon,
    required this.message,
    this.backgroundColor = OvoloColors.primaryTint,
    this.borderColor = OvoloColors.border,
    this.foregroundColor = OvoloColors.textPrimary,
    this.liveRegion = false,
  });

  final IconData icon;
  final String message;
  final Color backgroundColor;
  final Color borderColor;
  final Color foregroundColor;
  final bool liveRegion;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    liveRegion: liveRegion,
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: borderColor),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: ExcludeSemantics(
              child: Icon(icon, size: 20, color: foregroundColor),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: OvoloTypography.body.copyWith(color: foregroundColor),
              softWrap: true,
            ),
          ),
        ],
      ),
    ),
  );
}
