import 'package:material_ui/material_ui.dart';

import '../../../core/theme/ovolo_colors.dart';
import '../../../core/theme/ovolo_typography.dart';
import '../contextual_notifications_controller.dart';

/// Accessible, feature-scoped Greek control for Ovolo contextual notifications.
///
/// Uses the shared [OvoloColors] and [OvoloTypography] tokens while employing
/// a feature-local dynamic-height button instead of shared `OvoloButton` so
/// multiline Greek labels wrap cleanly without clipping at large text scales
/// (2.0x+) and narrow screen widths (280dp–320dp).
class ContextualNotificationsControl extends StatelessWidget {
  const ContextualNotificationsControl({super.key, required this.controller});

  final ContextualNotificationsController controller;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final currentStatus = controller.status;
        final statusText = controller.greekStatus;
        final visual = _statusVisual(currentStatus);

        return Semantics(
          container: true,
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: OvoloColors.surface,
              borderRadius: BorderRadius.circular(16),
              border: Border.all(color: OvoloColors.border),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Semantics(
                  header: true,
                  child: const Text(
                    'Ειδοποιήσεις συνειδητών αγορών',
                    style: OvoloTypography.heading,
                  ),
                ),
                const SizedBox(height: 12),
                Semantics(
                  container: true,
                  liveRegion: true,
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: visual.background,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: visual.border),
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Padding(
                          padding: const EdgeInsets.only(top: 2),
                          child: ExcludeSemantics(
                            child: Icon(
                              visual.icon,
                              size: 20,
                              color: visual.foreground,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            statusText,
                            style: OvoloTypography.body.copyWith(
                              color: visual.foreground,
                            ),
                            softWrap: true,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                if (controller.canEnable)
                  _ContextualActionButton(
                    key: const ValueKey('contextual_notifications_enable'),
                    label: 'Ενεργοποίηση ειδοποιήσεων',
                    variant: _ActionVariant.primary,
                    onPressed: controller.enable,
                  ),
                if (controller.canDisable) ...[
                  if (controller.canEnable) const SizedBox(height: 8),
                  _ContextualActionButton(
                    key: const ValueKey('contextual_notifications_disable'),
                    label: 'Απενεργοποίηση ειδοποιήσεων',
                    variant: _ActionVariant.secondary,
                    onPressed: controller.disable,
                  ),
                ],
                if (controller.shouldShowOpenSettings) ...[
                  const SizedBox(height: 8),
                  _ContextualActionButton(
                    key: const ValueKey('contextual_notifications_settings'),
                    label: 'Άνοιγμα ρυθμίσεων',
                    variant: _ActionVariant.text,
                    onPressed: controller.openSettings,
                  ),
                ],
                const SizedBox(height: 12),
                Text(
                  'Προαιρετικές τοπικές ειδοποιήσεις χωρίς σύνδεση στο διαδίκτυο. '
                  'Λειτουργούν μόνο όταν το Ovolo είναι ενεργό στο προσκήνιο, '
                  'δεν αποθηκεύουν ιστορικό μετακινήσεων και δεν εμφανίζουν '
                  'συντεταγμένες ή ιδιωτικές ετικέτες τοποθεσιών.',
                  style: OvoloTypography.caption.copyWith(
                    color: OvoloColors.textSecondary,
                  ),
                  softWrap: true,
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  ({Color background, Color foreground, Color border, IconData icon})
  _statusVisual(ContextualNotificationsStatus status) => switch (status) {
    ContextualNotificationsStatus.ready => (
      background: OvoloColors.successBackground,
      foreground: OvoloColors.successText,
      border: OvoloColors.success,
      icon: Icons.notifications_active_outlined,
    ),
    ContextualNotificationsStatus.disabled ||
    ContextualNotificationsStatus.disposed => (
      background: OvoloColors.background,
      foreground: OvoloColors.textSecondary,
      border: OvoloColors.border,
      icon: Icons.notifications_off_outlined,
    ),
    ContextualNotificationsStatus.initializing ||
    ContextualNotificationsStatus.requestingPermission => (
      background: OvoloColors.primaryTint,
      foreground: OvoloColors.primary,
      border: OvoloColors.primary,
      icon: Icons.sync_outlined,
    ),
    ContextualNotificationsStatus.suspended ||
    ContextualNotificationsStatus.denied ||
    ContextualNotificationsStatus.blocked ||
    ContextualNotificationsStatus.unavailable => (
      background: OvoloColors.warningBackground,
      foreground: OvoloColors.warningText,
      border: OvoloColors.warning,
      icon: Icons.notifications_paused_outlined,
    ),
    ContextualNotificationsStatus.error => (
      background: OvoloColors.dangerBackground,
      foreground: OvoloColors.dangerText,
      border: OvoloColors.danger,
      icon: Icons.error_outline,
    ),
  };
}

enum _ActionVariant { primary, secondary, text }

/// Feature-local accessible button matching Ovolo's visual style while using
/// dynamic height (`minimumSize: Size(48, 48)`, no `fixedSize`) so multiline
/// Greek labels never clip at large accessibility text scales.
class _ContextualActionButton extends StatelessWidget {
  const _ContextualActionButton({
    super.key,
    required this.label,
    required this.variant,
    required this.onPressed,
  });

  final String label;
  final _ActionVariant variant;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final isPrimary = variant == _ActionVariant.primary;
    final isSecondary = variant == _ActionVariant.secondary;

    return TextButton(
      onPressed: onPressed,
      style: ButtonStyle(
        textStyle: const WidgetStatePropertyAll(OvoloTypography.body),
        backgroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) {
            return OvoloColors.disabledBackground;
          }
          if (states.contains(WidgetState.pressed)) {
            return isPrimary
                ? OvoloColors.primaryPressed
                : OvoloColors.primaryTint;
          }
          return isPrimary ? OvoloColors.primary : Colors.transparent;
        }),
        foregroundColor: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.disabled)) {
            return OvoloColors.disabledText;
          }
          return isPrimary ? OvoloColors.onPrimary : OvoloColors.primary;
        }),
        side: WidgetStateProperty.resolveWith((states) {
          if (isSecondary && !states.contains(WidgetState.disabled)) {
            return const BorderSide(color: OvoloColors.primary, width: 1);
          }
          return BorderSide.none;
        }),
        shape: const WidgetStatePropertyAll(
          RoundedRectangleBorder(
            borderRadius: BorderRadius.all(Radius.circular(16)),
          ),
        ),
        minimumSize: const WidgetStatePropertyAll(Size(48, 48)),
        padding: const WidgetStatePropertyAll(
          EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        ),
        elevation: const WidgetStatePropertyAll(0),
        shadowColor: const WidgetStatePropertyAll(Colors.transparent),
        splashFactory: NoSplash.splashFactory,
        overlayColor: WidgetStateProperty.resolveWith(
          (states) =>
              states.contains(WidgetState.focused) &&
                  !states.contains(WidgetState.pressed)
              ? null
              : Colors.transparent,
        ),
      ),
      child: Text(
        label,
        textAlign: TextAlign.center,
        softWrap: true,
      ),
    );
  }
}
