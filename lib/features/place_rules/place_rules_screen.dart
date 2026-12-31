import 'package:material_ui/material_ui.dart';

import '../../core/models/place_rule.dart';
import '../../core/theme/ovolo_colors.dart';
import '../../core/theme/ovolo_typography.dart';
import 'place_rules_controller.dart';
import 'widgets/place_rule_card.dart';

/// Displays saved place rules and the state of their controller.
///
/// The parent supplies the values and handles the actions. This screen does
/// not load, save or navigate.
class PlaceRulesScreen extends StatelessWidget {
  const PlaceRulesScreen({
    super.key,
    required this.rules,
    required this.state,
    required this.statusText,
    this.errorMessage,
    this.canMutate = false,
    this.onRefreshPressed,
    this.onCreatePressed,
    this.onEditPressed,
    this.onEnabledChanged,
    this.onDeletePressed,
    this.actionMessage,
  });

  /// Displayed in the supplied order. Current only in the success state.
  final List<PlaceRule> rules;
  final PlaceRulesState state;
  final String statusText;

  /// Displayed only in the failure state.
  final String? errorMessage;

  /// Whether rules can be changed now. Every action except refreshing is
  /// unavailable without it, so a parent can also use it as a temporary lock.
  final bool canMutate;
  final VoidCallback? onRefreshPressed;
  final VoidCallback? onCreatePressed;

  /// Each action is displayed below every rule only if it is supplied.
  final ValueChanged<PlaceRule>? onEditPressed;
  final void Function(PlaceRule rule, bool isEnabled)? onEnabledChanged;
  final ValueChanged<PlaceRule>? onDeletePressed;

  /// Feedback on the last action. It stays visible while the list scrolls.
  final String? actionMessage;

  @override
  Widget build(BuildContext context) {
    final isBusy =
        state == PlaceRulesState.loading || state == PlaceRulesState.mutating;
    final isCurrent = state == PlaceRulesState.success;
    final isFailure = state == PlaceRulesState.failure;
    final canAct = isCurrent && canMutate;
    final onCreate = canAct ? onCreatePressed : null;
    final hasRuleActions =
        onEditPressed != null ||
        onEnabledChanged != null ||
        onDeletePressed != null;
    final message = actionMessage;

    return Scaffold(
      appBar: AppBar(
        title: const Text('Οι τοποθεσίες μου'),
        titleTextStyle: OvoloTypography.heading,
      ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  const Text(
                    'Διαχειρίσου τις αποθηκευμένες περιοχές σου.',
                    style: OvoloTypography.body,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Η ένδειξη «Ενεργή» αφορά μόνο την αποθηκευμένη ρύθμιση. '
                    'Δεν δίνει άδεια τοποθεσίας και δεν σημαίνει ότι γίνεται '
                    'παρακολούθηση.',
                    style: OvoloTypography.caption.copyWith(
                      color: OvoloColors.textSecondary,
                    ),
                  ),
                  const SizedBox(height: 16),
                  _StatusPanel(
                    isBusy: isBusy,
                    isFailure: isFailure,
                    messages: [
                      statusText,
                      if (isFailure) ?errorMessage,
                      if (rules.isNotEmpty && !isCurrent)
                        'Εμφανίζονται τα τελευταία διαθέσιμα δεδομένα, '
                            'που μπορεί να μην είναι ενημερωμένα.',
                      if (rules.isEmpty && onCreate != null)
                        'Πρόσθεσε μια νέα τοποθεσία για να ξεκινήσεις.',
                    ],
                  ),
                  const SizedBox(height: 16),
                  _AdaptiveActionButton(
                    label: 'Ανανέωση λίστας',
                    onPressed: isBusy ? null : onRefreshPressed,
                  ),
                  const SizedBox(height: 12),
                  _AdaptiveActionButton(
                    label: 'Νέα τοποθεσία',
                    isPrimary: true,
                    onPressed: onCreate,
                  ),
                  const SizedBox(height: 16),
                  for (final rule in rules)
                    Padding(
                      key: ValueKey(rule.id),
                      padding: EdgeInsets.only(bottom: hasRuleActions ? 24 : 8),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          PlaceRuleCard(rule: rule),
                          if (hasRuleActions)
                            _RuleActions(
                              rule: rule,
                              canAct: canAct,
                              onEditPressed: onEditPressed,
                              onEnabledChanged: onEnabledChanged,
                              onDeletePressed: onDeletePressed,
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
            if (message != null) _ActionMessage(message),
          ],
        ),
      ),
    );
  }
}

