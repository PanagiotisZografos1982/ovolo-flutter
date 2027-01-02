import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ovolo/core/app/app_dependencies.dart';
import 'package:ovolo/core/models/expense.dart';
import 'package:ovolo/core/models/expense_draft.dart';
import 'package:ovolo/core/models/expense_entry_method.dart';
import 'package:ovolo/core/theme/ovolo_theme.dart';
import 'package:ovolo/features/habits/calculations/spending_habits_calculator.dart';
import 'package:ovolo/features/habits/data/habits_data_exception.dart';
import 'package:ovolo/features/habits/data/habits_expense_source.dart';
import 'package:ovolo/features/habits/data/habits_snapshot_loader.dart';
import 'package:ovolo/features/habits/domain/habits_period.dart';
import 'package:ovolo/features/habits/domain/habits_snapshot.dart';
import 'package:ovolo/features/habits/habits_controller.dart';
import 'package:ovolo/features/habits/habits_page.dart';
import 'package:ovolo/features/habits/habits_screen.dart';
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

HabitsSnapshot _snapshot(HabitsPeriod period, List<Expense> expenses) {
  const calc = SpendingHabitsCalculator();
  const engine = BehavioralInsightsEngine();
  return engine.buildSnapshot(
    calc.calculate(expenses: expenses, period: period),
  );
}

