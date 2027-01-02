import 'package:material_ui/material_ui.dart';

import '../../../core/theme/ovolo_colors.dart';
import '../../../core/theme/ovolo_typography.dart';
import '../../location/location_controller.dart';
import '../../location/services/location_service.dart';

/// Displays a location measurement and lets the user select it explicitly.
///
/// The parent supplies the values of its location controller, owns
/// [selectedFix] and handles the actions. Nothing is requested, selected or
/// saved here.
///
/// A measurement can expire without a rebuild, so the parent must check it
/// again when it is selected and immediately before it is saved.
class LocationSelectionWidget extends StatelessWidget {
  const LocationSelectionWidget({
    super.key,
    required this.state,
    required this.statusText,
    this.fix,
    this.selectedFix,
    this.errorMessage,
    this.qualityMessages = const [],
    this.canRequestLocation = false,
    this.canUseFix = false,
    this.onRequestPressed,
    this.onSelectPressed,
    this.onClearSelectionPressed,
  });

  final LocationState state;
  final String statusText;

  /// The current measurement. Displayed only in the success state.
  final LocationFix? fix;

  /// The measurement that the user selected, which may not be current.
  final LocationFix? selectedFix;

  /// Displayed only in the failure state.
  final String? errorMessage;

  /// Displayed only together with a measurement.
  final List<String> qualityMessages;
  final bool canRequestLocation;
  final bool canUseFix;
  final VoidCallback? onRequestPressed;

  /// Receives the exact current [fix].
  final ValueChanged<LocationFix>? onSelectPressed;
  final VoidCallback? onClearSelectionPressed;

  @override
  Widget build(BuildContext context) {
    final isLoading = state == LocationState.loading;
    final isFailure = state == LocationState.failure;
    final measurement = state == LocationState.success ? fix : null;
    final isUsable = measurement != null && canUseFix;
    final isSelected = isUsable && identical(measurement, selectedFix);
    final onSelect = onSelectPressed;
    final hasMockWarning = qualityMessages.any(
      (message) =>
          message == _controllerMockedWarning ||
          message == _fallbackMockedWarning,
    );

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: const Text(
            'Τοποθεσία περιοχής',
            style: OvoloTypography.heading,
          ),
        ),
        const SizedBox(height: 8),
        _StatusPanel(
          isLoading: isLoading,
          needsAttention: isFailure || (measurement != null && !isUsable),
          statusText: statusText,
          details: [
            if (isFailure && errorMessage != null)
              (Icons.info_outline, errorMessage!),
            if (measurement != null) ...[
              if (!isUsable)
                (
                  Icons.info_outline,
                  'Η μέτρηση δεν είναι κατάλληλη για χρήση.',
                ),
              for (final message in qualityMessages)
                (Icons.info_outline, message),
              // Never hide a simulated location unless an explicit mock warning
              // is already present.
              if (measurement.isMocked && !hasMockWarning)
                (Icons.info_outline, _fallbackMockedWarning),
            ],
            if (isSelected)
              (Icons.check_circle_outline, 'Έχεις επιλέξει αυτή την τοποθεσία.')
            else if (selectedFix != null)
              (
                Icons.info_outline,
                isUsable
                    ? 'Η προηγούμενη επιλογή σου δεν ισχύει για τη νέα '
                          'μέτρηση. Επίλεξε ξανά την τρέχουσα τοποθεσία.'
                    : 'Η προηγούμενη επιλογή σου δεν μπορεί να '
                          'χρησιμοποιηθεί τώρα.',
              )
            else if (isUsable)
              (null, 'Δεν έχεις επιλέξει ακόμη αυτή την τοποθεσία.'),
          ],
        ),
        if (measurement != null) ...[
          const SizedBox(height: 8),
          _MeasurementDetails(measurement),
        ],
        const SizedBox(height: 16),
        _ActionButton(
          label: measurement != null || isFailure
              ? 'Νέα μέτρηση GPS'
              : 'Λήψη τρέχουσας τοποθεσίας',
          onPressed: !isLoading && canRequestLocation ? onRequestPressed : null,
        ),
        const SizedBox(height: 12),
        _ActionButton(
          label: 'Χρήση αυτής της τοποθεσίας',
          isPrimary: true,
          onPressed: isUsable && !isSelected && onSelect != null
              ? () => onSelect(measurement)
              : null,
        ),
        if (selectedFix != null) ...[
          const SizedBox(height: 12),
          _ActionButton(
            label: 'Αφαίρεση επιλογής',
            onPressed: isLoading ? null : onClearSelectionPressed,
          ),
        ],
      ],
    );
  }
}

