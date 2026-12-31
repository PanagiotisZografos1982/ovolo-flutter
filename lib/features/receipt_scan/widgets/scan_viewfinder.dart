import 'package:material_ui/material_ui.dart';

import '../../../core/theme/ovolo_colors.dart';
import '../../../core/theme/ovolo_typography.dart';

/// A 3:4 frame for the receipt preview with a wrapping hint below it.
class ScanViewfinder extends StatelessWidget {
  const ScanViewfinder({
    super.key,
    this.preview,
    this.hint = 'Βάλτε την απόδειξη μέσα στο πλαίσιο',
  });

  final Widget? preview;
  final String hint;

  static const double maxWidth = 360;
  static const double aspectRatio = 3 / 4;
  static const double _radius = 16;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Flexible(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: maxWidth),
            child: Center(
              widthFactor: 1,
              heightFactor: 1,
              child: AspectRatio(
                aspectRatio: aspectRatio,
                child: _buildFrame(),
              ),
            ),
          ),
        ),
        const SizedBox(height: 16),
        Text(hint, style: OvoloTypography.body, textAlign: TextAlign.center),
      ],
    );
  }

  Widget _buildFrame() {
    return ClipRRect(
      borderRadius: BorderRadius.circular(_radius),
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (preview != null)
            preview!
          else
            const ColoredBox(color: OvoloColors.border),
          IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(_radius),
                border: Border.all(color: OvoloColors.primary, width: 2),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
