import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/models/place_rule.dart';
import '../../core/theme/ovolo_colors.dart';
import '../../core/theme/ovolo_typography.dart';
import 'place_rules_controller.dart';
import 'place_rules_screen.dart';

/// Connects the list of place rules to a [PlaceRulesController].
///
/// The caller owns [rulesController] and loads it for the first time; this
/// widget loads only when the user asks for a refresh. The controller may be
/// replaced, in which case a pending confirmation no longer has any effect.
///
/// Only one action runs at a time in this list. This does not lock the
/// database, and closing the list does not cancel a write that has started.
class PlaceRulesList extends StatefulWidget {
  const PlaceRulesList({
    super.key,
    required this.rulesController,
    this.onCreatePressed,
    this.onEditPressed,
    this.editorMessage,
    this.onEditorMessageCleared,
  });

  final PlaceRulesController rulesController;
  final VoidCallback? onCreatePressed;

  /// Receives the current saved version of the rule.
  final ValueChanged<PlaceRule>? onEditPressed;

  /// Optional parent-supplied feedback (for example, after returning from an
  /// editor route). Displayed in the pinned feedback area unless superseded by
  /// newer list-owned feedback.
  final String? editorMessage;

  /// Called when an accepted explicit list action supersedes [editorMessage].
  /// Not invoked during build or ordinary rebuilds.
  final VoidCallback? onEditorMessageCleared;

  @override
  State<PlaceRulesList> createState() => _PlaceRulesListState();
}

class _PlaceRulesListState extends State<PlaceRulesList> {
  /// Held from the first tap until the action has completely finished.
  bool _isLocked = false;
  String? _feedback;
  bool _hideEditorMessage = false;

  /// Monotonically incremented whenever [PlaceRulesList.rulesController] is
  /// replaced so retained callbacks and pending confirmations from earlier
  /// controller sessions cannot affect a replacement or restored controller.
  int _controllerSession = 0;

  PlaceRulesController get _controller => widget.rulesController;

  bool get _canStart => mounted && !_isLocked && _controller.canMutate;

  @override
  void didUpdateWidget(covariant PlaceRulesList oldWidget) {
    super.didUpdateWidget(oldWidget);
    final controllerChanged = !identical(
      widget.rulesController,
      oldWidget.rulesController,
    );
    if (controllerChanged) {
      _controllerSession++;
      _isLocked = false;
      _feedback = null;
    }
    if (widget.editorMessage != oldWidget.editorMessage) {
      _hideEditorMessage = false;
    } else if (controllerChanged && widget.editorMessage != null) {
      _hideEditorMessage = true;
    }
  }

  void _refresh(int session) {
    if (!mounted || _isLocked || session != _controllerSession) return;
    final clearEditor = widget.editorMessage != null;
    setState(() {
      _feedback = null;
      if (clearEditor) _hideEditorMessage = true;
    });
    if (clearEditor) widget.onEditorMessageCleared?.call();
    unawaited(_controller.load());
  }

  void _create(int session) {
    if (!_canStart || session != _controllerSession) return;
    final clearEditor = widget.editorMessage != null;
    setState(() {
      _feedback = null;
      if (clearEditor) _hideEditorMessage = true;
    });
    if (clearEditor) widget.onEditorMessageCleared?.call();
    widget.onCreatePressed?.call();
  }

  void _edit(int session, PlaceRule rule) {
    if (!_canStart || session != _controllerSession) return;
    final current = _findUnchanged(rule);
    final clearEditor = current != null && widget.editorMessage != null;
    setState(() {
      _feedback = current == null ? _changedMessage : null;
      if (clearEditor) _hideEditorMessage = true;
    });
    if (clearEditor) widget.onEditorMessageCleared?.call();
    if (current != null) widget.onEditPressed?.call(current);
  }

  Future<void> _setEnabled(int session, PlaceRule rule, bool isEnabled) async {
    if (!_lock(session, rule)) return;

    final controller = _controller;
    final result = await controller.setRuleEnabled(rule.id, isEnabled);
    _finish(
      session,
      controller,
      result,
      isEnabled ? 'Ο κανόνας ενεργοποιήθηκε.' : 'Ο κανόνας απενεργοποιήθηκε.',
    );
  }

  Future<void> _delete(int session, PlaceRule rule) async {
    if (!_lock(session, rule)) return;

    final controller = _controller;
    final isConfirmed = await showDialog<bool>(
      context: context,
      useRootNavigator: false,
      builder: (_) => _DeleteConfirmation(rule.placeLabel),
    );

    if (!mounted) return;
    if (isConfirmed != true) {
      if (session == _controllerSession) _unlock();
      return;
    }

    // The confirmation applies only to the same controller session and rule.
    if (session != _controllerSession ||
        !identical(controller, _controller) ||
        !controller.canMutate ||
        !(ModalRoute.isCurrentOf(context) ?? true)) {
      if (session == _controllerSession) {
        _unlock(_notDoneMessage);
      } else {
        setState(() => _feedback = _notDoneMessage);
      }
      return;
    }
    if (_findUnchanged(rule) == null) return _unlock(_changedMessage);

    final result = await controller.deleteRule(rule.id);
    _finish(session, controller, result, 'Η τοποθεσία διαγράφηκε.');
  }

  /// Blocks every other action, unless an action on [rule] cannot start.
  bool _lock(int session, PlaceRule rule) {
    if (!_canStart || session != _controllerSession) return false;
    final isUnchanged = _findUnchanged(rule) != null;
    final clearEditor = isUnchanged && widget.editorMessage != null;
    setState(() {
      _isLocked = isUnchanged;
      _feedback = isUnchanged ? null : _changedMessage;
      if (clearEditor) _hideEditorMessage = true;
    });
    if (clearEditor) widget.onEditorMessageCleared?.call();
    return isUnchanged;
  }

