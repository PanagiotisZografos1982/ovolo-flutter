import 'package:material_ui/material_ui.dart';

import '../../core/theme/ovolo_colors.dart';
import '../../core/theme/ovolo_typography.dart';
import '../../core/widgets/ovolo_button.dart';
import 'widgets/voice_microphone_button.dart';
import 'widgets/voice_transcript.dart';

class VoiceEntryScreen extends StatelessWidget {
  const VoiceEntryScreen({
    super.key,
    required this.isListening,
    required this.transcript,
    this.onMicrophonePressed,
    this.onEditPressed,
    this.onConfirmPressed,
  });

  final bool isListening;
  final String transcript;
  final VoidCallback? onMicrophonePressed;
  final VoidCallback? onEditPressed;
  final VoidCallback? onConfirmPressed;

  @override
  Widget build(BuildContext context) {
    final actionsEnabled = !isListening && transcript.trim().isNotEmpty;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Φωνητική καταχώρηση'),
        titleTextStyle: OvoloTypography.heading,
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: VoiceMicrophoneButton(
                  isListening: isListening,
                  onPressed: onMicrophonePressed,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                isListening ? 'Ακρόαση σε εξέλιξη…' : 'Σε αναμονή',
                textAlign: TextAlign.center,
                style: OvoloTypography.body.copyWith(
                  color: OvoloColors.textSecondary,
                ),
              ),
              const SizedBox(height: 24),
              VoiceTranscript(transcript: transcript),
              const SizedBox(height: 24),
              OvoloButton(
                label: 'Επεξεργασία',
                type: OvoloButtonType.secondary,
                onPressed: actionsEnabled ? onEditPressed : null,
              ),
              const SizedBox(height: 12),
              OvoloButton(
                label: 'Επιβεβαίωση',
                type: OvoloButtonType.primary,
                onPressed: actionsEnabled ? onConfirmPressed : null,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
