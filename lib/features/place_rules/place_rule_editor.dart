import 'dart:async';
import 'dart:math';

import 'package:material_ui/material_ui.dart';

import '../../core/models/place_rule.dart';
import '../../core/theme/ovolo_colors.dart';
import '../../core/theme/ovolo_typography.dart';
import '../location/location_controller.dart';
import '../location/services/location_service.dart';
import 'place_rule_location_mapper.dart';
import 'place_rules_controller.dart';
import 'widgets/location_selection_widget.dart';
import 'widgets/place_rule_form.dart';

/// Route-facing snapshot of a [PlaceRuleEditor] session.
///
/// Contains only safe session flags and mutation outcomes—never raw exceptions,
/// database paths, rule IDs, or coordinates.
final class PlaceRuleEditorSessionState {
  const PlaceRuleEditorSessionState({
    required this.hasLocalEdits,
    required this.isSubmitting,
    required this.isFinished,
    this.mutationResult,
  });

  /// Initial state of a newly mounted session.
  static const pristine = PlaceRuleEditorSessionState(
    hasLocalEdits: false,
    isSubmitting: false,
    isFinished: false,
  );

  /// Whether the session holds local edits not confirmed as saved.
  ///
  /// Combines form metadata edits with explicit location selection (creation)
  /// or relocation intent (editing). Cleared to `false` after confirmed
  /// persistence ([PlaceRuleMutationResult.applied] or
  /// [PlaceRuleMutationResult.appliedNotRefreshed]). Callers must inspect
  /// [isFinished] and [mutationResult] before treating local edits as unsaved,
  /// so an uncertain [PlaceRuleMutationResult.writeFailed] outcome is never
  /// presented as confirmed unsaved or rolled back.
  final bool hasLocalEdits;

  /// Whether a persistence write or its post-write refresh is in progress.
  final bool isSubmitting;

  /// Whether the session has ended in a terminal state and is now read-only.
  ///
  /// True after confirmed persistence (`applied`, `appliedNotRefreshed`),
  /// uncertain persistence (`writeFailed`), or non-recoverable conflicts
  /// (`duplicateId`, `notFound`, or pre-write stale-original rejection where
  /// [mutationResult] is `null`).
  final bool isFinished;

  /// Terminal controller outcome, when the session ended after a mutation
  /// attempt; `null` while active, after recoverable rejections, or when
  /// terminated before a write due to a changed or deleted original rule.
  final PlaceRuleMutationResult? mutationResult;

  /// Whether the session ended with confirmed persistence.
  bool get isSaved =>
      isFinished &&
      (mutationResult == PlaceRuleMutationResult.applied ||
          mutationResult == PlaceRuleMutationResult.appliedNotRefreshed);

  /// Whether the session ended with an uncertain write outcome.
  bool get hasUncertainOutcome =>
      isFinished && mutationResult == PlaceRuleMutationResult.writeFailed;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PlaceRuleEditorSessionState &&
          hasLocalEdits == other.hasLocalEdits &&
          isSubmitting == other.isSubmitting &&
          isFinished == other.isFinished &&
          mutationResult == other.mutationResult;

  @override
  int get hashCode =>
      Object.hash(hasLocalEdits, isSubmitting, isFinished, mutationResult);

  @override
  String toString() =>
      'PlaceRuleEditorSessionState('
      'hasLocalEdits: $hasLocalEdits, '
      'isSubmitting: $isSubmitting, '
      'isFinished: $isFinished, '
      'mutationResult: $mutationResult)';
}

/// Creates a place rule, or edits [initialRule], and saves it when asked.
///
/// One editor is one session: every argument except [onSaved] and
/// [onSessionStateChanged] is read once. Give the editor a new key to start
/// another session.
///
/// A newly mounted session starts in [PlaceRuleEditorSessionState.pristine]
/// and emits through [onSessionStateChanged] only on semantic state changes.
///
/// The caller owns [rulesController], loads it, and scrolls the editor.
/// Closing the editor does not cancel a write that has already started.
class PlaceRuleEditor extends StatefulWidget {
  const PlaceRuleEditor({
    super.key,
    required this.rulesController,
    required this.readLocation,
    required this.onSaved,
    this.onSessionStateChanged,
    this.initialRule,
    this.now,
    this.createId,
  });

  final PlaceRulesController rulesController;

  /// Reads one location. Called only when the user asks for a measurement.
  final Future<LocationReadResult> Function() readLocation;

  /// Called once, after the rule was saved and after the terminal session
  /// state has been published. The result is either
  /// [PlaceRuleMutationResult.applied] or
  /// [PlaceRuleMutationResult.appliedNotRefreshed].
  final ValueChanged<PlaceRuleMutationResult> onSaved;