  void _unlock([String? feedback]) => setState(() {
    _isLocked = false;
    _feedback = feedback;
  });

  void _finish(
    int session,
    PlaceRulesController controller,
    PlaceRuleMutationResult result,
    String appliedMessage,
  ) {
    if (!mounted) return;
    // The outcome belongs to a controller session that is no longer displayed.
    if (session != _controllerSession || !identical(controller, _controller)) {
      return;
    }

    _unlock(switch (result) {
      PlaceRuleMutationResult.applied => appliedMessage,
      PlaceRuleMutationResult.unchanged =>
        'Η ρύθμιση ισχύει ήδη. Δεν έγινε νέα αλλαγή.',
      PlaceRuleMutationResult.notReady ||
      PlaceRuleMutationResult.duplicateId => _notDoneMessage,
      // The controller explains these itself, in the status of the list.
      PlaceRuleMutationResult.appliedNotRefreshed ||
      PlaceRuleMutationResult.notFound ||
      PlaceRuleMutationResult.writeFailed => null,
    });
  }

  /// Returns the loaded rule, or null if it is not what [rule] displays.
  ///
  /// Values are compared because a refresh returns new objects.
  PlaceRule? _findUnchanged(PlaceRule rule) => _controller.rules
      .where(
        (current) =>
            current.id == rule.id &&
            current.placeLabel == rule.placeLabel &&
            current.latitude == rule.latitude &&
            current.longitude == rule.longitude &&
            current.radiusMeters == rule.radiusMeters &&
            current.categoryId == rule.categoryId &&
            current.isEnabled == rule.isEnabled,
      )
      .firstOrNull;

  @override
  Widget build(BuildContext context) {
    final session = _controllerSession;
    return ListenableBuilder(
      listenable: _controller,
      builder: (context, _) {
        final isFailure = _controller.state == PlaceRulesState.failure;
        final activeEditorMessage = _hideEditorMessage
            ? null
            : widget.editorMessage;
        return PlaceRulesScreen(
          rules: _controller.rules,
          state: _controller.state,
          statusText: _controller.statusText,
          errorMessage: _controller.errorMessage,
          canMutate: _controller.canMutate && !_isLocked,
          onRefreshPressed: _isLocked ? null : () => _refresh(session),
          onCreatePressed: widget.onCreatePressed == null
              ? null
              : () => _create(session),
          onEditPressed: widget.onEditPressed == null
              ? null
              : (rule) => _edit(session, rule),
          onEnabledChanged: (rule, isEnabled) =>
              _setEnabled(session, rule, isEnabled),
          onDeletePressed: (rule) => _delete(session, rule),
          actionMessage:
              _feedback ??
              activeEditorMessage ??
              // The status itself may be scrolled out of view.
              (isFailure && _controller.rules.isNotEmpty
                  ? 'Οι αλλαγές δεν είναι διαθέσιμες. '
                        'Δες το μήνυμα στην αρχή της λίστας.'
                  : null),
        );
      },
    );
  }
}

const _changedMessage =
    'Δεν έγινε καμία ενέργεια, γιατί η τοποθεσία άλλαξε ή δεν υπάρχει πλέον. '
    'Έλεγξε τη λίστα.';

const _notDoneMessage =
    'Δεν έγινε καμία αλλαγή, γιατί η ενέργεια δεν είναι διαθέσιμη αυτή τη '
    'στιγμή. Έλεγξε τη λίστα και δοκίμασε ξανά.';

/// Returns true only if the user chooses to delete.
class _DeleteConfirmation extends StatefulWidget {
  const _DeleteConfirmation(this.placeLabel);

  final String placeLabel;

  @override
  State<_DeleteConfirmation> createState() => _DeleteConfirmationState();
}

class _DeleteConfirmationState extends State<_DeleteConfirmation> {
  ModalRoute<Object?>? _route;
  bool _hasResponded = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _route ??= ModalRoute.of(context);
  }

  void _respond(bool isConfirmed) {
    if (!mounted || _hasResponded) return;
    final route = _route;
    if (route == null || !route.isActive || !route.isCurrent) return;
    final navigator = route.navigator;
    if (navigator == null || !navigator.canPop()) return;
    _hasResponded = true;
    navigator.pop<bool>(isConfirmed);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    backgroundColor: OvoloColors.surface,
    title: const Text('Διαγραφή τοποθεσίας;', style: OvoloTypography.heading),
    content: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Θέλεις να διαγράψεις την περιοχή «${widget.placeLabel}»; '
          'Η ενέργεια δεν μπορεί να αναιρεθεί.',
          style: OvoloTypography.body,
        ),
        const SizedBox(height: 8),
        const Text(
          'Τα καταχωρισμένα έξοδά σου δεν διαγράφονται.',
          style: OvoloTypography.body,
        ),
      ],
    ),
    actions: [
      _button('Ακύρωση', OvoloColors.primary, isConfirmed: false),
      _button('Διαγραφή', OvoloColors.dangerText, isConfirmed: true),
    ],
  );

  Widget _button(String label, Color color, {required bool isConfirmed}) =>
      TextButton(
        autofocus: !isConfirmed,
        onPressed: () => _respond(isConfirmed),
        style: TextButton.styleFrom(
          textStyle: OvoloTypography.body,
          foregroundColor: color,
          minimumSize: const Size(48, 48),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        ),
        child: Text(label, textAlign: TextAlign.center),
      );
}
