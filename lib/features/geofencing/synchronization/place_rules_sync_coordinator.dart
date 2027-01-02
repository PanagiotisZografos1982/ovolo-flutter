import 'dart:async';

import '../../../core/database/place_rule_repository.dart';
import '../../../core/models/place_rule.dart';
import '../domain/geofence_region.dart';
import '../domain/geofence_region_changes.dart';
import 'place_rule_region_mapper.dart';

/// Lifecycle and authority status of [PlaceRulesSyncCoordinator].
enum PlaceRulesSyncState { idle, busy, ready, unavailable, closed }

/// Immutable verified snapshot of authoritative place rules, enabled geofence
/// regions, and per-region continuity generations.
///
/// [revision] is an in-memory publication token, not a database version,
/// timestamp, or persistent identifier. Each value in [regionGenerations]
/// identifies one continuous verified activation of that rule's geometry within
/// the coordinator's lifetime and does not represent a physical visit.
final class PlaceRulesSnapshot {
  const PlaceRulesSnapshot._({
    required this.revision,
    required this.rules,
    required this.regions,
    required this.regionGenerations,
  });

  /// Monotonic in-memory publication revision for this snapshot.
  final int revision;

  /// Complete immutable list of authoritative place rules, including disabled
  /// records.
  final List<PlaceRule> rules;

  /// Immutable sorted list of enabled [GeofenceRegion] geometries derived via
  /// [mapEnabledPlaceRules].
  final List<GeofenceRegion> regions;

  /// Immutable map of continuity generations keyed strictly by active region
  /// IDs in deterministic rule-ID order.
  final Map<String, int> regionGenerations;
}

/// Application-owned coordinator that serializes authoritative place-rule
/// reads and writes, enforces a synchronous snapshot-validity gate, tracks
/// per-region continuity generations, and fails closed when verification fails.
///
/// Serialization and continuity tracking apply only to operations routed
/// through this coordinator instance; direct external repository writers are
/// outside its guarantees. Does not own the database or close the repository.
///
/// Accepted asynchronous callbacks are awaited to completion rather than
/// forcibly cancelled; a repository callback that never completes will delay
/// subsequent queued work and [close].
final class PlaceRulesSyncCoordinator {
  PlaceRulesSyncCoordinator({
    required this._loadRules,
    required this._insertRule,
    required this._updateRule,
    required this._deleteRule,
  });

  /// Creates a coordinator backed by [repository], using [PlaceRuleRepository.getAll]
  /// for authoritative readbacks. Does not open or close the database.
  PlaceRulesSyncCoordinator.fromRepository(PlaceRuleRepository repository)
    : this(
        loadRules: repository.getAll,
        insertRule: repository.insert,
        updateRule: repository.update,
        deleteRule: repository.deleteById,
      );

  final Future<List<PlaceRule>> Function() _loadRules;
  final Future<void> Function(PlaceRule rule) _insertRule;
  final Future<bool> Function(PlaceRule rule) _updateRule;
  final Future<bool> Function(String id) _deleteRule;

  Future<void> _queueTail = Future<void>.value();
  Future<void>? _closeFuture;

  int _pendingOperations = 0;
  int _revision = 0;
  int _nextGeneration = 1;
  bool _hasAttemptedOperation = false;
  bool _authorityValid = false;
  bool _continuityUncertain = true;
  bool _isClosingOrClosed = false;

  PlaceRulesSnapshot? _publishedSnapshot;
  List<PlaceRule> _lastVerifiedRules = const <PlaceRule>[];
  List<GeofenceRegion> _lastVerifiedRegions = const <GeofenceRegion>[];
  Map<String, int> _activeGenerations = const <String, int>{};

  /// Current synchronization and gate state.
  PlaceRulesSyncState get state {
    if (_isClosingOrClosed) {
      return PlaceRulesSyncState.closed;
    }
    if (_pendingOperations > 0) {
      return PlaceRulesSyncState.busy;
    }
    if (!_hasAttemptedOperation) {
      return PlaceRulesSyncState.idle;
    }
    if (_authorityValid && _publishedSnapshot != null) {
      return PlaceRulesSyncState.ready;
    }
    return PlaceRulesSyncState.unavailable;
  }

  /// Current verified snapshot when [state] is [PlaceRulesSyncState.ready], or
  /// `null` while idle, busy, unavailable, closing, or closed.
  PlaceRulesSnapshot? get snapshot => _publishedSnapshot;

  /// Synchronously verifies that this coordinator is ready and that [candidate]
  /// is the exact currently published snapshot instance from this coordinator.
  bool isCurrent(PlaceRulesSnapshot candidate) =>
      !_isClosingOrClosed &&
      _pendingOperations == 0 &&
      _authorityValid &&
      identical(_publishedSnapshot, candidate);

  /// Queues an authoritative full-list readback and verification.
  ///
  /// Synchronously closes the snapshot gate on invocation. Returns the
  /// verified immutable rule list, or propagates any load or mapping error.
  Future<List<PlaceRule>> refresh() => _enqueue(_verifyAuthoritativeState);

  /// Queues an insert followed by an authoritative readback.
  ///
  /// Preserves the underlying insert outcome: completes normally even if the
  /// subsequent readback fails, or rethrows the original insert error and
  /// stack trace.
  Future<void> insertRule(PlaceRule rule) => _runWrite(() => _insertRule(rule));

