import 'package:flutter/foundation.dart';

import '../../core/database/place_rule_repository.dart';
import '../../core/models/place_rule.dart';

enum PlaceRulesState { idle, loading, mutating, success, failure }

/// The outcome of one requested change to the saved rules.
enum PlaceRuleMutationResult {
  /// The change was saved and the list was refreshed.
  applied,

  /// The change was saved, but the list was not refreshed.
  appliedNotRefreshed,

  /// A loaded rule already has this ID. Nothing was written.
  duplicateId,

  /// The rule is not in the loaded list or no longer exists in storage.
  notFound,

  /// The rule already has the requested state. Nothing was written.
  unchanged,

  /// The controller cannot write now. Nothing was written.
  notReady,

  /// The write threw an error. Whether it was saved is unknown.
  writeFailed,
}

enum _Failure { load, refresh, write, missingRule }

/// Exposes the saved place rules and applies explicit changes to them.
///
/// Nothing is loaded during construction; call [load] explicitly.
/// The caller owns the repository and its database connection.
///
/// Only one load or change runs at a time in this controller. This does not
/// lock the database or prevent changes made elsewhere.
final class PlaceRulesController extends ChangeNotifier {
  /// Supply all three write callbacks, or none for a read-only controller.
  PlaceRulesController({
    required this._loadRules,
    this._insertRule,
    this._updateRule,
    this._deleteRule,
  });

  /// Reads all rules, including disabled ones, and writes to [repository].
  PlaceRulesController.fromRepository(PlaceRuleRepository repository)
    : this(
        loadRules: repository.getAll,
        insertRule: repository.insert,
        updateRule: repository.update,
        deleteRule: repository.deleteById,
      );

  final Future<List<PlaceRule>> Function() _loadRules;
  final Future<void> Function(PlaceRule rule)? _insertRule;
  final Future<bool> Function(PlaceRule rule)? _updateRule;
  final Future<bool> Function(String id)? _deleteRule;

  PlaceRulesState _state = PlaceRulesState.idle;
  _Failure? _failure;
  List<PlaceRule> _rules = const [];
  bool _disposed = false;

  PlaceRulesState get state => _state;

  /// The last successfully loaded rules, in the order they were returned.
  ///
  /// The list is unmodifiable. It is current only while [state] is
  /// [PlaceRulesState.success]; during an operation or after a failed one
  /// it still holds the previous result.
  List<PlaceRule> get rules => _rules;

  bool get isLoading => _state == PlaceRulesState.loading;

  bool get isMutating => _state == PlaceRulesState.mutating;

  bool get isBusy => isLoading || isMutating;

  bool get canLoad => !_disposed && !isBusy;

  /// Changes require write callbacks and a current list.
  ///
  /// After any failure, a successful [load] is needed first.
  bool get canMutate =>
      !_disposed &&
      _state == PlaceRulesState.success &&
      _insertRule != null &&
      _updateRule != null &&
      _deleteRule != null;

  String get statusText => switch (_state) {
    PlaceRulesState.idle => 'Οι τοποθεσίες δεν έχουν φορτωθεί ακόμη.',
    PlaceRulesState.loading => 'Γίνεται φόρτωση των τοποθεσιών…',
    PlaceRulesState.mutating => 'Γίνεται ενημέρωση των τοποθεσιών…',
    PlaceRulesState.success when _rules.isEmpty =>
      'Δεν υπάρχουν αποθηκευμένες τοποθεσίες.',
    PlaceRulesState.success => 'Οι τοποθεσίες φορτώθηκαν.',
    PlaceRulesState.failure => switch (_failure) {
      _Failure.refresh => 'Η λίστα των τοποθεσιών δεν ανανεώθηκε.',
      _Failure.write => 'Η αλλαγή δεν επιβεβαιώθηκε.',
      _Failure.missingRule => 'Η τοποθεσία δεν βρέθηκε.',
      _Failure.load || null => 'Δεν ήταν δυνατή η φόρτωση των τοποθεσιών.',
    },
  };

  String? get errorMessage => switch (_failure) {
    null => null,
    _Failure.load => 'Παρουσιάστηκε πρόβλημα. Δοκίμασε ξανά.',
    _Failure.refresh =>
      'Η αλλαγή αποθηκεύτηκε, αλλά η λίστα δεν ανανεώθηκε. '
          'Δοκίμασε ανανέωση.',
    _Failure.write =>
      'Δεν ήταν δυνατό να επιβεβαιωθεί αν η αλλαγή αποθηκεύτηκε. '
          'Ανανέωσε τη λίστα για να ελέγξεις.',
    _Failure.missingRule => 'Η τοποθεσία δεν υπάρχει πλέον. Ανανέωσε τη λίστα.',
  };