  /// Called whenever the route-facing [PlaceRuleEditorSessionState] changes.
  ///
  /// Not invoked during initialization, build, or after disposal.
  final ValueChanged<PlaceRuleEditorSessionState>? onSessionStateChanged;

  /// The saved rule to edit, or null to create one.
  final PlaceRule? initialRule;
  final DateTime Function()? now;

  /// Creates the ID of a new rule. Defaults to a random UUID (version 4).
  final String Function()? createId;

  @override
  State<PlaceRuleEditor> createState() => _PlaceRuleEditorState();
}

class _PlaceRuleEditorState extends State<PlaceRuleEditor> {
  static const _freshnessInterval = Duration(seconds: 1);

  late final PlaceRulesController _rules;
  late final PlaceRule? _original;
  late final String Function() _createId;
  late final LocationController _location;
  late final AppLifecycleListener _lifecycle;

  Timer? _freshnessTimer;
  bool _isHidden = false;

  LocationFix? _selectedFix;
  bool _isRelocating = false;
  bool _hasMetadataEdits = false;

  /// Kept for the whole session, so that a corrected attempt reuses it.
  String? _newId;

  bool _isSubmitting = false;

  /// Whether the session ended, so that nothing more can be saved from it.
  bool _isFinished = false;
  PlaceRuleMutationResult? _mutationResult;
  PlaceRuleEditorSessionState _lastSessionState =
      PlaceRuleEditorSessionState.pristine;
  String? _error;
  String? _savedMessage;

  bool get _isLocked => _isSubmitting || _isFinished;

  bool get _needsNewLocation => _original == null || _isRelocating;

  bool get _isSaved =>
      _isFinished &&
      (_mutationResult == PlaceRuleMutationResult.applied ||
          _mutationResult == PlaceRuleMutationResult.appliedNotRefreshed);

  bool get _hasLocationEdits =>
      _original == null ? _selectedFix != null : _isRelocating;

  PlaceRuleEditorSessionState get _sessionState => PlaceRuleEditorSessionState(
    hasLocalEdits: !_isSaved && (_hasMetadataEdits || _hasLocationEdits),
    isSubmitting: _isSubmitting,
    isFinished: _isFinished,
    mutationResult: _mutationResult,
  );

  @override
  void initState() {
    super.initState();
    _rules = widget.rulesController..addListener(_onControllerChanged);
    _original = widget.initialRule;
    _createId = widget.createId ?? _createUuid;
    _location = LocationController(
      readLocation: widget.readLocation,
      now: widget.now,
    )..addListener(_onControllerChanged);
    _lifecycle = AppLifecycleListener(
      onHide: () {
        _isHidden = true;
        _updateFreshnessTimer();
      },
      onResume: () {
        _isHidden = false;
        _onControllerChanged();
      },
    );
  }

  @override
  void dispose() {
    _freshnessTimer?.cancel();
    _lifecycle.dispose();
    _rules.removeListener(_onControllerChanged);
    _location
      ..removeListener(_onControllerChanged)
      ..dispose();
    super.dispose();
  }

  void _onControllerChanged() {
    setState(() {});
    _updateFreshnessTimer();
  }

  /// Checks the age of a usable measurement, so that its expiry is displayed.
  ///
  /// This never reads a location. The timer stops once the measurement is
  /// unusable, and nothing relies on it: selecting and saving check again.
  void _updateFreshnessTimer() {
    if (_isHidden || _isLocked || !_location.canUseFix) {
      _freshnessTimer?.cancel();
      _freshnessTimer = null;
      return;
    }
    _freshnessTimer ??= Timer.periodic(_freshnessInterval, (_) {
      if (!_location.canUseFix) _onControllerChanged();
    });
  }

  void _notifySessionStateIfChanged() {
    if (!mounted) return;
    final next = _sessionState;
    if (next == _lastSessionState) return;
    _lastSessionState = next;
    widget.onSessionStateChanged?.call(next);
  }

  void _onMetadataDirtyChanged(bool isDirty) {
    if (_isLocked || _hasMetadataEdits == isDirty) return;
    _hasMetadataEdits = isDirty;
    _notifySessionStateIfChanged();
  }

  void _requestLocation() {
    if (_isLocked) return;
    unawaited(_location.requestLocation());
  }

  void _select(LocationFix fix) {
    if (_isLocked) return;
    setState(() {
      // It may have expired or been replaced since it was displayed.
      if (!identical(fix, _location.usableFix)) return;
      _selectedFix = fix;
      _error = null;
    });
    _notifySessionStateIfChanged();
  }