  /// Queues an update followed by an authoritative readback.
  ///
  /// Preserves the underlying `true`/`false` result even if readback fails, or
  /// rethrows the original update error and stack trace.
  Future<bool> updateRule(PlaceRule rule) => _runWrite(() => _updateRule(rule));

  /// Queues a delete followed by an authoritative readback.
  ///
  /// Preserves the underlying `true`/`false` result even if readback fails, or
  /// rethrows the original delete error and stack trace.
  Future<bool> deleteRule(String id) => _runWrite(() => _deleteRule(id));

  /// Immediately closes the snapshot gate, rejects subsequent requests, and
  /// waits for all already-accepted operations to finish.
  ///
  /// Idempotent. Never publishes a new current snapshot during shutdown and
  /// never closes the underlying repository or database.
  Future<void> close() {
    _isClosingOrClosed = true;
    _publishedSnapshot = null;
    if (_pendingOperations == 0) {
      _clearRetainedState();
    }
    return _closeFuture ??= _queueTail.then((_) {
      _publishedSnapshot = null;
      _clearRetainedState();
    });
  }

  Future<T> _runWrite<T>(Future<T> Function() writeOperation) {
    return _enqueue(() async {
      T? writeResult;
      Object? writeError;
      StackTrace? writeStackTrace;
      var writeSucceeded = false;

      try {
        writeResult = await writeOperation();
        writeSucceeded = true;
      } catch (error, stackTrace) {
        writeError = error;
        writeStackTrace = stackTrace;
        // Treat thrown write outcome as uncertain even if readback succeeds.
        _continuityUncertain = true;
      }

      try {
        await _verifyAuthoritativeState();
      } catch (_) {
        // Readback failure is recorded inside _verifyAuthoritativeState.
        // Preserve the write callback's own outcome.
      }

      if (!writeSucceeded) {
        Error.throwWithStackTrace(writeError!, writeStackTrace!);
      }
      return writeResult as T;
    });
  }

  Future<T> _enqueue<T>(Future<T> Function() action) {
    if (_isClosingOrClosed) {
      return Future<T>.error(
        StateError('Place rules sync coordinator is closed.'),
      );
    }

    // Close the synchronous safety gate immediately at invocation time.
    _hasAttemptedOperation = true;
    _pendingOperations += 1;
    _revision += 1;
    _publishedSnapshot = null;

    final completer = Completer<T>();

    Future<void> run() async {
      T? result;
      Object? caughtError;
      StackTrace? caughtStackTrace;
      var succeeded = false;

      try {
        result = await action();
        succeeded = true;
      } catch (error, stackTrace) {
        caughtError = error;
        caughtStackTrace = stackTrace;
      }

      _pendingOperations -= 1;
      if (_pendingOperations == 0 && !_isClosingOrClosed && _authorityValid) {
        _publishCurrentSnapshot();
      } else if (_pendingOperations == 0 && _isClosingOrClosed) {
        _clearRetainedState();
      }

      if (succeeded) {
        completer.complete(result as T);
      } else {
        completer.completeError(caughtError!, caughtStackTrace);
      }
    }

    // Keep _queueTail error-free so a failing operation never poisons the queue.
    _queueTail = _queueTail.then((_) => run());
    return completer.future;
  }

  Future<List<PlaceRule>> _verifyAuthoritativeState() async {
    try {
      final loaded = await _loadRules();
      final rules = loaded.isEmpty
          ? const <PlaceRule>[]
          : List<PlaceRule>.unmodifiable(loaded);
      final regions = mapEnabledPlaceRules(rules);

      final Map<String, int> nextGenerations;
      if (_continuityUncertain) {
        nextGenerations = {
          for (final region in regions) region.ruleId: _allocateGeneration(),
        };
      } else {
        final plan = compareGeofenceRegions(
          current: _lastVerifiedRegions,
          next: regions,
        );
        nextGenerations = <String, int>{};
        for (final unchanged in plan.unchanged) {
          nextGenerations[unchanged.ruleId] =
              _activeGenerations[unchanged.ruleId]!;
        }
        for (final added in plan.added) {
          nextGenerations[added.ruleId] = _allocateGeneration();
        }
        for (final replaced in plan.replaced) {
          nextGenerations[replaced.ruleId] = _allocateGeneration();
        }
      }

      final frozenGenerations = nextGenerations.isEmpty
          ? const <String, int>{}
          : Map<String, int>.unmodifiable({
              for (final region in regions)
                region.ruleId: nextGenerations[region.ruleId]!,
            });

      _lastVerifiedRules = rules;
      _lastVerifiedRegions = regions;
      _activeGenerations = frozenGenerations;
      _authorityValid = true;
      _continuityUncertain = false;
      return rules;
    } catch (_) {
      _authorityValid = false;
      _continuityUncertain = true;
      rethrow;
    }
  }

  void _publishCurrentSnapshot() {
    _publishedSnapshot = PlaceRulesSnapshot._(
      revision: _revision,
      rules: _lastVerifiedRules,
      regions: _lastVerifiedRegions,
      regionGenerations: _activeGenerations,
    );
  }

  void _clearRetainedState() {
    _lastVerifiedRules = const <PlaceRule>[];
    _lastVerifiedRegions = const <GeofenceRegion>[];
    _activeGenerations = const <String, int>{};
  }

  int _allocateGeneration() => _nextGeneration++;
}
