import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:ovolo/core/app/app_dependencies.dart';
import 'package:ovolo/core/models/expense.dart';
import 'package:ovolo/core/models/expense_draft.dart';
import 'package:ovolo/core/models/expense_entry_method.dart';
import 'package:ovolo/features/habits/calculations/habits_arithmetic.dart';
import 'package:ovolo/features/habits/calculations/spending_habits_calculator.dart';
import 'package:ovolo/features/habits/data/habits_data_exception.dart';
import 'package:ovolo/features/habits/data/habits_expense_source.dart';
import 'package:ovolo/features/habits/data/habits_snapshot_loader.dart';
import 'package:ovolo/features/habits/domain/behavioral_insight.dart';
import 'package:ovolo/features/habits/domain/habits_period.dart';
import 'package:ovolo/features/habits/domain/habits_snapshot.dart';
import 'package:ovolo/features/habits/habits_controller.dart';
import 'package:ovolo/features/habits/insights/behavioral_insights_engine.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Expense _exp({
  required String id,
  required int cents,
  required String category,
  required DateTime date,
  String merchant = 'Καφέ Αγορά',
}) => Expense.fromDraft(
  draft: ExpenseDraft(
    entryMethod: ExpenseEntryMethod.manual,
    amountCents: cents,
    merchant: merchant,
    categoryId: category,
    date: date,
  ),
  id: id,
  createdAt: DateTime.utc(2026, 1, 1),
  updatedAt: DateTime.utc(2026, 1, 1),
);

HabitsSnapshot _buildSnapshot(HabitsPeriod period, List<Expense> expenses) {
  const calculator = SpendingHabitsCalculator();
  const engine = BehavioralInsightsEngine();
  return engine.buildSnapshot(
    calculator.calculate(expenses: expenses, period: period),
  );
}