  void _clearSelection() {
    if (_isLocked) return;
    setState(() => _selectedFix = null);
    _notifySessionStateIfChanged();
  }

  void _changeRelocation(bool isRelocating) {
    if (_isLocked || _location.isLoading || isRelocating == _isRelocating) {
      return;
    }
    setState(() {
      _isRelocating = isRelocating;
      _selectedFix = null;
      _error = null;
    });
    // An earlier measurement must not become available again by itself.
    _location.clear();
    _notifySessionStateIfChanged();
  }

  Future<void> _submit(PlaceRuleFormInput input) async {
    if (!mounted || _isLocked) return;

    // Nothing is awaited between these checks and the start of the write.
    final rule = _prepareRule(input);
    if (rule == null) return;

    setState(() {
      _isSubmitting = true;
      _error = null;
    });
    _updateFreshnessTimer();
    _notifySessionStateIfChanged();
    if (!mounted) return;

    final result = _original == null
        ? await _rules.createRule(rule)
        : await _rules.updateRule(rule);

    if (!mounted) return;
    _isSubmitting = false;

    switch (result) {
      case PlaceRuleMutationResult.applied:
        _finishSaved('Η τοποθεσία αποθηκεύτηκε.', result);

      case PlaceRuleMutationResult.appliedNotRefreshed:
        _finishSaved(
          _rules.errorMessage ??
              'Η αλλαγή αποθηκεύτηκε, αλλά η λίστα δεν ανανεώθηκε.',
          result,
        );

      case PlaceRuleMutationResult.writeFailed:
        final message =
            _rules.errorMessage ??
            'Δεν ήταν δυνατό να επιβεβαιωθεί αν η αλλαγή αποθηκεύτηκε.';
        _reject(
          '$message Επίστρεψε στη λίστα και έλεγξε τα αποθηκευμένα στοιχεία '
          'πριν ξεκινήσεις νέα αλλαγή.',
          endsSession: true,
          result: result,
        );

      case PlaceRuleMutationResult.duplicateId:
        _reject(
          'Η νέα τοποθεσία συγκρούεται με μια ήδη αποθηκευμένη και δεν '
          'αποθηκεύτηκε. Επίστρεψε στη λίστα και ξεκίνα νέα καταχώριση.',
          endsSession: true,
          result: result,
        );

      case PlaceRuleMutationResult.notFound:
        _reject(_missingRuleMessage, endsSession: true, result: result);

      case PlaceRuleMutationResult.notReady ||
          PlaceRuleMutationResult.unchanged:
        _reject(_notSavedMessage);
    }
  }

  /// Returns a rule that is ready to be written, or null after a rejection.
  PlaceRule? _prepareRule(PlaceRuleFormInput input) {
    if (!_rules.canMutate) return _reject(_notSavedMessage);

    // The form may still hold a choice that has changed since it was built.
    final fix = _needsNewLocation ? _selectedFix : null;
    if (!identical(input.selectedFix, fix) ||
        (_needsNewLocation && fix == null)) {
      return _reject(_changedSelection.message);
    }

    final original = _original;
    final PlaceRuleMappingResult result;

    if (original == null) {
      final id = _obtainNewId();
      if (id == null) return _reject(_notSavedMessage);

      result = createPlaceRuleFromLocation(
        locationController: _location,
        selectedFix: fix!,
        id: id,
        placeLabel: input.placeLabel,
        radiusMeters: input.radiusMeters,
        categoryId: input.categoryId,
        isEnabled: input.isEnabled,
      );
    } else {
      final saved = _rules.rules
          .where((rule) => rule.id == original.id)
          .firstOrNull;
      if (saved == null) {
        return _reject(_missingRuleMessage, endsSession: true);
      }
      if (!_hasSameValues(saved, original)) {
        return _reject(
          'Η τοποθεσία άλλαξε αφότου άνοιξες τη φόρμα. '
          'Επίστρεψε στη λίστα και άνοιξέ την ξανά.',
          endsSession: true,
        );
      }
      result = _editRule(original, input, fix);
    }

    return switch (result) {
      PlaceRuleMappingSuccess(:final rule) => rule,
      PlaceRuleMappingFailure(:final message) => _reject(message),
    };
  }

