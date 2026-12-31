import 'package:material_ui/material_ui.dart';

import '../../../core/theme/ovolo_colors.dart';
import '../../../core/theme/ovolo_typography.dart';
import '../../../core/widgets/ovolo_button.dart';
import 'expense_action_tile.dart';

/// Lets the user choose how to enter a new expense.
///
/// The surrounding screen owns navigation. An entry method is disabled while
/// its callback is null.
class NewExpenseSheet extends StatelessWidget {
  const NewExpenseSheet({
    super.key,
    this.onPhoto,
    this.onVoice,
    this.onManual,
    required this.onCancel,
  });

  final VoidCallback? onPhoto;
  final VoidCallback? onVoice;
  final VoidCallback? onManual;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(24),
      decoration: const BoxDecoration(
        color: OvoloColors.surface,
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            header: true,
            child: const Text('Νέο έξοδο', style: OvoloTypography.heading),
          ),
          const SizedBox(height: 16),
          ExpenseActionTile(
            icon: Icons.photo_camera_outlined,
            label: 'Φωτογραφία',
            onTap: onPhoto,
          ),
          const SizedBox(height: 16),
          ExpenseActionTile(
            icon: Icons.mic_outlined,
            label: 'Φωνή',
            onTap: onVoice,
          ),
          const SizedBox(height: 16),
          ExpenseActionTile(
            icon: Icons.edit_outlined,
            label: 'Χειροκίνητα',
            onTap: onManual,
          ),
          const SizedBox(height: 16),
          OvoloButton(
            label: 'Ακύρωση',
            type: OvoloButtonType.text,
            onPressed: onCancel,
          ),
        ],
      ),
    );
  }
}
