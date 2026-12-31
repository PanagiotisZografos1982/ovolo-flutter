import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/models/place_rule.dart';
import '../../core/theme/ovolo_colors.dart';
import '../../core/theme/ovolo_typography.dart';
import '../location/services/location_service.dart';
import 'place_rule_editor.dart';
import 'place_rules_controller.dart';

/// Typed outcome returned by [PlaceRuleEditorPage] to its launching route.
///
/// A `null` route result represents an ordinary exit without a confirmed saved
/// outcome (such as a pristine exit, confirmed discard, or external route
/// removal). It must not be treated as proof of a database rollback.
enum PlaceRuleEditorExit {
  /// The rule was persisted and the controller's list was refreshed.
  saved,

  /// The rule was persisted, but the controller's post-write refresh failed.
  savedNotRefreshed,

  /// Persistence could not be confirmed (`writeFailed`), and the user
  /// explicitly chose to leave the editor.
  uncertainWrite,
}

/// Standalone editor route hosting [PlaceRuleEditor] with safe exit handling.
///
/// The caller owns and loads [rulesController] and owns the location service
/// behind [readLocation]. This page never loads the controller, acquires GPS
/// automatically, opens a database, or disposes [rulesController].
///
/// Uncontrolled popping is disabled (`PopScope(canPop: false)`) so AppBar back
/// and system back share one authoritative action-time exit check; this may
/// limit platform predictive-back animations.
///
/// If a confirmed save completes while this route is temporarily covered by
/// another route, the confirmed outcome is preserved in route state rather than
/// popping the covering route. A subsequent back request after this page
/// becomes current again returns the confirmed [PlaceRuleEditorExit] result.
class PlaceRuleEditorPage extends StatefulWidget {
  const PlaceRuleEditorPage({
    super.key,
    required this.rulesController,
    required this.readLocation,
    this.initialRule,
    this.now,
    this.createId,
  });

  final PlaceRulesController rulesController;

  /// Reads one location when explicitly requested by the user.
  final Future<LocationReadResult> Function() readLocation;

  /// The saved rule to edit, or `null` to create a new rule.
  final PlaceRule? initialRule;
  final DateTime Function()? now;
  final String Function()? createId;

  @override
  State<PlaceRuleEditorPage> createState() => _PlaceRuleEditorPageState();
}

class _PlaceRuleEditorPageState extends State<PlaceRuleEditorPage> {
  static const _savingInProgressMessage = 'Η αποθήκευση βρίσκεται σε εξέλιξη.';

  /// Stable session identity for the lifetime of this editor route.
  final Key _editorKey = UniqueKey();

  ModalRoute<Object?>? _route;
  PlaceRuleEditorSessionState _session = PlaceRuleEditorSessionState.pristine;
  bool _isConfirming = false;
  bool _isExiting = false;
  String? _exitNotice;

  bool get _isCurrentRoute {
    final route = _route;
    return mounted && route != null && route.isActive && route.isCurrent;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _route ??= ModalRoute.of(context);
  }

  void _onSessionStateChanged(PlaceRuleEditorSessionState next) {
    if (!mounted) return;
    _session = next;
    if (!next.isSubmitting && _exitNotice != null) {
      setState(() => _exitNotice = null);
    }
  }

  PlaceRuleEditorExit? _savedExitFor(PlaceRuleMutationResult? result) =>
      switch (result) {
        PlaceRuleMutationResult.applied => PlaceRuleEditorExit.saved,
        PlaceRuleMutationResult.appliedNotRefreshed =>
          PlaceRuleEditorExit.savedNotRefreshed,
        _ => null,
      };

  void _onSaved(PlaceRuleMutationResult result) {
    if (!mounted || _isExiting) return;
    final exit = _savedExitFor(result);
    if (exit == null) return;
    if (!_isCurrentRoute) return;
    _popSelf(exit);
  }

  Future<void> _handleBackRequest() async {
    if (!mounted || _isExiting || _isConfirming || !_isCurrentRoute) return;

    final session = _session;

    // A. Submission in progress (including post-write refresh): block exit.
    if (session.isSubmitting) {
      if (_exitNotice != _savingInProgressMessage) {
        setState(() => _exitNotice = _savingInProgressMessage);
      }
      return;
    }

    // B. Confirmed terminal save: exit with the matching typed outcome.
    if (session.isSaved) {
      final exit = _savedExitFor(session.mutationResult);
      if (exit != null) _popSelf(exit);
      return;
    }

    // C. Terminal uncertain write: handle before generic local-edit checks.
    if (session.hasUncertainOutcome) {
      await _confirmAndExit(
        dialog: const _ExitConfirmationDialog(
          title: 'Μη επιβεβαιωμένη αποθήκευση',
          message:
              'Η αλλαγή μπορεί να έχει αποθηκευτεί. Επίστρεψε στη λίστα, '
              'ανανέωσέ την και έλεγξε τα αποθηκευμένα δεδομένα πριν '
              'επιχειρήσεις νέα καταχώριση.',
          stayLabel: 'Παραμονή',
          leaveLabel: 'Επιστροφή στη λίστα',
          isLeaveDestructive: false,
        ),
        expectedExit: PlaceRuleEditorExit.uncertainWrite,
      );
      return;
    }

    // D. Local edits (including dirty terminal non-uncertain rejections).
    if (session.hasLocalEdits) {
      await _confirmAndExit(
        dialog: const _ExitConfirmationDialog(
          title: 'Έξοδος χωρίς αποθήκευση;',
          message:
              'Έχεις μη αποθηκευμένες αλλαγές. Αν επιστρέψεις, οι αλλαγές της '
              'φόρμας θα χαθούν.',
          stayLabel: 'Παραμονή',
          leaveLabel: 'Έξοδος χωρίς αποθήκευση',
          isLeaveDestructive: true,
        ),
        expectedExit: null,
      );
      return;
    }

    // E. Pristine session: allow immediate exit.
    _popSelf(null);
  }

