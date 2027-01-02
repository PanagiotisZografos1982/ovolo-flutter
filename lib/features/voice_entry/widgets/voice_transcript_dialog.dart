import 'package:material_ui/material_ui.dart';

import '../../../core/theme/ovolo_typography.dart';

/// Edits the recognized text. Pops with the new text, or null if cancelled.
class VoiceTranscriptDialog extends StatefulWidget {
  const VoiceTranscriptDialog({super.key, required this.transcript});

  final String transcript;

  @override
  State<VoiceTranscriptDialog> createState() => _VoiceTranscriptDialogState();
}

class _VoiceTranscriptDialogState extends State<VoiceTranscriptDialog> {
  late final _text = TextEditingController(text: widget.transcript);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true,
      title: const Text('Διόρθωση κειμένου', style: OvoloTypography.heading),
      content: TextField(
        controller: _text,
        autofocus: true,
        minLines: 2,
        maxLines: 6,
        style: OvoloTypography.body,
        decoration: const InputDecoration(labelText: 'Αναγνωρισμένο κείμενο'),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Ακύρωση'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context, _text.text),
          child: const Text('Αποθήκευση'),
        ),
      ],
    );
  }
}
