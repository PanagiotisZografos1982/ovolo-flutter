import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ovolo/core/app/app_dependencies.dart';
import 'package:ovolo/core/models/expense.dart';
import 'package:ovolo/core/models/expense_draft.dart';
import 'package:ovolo/core/models/expense_entry_method.dart';
import 'package:ovolo/core/theme/ovolo_colors.dart';
import 'package:ovolo/core/theme/ovolo_theme.dart';
import 'package:ovolo/core/widgets/ovolo_button.dart';
import 'package:ovolo/features/expense_entry/widgets/expense_date_field.dart';
import 'package:ovolo/features/expense_history/edit_expense_screen.dart';
import 'package:ovolo/features/expense_history/expense_history_screen.dart';
import 'package:ovolo/features/expense_history/widgets/expense_list_item.dart';
import 'package:ovolo/features/expense_history/widgets/month_total_card.dart';
import 'package:ovolo/features/gamification/monthly_overview_screen.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

Expense _expense(String id, String merchant, int cents, DateTime date) {
  final created = DateTime.utc(date.year, date.month, date.day, 9);
  return Expense.fromDraft(
    draft: ExpenseDraft(
      entryMethod: ExpenseEntryMethod.manual,
      amountCents: cents,
      merchant: merchant,
      categoryId: 'coffee',
      date: date,
    ),
    id: id,
    createdAt: created,
    updatedAt: created,
  );
}