  /// Applies the new details first, so that the new radius is validated.
  PlaceRuleMappingResult _editRule(
    PlaceRule original,
    PlaceRuleFormInput input,
    LocationFix? fix,
  ) {
    final PlaceRule edited;
    try {
      edited = original.copyWith(
        placeLabel: input.placeLabel,
        radiusMeters: input.radiusMeters,
        categoryId: () => input.categoryId,
        isEnabled: input.isEnabled,
      );
    } on ArgumentError {
      return const PlaceRuleMappingFailure(
        PlaceRuleMappingFailureReason.invalidRule,
      );
    }
    return fix == null
        ? PlaceRuleMappingSuccess(edited)
        : relocatePlaceRule(
            locationController: _location,
            selectedFix: fix,
            existingRule: edited,
          );
  }

  String? _obtainNewId() {
    if (_newId != null) return _newId;
    try {
      final id = _createId();
      return id.trim().isEmpty ? null : _newId = id;
    } catch (_) {
      return null;
    }
  }

  /// Explains why nothing was confirmed as saved. Always returns null.
  Null _reject(
    String message, {
    bool endsSession = false,
    PlaceRuleMutationResult? result,
  }) {
    setState(() {
      _error = message;
      _isFinished = endsSession;
      _mutationResult = endsSession ? result : null;
    });
    _updateFreshnessTimer();
    _notifySessionStateIfChanged();
  }

  void _finishSaved(String message, PlaceRuleMutationResult result) {
    setState(() {
      _savedMessage = message;
      _isFinished = true;
      _mutationResult = result;
    });
    _notifySessionStateIfChanged();
    if (!mounted) return;
    widget.onSaved(result);
  }

  @override
  Widget build(BuildContext context) {
    assert(
      identical(widget.rulesController, _rules) &&
          widget.initialRule?.id == _original?.id,
      'Give PlaceRuleEditor a new key to start another session.',
    );
    final usableFix = _location.usableFix;
    final savedMessage = _savedMessage;

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PlaceRuleForm(
          initialRule: _original,
          locationSelection: LocationSelectionWidget(
            state: _location.state,
            statusText: _location.statusText,
            fix: _location.fix,
            selectedFix: _selectedFix,
            errorMessage: _location.errorMessage,
            qualityMessages: _location.qualityMessages,
            canRequestLocation: _location.canRequestLocation,
            canUseFix: usableFix != null,
            onRequestPressed: _isLocked ? null : _requestLocation,
            onSelectPressed: _isLocked ? null : _select,
            onClearSelectionPressed: _isLocked ? null : _clearSelection,
          ),
          usableSelectedFix: identical(_selectedFix, usableFix)
              ? _selectedFix
              : null,
          isRelocating: _isRelocating,
          onRelocationChanged: _isLocked || _location.isLoading
              ? null
              : _changeRelocation,
          canSubmit: !_isFinished && _rules.canMutate,
          isSubmitting: _isSubmitting,
          isReadOnly: _isFinished,
          submissionError: _error,
          onDirtyChanged: _onMetadataDirtyChanged,
          onSubmit: _submit,
        ),
        if (savedMessage != null) ...[
          const SizedBox(height: 16),
          _SavedMessage(savedMessage),
        ],
      ],
    );
  }
}

const _notSavedMessage =
    'Δεν αποθηκεύτηκε καμία αλλαγή, γιατί η αποθήκευση δεν είναι διαθέσιμη '
    'αυτή τη στιγμή. Δοκίμασε ξανά.';

const _missingRuleMessage =
    'Η τοποθεσία δεν υπάρχει πλέον. '
    'Επίστρεψε στη λίστα και ανανέωσέ την.';

const _changedSelection = PlaceRuleMappingFailure(
  PlaceRuleMappingFailureReason.selectionChanged,
);

bool _hasSameValues(PlaceRule a, PlaceRule b) =>
    a.placeLabel == b.placeLabel &&
    a.latitude == b.latitude &&
    a.longitude == b.longitude &&
    a.radiusMeters == b.radiusMeters &&
    a.categoryId == b.categoryId &&
    a.isEnabled == b.isEnabled;

/// Returns a random UUID (version 4), which reveals nothing about the place.
String _createUuid() {
  final random = Random.secure();
  final bytes = List.generate(16, (_) => random.nextInt(256));
  bytes[6] = bytes[6] & 0x0f | 0x40;
  bytes[8] = bytes[8] & 0x3f | 0x80;
  final hex = [for (final byte in bytes) byte.toRadixString(16).padLeft(2, '0')]
      .join();
  return [
    hex.substring(0, 8),
    hex.substring(8, 12),
    hex.substring(12, 16),
    hex.substring(16, 20),
    hex.substring(20),
  ].join('-');
}

class _SavedMessage extends StatelessWidget {
  const _SavedMessage(this.message);

  final String message;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: OvoloColors.surface,
        border: Border.all(color: OvoloColors.border),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Text(message, style: OvoloTypography.body),
    ),
  );
}