void main() {
  sqfliteFfiInit();

  group('HabitsScreen — all controller states, rapid switching, and error sanitization', () {
    testWidgets('renders idle, loading, error+retry, empty+future notice, and ready states accurately', (tester) async {
      final completers = <Completer<HabitsSnapshot>>[];
      final controller = HabitsController(
        loadSnapshot: (_) {
          final c = Completer<HabitsSnapshot>();
          completers.add(c);
          return c.future;
        },
        now: () => DateTime(2026, 4, 15),
      );
      addTearDown(controller.dispose);

      await tester.pumpWidget(
        MaterialApp(
          theme: OvoloTheme.light,
          home: Scaffold(body: HabitsScreen(controller: controller)),
        ),
      );

      // 1. idle (no read triggered in build).
      expect(completers, isEmpty);
      expect(find.byKey(const ValueKey('habits_initial_load_button')), findsOneWidget);

      // 2. Tap initial load -> loading state.
      await tester.tap(find.byKey(const ValueKey('habits_initial_load_button')));
      await tester.pump();
      expect(completers, hasLength(1));
      expect(find.text('Φόρτωση συνηθειών δαπανών…'), findsOneWidget);

      // 3. Complete with sanitized error -> error state + retry button.
      completers[0].completeError(
        const HabitsDataException(
          HabitsDataFailureKind.readFailed,
          'storage read failed',
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.text(
          'Δεν ήταν δυνατή η φόρτωση των καταγεγραμμένων δαπανών. Δοκίμασε ξανά.',
        ),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('habits_retry_button')), findsOneWidget);

      // 4. Retry -> complete with empty snapshot + 2 future records.
      await tester.tap(find.byKey(const ValueKey('habits_retry_button')));
      await tester.pump();
      final aprilPeriod = HabitsPeriod.resolve(
        kind: HabitsPeriodKind.currentMonth,
        referenceDate: DateTime(2026, 4, 15),
      );
      completers[1].complete(
        _snapshot(aprilPeriod, [
          _exp(id: 'f1', cents: 500, category: 'coffee', date: DateTime(2026, 5, 1)),
          _exp(id: 'f2', cents: 500, category: 'food', date: DateTime(2026, 5, 2)),
        ]),
      );
      await tester.pumpAndSettle();
      expect(find.text('Χωρίς καταγραφές για την περίοδο'), findsOneWidget);
      expect(
        find.textContaining('Εξαιρέθηκαν 2 μελλοντικές καταχωρήσεις'),
        findsOneWidget,
      );

      // 5. Rapid period switch during active load: clears stale metrics and shows only latest selection.
      await tester.tap(find.byKey(const ValueKey('habits_period_last30Days')));
      await tester.pump();
      expect(find.text('Χωρίς καταγραφές για την περίοδο'), findsNothing);
      expect(find.text('Φόρτωση συνηθειών δαπανών…'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('habits_period_last7Days')));
      await tester.pump();
      expect(completers, hasLength(3)); // Still single-flight!

      // Resolve stale last30Days request -> discarded; triggers coalesced last7Days request.
      completers[2].complete(
        _snapshot(
          HabitsPeriod.resolve(
            kind: HabitsPeriodKind.last30Days,
            referenceDate: DateTime(2026, 4, 15),
          ),
          [_exp(id: 'stale', cents: 99900, category: 'food', date: DateTime(2026, 4, 1))],
        ),
      );
      await tester.pump();
      expect(completers, hasLength(4));
      expect(find.text('999 €'), findsNothing);

      // Resolve latest last7Days request -> displayed!
      completers[3].complete(
        _snapshot(
          HabitsPeriod.resolve(
            kind: HabitsPeriodKind.last7Days,
            referenceDate: DateTime(2026, 4, 15),
          ),
          [
            _exp(id: 'k1', cents: 450, category: 'coffee', date: DateTime(2026, 4, 14)),
          ],
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('4,50 €'), findsWidgets);
      expect(find.text('999 €'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('HabitsPage — ownership, disposal, rebuild stability, and full-stack integration', () {
    testWidgets('creates controller once across rebuilds, disposes cleanly on removal, and keeps caller DB open', (tester) async {
      final deps = await tester.runAsync(
        () => AppDependencies.open(
          factory: databaseFactoryFfi,
          path: inMemoryDatabasePath,
        ),
      );
      addTearDown(deps!.close);

      var createdCount = 0;
      var loadCalls = 0;
      late HabitsController owned;
      final pending = Completer<HabitsSnapshot>();

      Widget buildHost(int counter) => MaterialApp(
        theme: OvoloTheme.light,
        home: Scaffold(
          body: Column(
            children: [
              Text('rebuild-$counter'),
              Expanded(
                child: HabitsPage(
                  createController: () {
                    createdCount++;
                    owned = HabitsController(
                      loadSnapshot: (_) {
                        loadCalls++;
                        return pending.future;
                      },
                      now: () => DateTime(2026, 4, 15),
                    );
                    return owned;
                  },
                ),
              ),
            ],
          ),
        ),
      );

      await tester.pumpWidget(buildHost(1));
      expect(createdCount, 1);
      expect(loadCalls, 1);

      // Parent rebuild does NOT recreate controller or re-trigger initial load.
      await tester.pumpWidget(buildHost(2));
      expect(createdCount, 1);
      expect(loadCalls, 1);

      // Removing HabitsPage disposes owned controller cleanly; late completion causes no error.
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: SizedBox.shrink())),
      );
      expect(owned.isDisposed, isTrue);
      pending.complete(
        _snapshot(
          HabitsPeriod.resolve(
            kind: HabitsPeriodKind.currentMonth,
            referenceDate: DateTime(2026, 4, 15),
          ),
          const [],
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);

      // Caller-owned database remains usable after HabitsPage.fromDependencies disposal.
      await tester.pumpWidget(
        MaterialApp(
          theme: OvoloTheme.light,
          home: Scaffold(
            body: HabitsPage.fromDependencies(
              dependencies: deps,
              now: () => DateTime(2026, 4, 15),
            ),
          ),
        ),
      );
      await tester.runAsync(() async {
        await Future<void>.delayed(const Duration(milliseconds: 20));
      });
      await tester.pump();
      await tester.pumpWidget(
        const MaterialApp(home: Scaffold(body: SizedBox.shrink())),
      );
      final rowsAfterDispose = await tester.runAsync(() => deps.expenses.getAll());
      expect(rowsAfterDispose, isEmpty);
    });

    testWidgets('integrates real HabitsSnapshotLoader, calculator, insights engine, controller, and HabitsPage end-to-end', (tester) async {
      final expenses = <Expense>[
        // Previous comparable window (Mar 1..15): 30 € across 3 expenses.
        _exp(id: 'p1', cents: 1000, category: 'food', merchant: 'Π1', date: DateTime(2026, 3, 2)),
        _exp(id: 'p2', cents: 1000, category: 'supermarket', merchant: 'Π2', date: DateTime(2026, 3, 6)),
        _exp(id: 'p3', cents: 1000, category: 'coffee', merchant: 'Π3', date: DateTime(2026, 3, 12)),
        // Current window (Apr 1..15): 45 € (+50%, +15 €), 4 small coffee expenses at Φούρνος.
        _exp(id: 'c1', cents: 300, category: 'coffee', merchant: 'Φούρνος Πλατείας', date: DateTime(2026, 4, 1)),
        _exp(id: 'c2', cents: 300, category: 'coffee', merchant: 'Φούρνος Πλατείας', date: DateTime(2026, 4, 3)),
        _exp(id: 'c3', cents: 400, category: 'coffee', merchant: 'Φούρνος Πλατείας', date: DateTime(2026, 4, 6)),
        _exp(id: 'c4', cents: 500, category: 'coffee', merchant: 'Φούρνος Πλατείας', date: DateTime(2026, 4, 10)),
        _exp(id: 'c5', cents: 3000, category: 'supermarket', merchant: 'Μάρκετ', date: DateTime(2026, 4, 12)),
      ];

      final loader = HabitsSnapshotLoader(
        expenseSource: RepositoryHabitsExpenseSource.fromReader(
          () async => expenses,
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          theme: OvoloTheme.light,
          home: Scaffold(
            body: HabitsPage(
              createController: () => HabitsController.fromLoader(
                loader,
                now: () => DateTime(2026, 4, 15),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Συνήθειες & Παρατηρήσεις'), findsOneWidget);
      expect(find.text('45 €'), findsWidgets);
      await tester.scrollUntilVisible(find.text('Συμπεριφορικές παρατηρήσεις'), 200);
      expect(find.textContaining('αυξημένο κατά 50% (15 €)'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Φούρνος Πλατείας'), 200);
      expect(find.text('Φούρνος Πλατείας'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('HabitsScreen — responsive accessibility at 280dp/320dp and 1.0x/2.0x/3.0x font scales', () {
    for (final (width, scale) in [
      (280.0, 1.0),
      (280.0, 2.0),
      (280.0, 3.0),
      (320.0, 2.0),
      (320.0, 3.0),
    ]) {
      testWidgets('renders populated screen without overflow at width $width and textScale $scale', (tester) async {
        tester.view.physicalSize = Size(width, 800);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);

        final period = HabitsPeriod.resolve(
          kind: HabitsPeriodKind.currentMonth,
          referenceDate: DateTime(2026, 3, 31),
        );
        final expenses = <Expense>[
          _exp(id: 'p1', cents: 100000, category: 'food', merchant: 'Παλιό', date: DateTime(2026, 2, 1)),
          _exp(id: 'p2', cents: 100000, category: 'supermarket', merchant: 'Παλιό 2', date: DateTime(2026, 2, 10)),
          _exp(id: 'p3', cents: 100000, category: 'coffee', merchant: 'Παλιό 3', date: DateTime(2026, 2, 20)),
          _exp(
            id: 'c1',
            cents: 350,
            category: 'coffee',
            merchant: 'Εξαιρετικά Μεγάλη Ελληνική Ονομασία Καταστήματος Καφέ και Αρτοσκευασμάτων',
            date: DateTime(2026, 3, 1),
          ),
          _exp(
            id: 'c2',
            cents: 350,
            category: 'coffee',
            merchant: 'Εξαιρετικά Μεγάλη Ελληνική Ονομασία Καταστήματος Καφέ και Αρτοσκευασμάτων',
            date: DateTime(2026, 3, 5),
          ),
          _exp(
            id: 'c3',
            cents: 350,
            category: 'coffee',
            merchant: 'Εξαιρετικά Μεγάλη Ελληνική Ονομασία Καταστήματος Καφέ και Αρτοσκευασμάτων',
            date: DateTime(2026, 3, 10),
          ),
          _exp(
            id: 'c4',
            cents: 350,
            category: 'coffee',
            merchant: 'Εξαιρετικά Μεγάλη Ελληνική Ονομασία Καταστήματος Καφέ και Αρτοσκευασμάτων',
            date: DateTime(2026, 3, 15),
          ),
          _exp(id: 'c5', cents: 50000000, category: 'supermarket', merchant: 'Μεγάλο Μάρκετ', date: DateTime(2026, 3, 20)),
          _exp(id: 'f1', cents: 1000, category: 'food', merchant: 'Μελλοντικό', date: DateTime(2026, 4, 5)),
        ];

        final controller = HabitsController(
          loadSnapshot: (p) async => _snapshot(p, expenses),
          now: () => DateTime(2026, 3, 31),
        );
        addTearDown(controller.dispose);
        await controller.load();

        await tester.pumpWidget(
          MaterialApp(
            theme: OvoloTheme.light,
            home: MediaQuery(
              data: MediaQueryData(
                size: Size(width, 800),
                textScaler: TextScaler.linear(scale),
              ),
              child: Scaffold(body: HabitsScreen(controller: controller)),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        // Verify top-level heading has header semantics.
        final titleSemantics = tester.getSemantics(
          find.text('Συνήθειες & Παρατηρήσεις'),
        );
        expect(titleSemantics.flagsCollection.isHeader, isTrue);

        // Scroll through the entire screen to ensure every section renders cleanly without overflow.
        await tester.scrollUntilVisible(
          find.text('Επαναλαμβανόμενες ονομασίες εμπόρων'),
          400,
          maxScrolls: 150,
        );
        expect(tester.takeException(), isNull);
        await tester.scrollUntilVisible(
          find.text(
            'Εξαιρετικά Μεγάλη Ελληνική Ονομασία Καταστήματος Καφέ και Αρτοσκευασμάτων',
          ),
          400,
          maxScrolls: 60,
        );
        expect(tester.takeException(), isNull);
        expect(
          find.text(
            'Εξαιρετικά Μεγάλη Ελληνική Ονομασία Καταστήματος Καφέ και Αρτοσκευασμάτων',
          ),
          findsOneWidget,
        );
        expect(period.isTruncatedForEqualDuration, isTrue);
      });
    }
  });
}
