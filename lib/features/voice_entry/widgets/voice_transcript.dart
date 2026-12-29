import 'package:material_ui/material_ui.dart';

import '../../../core/theme/ovolo_colors.dart';
import '../../../core/theme/ovolo_typography.dart';

class VoiceTranscript extends StatelessWidget {
  const VoiceTranscript({super.key, required this.transcript});

  final String transcript;

  @override
  Widget build(BuildContext context) {
    final isEmpty = transcript.trim().isEmpty;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: const Text(
            'Αναγνωρισμένο κείμενο',
            style: OvoloTypography.heading,
          ),
        ),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: OvoloColors.surface,
            border: Border.all(color: OvoloColors.border),
            borderRadius: BorderRadius.circular(16),
          ),
          child: Text(
            isEmpty ? 'Δεν έχει αναγνωριστεί κείμενο ακόμη.' : transcript,
            style: isEmpty
                ? OvoloTypography.body.copyWith(
                    color: OvoloColors.textSecondary,
                  )
                : OvoloTypography.body,
          ),
        ),
      ],
    );
  }
}