/// Announces the current state as one message whenever it changes.
class _StatusPanel extends StatelessWidget {
  const _StatusPanel({
    required this.isBusy,
    required this.isFailure,
    required this.messages,
  });

  final bool isBusy;
  final bool isFailure;
  final List<String> messages;

  @override
  Widget build(BuildContext context) => MergeSemantics(
    child: Semantics(
      liveRegion: true,
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: isFailure
              ? OvoloColors.warningBackground
              : OvoloColors.surface,
          border: Border.all(color: OvoloColors.border),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (isBusy) ...[
              // The status text already announces the progress.
              const ExcludeSemantics(
                child: SizedBox.square(
                  dimension: 24,
                  child: CircularProgressIndicator(strokeWidth: 3),
                ),
              ),
              const SizedBox(width: 12),
            ] else if (isFailure) ...[
              const Icon(
                Icons.info_outline,
                size: 24,
                color: OvoloColors.warningText,
              ),
              const SizedBox(width: 12),
            ],
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final (index, message) in messages.indexed) ...[
                    if (index > 0) const SizedBox(height: 8),
                    Text(message, style: OvoloTypography.body),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// The actions of one rule, named after it for assistive technology.
class _RuleActions extends StatelessWidget {
  const _RuleActions({
    required this.rule,
    required this.canAct,
    required this.onEditPressed,
    required this.onEnabledChanged,
    required this.onDeletePressed,
  });

  final PlaceRule rule;
  final bool canAct;
  final ValueChanged<PlaceRule>? onEditPressed;
  final void Function(PlaceRule rule, bool isEnabled)? onEnabledChanged;
  final ValueChanged<PlaceRule>? onDeletePressed;

  @override
  Widget build(BuildContext context) {
    final onEdit = onEditPressed;
    final onEnabled = onEnabledChanged;
    final onDelete = onDeletePressed;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (onEnabled != null)
          SwitchListTile(
            contentPadding: const EdgeInsets.symmetric(horizontal: 12),
            title: Text(
              'Ενεργός κανόνας',
              semanticsLabel: 'Ενεργός κανόνας: ${rule.placeLabel}',
              style: OvoloTypography.body,
            ),
            value: rule.isEnabled,
            onChanged: canAct ? (value) => onEnabled(rule, value) : null,
          ),
        Wrap(
          spacing: 8,
          children: [
            if (onEdit != null)
              _button(
                'Επεξεργασία',
                Icons.edit_outlined,
                OvoloColors.primary,
                () => onEdit(rule),
              ),
            if (onDelete != null)
              _button(
                'Διαγραφή',
                Icons.delete_outline,
                OvoloColors.dangerText,
                () => onDelete(rule),
              ),
          ],
        ),
      ],
    );
  }

  Widget _button(
    String label,
    IconData icon,
    Color color,
    VoidCallback onPressed,
  ) => TextButton.icon(
    onPressed: canAct ? onPressed : null,
    style: TextButton.styleFrom(
      textStyle: OvoloTypography.body,
      foregroundColor: color,
      disabledForegroundColor: OvoloColors.disabledText,
      minimumSize: const Size(48, 48),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
    ),
    icon: Icon(icon, size: 24),
    label: Text(label, semanticsLabel: '$label: ${rule.placeLabel}'),
  );
}

/// Announces the result of an action, wherever the list is scrolled to.
class _ActionMessage extends StatelessWidget {
  const _ActionMessage(this.message);

  final String message;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    // Leaves most of the screen to the list, even with large text.
    constraints: BoxConstraints(
      maxHeight: MediaQuery.sizeOf(context).height * 0.4,
    ),
    decoration: const BoxDecoration(
      color: OvoloColors.surface,
      border: Border(top: BorderSide(color: OvoloColors.border)),
    ),
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Semantics(
        liveRegion: true,
        child: Text(message, style: OvoloTypography.body),
      ),
    ),
  );
}

/// Adaptive-height action button styled with Ovolo tokens without clamping
/// system text scaling.
///
/// The shared `OvoloButton` has a fixed height that clips enlarged text.
class _AdaptiveActionButton extends StatelessWidget {
  const _AdaptiveActionButton({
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
