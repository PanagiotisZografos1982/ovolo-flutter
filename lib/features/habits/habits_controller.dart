import 'package:flutter/foundation.dart';

import '../../core/app/app_dependencies.dart';
import 'data/habits_data_exception.dart';
import 'data/habits_expense_source.dart';
import 'data/habits_snapshot_loader.dart';
import 'domain/behavioral_insight.dart';
import 'domain/habits_period.dart';
import 'domain/habits_policy.dart';
import 'domain/habits_snapshot.dart';

/// Signature for an injectable asynchronous snapshot loader consumed by
/// [HabitsController].
typedef HabitsSnapshotLoadCallback =
    Future<HabitsSnapshot> Function(HabitsPeriod period);

/// Signature for an injectable local calendar clock used to resolve periods
/// deterministically (defaults to `DateTime.now`).
typedef HabitsReferenceDateClock = DateTime Function();

/// Lifecycle state of [HabitsController].
enum HabitsControllerStatus {
  /// Initial state before the first explicit load.
  idle,

  /// An asynchronous snapshot load is currently in progress.
  loading,

  /// A non-empty [HabitsSnapshot] matching the selected period is loaded.
  ///
  /// Remains `ready` even when `snapshot.insightAvailability` is
  /// `insufficientData` or `noNotablePatterns`, because factual metrics are
  /// available and displayed.
  ready,

  /// The load succeeded with zero recorded expenses in the selected period.
  empty,

  /// The latest requested load failed with a sanitized [HabitsControllerFailureKind].
  error,
}

/// Sanitized controller failure categories mapped to user-facing Greek messages.
enum HabitsControllerFailureKind {
  /// Underlying storage/repository read failure.
  readFailed,

  /// Persisted expense storage contains malformed or unsupported records.
  invalidPersistedData,

  /// Deterministic calculation failed (e.g. duplicate ID or int64 overflow).
  calculationFailed,

  /// Selected period could not be resolved for the captured reference date
  /// (e.g. year-1 rolling period or unsupported year).
  unsupportedPeriod,

  /// Unexpected failure or mismatched snapshot returned by an injected loader.
  unexpected,
}

/// Immutable UI-facing state snapshot published by [HabitsController].
///
/// Guarantees:
/// - [snapshot] is non-null iff [status] is `ready` or `empty`, and always
///   matches [selectedPeriodKind] and [resolvedPeriod].
/// - During `loading` (both on period switch and explicit refresh), previous
///   metrics are cleared (`snapshot == null`) so stale or wrong-period data is
///   never shown under an updated period label.
/// - [failureKind] is non-null iff [status] is `error`.
final class HabitsViewState {
  /// Creates a validated immutable controller view state.
  HabitsViewState({
    required this.status,
    required this.selectedPeriodKind,
    required this.resolvedPeriod,
    required this.snapshot,
    required this.failureKind,
    required this.statusMessage,
  }) {
    if (statusMessage.trim().isEmpty) {
      throw ArgumentError.value(
        statusMessage,
        'statusMessage',
        'Must not be blank',
      );
    }
    switch (status) {
      case HabitsControllerStatus.idle:
        if (snapshot != null || failureKind != null) {
          throw ArgumentError('idle state cannot hold a snapshot or failure');
        }
      case HabitsControllerStatus.loading:
        if (snapshot != null || failureKind != null) {
          throw ArgumentError('loading state clears snapshot and failure');
        }
      case HabitsControllerStatus.ready:
        if (snapshot == null ||
            snapshot!.isEmpty ||
            resolvedPeriod == null ||
            snapshot!.period != resolvedPeriod ||
            resolvedPeriod!.kind != selectedPeriodKind ||
            failureKind != null) {
          throw ArgumentError(
            'ready state requires a non-empty snapshot matching selectedPeriodKind and resolvedPeriod',
          );
        }
      case HabitsControllerStatus.empty:
        if (snapshot == null ||
            !snapshot!.isEmpty ||
            resolvedPeriod == null ||
            snapshot!.period != resolvedPeriod ||
            resolvedPeriod!.kind != selectedPeriodKind ||
            failureKind != null) {
          throw ArgumentError(
            'empty state requires an empty snapshot matching selectedPeriodKind and resolvedPeriod',
          );
        }
      case HabitsControllerStatus.error:
        if (snapshot != null || failureKind == null) {
          throw ArgumentError(
            'error state requires failureKind and must not hold a snapshot',
          );
        }
    }
  }

