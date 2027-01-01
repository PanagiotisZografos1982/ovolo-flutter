import 'dart:async';

import 'package:flutter/widgets.dart';

import 'deduplication/geofence_session_deduplicator.dart';
import 'domain/geofence_event.dart';
import 'monitoring/location_monitoring_preflight.dart';
import 'monitoring/location_monitoring_runtime.dart';

/// Application-facing controller bridging [LocationMonitoringRuntime] and
/// [GeofenceSessionDeduplicator] to Flutter widgets.
///
/// Propagates every runtime state transition to listeners, preserves real
/// synchronous batch validity through deduplication, guards against
/// post-disposal notifications, and provides an awaitable [shutdown] path.
final class LocationMonitoringController extends ChangeNotifier {
  LocationMonitoringController(this._runtime, {this._eventCandidateConsumer})
    : _deduplicator = GeofenceSessionDeduplicator() {
    _runtime
      ..addStatusListener(_handleRuntimeStatusChanged)
      ..setBatchConsumer(_handleEventBatch);
  }

  final LocationMonitoringRuntime _runtime;
  final GeofenceSessionDeduplicator _deduplicator;
  void Function(List<GeofenceEvent> events)? _eventCandidateConsumer;

  bool _disposed = false;
  Future<void>? _shutdownFuture;

  LocationRuntimeStatus get state => _runtime.status;
  LocationEvidenceHealth get evidenceHealth => _runtime.evidenceHealth;
  LocationPreflightOutcome? get lastBlockedOutcome =>
      _runtime.lastPreflightOutcome;
  bool get isAuthorizationActive => _runtime.isExplicitSessionActive;
  bool get isAcquisitionRunning => _runtime.isAcquisitionRunning;
  bool get hasNativeOwnershipUncertainty =>
      _runtime.hasNativeOwnershipUncertainty;
  int get sessionRevision => _deduplicator.sessionRevision;

  bool get canStart =>
      !_disposed &&
      !hasNativeOwnershipUncertainty &&
      state != LocationRuntimeStatus.starting &&
      state != LocationRuntimeStatus.monitoring &&
      state != LocationRuntimeStatus.disposed &&
      !(isAuthorizationActive && state == LocationRuntimeStatus.suspended);

  bool get canStop =>
      !_disposed &&
      isAuthorizationActive &&
      state != LocationRuntimeStatus.disposed;

  String? get greekEvidenceStatus {
    if (state != LocationRuntimeStatus.monitoring) {
      return null;
    }
    return switch (evidenceHealth) {
      LocationEvidenceHealth.awaitingFix => 'Αναμονή έγκυρου σήματος GPS…',
      LocationEvidenceHealth.healthy => 'Λήψη έγκυρου σήματος GPS.',
      LocationEvidenceHealth.degraded => 'Χωρίς πρόσφατο έγκυρο σήμα GPS.',
      LocationEvidenceHealth.inactive => null,
    };
  }

  String get greekStatus {
    if (hasNativeOwnershipUncertainty) {
      return 'Η διακοπή της εγγενούς ροής GPS απέτυχε. Απαιτείται επανεκκίνηση της εφαρμογής.';
    }
    if (state == LocationRuntimeStatus.off && isAuthorizationActive) {
      return 'Η παρακολούθηση είναι ενεργοποιημένη, αλλά δεν υπάρχουν ενεργοί κανόνες τοποθεσίας.';
    }
    return switch (state) {
      LocationRuntimeStatus.off => 'Η παρακολούθηση είναι απενεργοποιημένη.',
      LocationRuntimeStatus.starting => 'Έλεγχος παρακολούθησης τοποθεσίας…',
      LocationRuntimeStatus.monitoring => 'Η παρακολούθηση είναι ενεργή.',
      LocationRuntimeStatus.suspended =>
        'Η παρακολούθηση είναι σε παύση ενώ η εφαρμογή δεν είναι ενεργή.',
      LocationRuntimeStatus.unavailable =>
        'Οι κανόνες τοποθεσίας δεν είναι διαθέσιμοι.',
      LocationRuntimeStatus.blocked => switch (lastBlockedOutcome) {
        LocationPreflightOutcome.serviceDisabled =>
          'Οι υπηρεσίες τοποθεσίας είναι απενεργοποιημένες.',
        LocationPreflightOutcome.approximatePrecision =>
          'Απαιτείται ακριβής (όχι κατά προσέγγιση) άδεια τοποθεσίας.',
        LocationPreflightOutcome.permissionDeniedForever =>
          'Η άδεια τοποθεσίας έχει απορριφθεί μόνιμα στις ρυθμίσεις.',
        LocationPreflightOutcome.permissionDenied =>
          'Δεν δόθηκε άδεια τοποθεσίας.',
        LocationPreflightOutcome.unsupportedPlatform =>
          'Η παρακολούθηση τοποθεσίας υποστηρίζεται μόνο σε Android.',
        _ => 'Η παρακολούθηση αποκλείστηκε από τις άδειες ή τις ρυθμίσεις τοποθεσίας.',
      },
      LocationRuntimeStatus.failure =>
        'Η παρακολούθηση διακόπηκε λόγω σφάλματος.',
      LocationRuntimeStatus.disposed => 'Η παρακολούθηση έχει κλείσει.',
    };
  }

  /// Starts an explicit monitoring session, resetting session-level
  /// deduplication only when beginning a new explicit session (never on
  /// duplicate starts or lifecycle resumes).
  Future<LocationPreflightOutcome> start() async {
    if (_disposed) {
      return LocationPreflightOutcome.failure;
    }
    if (!canStart) {
      return state == LocationRuntimeStatus.monitoring
          ? LocationPreflightOutcome.ready
          : LocationPreflightOutcome.busy;
    }
    if (!isAuthorizationActive) {
      _deduplicator.beginNewExplicitSession();
    }
    final outcome = await _runtime.start();
    _notifySafely();
    return outcome;
  }

  /// Explicitly stops the monitoring session and clears active authorization.
  Future<void> stop() async {
    if (_disposed) {
      return;
    }
    await _runtime.stop();
    _notifySafely();
  }

  /// Forwards authoritative lifecycle transitions to the owned runtime.
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_disposed) {
      return;
    }
    _runtime.didChangeAppLifecycleState(state);
  }

  /// Idempotent, awaitable teardown that detaches listeners and consumers and
  /// disposes the underlying runtime before returning.
  Future<void> shutdown() {
    _disposed = true;
    _eventCandidateConsumer = null;
    _runtime
      ..removeStatusListener(_handleRuntimeStatusChanged)
      ..setBatchConsumer(null);
    return _shutdownFuture ??= _runtime.dispose();
  }

  @override
  void dispose() {
    unawaited(shutdown());
    super.dispose();
  }

  void _handleRuntimeStatusChanged() {
    _notifySafely();
  }

  void _handleEventBatch(
    List<GeofenceEvent> events,
    bool Function() isBatchValid,
  ) {
    if (_disposed || !isBatchValid()) {
      return;
    }
    final candidates = _deduplicator.consume(
      events: events,
      isBatchValid: () => !_disposed && isBatchValid(),
    );
    if (candidates.isEmpty || _disposed || !isBatchValid()) {
      return;
    }
    final consumer = _eventCandidateConsumer;
    if (consumer == null) {
      return;
    }
    consumer(candidates);
  }

  void _notifySafely() {
    if (!_disposed) {
      notifyListeners();
    }
  }
}