void main() {
  sqfliteFfiInit();

  group('HabitsController — initial state, basic transitions, and snapshot states', () {
    test('starts idle on currentMonth with zero construction reads and transitions cleanly through loading to empty/ready', () async {
      var loadCalls = 0;
      final completer = Completer<HabitsSnapshot>();
      final controller = HabitsController(
        loadSnapshot: (period) {
          loadCalls++;
          return completer.future;
        },
        now: () => DateTime(2026, 4, 15),
      );
      addTearDown(controller.dispose);

      // Initial idle state, no hidden load at construction.
      expect(loadCalls, 0);
      expect(controller.status, HabitsControllerStatus.idle);
      expect(controller.selectedPeriodKind, HabitsPeriodKind.currentMonth);
      expect(controller.resolvedPeriod, isNull);
      expect(controller.snapshot, isNull);
      expect(controller.failureKind, isNull);
      expect(controller.errorMessage, isNull);
      expect(controller.canLoad, isTrue);
      expect(controller.canRefresh, isTrue);
      expect(controller.canRetry, isFalse);
      expect(controller.canSelectPeriod, isTrue);

      final observedStatuses = <HabitsControllerStatus>[];
      final observedCanRefresh = <bool>[];
      controller.addListener(() {
        observedStatuses.add(controller.status);
        observedCanRefresh.add(controller.canRefresh);
      });

      final loadFuture = controller.load();
      expect(loadCalls, 1);
      expect(controller.status, HabitsControllerStatus.loading);
      expect(controller.isLoading, isTrue);
      expect(controller.canLoad, isFalse);
      expect(controller.canRefresh, isFalse);
      expect(controller.canRetry, isFalse);

      // Repeated load/refresh while in-flight are guarded no-ops.
      await controller.load();
      await controller.refresh();
      expect(loadCalls, 1);

      final resolved = HabitsPeriod.resolve(
        kind: HabitsPeriodKind.currentMonth,
        referenceDate: DateTime(2026, 4, 15),
      );
      completer.complete(_buildSnapshot(resolved, const []));
      await loadFuture;

      expect(controller.status, HabitsControllerStatus.empty);
      expect(controller.snapshot!.isEmpty, isTrue);
      expect(controller.resolvedPeriod, resolved);
      expect(controller.canRefresh, isTrue);
      expect(controller.canRetry, isFalse);
      expect(
        controller.statusMessage,
        'Δεν υπάρχουν καταγεγραμμένες δαπάνες για αυτή την περίοδο.',
      );
      expect(observedStatuses, [
        HabitsControllerStatus.loading,
        HabitsControllerStatus.empty,
      ]);
      // When terminal empty notification fires, canRefresh is already true.
      expect(observedCanRefresh, [false, true]);

      // Selecting the already-loaded same period is a no-op (no extra read).
      await controller.selectPeriod(HabitsPeriodKind.currentMonth);
      expect(loadCalls, 1);
    });

    test('keeps ready state for insufficientData, noNotablePatterns, and available insights', () async {
      var dataset = <Expense>[
        _exp(id: '1', cents: 400, category: 'coffee', date: DateTime(2026, 4, 5)),
      ];
      final controller = HabitsController(
        loadSnapshot: (period) async => _buildSnapshot(period, dataset),
        now: () => DateTime(2026, 4, 15),
      );
      addTearDown(controller.dispose);

      // 1. Insufficient insight evidence -> controller status is READY (preserves metrics).
      await controller.load();
      expect(controller.status, HabitsControllerStatus.ready);
      expect(
        controller.snapshot!.insightAvailability,
        HabitsInsightAvailability.insufficientData,
      );
      expect(controller.snapshot!.summary.totalSpentCents, 400);
      expect(controller.statusMessage, contains('περισσότερα δεδομένα'));

      // 2. Sufficient data, no notable patterns -> controller remains READY.
      dataset = [
        _exp(id: '1', cents: 1500, category: 'food', merchant: 'Α', date: DateTime(2026, 4, 1)),
        _exp(id: '2', cents: 1500, category: 'coffee', merchant: 'Β', date: DateTime(2026, 4, 2)),
        _exp(id: '3', cents: 1500, category: 'supermarket', merchant: 'Γ', date: DateTime(2026, 4, 3)),
      ];
      await controller.refresh();
      expect(controller.status, HabitsControllerStatus.ready);
      expect(
        controller.snapshot!.insightAvailability,
        HabitsInsightAvailability.noNotablePatterns,
      );
      expect(controller.snapshot!.summary.totalSpentCents, 4500);

      // 3. Available insights -> READY with insights.
      dataset = [
        _exp(id: '1', cents: 2000, category: 'coffee', merchant: 'Καφέ Α', date: DateTime(2026, 4, 1)),
        _exp(id: '2', cents: 2000, category: 'coffee', merchant: 'Καφέ Α', date: DateTime(2026, 4, 2)),
        _exp(id: '3', cents: 1000, category: 'food', merchant: 'Φαγητό', date: DateTime(2026, 4, 3)),
      ];
      await controller.refresh();
      expect(controller.status, HabitsControllerStatus.ready);
      expect(
        controller.snapshot!.insightAvailability,
        HabitsInsightAvailability.available,
      );
      expect(controller.snapshot!.insights, isNotEmpty);
    });
  });

  group('HabitsController — error mapping, sanitization, retry, and clock/period edges', () {
    test('maps every failure kind to sanitized Greek messages, enables retry, and recovers cleanly', () async {
      Object? nextError = const HabitsDataException(
        HabitsDataFailureKind.readFailed,
        'storage failure',
      );
      var calls = 0;

      final controller = HabitsController(
        loadSnapshot: (period) async {
          calls++;
          if (nextError != null) {
            throw nextError;
          }
          return _buildSnapshot(period, const []);
        },
        now: () => DateTime(2026, 4, 15),
      );
      addTearDown(controller.dispose);

      // 1. readFailed
      await controller.load();
      expect(controller.status, HabitsControllerStatus.error);
      expect(controller.failureKind, HabitsControllerFailureKind.readFailed);
      expect(
        controller.errorMessage,
        'Δεν ήταν δυνατή η φόρτωση των καταγεγραμμένων δαπανών. Δοκίμασε ξανά.',
      );
      expect(controller.snapshot, isNull);
      expect(controller.canRetry, isTrue);

      // 2. invalidPersistedData
      nextError = const HabitsDataException(
        HabitsDataFailureKind.invalidPersistedData,
        'malformed row',
      );
      await controller.retry();
      expect(
        controller.failureKind,
        HabitsControllerFailureKind.invalidPersistedData,
      );
      expect(
        controller.errorMessage,
        'Ορισμένα αποθηκευμένα δεδομένα δεν μπορούν να αναλυθούν αυτή τη στιγμή.',
      );

      // 3. calculationFailed
      nextError = const HabitsDataException(
        HabitsDataFailureKind.calculationFailed,
        'overflow',
        calculationFailureKind:
            HabitsCalculationFailureKind.unrepresentableMonetaryTotal,
      );
      await controller.retry();
      expect(
        controller.failureKind,
        HabitsControllerFailureKind.calculationFailed,
      );
      expect(
        controller.errorMessage,
        'Δεν ήταν δυνατός ο υπολογισμός των συνηθειών για αυτή την περίοδο.',
      );

      // 4. Unexpected raw error is completely sanitized (never exposes paths/merchants).
      nextError = StateError(
        'raw failure at /Users/secret/ovolo.db merchant=Μυστικό amount=9999',
      );
      await controller.retry();
      expect(controller.failureKind, HabitsControllerFailureKind.unexpected);
      expect(controller.errorMessage, isNot(contains('/Users/secret')));
      expect(controller.errorMessage, isNot(contains('Μυστικό')));
      expect(controller.errorMessage, isNot(contains('9999')));

      // 5. Successful retry recovers cleanly.
      nextError = null;
      await controller.retry();
      expect(calls, 5);
      expect(controller.status, HabitsControllerStatus.empty);
      expect(controller.failureKind, isNull);
      expect(controller.canRetry, isFalse);

      // Guarded retry when not in error is a no-op.
      await controller.retry();
      expect(calls, 5);
    });

    test('captures clock once per request, re-resolves across midnight/month change, handles unsupported period and mismatched snapshot', () async {
      var clockReads = 0;
      var currentClock = DateTime(2026, 3, 31, 23, 59);
      HabitsPeriod? overrideReturnedPeriod;

      final controller = HabitsController(
        loadSnapshot: (period) async {
          return _buildSnapshot(overrideReturnedPeriod ?? period, const []);
        },
        now: () {
          clockReads++;
          return currentClock;
        },
      );
      addTearDown(controller.dispose);

      // Captures clock once for initial load.
      await controller.load();
      expect(clockReads, 1);
      expect(controller.resolvedPeriod!.referenceDate, DateTime(2026, 3, 31));
      expect(controller.resolvedPeriod!.selectedRange.dayCount, 31);

      // Midnight & month transition -> refresh re-resolves to April 1!
      currentClock = DateTime(2026, 4, 1, 0, 1);
      await controller.refresh();
      expect(clockReads, 2);
      expect(controller.resolvedPeriod!.referenceDate, DateTime(2026, 4, 1));
      expect(controller.resolvedPeriod!.selectedRange.dayCount, 1);

      // Unsupported rolling period on year 1 (0001-01-05 for last30Days) -> sanitized recoverable error.
      currentClock = DateTime(1, 1, 5);
      await controller.selectPeriod(HabitsPeriodKind.last30Days);
      expect(controller.status, HabitsControllerStatus.error);
      expect(
        controller.failureKind,
        HabitsControllerFailureKind.unsupportedPeriod,
      );
      expect(controller.resolvedPeriod, isNull);
      expect(controller.canRetry, isTrue);

      // Mismatched returned snapshot period -> rejected as unexpected error (never published under wrong period!).
      currentClock = DateTime(2026, 4, 15);
      overrideReturnedPeriod = HabitsPeriod.resolve(
        kind: HabitsPeriodKind.last7Days,
        referenceDate: DateTime(2026, 4, 15),
      );
      await controller.retry();
      expect(controller.status, HabitsControllerStatus.error);
      expect(controller.failureKind, HabitsControllerFailureKind.unexpected);
      expect(controller.snapshot, isNull);
    });
  });

  group('HabitsController — single-flight concurrency, coalescing, and disposal safety', () {
    test('coalesces rapid period switches, discards stale successes and stale failures, and handles switch-back safely', () async {
      final requestedKinds = <HabitsPeriodKind>[];
      final completers = <Completer<HabitsSnapshot>>[];

      final controller = HabitsController(
        loadSnapshot: (period) {
          requestedKinds.add(period.kind);
          final c = Completer<HabitsSnapshot>();
          completers.add(c);
          return c.future;
        },
        now: () => DateTime(2026, 4, 15),
      );
      addTearDown(controller.dispose);

      // Start load #1 for currentMonth.
      final f1 = controller.load();
      expect(requestedKinds, [HabitsPeriodKind.currentMonth]);

      // Rapidly switch currentMonth -> last30Days -> last7Days while #1 is still in-flight!
      // Pending selections MUST coalesce to last7Days (never loading last30Days) and never overlap #1.
      final f2 = controller.selectPeriod(HabitsPeriodKind.last30Days);
      expect(controller.selectedPeriodKind, HabitsPeriodKind.last30Days);
      expect(controller.status, HabitsControllerStatus.loading);
      expect(controller.snapshot, isNull);

      final f3 = controller.selectPeriod(HabitsPeriodKind.last7Days);
      expect(controller.selectedPeriodKind, HabitsPeriodKind.last7Days);
      expect(requestedKinds, [HabitsPeriodKind.currentMonth]); // Still only 1 active load!

      // Stale load #1 fails -> failure MUST be discarded, triggering coalesced load #2 (last7Days).
      completers[0].completeError(
        const HabitsDataException(HabitsDataFailureKind.readFailed, 'stale'),
      );
      await Future<void>.delayed(Duration.zero);
      expect(requestedKinds, [
        HabitsPeriodKind.currentMonth,
        HabitsPeriodKind.last7Days,
      ]);
      expect(controller.status, HabitsControllerStatus.loading);
      expect(controller.failureKind, isNull);

      // While #2 (last7Days) is in-flight, switch away to last30Days and then BACK to last7Days!
      // Obsolete #2 completion must NOT publish stale data; a clean fresh #3 runs for last7Days.
      final f4 = controller.selectPeriod(HabitsPeriodKind.last30Days);
      final f5 = controller.selectPeriod(HabitsPeriodKind.last7Days);
      final last7Period = HabitsPeriod.resolve(
        kind: HabitsPeriodKind.last7Days,
        referenceDate: DateTime(2026, 4, 15),
      );
      completers[1].complete(
        _buildSnapshot(last7Period, [
          _exp(id: 'stale', cents: 999, category: 'coffee', date: DateTime(2026, 4, 14)),
        ]),
      );
      await Future<void>.delayed(Duration.zero);
      expect(requestedKinds, [
        HabitsPeriodKind.currentMonth,
        HabitsPeriodKind.last7Days,
        HabitsPeriodKind.last7Days,
      ]);
      expect(controller.snapshot, isNull); // Stale #2 was discarded!

      // Complete #3 with fresh data -> published!
      completers[2].complete(
        _buildSnapshot(last7Period, [
          _exp(id: 'fresh', cents: 450, category: 'coffee', date: DateTime(2026, 4, 15)),
        ]),
      );
      await Future.wait([f1, f2, f3, f4, f5]);

      expect(controller.status, HabitsControllerStatus.ready);
      expect(controller.selectedPeriodKind, HabitsPeriodKind.last7Days);
      expect(controller.snapshot!.summary.totalSpentCents, 450);
    });

    test('disposal during active load and pending selection suppresses late successes, late failures, and listener notifications', () async {
      final completers = <Completer<HabitsSnapshot>>[];
      var loadCalls = 0;

      final controller = HabitsController(
        loadSnapshot: (period) {
          loadCalls++;
          final c = Completer<HabitsSnapshot>();
          completers.add(c);
          return c.future;
        },
        now: () => DateTime(2026, 4, 15),
      );

      var notificationsAfterDispose = 0;
      controller.addListener(() {
        if (controller.isDisposed) {
          notificationsAfterDispose++;
        }
      });

      final loadFuture = controller.load();
      final pendingFuture = controller.selectPeriod(HabitsPeriodKind.last7Days);
      controller.dispose();
      expect(controller.isDisposed, isTrue);
      expect(controller.canLoad, isFalse);
      expect(controller.canRefresh, isFalse);
      expect(controller.canRetry, isFalse);
      expect(controller.canSelectPeriod, isFalse);

      // Late success after disposal must not schedule pending selection or notify listeners.
      completers[0].complete(
        _buildSnapshot(
          HabitsPeriod.resolve(
            kind: HabitsPeriodKind.currentMonth,
            referenceDate: DateTime(2026, 4, 15),
          ),
          const [],
        ),
      );
      await Future.wait([loadFuture, pendingFuture]);
      expect(loadCalls, 1);
      expect(notificationsAfterDispose, 0);

      // Late failure after disposal must be caught silently without unhandled errors or notifications.
      final failCompleter = Completer<HabitsSnapshot>();
      final controller2 = HabitsController(
        loadSnapshot: (_) => failCompleter.future,
        now: () => DateTime(2026, 4, 15),
      );
      var postDisposeNotifications2 = 0;
      controller2.addListener(() {
        if (controller2.isDisposed) postDisposeNotifications2++;
      });
      final failFuture = controller2.load();
      controller2.dispose();
      failCompleter.completeError(StateError('late failure after dispose'));
      await failFuture;
      expect(postDisposeNotifications2, 0);
    });

    test('handles synchronous listener reentrancy during loading and terminal notifications without obsolete or post-dispose loads', () async {
      // Case A: Reentrant listener switches period during loading notification ->
      // obsolete currentMonth loader MUST NOT be invoked; only last7Days runs.
      final requestedA = <HabitsPeriodKind>[];
      final controllerA = HabitsController(
        loadSnapshot: (period) async {
          requestedA.add(period.kind);
          return _buildSnapshot(period, const []);
        },
        now: () => DateTime(2026, 4, 15),
      );
      addTearDown(controllerA.dispose);

      var switchedInLoading = false;
      controllerA.addListener(() {
        if (!switchedInLoading &&
            controllerA.status == HabitsControllerStatus.loading &&
            controllerA.selectedPeriodKind == HabitsPeriodKind.currentMonth) {
          switchedInLoading = true;
          unawaited(controllerA.selectPeriod(HabitsPeriodKind.last7Days));
        }
      });

      await controllerA.load();
      expect(requestedA, [HabitsPeriodKind.last7Days]);
      expect(controllerA.selectedPeriodKind, HabitsPeriodKind.last7Days);
      expect(controllerA.status, HabitsControllerStatus.empty);

      // Case B: Reentrant listener switches period during the loading notification
      // of a draining pending request -> intermediate last30Days loader is skipped.
      final requestedB = <HabitsPeriodKind>[];
      final firstCompleterB = Completer<HabitsSnapshot>();
      final controllerB = HabitsController(
        loadSnapshot: (period) {
          requestedB.add(period.kind);
          if (requestedB.length == 1) return firstCompleterB.future;
          return Future.value(_buildSnapshot(period, const []));
        },
        now: () => DateTime(2026, 4, 15),
      );
      addTearDown(controllerB.dispose);

      var redirectedDrain = false;
      controllerB.addListener(() {
        if (!redirectedDrain &&
            controllerB.status == HabitsControllerStatus.loading &&
            controllerB.selectedPeriodKind == HabitsPeriodKind.last30Days &&
            controllerB.resolvedPeriod != null) {
          redirectedDrain = true;
          unawaited(controllerB.selectPeriod(HabitsPeriodKind.last7Days));
        }
      });

      final loadB = controllerB.load();
      final pendingB = controllerB.selectPeriod(HabitsPeriodKind.last30Days);
      firstCompleterB.complete(
        _buildSnapshot(
          HabitsPeriod.resolve(
            kind: HabitsPeriodKind.currentMonth,
            referenceDate: DateTime(2026, 4, 15),
          ),
          const [],
        ),
      );
      await Future.wait([loadB, pendingB]);
      expect(requestedB, [
        HabitsPeriodKind.currentMonth,
        HabitsPeriodKind.last7Days,
      ]);
      expect(controllerB.selectedPeriodKind, HabitsPeriodKind.last7Days);
      expect(controllerB.status, HabitsControllerStatus.empty);

      // Case C: Reentrant listener calls refresh() immediately upon terminal ready notification ->
      // runs a clean second load because _inFlight was cleared before publishing.
      var loadsC = 0;
      final controllerC = HabitsController(
        loadSnapshot: (period) async {
          loadsC++;
          return _buildSnapshot(period, [
            _exp(
              id: 'r$loadsC',
              cents: 500 * loadsC,
              category: 'coffee',
              date: DateTime(2026, 4, 10),
            ),
          ]);
        },
        now: () => DateTime(2026, 4, 15),
      );
      addTearDown(controllerC.dispose);

      Future<void>? secondRefresh;
      controllerC.addListener(() {
        if (loadsC == 1 &&
            controllerC.status == HabitsControllerStatus.ready &&
            secondRefresh == null) {
          expect(controllerC.canRefresh, isTrue);
          secondRefresh = controllerC.refresh();
        }
      });
      await controllerC.load();
      await secondRefresh;
      expect(loadsC, 2);
      expect(controllerC.snapshot!.summary.totalSpentCents, 1000);
    });
  });

  group('HabitsController — real HabitsSnapshotLoader & SQLite integration', () {
    test('reflects real SQLite edits and deletions on explicit refresh without closing caller database', () async {
      final deps = await AppDependencies.open(
        factory: databaseFactoryFfi,
        path: inMemoryDatabasePath,
      );
      addTearDown(deps.close);

      final exp1 = _exp(
        id: 'e1',
        cents: 500,
        category: 'coffee',
        date: DateTime(2026, 4, 10),
      );
      await deps.expenses.insert(exp1);

      final controller = HabitsController.fromDependencies(
        deps,
        now: () => DateTime(2026, 4, 15),
      );

      await controller.load();
      expect(controller.status, HabitsControllerStatus.ready);
      expect(controller.snapshot!.summary.totalSpentCents, 500);

      // Edit in SQLite -> no automatic reload until explicit refresh.
      await deps.expenses.update(
        exp1.copyWith(
          amountCents: 1800,
          updatedAt: DateTime.utc(2026, 4, 10, 12),
        ),
      );
      expect(controller.snapshot!.summary.totalSpentCents, 500);

      await controller.refresh();
      expect(controller.snapshot!.summary.totalSpentCents, 1800);

      // Delete in SQLite -> refresh transitions cleanly to empty.
      await deps.expenses.deleteById('e1');
      await controller.refresh();
      expect(controller.status, HabitsControllerStatus.empty);

      // Disposing controller must NEVER close caller-owned database.
      controller.dispose();
      expect(await deps.expenses.getAll(), isEmpty);
    });

    test('integrates HabitsSnapshotLoader with injected expense source end-to-end', () async {
      final expenses = <Expense>[
        _exp(id: '1', cents: 300, category: 'coffee', merchant: 'Φούρνος', date: DateTime(2026, 4, 1)),
        _exp(id: '2', cents: 300, category: 'coffee', merchant: 'Φούρνος', date: DateTime(2026, 4, 2)),
        _exp(id: '3', cents: 300, category: 'coffee', merchant: 'Φούρνος', date: DateTime(2026, 4, 3)),
        _exp(id: '4', cents: 300, category: 'coffee', merchant: 'Φούρνος', date: DateTime(2026, 4, 4)),
        _exp(id: '5', cents: 2000, category: 'food', merchant: 'Ταβέρνα', date: DateTime(2026, 4, 5)),
      ];
      final loader = HabitsSnapshotLoader(
        expenseSource: RepositoryHabitsExpenseSource.fromReader(
          () async => expenses,
        ),
      );
      final controller = HabitsController.fromLoader(
        loader,
        now: () => DateTime(2026, 4, 15),
      );
      addTearDown(controller.dispose);

      await controller.load();
      expect(controller.status, HabitsControllerStatus.ready);
      expect(controller.snapshot!.summary.totalSpentCents, 3200);
      expect(
        controller.snapshot!.insights.map((i) => i.type),
        [
          BehavioralInsightType.smallRecurringSpending,
          BehavioralInsightType.recurringMerchant,
        ],
      );
    });
  });
}