  /// Current lifecycle state.
  final HabitsControllerStatus status;

  /// Currently selected period kind.
  final HabitsPeriodKind selectedPeriodKind;

  /// Resolved calendar boundaries for the current/latest request, if resolved.
  final HabitsPeriod? resolvedPeriod;

  /// Immutable snapshot matching [selectedPeriodKind], non-null iff `ready`/`empty`.
  final HabitsSnapshot? snapshot;

  /// Sanitized failure kind, non-null iff `error`.
  final HabitsControllerFailureKind? failureKind;

  /// User-facing sanitized Greek status or error message.
  final String statusMessage;

  /// Whether a load is currently active.
  bool get isLoading => status == HabitsControllerStatus.loading;

  /// Whether the latest request ended in an error state.
  bool get hasError => status == HabitsControllerStatus.error;

  /// Whether a valid snapshot (`ready` or `empty`) is present.
  bool get hasSnapshot => snapshot != null;

  /// User-facing Greek error message when `hasError`, otherwise `null`.
  String? get errorMessage => hasError ? statusMessage : null;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is HabitsViewState &&
          other.status == status &&
          other.selectedPeriodKind == selectedPeriodKind &&
          other.resolvedPeriod == resolvedPeriod &&
          other.snapshot == snapshot &&
          other.failureKind == failureKind &&
          other.statusMessage == statusMessage;

  @override
  int get hashCode => Object.hash(
    status,
    selectedPeriodKind,
    resolvedPeriod,
    snapshot,
    failureKind,
    statusMessage,
  );
}

/// Application-facing [ChangeNotifier] controller for A8 Habits & Behavioral
/// Insights.
///
/// Key guarantees:
/// - **No hidden construction side effects:** starts in `idle` with default
///   [HabitsPeriodKind.currentMonth] and zero database reads until [load] or
///   [selectPeriod] is invoked explicitly.
/// - **Single-flight latest-user-intent concurrency:** at most one repository-
///   backed load runs at a time. Rapid period switches invalidate the obsolete
///   request's publication authority, coalesce pending selections to the single
///   latest requested period, discard stale successes and stale failures, and
///   load only the newest period once the in-flight Future settles.
/// - **Reference-date determinism:** captures the injected clock once per load
///   request and re-resolves the period on every subsequent refresh.
/// - **No ownership of shared persistence:** never owns or closes
///   [AppDependencies], [OvoloDatabase], or repositories. The future
///   `HabitsPage` wrapper owns this controller's lifecycle and must call
///   [dispose] when removed from the tree.
/// - **Known Dart Future limitation:** underlying repository/SQLite Futures
///   cannot be cancelled mid-flight; if an injected loader never completes, the
///   single-flight guard stays engaged rather than spawning overlapping reads.
final class HabitsController extends ChangeNotifier {
  static const String _idleMessage =
      'Επίλεξε περίοδο για προβολή των συνηθειών δαπανών.';
  static const String _loadingMessage = 'Φόρτωση συνηθειών δαπανών…';
  static const String _emptyMessage =
      'Δεν υπάρχουν καταγεγραμμένες δαπάνες για αυτή την περίοδο.';
  static const String _readyMessage = 'Οι συνήθειες δαπανών ενημερώθηκαν.';
  static const String _readyInsufficientInsightsMessage =
      'Υπάρχουν καταγεγραμμένες δαπάνες, αλλά χρειάζονται περισσότερα δεδομένα για παρατηρήσεις.';

  /// Creates a controller backed by an injectable [loadSnapshot] callback.
  HabitsController({
    required this._loadSnapshot,
    HabitsReferenceDateClock? now,
    HabitsPeriodKind initialPeriodKind = HabitsPeriodKind.currentMonth,
  }) : _now = now ?? DateTime.now,
       _desiredPeriodKind = initialPeriodKind,
       _state = HabitsViewState(
         status: HabitsControllerStatus.idle,
         selectedPeriodKind: initialPeriodKind,
         resolvedPeriod: null,
         snapshot: null,
         failureKind: null,
         statusMessage: _idleMessage,
       );