  Future<void> _confirmAndExit({
    required Widget dialog,
    required PlaceRuleEditorExit? expectedExit,
  }) async {
    _isConfirming = true;
    FocusManager.instance.primaryFocus?.unfocus();
    bool? confirmed;
    try {
      confirmed = await showDialog<bool>(
        context: context,
        useRootNavigator: false,
        builder: (_) => dialog,
      );
    } finally {
      _isConfirming = false;
    }

    if (confirmed != true) return;
    if (!mounted || _isExiting || !_isCurrentRoute) return;

    // Recheck the latest session state after the dialog resolves.
    final latest = _session;
    if (latest.isSubmitting) {
      setState(() => _exitNotice = _savingInProgressMessage);
      return;
    }
    if (latest.isSaved) {
      final savedExit = _savedExitFor(latest.mutationResult);
      if (savedExit != null) _popSelf(savedExit);
      return;
    }
    if (latest.hasUncertainOutcome) {
      if (expectedExit == PlaceRuleEditorExit.uncertainWrite) {
        _popSelf(PlaceRuleEditorExit.uncertainWrite);
      }
      return;
    }

    if (expectedExit == null) {
      _popSelf(null);
    }
  }

  void _popSelf(PlaceRuleEditorExit? result) {
    if (_isExiting || !_isCurrentRoute) return;
    final navigator = _route?.navigator;
    if (navigator == null || !navigator.canPop()) return;
    _isExiting = true;
    FocusManager.instance.primaryFocus?.unfocus();
    navigator.pop<PlaceRuleEditorExit?>(result);
  }

  @override
  Widget build(BuildContext context) {
    final exitNotice = _exitNotice;
    return PopScope<Object?>(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        unawaited(_handleBackRequest());
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            widget.initialRule == null
                ? 'Νέα τοποθεσία'
                : 'Επεξεργασία τοποθεσίας',
          ),
          titleTextStyle: OvoloTypography.heading,
          backgroundColor: OvoloColors.surface,
          leading: BackButton(onPressed: _handleBackRequest),
        ),
        body: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  keyboardDismissBehavior:
                      ScrollViewKeyboardDismissBehavior.onDrag,
                  padding: const EdgeInsets.all(16),
                  child: PlaceRuleEditor(
                    key: _editorKey,
                    rulesController: widget.rulesController,
                    readLocation: widget.readLocation,
                    onSaved: _onSaved,
                    onSessionStateChanged: _onSessionStateChanged,
                    initialRule: widget.initialRule,
                    now: widget.now,
                    createId: widget.createId,
                  ),
                ),
              ),
              if (exitNotice != null) _ExitNotice(exitNotice),
            ],
          ),
        ),
      ),
    );
  }
}

class _ExitConfirmationDialog extends StatefulWidget {
  const _ExitConfirmationDialog({
    required this.title,
    required this.message,
    required this.stayLabel,
    required this.leaveLabel,
    required this.isLeaveDestructive,
  });

  final String title;
  final String message;
  final String stayLabel;
  final String leaveLabel;
  final bool isLeaveDestructive;

  @override
  State<_ExitConfirmationDialog> createState() =>
      _ExitConfirmationDialogState();
}

class _ExitConfirmationDialogState extends State<_ExitConfirmationDialog> {
  ModalRoute<Object?>? _route;
  bool _hasResponded = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _route ??= ModalRoute.of(context);
  }

  void _respond(bool result) {
    if (!mounted || _hasResponded) return;
    final route = _route;
    if (route == null || !route.isActive || !route.isCurrent) return;
    final navigator = route.navigator;
    if (navigator == null || !navigator.canPop()) return;
    _hasResponded = true;
    navigator.pop<bool>(result);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    scrollable: true,
    backgroundColor: OvoloColors.surface,
    title: Text(widget.title, style: OvoloTypography.heading),
    content: Text(widget.message, style: OvoloTypography.body),
    actions: [
      _actionButton(
        label: widget.stayLabel,
        color: OvoloColors.primary,
        autofocus: true,
        result: false,
      ),
      _actionButton(
        label: widget.leaveLabel,
        color: widget.isLeaveDestructive
            ? OvoloColors.dangerText
            : OvoloColors.primary,
        autofocus: false,
        result: true,
      ),
    ],
  );

  Widget _actionButton({
    required String label,
    required Color color,
    required bool autofocus,
    required bool result,
  }) => TextButton(
    autofocus: autofocus,
    onPressed: () => _respond(result),
    style: TextButton.styleFrom(
      textStyle: OvoloTypography.body,
      foregroundColor: color,
      minimumSize: const Size(48, 48),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
    ),
    child: Text(label, textAlign: TextAlign.center),
  );
}

class _ExitNotice extends StatelessWidget {
  const _ExitNotice(this.message);

  final String message;

  @override
  Widget build(BuildContext context) => Container(
    width: double.infinity,
    // Leaves most of the screen to the editor, even with large text.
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
