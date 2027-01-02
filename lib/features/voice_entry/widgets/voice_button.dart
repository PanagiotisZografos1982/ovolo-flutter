import 'package:material_ui/material_ui.dart';

import '../../../core/widgets/ovolo_button.dart';

/// An [OvoloButton] whose label stays readable with a large system font.
///
/// [OvoloButton] has a fixed height for one line of normal text and would cut a
/// larger label, which could hide an amount. All other text scales fully.
class VoiceButton extends StatelessWidget {
  const VoiceButton({
    super.key,
    required this.label,
    required this.type,
    required this.onPressed,
  });

  final String label;
  final OvoloButtonType type;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => MediaQuery.withClampedTextScaling(
    maxScaleFactor: 1.1,
    child: OvoloButton(label: label, type: type, onPressed: onPressed),
  );
}