  /// Creates a controller wired to a stateless [HabitsSnapshotLoader].
  HabitsController.fromLoader(
    HabitsSnapshotLoader loader, {
    HabitsReferenceDateClock? now,
    HabitsPeriodKind initialPeriodKind = HabitsPeriodKind.currentMonth,
    HabitsPolicy? policyOverride,
  }) : this(
         loadSnapshot: (period) =>
             loader.loadSnapshot(period: period, policyOverride: policyOverride),
         now: now,
         initialPeriodKind: initialPeriodKind,
       );

  /// Creates a controller wired to caller-owned [AppDependencies] without
  /// taking ownership of the underlying database.
  factory HabitsController.fromDependencies(
    AppDependencies dependencies, {
    HabitsReferenceDateClock? now,
    HabitsPeriodKind initialPeriodKind = HabitsPeriodKind.currentMonth,
    HabitsPolicy? policy,
  }) => HabitsController.fromLoader(
    HabitsSnapshotLoader(
      expenseSource: RepositoryHabitsExpenseSource.fromDependencies(
        dependencies,
      ),
      policy: policy,
    ),
    now: now,
    initialPeriodKind: initialPeriodKind,
  );

  final HabitsSnapshotLoadCallback _loadSnapshot;
  final HabitsReferenceDateClock _now;

  HabitsViewState _state;
  HabitsPeriodKind _desiredPeriodKind;
  HabitsPeriodKind? _pendingPeriodKind;
  int _intentGeneration = 0;
  bool _inFlight = false;
  Future<void>? _activeDrain;
  bool _disposed = false;

  /// Current immutable UI state snapshot.
  HabitsViewState get state => _state;

  /// Current controller lifecycle status.
  HabitsControllerStatus get status => _state.status;

  /// Currently selected period kind.
  HabitsPeriodKind get selectedPeriodKind => _state.selectedPeriodKind;

  /// Resolved calendar boundaries for the current/latest request, if available.
  HabitsPeriod? get resolvedPeriod => _state.resolvedPeriod;

  /// Loaded snapshot when `status` is `ready` or `empty`, otherwise `null`.
  HabitsSnapshot? get snapshot => _state.snapshot;

  /// Sanitized failure kind when `status` is `error`, otherwise `null`.
  HabitsControllerFailureKind? get failureKind => _state.failureKind;

  /// Current sanitized Greek status or error message.
  String get statusMessage => _state.statusMessage;

  /// Current sanitized Greek error message when in `error`, otherwise `null`.
  String? get errorMessage => _state.errorMessage;

  /// Whether a load is currently active.
  bool get isLoading => _state.isLoading;

  /// Whether [dispose] has been called on this controller.
  bool get isDisposed => _disposed;

  /// Whether an initial [load] call is currently permitted.
  bool get canLoad => !_disposed && !_inFlight;

  /// Whether an explicit [refresh] call is currently permitted.
  bool get canRefresh => !_disposed && !_inFlight;

  /// Whether an explicit [retry] call is currently permitted.
  bool get canRetry => !_disposed && !_inFlight && _state.hasError;

  /// Whether [selectPeriod] can be invoked (always allowed until disposed so
  /// latest-user-intent period switching works during active reads).
  bool get canSelectPeriod => !_disposed;

  /// Performs an explicit load for the currently selected period.
  ///
  /// Guarded: no-op when disposed or when a load is already in progress.
  Future<void> load() {
    if (!canLoad) return Future<void>.value();
    _intentGeneration++;
    return _startDrainLoop(_desiredPeriodKind, _intentGeneration);
  }

  /// Re-resolves the selected period from the clock and loads a fresh snapshot.
  ///
  /// Guarded: no-op when disposed or when a load is already in progress.
  Future<void> refresh() {
    if (!canRefresh) return Future<void>.value();
    _intentGeneration++;
    return _startDrainLoop(_desiredPeriodKind, _intentGeneration);
  }

  /// Retries loading the selected period after a failure.
  ///
  /// Guarded: no-op unless currently in `error` state and idle of in-flight work.
  Future<void> retry() {
    if (!canRetry) return Future<void>.value();
    _intentGeneration++;
    return _startDrainLoop(_desiredPeriodKind, _intentGeneration);
  }

