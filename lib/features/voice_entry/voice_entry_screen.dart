import 'package:material_ui/material_ui.dart';

import '../../core/theme/ovolo_colors.dart';
import '../../core/theme/ovolo_typography.dart';
import '../../core/widgets/ovolo_button.dart';
import 'widgets/voice_button.dart';
import 'widgets/voice_microphone_button.dart';
import 'widgets/voice_transcript.dart';

class VoiceEntryScreen extends StatelessWidget {
  const VoiceEntryScreen({
    super.key,
    required this.isListening,
    required this.transcript,
    this.statusText,
    this.errorMessage,
    this.elapsedText,
    this.amountReview,
    this.onSettingsPressed,
    this.onCancelPressed,
    this.onMicrophonePressed,
    this.onEditPressed,
    this.onConfirmPressed,
  });

  final bool isListening;
  final String transcript;
  final String? statusText;
  final String? errorMessage;

  /// Recording time. Not announced, unlike [statusText].
  final String? elapsedText;

  /// Shown below the transcript, where the user checks the amount.
  final Widget? amountReview;
  final VoidCallback? onSettingsPressed;
  final VoidCallback? onCancelPressed;
  final VoidCallback? onMicrophonePressed;
  final VoidCallback? onEditPressed;
  final VoidCallback? onConfirmPressed;

  @override
  Widget build(BuildContext context) {
    final actionsEnabled = !isListening && transcript.trim().isNotEmpty;
    final hasError = errorMessage?.trim().isNotEmpty ?? false;
    final message = hasError
        ? errorMessage!
        : statusText ?? (isListening ? 'Ακρόαση σε εξέλιξη…' : 'Σε αναμονή');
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
              Semantics(
                container: true,
                liveRegion: true,
                child: Text(
                  message,
                  textAlign: TextAlign.center,
                  style: OvoloTypography.body.copyWith(
                    color: hasError
                        ? OvoloColors.dangerText
                        : OvoloColors.textSecondary,
                  ),
                ),
              ),
              if (elapsedText case final elapsed?) ...[
                const SizedBox(height: 8),
                Text(
                  elapsed,
                  textAlign: TextAlign.center,
                  style: OvoloTypography.caption,
                ),
              ],
              if (onSettingsPressed != null) ...[
                const SizedBox(height: 8),
                VoiceButton(
                  label: 'Ρυθμίσεις',
                  type: OvoloButtonType.text,
                  onPressed: onSettingsPressed,
                ),
              ],
              if (onCancelPressed != null) ...[
                const SizedBox(height: 8),
                VoiceButton(
                  label: 'Ακύρωση',
                  type: OvoloButtonType.text,
                  onPressed: onCancelPressed,
                ),
              ],
              const SizedBox(height: 24),
              VoiceTranscript(transcript: transcript),
              const SizedBox(height: 24),
              VoiceButton(
                label: 'Επεξεργασία',
                type: OvoloButtonType.secondary,
                onPressed: actionsEnabled ? onEditPressed : null,
              ),
              SizedBox(height: amountReview == null ? 12 : 24),
              if (amountReview case final review?) ...[
                review,
                const SizedBox(height: 24),
              ],
              VoiceButton(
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