void main() {
  sqfliteFfiInit();

  final now = DateTime(2026, 6, 15, 12);
  const unavailable = 'Η βάση δεδομένων δεν είναι διαθέσιμη.';
  const loading = 'Φόρτωση…';
  const failure = 'Αδυναμία φόρτωσης εξόδων.';
  const empty = 'Δεν υπάρχουν έξοδα για αυτόν τον μήνα.';

  // Newest first, as the repository returns them.
  final june = [
    _expense('a', 'Καφενείο', 570, DateTime(2026, 6, 15)),
    _expense('b', 'Φούρνος', 300, DateTime(2026, 6, 15)),
    _expense('c', 'Ταβέρνα', 2000, DateTime(2026, 6, 14)),
    _expense('d', 'Περίπτερο', 130, DateTime(2026, 6, 3)),
  ];
  final may = [_expense('m', 'Βιβλιοπωλείο', 1200, DateTime(2026, 5, 20))];

  final screen = find.byType(ExpenseHistoryScreen);
  final card = find.byType(MonthTotalCard);
  final list = find.byType(ListView);
  final previousMonth = find.byTooltip('Προηγούμενος μήνας');
  final nextMonth = find.byTooltip('Επόμενος μήνας');

  Future<List<Expense>> loadSample(int year, int month) async =>
      switch ((year, month)) {
        (2026, 6) => june,
        (2026, 5) => may,
        _ => [],
      };

  Future<void> mount(
    WidgetTester tester, {
    AppDependencies? dependencies,
    Future<List<Expense>> Function(int year, int month)? load,
    Future<void> Function(String id)? delete,
  }) => tester.pumpWidget(
    MaterialApp(
      theme: OvoloTheme.light,
      home: Scaffold(
        body: ExpenseHistoryScreen(
          dependencies: dependencies,
          now: now,
          loadExpenses: load,
          deleteExpense: delete,
        ),
      ),
    ),
  );

  void setView(WidgetTester tester, Size size, {double textScale = 1}) {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = size;
    tester.platformDispatcher.textScaleFactorTestValue = textScale;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  /// Swipes the row away and confirms the dialog.
  Future<void> swipeAndConfirm(WidgetTester tester, String merchant) async {
    await tester.fling(find.text(merchant), const Offset(-600, 0), 1000);
    await tester.pumpAndSettle();
    await tap(tester, find.widgetWithText(TextButton, 'Διαγραφή'));
  }

  void expectTotal(WidgetTester tester, int cents, int count) {
    final widget = tester.widget<MonthTotalCard>(card);
    expect(widget.totalCents, cents);
    expect(widget.count, count);
  }

  List<String> merchants(WidgetTester tester) => [
    for (final item in tester.widgetList<ExpenseListItem>(
      find.byType(ExpenseListItem),
    ))
      item.expense.merchant,
  ];

  group('list', () {
    testWidgets('starts at the current month, grouped by day', (tester) async {
      setView(tester, const Size(375, 812));
      await mount(tester, load: loadSample);
      await tester.pumpAndSettle();

      expect(find.text('Ιούνιος 2026'), findsOneWidget);
      expect(merchants(tester), [
        'Καφενείο',
        'Φούρνος',
        'Ταβέρνα',
        'Περίπτερο',
      ]);
      // One header per day, each above the first expense of that day.
      final order = [
        'Σήμερα',
        'Καφενείο',
        'Φούρνος',
        'Χθες',
        'Ταβέρνα',
        '3/6/2026',
        'Περίπτερο',
      ];
      final tops = [
        for (final text in order) tester.getTopLeft(find.text(text)).dy,
      ];
      expect(tops, [...tops]..sort());
      for (final header in ['Σήμερα', 'Χθες', '3/6/2026']) {
        expect(
          tester.getSemantics(find.text(header)),
          isSemantics(label: header, isHeader: true),
        );
      }
      expectTotal(tester, 3000, 4);
    });

    testWidgets('yesterday can be in the previous month', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ExpenseHistoryScreen(
              dependencies: null,
              now: DateTime(2026, 6),
              loadExpenses: (_, month) async => month == 5
                  ? [_expense('m', 'Φούρνος', 300, DateTime(2026, 5, 31))]
                  : [],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tap(tester, previousMonth);

      expect(find.text('Χθες'), findsOneWidget);
    });

    testWidgets('changes month and never goes past the current one', (
      tester,
    ) async {
      await mount(tester, load: loadSample);
      await tester.pumpAndSettle();
      final next = find.widgetWithIcon(IconButton, Icons.chevron_right);
      expect(tester.widget<IconButton>(next).onPressed, isNull);

      await tap(tester, previousMonth);
      expect(find.text('Μάιος 2026'), findsOneWidget);
      expect(merchants(tester), ['Βιβλιοπωλείο']);
      expect(find.text('20/5/2026'), findsOneWidget);
      expectTotal(tester, 1200, 1);

      await tap(tester, nextMonth);
      expect(find.text('Ιούνιος 2026'), findsOneWidget);
      expectTotal(tester, 3000, 4);
    });

    testWidgets('ignores a late answer for another month', (tester) async {
      final gates = <int, Completer<List<Expense>>>{};
      await mount(
        tester,
        load: (_, month) => (gates[month] = Completer()).future,
      );
      await tap(tester, previousMonth);

      gates[5]!.complete(may);
      await tester.pumpAndSettle();
      gates[6]!.complete(june);
      await tester.pumpAndSettle();

      expect(find.text('Μάιος 2026'), findsOneWidget);
      expect(merchants(tester), ['Βιβλιοπωλείο']);
      expectTotal(tester, 1200, 1);
    });

    testWidgets('ignores a late failure for another month', (tester) async {
      final gates = <int, Completer<List<Expense>>>{};
      await mount(
        tester,
        load: (_, month) => (gates[month] = Completer()).future,
      );
      await tap(tester, previousMonth);

      gates[6]!.completeError(StateError('late'));
      await tester.pumpAndSettle();
      expect(find.text(loading), findsOneWidget);
      gates[5]!.complete(may);
      await tester.pumpAndSettle();
      expect(merchants(tester), ['Βιβλιοπωλείο']);
    });
  });

  group('states', () {
    testWidgets('no database', (tester) async {
      await mount(tester);
      await tester.pumpAndSettle();
      expect(find.text(unavailable), findsOneWidget);
      expect(card, findsNothing);
    });

    testWidgets('loading keeps the month buttons and hides the total', (
      tester,
    ) async {
      final requested = <int>[];
      await mount(
        tester,
        load: (_, month) {
          requested.add(month);
          return Completer<List<Expense>>().future;
        },
      );
      await tester.pumpAndSettle();
      expect(find.text(loading), findsOneWidget);
      expect(card, findsNothing);

      await tap(tester, previousMonth);
      expect(find.text(loading), findsOneWidget);
      expect(requested, [6, 5]);
    });

    testWidgets('an error can be retried', (tester) async {
      var fail = true;
      await mount(
        tester,
        load: (year, month) =>
            fail ? throw StateError('disk') : loadSample(year, month),
      );
      await tester.pumpAndSettle();
      expect(find.text(failure), findsOneWidget);
      expect(card, findsNothing);

      final retry = find.widgetWithText(OvoloButton, 'Δοκιμή ξανά');
      await tap(tester, retry);
      expect(find.text(failure), findsOneWidget);

      fail = false;
      await tap(tester, retry);
      expect(find.text(failure), findsNothing);
      expectTotal(tester, 3000, 4);
    });

    testWidgets('the month can change after an error', (tester) async {
      await mount(
        tester,
        load: (year, month) =>
            month == 6 ? throw StateError('disk') : loadSample(year, month),
      );
      await tester.pumpAndSettle();
      expect(find.text(failure), findsOneWidget);

      await tap(tester, previousMonth);
      expect(find.text(failure), findsNothing);
      expect(merchants(tester), ['Βιβλιοπωλείο']);
    });

    testWidgets('an empty month shows a message and a zero total', (
      tester,
    ) async {
      await mount(tester, load: (_, _) async => []);
      await tester.pumpAndSettle();
      expect(find.text(empty), findsOneWidget);
      expectTotal(tester, 0, 0);
    });

    testWidgets('an answer after leaving the screen is ignored', (
      tester,
    ) async {
      final gate = Completer<List<Expense>>();
      await mount(tester, load: (_, _) => gate.future);
      await tester.pumpWidget(const SizedBox());
      gate.complete(june);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });

  group('delete', () {
    testWidgets('updates the list, the headers and the total', (tester) async {
      setView(tester, const Size(375, 812));
      final deleted = <String>[];
      var loads = 0;
      await mount(
        tester,
        load: (year, month) {
          loads++;
          return loadSample(year, month);
        },
        delete: (id) async => deleted.add(id),
      );
      await tester.pumpAndSettle();

      await swipeAndConfirm(tester, 'Ταβέρνα');

      expect(deleted, ['c']);
      expect(merchants(tester), ['Καφενείο', 'Φούρνος', 'Περίπτερο']);
      expect(find.text('Χθες'), findsNothing);
      expect(find.text('Σήμερα'), findsOneWidget);
      expectTotal(tester, 1000, 3);
      expect(loads, 1);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the last expense leaves the empty state', (tester) async {
      await mount(
        tester,
        load: (_, _) async => [june.first],
        delete: (_) async {},
      );
      await tester.pumpAndSettle();

      await swipeAndConfirm(tester, 'Καφενείο');

      expect(find.text(empty), findsOneWidget);
      expect(find.text('Σήμερα'), findsNothing);
      expectTotal(tester, 0, 0);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a failure keeps the expense', (tester) async {
      setView(tester, const Size(375, 812));
      await mount(
        tester,
        load: loadSample,
        delete: (_) async => throw StateError('disk'),
      );
      await tester.pumpAndSettle();

      await swipeAndConfirm(tester, 'Ταβέρνα');

      expect(find.text('Η διαγραφή απέτυχε. Δοκιμάστε ξανά.'), findsOneWidget);
      expectTotal(tester, 3000, 4);
    });

    testWidgets('the gap between rows stays outside the red background', (
      tester,
    ) async {
      setView(tester, const Size(375, 812));
      await mount(tester, load: loadSample);
      await tester.pumpAndSettle();
      final first = tester.getRect(find.byType(ExpenseListItem).at(0));
      final second = tester.getRect(find.byType(ExpenseListItem).at(1));
      expect(second.top - first.bottom, 8);

      final gesture = await tester.startGesture(first.center);
      await gesture.moveBy(const Offset(-40, 0));
      await gesture.moveBy(const Offset(-100, 0));
      await tester.pump();

      final red = find.byWidgetPredicate(
        (widget) =>
            widget is Container &&
            widget.decoration is BoxDecoration &&
            (widget.decoration! as BoxDecoration).color == OvoloColors.danger,
      );
      final background = tester.getRect(red);
      expect(background.top, first.top);
      expect(background.bottom, first.bottom);
      await gesture.up();
      await tester.pumpAndSettle();
    });
  });

  testWidgets('the total opens the overview of the current month', (
    tester,
  ) async {
    await mount(tester, load: loadSample);
    await tester.pumpAndSettle();
    await tap(tester, card);

    expect(find.byType(MonthlyOverviewScreen), findsOneWidget);
    expect(find.text('Ιούνιος 2026'), findsOneWidget);
  });

  testWidgets('the total opens the overview of the selected past month', (
    tester,
  ) async {
    await mount(tester, load: loadSample);
    await tester.pumpAndSettle();
    await tap(tester, previousMonth);
    await tap(tester, previousMonth);
    await tap(tester, card);

    expect(find.byType(MonthlyOverviewScreen), findsOneWidget);
    expect(find.text('Απρίλιος 2026'), findsOneWidget);
  });

  group('layout', () {
    testWidgets('the total stays at the bottom on 375x812', (tester) async {
      setView(tester, const Size(375, 812));
      await mount(
        tester,
        load: (_, _) async => [
          for (var i = 0; i < 20; i++)
            _expense('$i', 'Κατάστημα $i', 100, DateTime(2026, 6, 10)),
        ],
      );
      await tester.pumpAndSettle();
      expect(find.descendant(of: list, matching: card), findsNothing);
      final before = tester.getRect(card);
      expect(before.left, 24);
      expect(before.right, 375 - 24);
      expect(before.bottom, 812 - 16);
      expect(tester.getRect(list).bottom, lessThanOrEqualTo(before.top));

      await tester.drag(list, const Offset(0, -300));
      await tester.pumpAndSettle();
      expect(find.text('Κατάστημα 0').hitTestable(), findsNothing);
      expect(tester.getRect(card), before);
    });

    testWidgets('the total scrolls on 320x568 with double text size', (
      tester,
    ) async {
      setView(tester, const Size(320, 568), textScale: 2);
      await mount(tester, load: loadSample);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(card.hitTestable(), findsNothing);

      await tester.scrollUntilVisible(
        card,
        200,
        scrollable: find.descendant(
          of: list,
          matching: find.byType(Scrollable),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.descendant(of: list, matching: card), findsOneWidget);
      expectTotal(tester, 3000, 4);
      await tester.ensureVisible(card);
      await tap(tester, card);
      expect(find.byType(MonthlyOverviewScreen), findsOneWidget);
    });

    testWidgets('every other state fits 320x568 with double text size', (
      tester,
    ) async {
      setView(tester, const Size(320, 568), textScale: 2);
      await mount(tester);
      expect(tester.takeException(), isNull);

      // The state above had no loader, so start with a new screen.
      await tester.pumpWidget(const SizedBox());
      await mount(
        tester,
        load: (_, month) => switch (month) {
          6 => throw StateError('disk'),
          5 => Future.value([]),
          _ => Completer<List<Expense>>().future,
        },
      );
      await tester.pumpAndSettle();
      expect(find.text(failure), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tap(tester, previousMonth);
      expect(find.text(empty), findsOneWidget);
      await tester.drag(list, const Offset(0, -600));
      await tester.pumpAndSettle();
      expect(find.descendant(of: list, matching: card), findsOneWidget);
      expect(tester.getRect(card).bottom, lessThanOrEqualTo(568));
      expect(tester.takeException(), isNull);

      await tap(tester, previousMonth);
      expect(find.text(loading), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('real database', () {
    /// Lets the real database work finish until [done] returns true.
    Future<void> waitUntil(WidgetTester tester, bool Function() done) async {
      await tester.runAsync(() async {
        for (var attempt = 0; attempt < 100 && !done(); attempt++) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
          await tester.pump();
        }
      });
      await tester.pumpAndSettle();
      expect(done(), isTrue);
    }

    bool shows(Finder finder) => finder.evaluate().isNotEmpty;

    /// Shows two June expenses stored in an in-memory database.
    Future<AppDependencies> start(WidgetTester tester) async {
      setView(tester, const Size(375, 812));
      final deps = await tester.runAsync(
        () => AppDependencies.open(
          factory: databaseFactoryFfi,
          path: inMemoryDatabasePath,
        ),
      );
      addTearDown(deps!.close);
      await tester.runAsync(() async {
        await deps.expenses.insert(june[0]);
        await deps.expenses.insert(june[2]);
        await mount(tester, dependencies: deps);
      });
      await waitUntil(tester, () => shows(card));
      expect(merchants(tester), ['Καφενείο', 'Ταβέρνα']);
      expectTotal(tester, 2570, 2);
      return deps;
    }

    Future<void> save(WidgetTester tester) async {
      final submit = find.widgetWithText(OvoloButton, 'Αποθήκευση αλλαγών');
      await tester.ensureVisible(submit);
      await tester.pumpAndSettle();
      await tester.runAsync(() => tester.tap(submit));
    }

    int total(WidgetTester tester) =>
        shows(card) ? tester.widget<MonthTotalCard>(card).totalCents : -1;

    testWidgets('an edited amount updates the row and the total', (
      tester,
    ) async {
      await start(tester);
      await tap(tester, find.text('Καφενείο'));
      expect(find.byType(EditExpenseScreen), findsOneWidget);
      await tester.enterText(find.byType(TextField).at(0), '6,20');
      await save(tester);
      await waitUntil(tester, () => total(tester) == 2620);

      expect(find.byType(EditExpenseScreen), findsNothing);
      expect(find.text('6,20 €'), findsOneWidget);
      expect(find.text('5,70 €'), findsNothing);
      expectTotal(tester, 2620, 2);
    });

    testWidgets('an expense moved to another month leaves this one', (
      tester,
    ) async {
      await start(tester);
      await tap(tester, find.text('Καφενείο'));
      tester
          .widget<ExpenseDateField>(find.byType(ExpenseDateField))
          .onChanged(DateTime(2026, 5, 20));
      await tester.pumpAndSettle();
      await save(tester);
      await waitUntil(tester, () => total(tester) == 2000);

      expect(merchants(tester), ['Ταβέρνα']);
      expect(find.text('Σήμερα'), findsNothing);

      await tester.runAsync(() => tester.tap(previousMonth));
      await waitUntil(tester, () => total(tester) == 570);
      expect(merchants(tester), ['Καφενείο']);
      expect(find.text('20/5/2026'), findsOneWidget);
    });

    testWidgets('closing the edit without saving also reloads', (tester) async {
      final deps = await start(tester);
      await tap(tester, find.text('Καφενείο'));
      await tester.runAsync(() => deps.expenses.deleteById('a'));

      await tester.runAsync(() => tester.tap(find.byType(BackButton)));
      await tester.pump();
      // The old list stays until the new one arrives.
      expect(find.text(loading, skipOffstage: false), findsNothing);
      await waitUntil(tester, () => total(tester) == 2000);
      expect(merchants(tester), ['Ταβέρνα']);
    });

    testWidgets('deletes, even when the expense is already gone', (
      tester,
    ) async {
      final deps = await start(tester);
      // Someone else deletes one of the two first.
      await tester.runAsync(() => deps.expenses.deleteById('a'));

      for (final (merchant, left) in [('Καφενείο', 2000), ('Ταβέρνα', 0)]) {
        await tester.fling(find.text(merchant), const Offset(-600, 0), 1000);
        await tester.pumpAndSettle();
        await tester.runAsync(
          () => tester.tap(find.widgetWithText(TextButton, 'Διαγραφή')),
        );
        await waitUntil(tester, () => total(tester) == left);
      }

      expect(screen, findsOneWidget);
      expect(find.text(empty), findsOneWidget);
      expect(await tester.runAsync(deps.expenses.getAll), isEmpty);
      expect(tester.takeException(), isNull);
    });
  });
}
