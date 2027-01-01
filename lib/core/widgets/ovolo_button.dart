import 'package:material_ui/material_ui.dart';

import '../theme/ovolo_colors.dart';
import '../theme/ovolo_typography.dart';

enum OvoloButtonType { primary, secondary, text, danger }

class OvoloButton extends StatelessWidget {
  const OvoloButton({
    super.key,
    required this.label,
    required this.type,
    required this.onPressed,
    this.leadingIcon,
  });

  final String label;
  final OvoloButtonType type;
  final VoidCallback? onPressed;
  final IconData? leadingIcon;

  @override
  Widget build(BuildContext context) {
    final primary = type == OvoloButtonType.primary;
    final danger = type == OvoloButtonType.danger;
    return TextButton(
      onPressed: onPressed,
      style: ButtonStyle(
        textStyle: const WidgetStatePropertyAll(OvoloTypography.body),
        backgroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) {
            return OvoloColors.disabledBackground;
          }
          if (states.contains(WidgetState.pressed)) {
            return primary
                ? OvoloColors.primaryPressed
                : danger
                ? OvoloColors.dangerBackground
                : OvoloColors.primaryTint;
          }
          return primary ? OvoloColors.primary : Colors.transparent;
        }),
        foregroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) {
            return OvoloColors.disabledText;
          }
          if (danger) return OvoloColors.dangerText;
          return primary ? OvoloColors.onPrimary : OvoloColors.primary;
        }),
        side: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) return BorderSide.none;
          return switch (type) {
            OvoloButtonType.secondary => const BorderSide(
              color: OvoloColors.primary,
            ),
            OvoloButtonType.danger => const BorderSide(
              color: OvoloColors.danger,
            ),
            _ => BorderSide.none,
          };
        }),
        shape: const WidgetStatePropertyAll(
          RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(16)),
          ),
        ),
        fixedSize: const WidgetStatePropertyAll(Size.fromHeight(48)),
        minimumSize: const WidgetStatePropertyAll(Size.zero),
        visualDensity: VisualDensity.standard,
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: 24, vertical: 12),
        ),
        elevation: const WidgetStatePropertyAll(0),
        shadowColor: const WidgetStatePropertyAll(Colors.transparent),
        splashFactory: NoSplash.splashFactory,
        // Keep Material's keyboard focus indication without tinting presses.
        overlayColor: WidgetStateProperty.resolveWith(
          (states) =>
              states.contains(WidgetState.focused) &&
                  !states.contains(WidgetState.pressed)
              ? null
              : Colors.transparent,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (leadingIcon != null) ...[
            Icon(leadingIcon, size: 24),
            const SizedBox(width: 8),
          ],
          Flexible(child: Text(label)),
        ],
      ),
    );
  }
}
