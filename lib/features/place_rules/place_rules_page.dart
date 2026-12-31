import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/models/place_rule.dart';
import '../location/services/location_service.dart';
import 'place_rule_editor_page.dart';
import 'place_rules_controller.dart';
import 'place_rules_list.dart';

/// Complete standalone Place Rules feature page.
///
/// Owns one [PlaceRulesController] created once via [createController] for the
/// lifetime of this page session, triggers one initial load, and owns one
/// [LocationService] when [readLocation] is omitted. All create and edit
/// routes share this page's controller and location-reading callback.
///
/// Every constructor argument is captured once per session; give this widget a
/// new key to start a fresh session. The caller retains ownership of the
/// underlying repository, database, and `AppDependencies`. Disposing this page
/// disposes only its owned controller and never closes the database.
///
/// Because [PlaceRulesList] renders [PlaceRulesScreen] (which owns its own
/// `Scaffold` and `AppBar`), this page does not wrap it in another `Scaffold`.
///
/// Ordinary user navigation away is guarded at action time
/// (`PopScope(canPop: false)`) so back requests check the current
/// `_controller.isMutating` state even before the next Flutter frame rebuilds.
/// This may limit platform predictive-back animations; forced route removal or
/// controller disposal still cannot cancel a write that has already started.
class PlaceRulesPage extends StatefulWidget {
  const PlaceRulesPage({
    super.key,
    required this.createController,
    this.readLocation,
    this.now,
    this.createId,
  });

  /// Creates the fresh [PlaceRulesController] owned by this page session.
  final PlaceRulesController Function() createController;

  /// Optional override for user-initiated foreground location reads.
  ///
  /// When omitted, this page owns one [LocationService] instance and reuses
  /// [LocationService.readCurrentLocation] across all editor visits.
  final Future<LocationReadResult> Function()? readLocation;
  final DateTime Function()? now;
  final String Function()? createId;

  @override
  State<PlaceRulesPage> createState() => _PlaceRulesPageState();
}

class _PlaceRulesPageState extends State<PlaceRulesPage> {
  static const _mutationInProgressMessage =
      'Γίνεται ενημέρωση των τοποθεσιών. Περίμενε να ολοκληρωθεί.';

  late final PlaceRulesController _controller;
  late final Future<LocationReadResult> Function() _readLocation;
  late final DateTime Function()? _now;
  late final String Function()? _createId;

  ModalRoute<Object?>? _route;
  bool _isOpeningEditor = false;
  bool _isExiting = false;
  String? _editorMessage;

  bool get _isCurrentRoute {
    final route = _route;
    return mounted && route != null && route.isActive && route.isCurrent;
  }

  @override
  void initState() {
    super.initState();
    _controller = widget.createController()..addListener(_onControllerChanged);
    _readLocation =
        widget.readLocation ?? LocationService().readCurrentLocation;
    _now = widget.now;
    _createId = widget.createId;
    unawaited(_controller.load());
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _route ??= ModalRoute.of(context);
  }

  @override
  void dispose() {
    _controller
      ..removeListener(_onControllerChanged)
      ..dispose();
    super.dispose();
  }

  void _onControllerChanged() {
    if (!mounted) return;
    if (!_controller.isMutating &&
        _editorMessage == _mutationInProgressMessage) {
      setState(() => _editorMessage = null);
    }
  }

  void _clearEditorMessage() {
    if (!mounted || _editorMessage == null) return;
    setState(() => _editorMessage = null);
  }

  void _openCreateEditor() => unawaited(_openEditor());

  void _openEditEditor(PlaceRule rule) =>
      unawaited(_openEditor(initialRule: rule));

  Future<void> _openEditor({PlaceRule? initialRule}) async {
    if (!mounted ||
        _isOpeningEditor ||
        !_isCurrentRoute ||
        !_controller.canMutate) {
      return;
    }

    final navigator = _route?.navigator;
    if (navigator == null) return;

    _isOpeningEditor = true;
    final PlaceRuleEditorExit? result;
    try {
      result = await navigator.push<PlaceRuleEditorExit>(
        MaterialPageRoute<PlaceRuleEditorExit>(
          builder: (_) => PlaceRuleEditorPage(
            rulesController: _controller,
            readLocation: _readLocation,
            initialRule: initialRule,
            now: _now,
            createId: _createId,
          ),
        ),
      );
    } finally {
      _isOpeningEditor = false;
    }

    if (!mounted) return;
    _applyEditorExit(result);
  }

  void _applyEditorExit(PlaceRuleEditorExit? result) {
    final message = switch (result) {
      PlaceRuleEditorExit.saved => 'Η τοποθεσία αποθηκεύτηκε.',
      PlaceRuleEditorExit.savedNotRefreshed =>
        'Η αλλαγή αποθηκεύτηκε, αλλά η λίστα χρειάζεται ανανέωση.',
      PlaceRuleEditorExit.uncertainWrite =>
        'Δεν ήταν δυνατό να επιβεβαιωθεί η αποθήκευση. Ανανέωσε τη λίστα και '
            'έλεγξε τα αποθηκευμένα δεδομένα πριν επιχειρήσεις νέα καταχώριση.',
      null => null,
    };
    if (message == _editorMessage) return;
    setState(() => _editorMessage = message);
  }

  void _handleBackRequest() {
    if (!mounted || _isExiting || !_isCurrentRoute) return;
    if (_controller.isMutating) {
      if (_editorMessage != _mutationInProgressMessage) {
        setState(() => _editorMessage = _mutationInProgressMessage);
      }
      return;
    }
    final navigator = _route?.navigator;
    if (navigator == null || !navigator.canPop()) return;
    _isExiting = true;
    navigator.pop();
  }

  @override
  Widget build(BuildContext context) => PopScope<Object?>(
    canPop: false,
    onPopInvokedWithResult: (didPop, _) {
      if (didPop) return;
      _handleBackRequest();
    },
    child: PlaceRulesList(
      rulesController: _controller,
      onCreatePressed: _openCreateEditor,
      onEditPressed: _openEditEditor,
      editorMessage: _editorMessage,
      onEditorMessageCleared: _clearEditorMessage,
    ),
  );
}
