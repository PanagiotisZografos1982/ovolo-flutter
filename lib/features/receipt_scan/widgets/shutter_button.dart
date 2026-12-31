import 'package:material_ui/material_ui.dart';

import '../../../core/theme/ovolo_colors.dart';

/// A round shutter control with an outer ring and a filled centre.
class ShutterButton extends StatelessWidget {
  const ShutterButton({super.key, required this.onPressed});

  final VoidCallback? onPressed;

  static const String label = 'Λήψη φωτογραφίας';
  static const double _size = 72;

  @override
  Widget build(BuildContext context) {
    final enabled = onPressed != null;
    final color = enabled
        ? OvoloColors.primary
        : OvoloColors.disabledBackground;
    return Tooltip(
      message: label,
      excludeFromSemantics: true,
      child: MergeSemantics(
        child: Semantics(
          button: true,
          enabled: enabled,
          label: label,
          child: Material(
            color: Colors.transparent,
            shape: const CircleBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onPressed,
              customBorder: const CircleBorder(),
              splashFactory: NoSplash.splashFactory,
              // Keep Material's keyboard focus indication without tinting presses.
              overlayColor: WidgetStateProperty.resolveWith(
                (states) =>
                    states.contains(WidgetState.focused) &&
                        !states.contains(WidgetState.pressed)
                    ? null
                    : Colors.transparent,
              ),
              child: SizedBox.square(
                dimension: _size,
                child: Container(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(color: color, width: 3),
                  ),
                  padding: const EdgeInsets.all(8),
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: color,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