const _controllerMockedWarning =
    'Η τοποθεσία έχει επισημανθεί ως προσομοιωμένη.';
const _fallbackMockedWarning = 'Η τοποθεσία είναι προσομοιωμένη.';

/// Announces the status and its details as one message when they change.
class _StatusPanel extends StatelessWidget {
  const _StatusPanel({
    required this.isLoading,
    required this.needsAttention,
    required this.statusText,
    required this.details,
  });

  final bool isLoading;
  final bool needsAttention;
  final String statusText;
  final List<(IconData?, String)> details;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: needsAttention
              ? OvoloColors.warningBackground
              : OvoloColors.surface,
          border: Border.all(color: OvoloColors.border),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          children: [
            _line(
              isLoading
                  // The status text already announces the progress.
                  ? const ExcludeSemantics(
                      child: SizedBox.square(
                        dimension: 24,
                        child: CircularProgressIndicator(strokeWidth: 3),
                      ),
                    )
                  : null,
              statusText,
            ),
            for (final (icon, text) in details) ...[
              const SizedBox(height: 8),
              _line(
                icon == null
                    ? null
                    : Icon(icon, size: 24, color: OvoloColors.textSecondary),
                text,
              ),
            ],
          ],
        ),
      ),
    ),
  );

  Widget _line(Widget? leading, String text) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (leading != null) ...[leading, const SizedBox(width: 8)],
      Expanded(child: Text(text, style: OvoloTypography.body)),
    ],
  );
}

class _MeasurementDetails extends StatelessWidget {
  const _MeasurementDetails(this.fix);

  final LocationFix fix;

  @override
  Widget build(BuildContext context) {
    final style = OvoloTypography.caption.copyWith(
      color: OvoloColors.textSecondary,
    );
    final lines = [
      'Ακρίβεια μέτρησης: ${_formatAccuracy(fix.accuracyMeters)}',
      'Τύπος άδειας τοποθεσίας: ${switch (fix.precision) {
        LocationPrecision.precise => 'ακριβής',
        LocationPrecision.approximate => 'κατά προσέγγιση',
        LocationPrecision.unknown => 'άγνωστος',
      }}',
      'Γεωγραφικό πλάτος: ${_formatCoordinate(fix.latitude)}',
      'Γεωγραφικό μήκος: ${_formatCoordinate(fix.longitude)}',
    ];

    return MergeSemantics(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final (index, line) in lines.indexed) ...[
              if (index > 0) const SizedBox(height: 4),
              Text(line, style: style),
            ],
          ],
        ),
      ),
    );
  }
}

/// Rounds up, so that a measurement never appears better than it is.
String _formatAccuracy(double? meters) {
  if (meters == null || meters <= 0) return 'άγνωστη';
  final rounded = meters.ceil();
  return 'περίπου $rounded ${rounded == 1 ? 'μέτρο' : 'μέτρα'}';
}

/// Shortens a coordinate for display only.
String _formatCoordinate(double degrees) =>
    degrees.toStringAsFixed(5).replaceFirst('.', ',');

/// A button in the Ovolo style that grows with its label.
///
/// The shared OvoloButton has a fixed height, which clips enlarged text.
class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.label,
    required this.onPressed,
    this.isPrimary = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool isPrimary;

  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: onPressed,
    style: TextButton.styleFrom(
      textStyle: OvoloTypography.body,
      foregroundColor: isPrimary ? OvoloColors.onPrimary : OvoloColors.primary,
      backgroundColor: isPrimary ? OvoloColors.primary : null,
      disabledForegroundColor: OvoloColors.disabledText,
      disabledBackgroundColor: OvoloColors.disabledBackground,
      side: isPrimary || onPressed == null
          ? null
          : const BorderSide(color: OvoloColors.primary),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      minimumSize: const Size.fromHeight(48),
      padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 12),
    ),
    child: Text(label, textAlign: TextAlign.center),
  );
}