  /// Loads all saved rules. Call again to refresh or to retry a failure.
  ///
  /// Ignored while another operation is pending and after disposal.
  Future<void> load() async {
    if (!canLoad) return;

    _begin(PlaceRulesState.loading);
    await _refresh(onFailure: _Failure.load);
  }

  /// Saves a new [rule]. Never overwrites an existing one.
  Future<PlaceRuleMutationResult> createRule(PlaceRule rule) async {
    if (!canMutate) return PlaceRuleMutationResult.notReady;
    if (_find(rule.id) != null) return PlaceRuleMutationResult.duplicateId;

    return _mutate(() async {
      await _insertRule!(rule);
      return true;
    });
  }

  /// Replaces the saved rule that has the same ID as [rule].
  Future<PlaceRuleMutationResult> updateRule(PlaceRule rule) async {
    if (!canMutate) return PlaceRuleMutationResult.notReady;
    if (_find(rule.id) == null) return PlaceRuleMutationResult.notFound;

    return _mutate(() => _updateRule!(rule));
  }

  /// Changes only the saved enablement of a rule.
  ///
  /// Does not request location access or start any location monitoring.
  Future<PlaceRuleMutationResult> setRuleEnabled(
    String id,
    bool isEnabled,
  ) async {
    if (!canMutate) return PlaceRuleMutationResult.notReady;

    final rule = _find(id);

    if (rule == null) return PlaceRuleMutationResult.notFound;
    if (rule.isEnabled == isEnabled) return PlaceRuleMutationResult.unchanged;

    return _mutate(() => _updateRule!(rule.copyWith(isEnabled: isEnabled)));
  }

  /// Deletes a saved rule. The caller must have confirmed this with the user.
  Future<PlaceRuleMutationResult> deleteRule(String id) async {
    if (!canMutate) return PlaceRuleMutationResult.notReady;
    if (_find(id) == null) return PlaceRuleMutationResult.notFound;

    return _mutate(() => _deleteRule!(id));
  }

  PlaceRule? _find(String id) {
    for (final rule in _rules) {
      if (rule.id == id) return rule;
    }
    return null;
  }

  /// Runs [write] once, then refreshes the list while still mutating.
  ///
  /// [write] returns false when the target row no longer exists.
  Future<PlaceRuleMutationResult> _mutate(Future<bool> Function() write) async {
    _begin(PlaceRulesState.mutating);

    final bool rowExisted;

    try {
      rowExisted = await write();
    } catch (_) {
      // Details are dropped because they may contain saved coordinates.
      _finish(_Failure.write);
      return PlaceRuleMutationResult.writeFailed;
    }

    if (!rowExisted) {
      _finish(_Failure.missingRule);
      return PlaceRuleMutationResult.notFound;
    }

    // Disposal does not undo the write, but no refresh should follow it.
    if (_disposed) return PlaceRuleMutationResult.appliedNotRefreshed;

    return await _refresh(onFailure: _Failure.refresh)
        ? PlaceRuleMutationResult.applied
        : PlaceRuleMutationResult.appliedNotRefreshed;
  }

  /// Completes the current operation by reading the list again.
  ///
  /// Returns whether a new list was stored.
  Future<bool> _refresh({required _Failure onFailure}) async {
    final List<PlaceRule> loaded;

    try {
      // Copied so that later changes to the source list have no effect here.
      loaded = List<PlaceRule>.unmodifiable(await _loadRules());
    } catch (_) {
      // Details are dropped because they may contain saved coordinates.
      _finish(onFailure);
      return false;
    }

    // The page may have been closed while loading.
    if (_disposed) return false;

    _rules = loaded;
    _finish(null);
    return true;
  }

  void _begin(PlaceRulesState operation) {
    _state = operation;
    _failure = null;
    notifyListeners();
  }

  void _finish(_Failure? failure) {
    if (_disposed) return;

    _state = failure == null
        ? PlaceRulesState.success
        : PlaceRulesState.failure;
    _failure = failure;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _rules = const [];
    _state = PlaceRulesState.idle;
    _failure = null;

    super.dispose();
  }
}
