import 'package:material_ui/material_ui.dart';

import '../../core/models/expense.dart';
import '../../core/theme/ovolo_colors.dart';
import '../../core/theme/ovolo_typography.dart';
import '../../core/widgets/ovolo_button.dart';
import 'app_settings.dart';
import 'csv_file_saver.dart';
import 'expense_csv.dart';

/// Lets the user export or delete the stored data and manage location access.
class DataPrivacyScreen extends StatefulWidget {
  const DataPrivacyScreen({
    super.key,
    required this.loadExpenses,
    required this.deleteAllData,
    this.saveFile = saveCsvFile,
    this.openSettings = openAppSettings,
    this.now = DateTime.now,
  });

  final Future<List<Expense>> Function() loadExpenses;

  /// Deletes everything or throws.
  final Future<void> Function() deleteAllData;

  /// Returns false when the user cancels. Throws when the file is not written.
  final Future<bool> Function({required String name, required String csv})
  saveFile;

  final Future<void> Function() openSettings;
  final DateTime Function() now;

  @override
  State<DataPrivacyScreen> createState() => _DataPrivacyScreenState();
}

class _DataPrivacyScreenState extends State<DataPrivacyScreen> {
  bool _busy = false;

  /// Runs one action at a time and shows the message it returns, if any.
  Future<void> _run(
    Future<String?> Function() action, {
    required String failure,
  }) async {
    if (_busy) return;
    setState(() => _busy = true);
    String? message;
    try {
      message = await action();
    } catch (_) {
      message = failure;
    }
    if (!mounted) return;
    setState(() => _busy = false);
    if (message == null) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<String?> _export() async {
    final expenses = await widget.loadExpenses();
    if (expenses.isEmpty) return 'Δεν υπάρχουν έξοδα για εξαγωγή.';
    final day = widget.now().toIso8601String().substring(0, 10);
    final saved = await widget.saveFile(
      name: 'ovolo-$day.csv',
      csv: expensesToCsv(expenses),
    );
    return saved ? 'Το ιστορικό αποθηκεύτηκε.' : null;
  }

  Future<String?> _delete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => const _DeleteAllDialog(),
    );
    // Null means the dialog closed with back or a tap outside.
    if (confirmed != true) return null;
    await widget.deleteAllData();
    return 'Όλα τα δεδομένα διαγράφηκαν.';
  }

  Future<String?> _openSettings() async {
    await widget.openSettings();
    return null;
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Δεδομένα και απόρρητο'),
      titleTextStyle: OvoloTypography.heading,
      toolbarHeight: 48,
      backgroundColor: OvoloColors.surface,
    ),
    body: SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 16,
          children: [
            Text(
              'Διαχειρίσου τα δεδομένα που αποθηκεύει το Ovolo και την '
              'πρόσβαση στην τοποθεσία σου.',
              style: OvoloTypography.body.copyWith(
                color: OvoloColors.textSecondary,
              ),
            ),
            _PrivacyCard(
              title: 'Τα δεδομένα σου',
              text:
                  'Οι καταχωρήσεις εξόδων και οι προτιμήσεις σου '
                  'αποθηκεύονται στη συσκευή σου.',
              button: OvoloButton(
                label: 'Εξαγωγή ιστορικού',
                type: OvoloButtonType.secondary,
                onPressed: _busy
                    ? null
                    : () => _run(
                        _export,
                        failure: 'Η εξαγωγή απέτυχε. Δοκίμασε ξανά.',
                      ),
              ),
            ),
            _PrivacyCard(
              title: 'Τοποθεσία',
              text:
                  'Η τοποθεσία χρησιμοποιείται για υπενθυμίσεις εξόδων κοντά '
                  'στα μέρη που έχεις επιλέξει. Μπορείς να αλλάξεις την άδεια '
                  'στις ρυθμίσεις της συσκευής σου.',
              button: OvoloButton(
                label: 'Διαχείριση τοποθεσίας',
                type: OvoloButtonType.secondary,
                onPressed: _busy
                    ? null
                    : () => _run(
                        _openSettings,
                        failure: 'Οι ρυθμίσεις δεν άνοιξαν. Δοκίμασε ξανά.',
                      ),
              ),
            ),
            _PrivacyCard(
              title: 'Διαγραφή δεδομένων',
              text:
                  'Διαγράφει οριστικά όλα τα έξοδα, τα όρια και τα μέρη που '
                  'έχεις αποθηκεύσει.',
              button: OvoloButton(
                label: 'Διαγραφή δεδομένων',
                type: OvoloButtonType.danger,
                onPressed: _busy
                    ? null
                    : () => _run(
                        _delete,
                        failure: 'Η διαγραφή απέτυχε. Δοκίμασε ξανά.',
                      ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _PrivacyCard extends StatelessWidget {
  const _PrivacyCard({
    required this.title,
    required this.text,
    required this.button,
  });

  final String title;
  final String text;
  final Widget button;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: OvoloColors.surface,
      borderRadius: BorderRadius.circular(16),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        Semantics(
          header: true,
          child: Text(title, style: OvoloTypography.heading),
        ),
        Text(text, style: OvoloTypography.body),
        button,
      ],
    ),
  );
}

class _DeleteAllDialog extends StatelessWidget {
  const _DeleteAllDialog();

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    backgroundColor: OvoloColors.surface,
    title: const Text('Διαγραφή όλων των δεδομένων;'),
    titleTextStyle: OvoloTypography.heading,
    content: const Text(
      'Θα διαγραφούν όλα τα έξοδα, τα όρια και τα μέρη σου. '
      'Η διαγραφή δεν αναιρείται.',
    ),
    contentTextStyle: OvoloTypography.body,
    actions: [
      TextButton(
        style: TextButton.styleFrom(textStyle: OvoloTypography.body),
        onPressed: () => Navigator.pop(context, false),
        child: const Text('Ακύρωση'),
      ),
      TextButton(
        style: TextButton.styleFrom(
          foregroundColor: OvoloColors.dangerText,
          textStyle: OvoloTypography.body,
        ),
        onPressed: () => Navigator.pop(context, true),
        child: const Text('Διαγραφή'),
      ),
    ],
  );
}
