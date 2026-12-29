import 'package:material_ui/material_ui.dart';
import 'package:ovolo/core/theme/ovolo_colors.dart';

class VoiceMicrophoneButton extends StatelessWidget {
  const VoiceMicrophoneButton({
    super.key,
    required this.isListening,
    required this.onPressed,
  });

  final bool isListening;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return TextButton(
      onPressed: onPressed,
      style: ButtonStyle(
        fixedSize: const WidgetStatePropertyAll(Size.square(100)),
        visualDensity: VisualDensity.standard,
        padding: const WidgetStatePropertyAll(EdgeInsets.zero),
        shape: const WidgetStatePropertyAll(CircleBorder()),
        backgroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) {
            return OvoloColors.disabledBackground;
          }
          return states.contains(WidgetState.pressed)
              ? OvoloColors.primaryPressed
              : OvoloColors.primary;
        }),
        foregroundColor: WidgetStateProperty.resolveWith(
          (states) => states.contains(WidgetState.disabled)
              ? OvoloColors.disabledText
              : OvoloColors.onPrimary,
        ),
        splashFactory: NoSplash.splashFactory,
        overlayColor: WidgetStateProperty.resolveWith(
          (states) =>
              states.contains(WidgetState.focused) &&
                  !states.contains(WidgetState.pressed)
              ? null
              : Colors.transparent,
        ),
      ),
      child: Icon(
        isListening ? Icons.stop : Icons.mic,
        size: 24,
        semanticLabel: isListening ? 'Διακοπή ακρόασης' : 'Έναρξη ακρόασης',
      ),
    );
  }
}