  /// Selects [periodKind] using latest-user-intent semantics.
  ///
  /// - No-op when disposed.
  /// - When idle of in-flight work and selecting the already-loaded (`ready` or
  ///   `empty`) period, returns immediately without reloading.
  /// - When a load is already active for a different period (or after switching
  ///   away and back), records [periodKind] as the single coalesced pending
  ///   selection, invalidates the obsolete request's publication authority,
  ///   clears outdated visible metrics into `loading`, and executes [periodKind]
  ///   immediately after the active Future settles.
  Future<void> selectPeriod(HabitsPeriodKind periodKind) {
    if (_disposed) return Future<void>.value();

    if (!_inFlight) {
      final alreadyLoadedSamePeriod =
          periodKind == _desiredPeriodKind &&
          (_state.status == HabitsControllerStatus.ready ||
              _state.status == HabitsControllerStatus.empty);
      if (alreadyLoadedSamePeriod) {
        return Future<void>.value();
      }
      _desiredPeriodKind = periodKind;
      _intentGeneration++;
      return _startDrainLoop(periodKind, _intentGeneration);
    }

    // While in-flight: selecting the exact same latest desired period is a no-op.
    if (periodKind == _desiredPeriodKind) {
      return _activeDrain ?? Future<void>.value();
    }

    // Latest user intent supersedes the active load and coalesces any pending
    // selection to this single newest period.
    _desiredPeriodKind = periodKind;
    _intentGeneration++;
    _pendingPeriodKind = periodKind;
    _publish(
      HabitsViewState(
        status: HabitsControllerStatus.loading,
        selectedPeriodKind: periodKind,
        resolvedPeriod: null,
        snapshot: null,
        failureKind: null,
        statusMessage: _loadingMessage,
      ),
    );
    return _activeDrain ?? Future<void>.value();
  }

  Future<void> _startDrainLoop(HabitsPeriodKind initialKind, int initialGen) {
    _inFlight = true;
    final future = _runDrainLoop(initialKind, initialGen);
    _activeDrain = future;
    return future;
  }

  Future<void> _runDrainLoop(
    HabitsPeriodKind firstKind,
    int firstGeneration,
  ) async {
    var currentKind = firstKind;
    var currentGen = firstGeneration;
    HabitsViewState? terminalState;
    try {
      while (!_disposed) {
        terminalState = await _executeSingleLoad(currentKind, currentGen);
        if (_disposed) {
          terminalState = null;
          break;
        }

        final nextKind = _pendingPeriodKind;
        if (nextKind == null) break;
        _pendingPeriodKind = null;
        terminalState = null;
        currentKind = nextKind;
        currentGen = _intentGeneration;
      }
    } finally {
      _inFlight = false;
      _activeDrain = null;
    }

    // Publish terminal state after _inFlight is cleared so listeners and UI
    // immediately observe accurate canRefresh / canRetry guards.
    if (!_disposed && terminalState != null) {
      _publish(terminalState);
    }
  }

  Future<HabitsViewState?> _executeSingleLoad(
    HabitsPeriodKind periodKind,
    int requestGeneration,
  ) async {
    final DateTime referenceDate;
    try {
      referenceDate = _now();
    } catch (_) {
      if (_disposed || requestGeneration != _intentGeneration) return null;
      return _buildErrorState(
        periodKind: periodKind,
        resolvedPeriod: null,
        failureKind: HabitsControllerFailureKind.unexpected,
      );
    }

    final resolvedPeriod = HabitsPeriod.tryResolve(
      kind: periodKind,
      referenceDate: referenceDate,
    );
    if (resolvedPeriod == null) {
      if (_disposed || requestGeneration != _intentGeneration) return null;
      return _buildErrorState(
        periodKind: periodKind,
        resolvedPeriod: null,
        failureKind: HabitsControllerFailureKind.unsupportedPeriod,
      );
    }

    if (_disposed || requestGeneration != _intentGeneration) return null;
    _publish(
      HabitsViewState(
        status: HabitsControllerStatus.loading,
        selectedPeriodKind: periodKind,
        resolvedPeriod: resolvedPeriod,
        snapshot: null,
        failureKind: null,
        statusMessage: _loadingMessage,
      ),
    );

    // Re-check after synchronous listener notifications in case a listener
    // switched periods or disposed the controller during the loading frame.
    if (_disposed || requestGeneration != _intentGeneration) return null;

    try {
      final loaded = await _loadSnapshot(resolvedPeriod);
      if (_disposed || requestGeneration != _intentGeneration) return null;

      if (loaded.period != resolvedPeriod) {
        return _buildErrorState(
          periodKind: periodKind,
          resolvedPeriod: resolvedPeriod,
          failureKind: HabitsControllerFailureKind.unexpected,
        );
      }

      if (loaded.isEmpty) {
        return HabitsViewState(
          status: HabitsControllerStatus.empty,
          selectedPeriodKind: periodKind,
          resolvedPeriod: resolvedPeriod,
          snapshot: loaded,
          failureKind: null,
          statusMessage: _emptyMessage,
        );
      }

      final readyMessage =
          loaded.insightAvailability ==
              HabitsInsightAvailability.insufficientData
          ? _readyInsufficientInsightsMessage
          : _readyMessage;
      return HabitsViewState(
        status: HabitsControllerStatus.ready,
        selectedPeriodKind: periodKind,
        resolvedPeriod: resolvedPeriod,
        snapshot: loaded,
        failureKind: null,
        statusMessage: readyMessage,
      );
    } on HabitsDataException catch (error) {
      if (_disposed || requestGeneration != _intentGeneration) return null;
      return _buildErrorState(
        periodKind: periodKind,
        resolvedPeriod: resolvedPeriod,
        failureKind: _mapDataFailure(error.kind),
      );
    } catch (_) {
      if (_disposed || requestGeneration != _intentGeneration) return null;
      return _buildErrorState(
        periodKind: periodKind,
        resolvedPeriod: resolvedPeriod,
        failureKind: HabitsControllerFailureKind.unexpected,
      );
    }
  }

  HabitsViewState _buildErrorState({
    required HabitsPeriodKind periodKind,
    required HabitsPeriod? resolvedPeriod,
    required HabitsControllerFailureKind failureKind,
  }) => HabitsViewState(
    status: HabitsControllerStatus.error,
    selectedPeriodKind: periodKind,
    resolvedPeriod: resolvedPeriod,
    snapshot: null,
    failureKind: failureKind,
    statusMessage: greekMessageForFailure(failureKind),
  );

  void _publish(HabitsViewState next) {
    if (_disposed || _state == next) return;
    _state = next;
    notifyListeners();
  }

  static HabitsControllerFailureKind _mapDataFailure(
    HabitsDataFailureKind kind,
  ) => switch (kind) {
    HabitsDataFailureKind.readFailed => HabitsControllerFailureKind.readFailed,
    HabitsDataFailureKind.invalidPersistedData =>
      HabitsControllerFailureKind.invalidPersistedData,
    HabitsDataFailureKind.calculationFailed =>
      HabitsControllerFailureKind.calculationFailed,
  };

  /// Returns the neutral, sanitized Greek message for [failureKind].
  static String greekMessageForFailure(HabitsControllerFailureKind failureKind) =>
      switch (failureKind) {
        HabitsControllerFailureKind.readFailed =>
          'Δεν ήταν δυνατή η φόρτωση των καταγεγραμμένων δαπανών. Δοκίμασε ξανά.',
        HabitsControllerFailureKind.invalidPersistedData =>
          'Ορισμένα αποθηκευμένα δεδομένα δεν μπορούν να αναλυθούν αυτή τη στιγμή.',
        HabitsControllerFailureKind.calculationFailed =>
          'Δεν ήταν δυνατός ο υπολογισμός των συνηθειών για αυτή την περίοδο.',
        HabitsControllerFailureKind.unsupportedPeriod =>
          'Η επιλεγμένη περίοδος δεν είναι διαθέσιμη για την τρέχουσα ημερομηνία.',
        HabitsControllerFailureKind.unexpected =>
          'Προέκυψε απρόσμενο σφάλμα κατά τη φόρτωση των συνηθειών. Δοκίμασε ξανά.',
      };

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _pendingPeriodKind = null;
    _intentGeneration++;
    super.dispose();
  }
}
