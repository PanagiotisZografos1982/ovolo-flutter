import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ovolo/core/app/app_dependencies.dart';
import 'package:ovolo/core/app/app_shell.dart';
import 'package:ovolo/core/models/budget.dart';
import 'package:ovolo/core/models/expense.dart';
import 'package:ovolo/core/models/expense_draft.dart';
import 'package:ovolo/core/models/expense_entry_method.dart';
import 'package:ovolo/core/theme/ovolo_colors.dart';
import 'package:ovolo/core/theme/ovolo_theme.dart';
import 'package:ovolo/features/dashboard/dashboard_data.dart';
import 'package:ovolo/features/dashboard/dashboard_screen.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

final month = DateTime(2026, 11);

Expense expense(
  String id,
  int cents,
  String category,
  DateTime date, {
  int created = 1,
}) => Expense.fromDraft(
  draft: ExpenseDraft(
    entryMethod: ExpenseEntryMethod.manual,
    amountCents: cents,
    merchant: id,
    categoryId: category,
    date: date,
  ),
  id: id,
  createdAt: DateTime.utc(2026, 11, 1, 0, created),
  updatedAt: DateTime.utc(2026, 11, 1, 0, created),
);

Budget budget(String? category, int cents, {int month = 11}) => Budget(
  id: category ?? 'total',
  year: 2026,
  month: month,
  categoryId: category,
  monthlyLimitCents: cents,
);

DashboardData empty() => DashboardData(month: month, expenses: [], budgets: []);

void main() {
  sqfliteFfiInit();

  test(
    'monthly totals count only matching dates and configured categories',
    () {
      final data = DashboardData(
        month: month,
        expenses: [
          expense('a', 100, 'coffee', DateTime(2026, 11, 30)),
          expense('b', 200, 'coffee', DateTime(2026, 11, 1)),
          expense('c', 50, 'food', DateTime(2026, 11, 1)),
          expense('old', 999, 'coffee', DateTime(2025, 11, 2)),
          expense('next', 999, 'coffee', DateTime(2026, 12, 1)),
        ],
        budgets: [
          budget(null, 1000),
          budget('coffee', 500),
          budget('supermarket', 300),
          budget('food', 100, month: 10),
        ],
      );
      expect(data.spentCents, 350);
      expect(data.totalBudget!.monthlyLimitCents, 1000);
      expect(data.categoryBudgets.map((b) => b.category.id), [
        'coffee',
        'supermarket',
      ]);
      expect(data.categoryBudgets.map((b) => b.progress.spentCents), [300, 0]);
    },
  );

  test('warning begins at 80 percent and over begins above limit', () {
    for (final (spent, status, fraction) in [
      (0, BudgetStatus.ok, 0.0),
      (79, BudgetStatus.ok, 0.79),
      (80, BudgetStatus.warning, 0.8),
      (100, BudgetStatus.warning, 1.0),
      (101, BudgetStatus.over, 1.0),
    ]) {
      final progress = BudgetProgress(spentCents: spent, limitCents: 100);
      expect(progress.status, status);
      expect(progress.fraction, fraction);
    }
    expect(
      const BudgetProgress(spentCents: 2, limitCents: 3).status,
      BudgetStatus.ok,
    );
    expect(
      const BudgetProgress(spentCents: 3, limitCents: 3).status,
      BudgetStatus.warning,
    );
  });

  test('zero limits produce finite empty or full progress', () {
    const zero = BudgetProgress(spentCents: 0, limitCents: 0);
    const over = BudgetProgress(spentCents: 1, limitCents: 0);
    expect(zero.status, BudgetStatus.ok);
    expect(zero.fraction, 0);
    expect(over.status, BudgetStatus.over);
    expect(over.fraction, 1);
  });

  test('empty data and exact Greek amount formatting', () {
    final data = empty();
    expect(data.spentCents, 0);
    expect(data.totalBudget, isNull);
    expect(data.categoryBudgets, isEmpty);
    expect(data.recentExpenses, isEmpty);
    expect(greekMonth(month), 'Νοέμβριος');
    expect(euro(4), '0,04 €');
    expect(euro(2340), '23,40 €');
    expect(euro(9007199254740993), '90071992547409,93 €');
  });

  test(
    'loads actual repository data and respects recent ordering across months',
    () async {
      final deps = await AppDependencies.open(
        factory: databaseFactoryFfi,
        path: inMemoryDatabasePath,
      );
      addTearDown(deps.close);
      await deps.expenses.insert(
        expense('a', 100, 'coffee', DateTime(2026, 11, 3)),
      );
      await deps.expenses.insert(
        expense('b', 200, 'coffee', DateTime(2026, 11, 3), created: 2),
      );
      await deps.expenses.insert(
        expense('c', 300, 'food', DateTime(2026, 10, 31)),
      );
      await deps.expenses.insert(
        expense('d', 400, 'food', DateTime(2026, 10, 1)),
      );
      await deps.budgets.insert(budget(null, 1000));
      await deps.budgets.insert(budget('coffee', 400));
      final data = await DashboardData.load(deps, month);
      expect(data.spentCents, 300);
      expect(data.totalBudget!.monthlyLimitCents, 1000);
      expect(data.categoryBudgets.single.progress.spentCents, 300);
      expect(data.recentExpenses.map((e) => e.id), ['b', 'a', 'c']);
    },
  );

  Future<void> render(
    WidgetTester tester,
    Future<DashboardData> Function() load,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: OvoloTheme.light,
        home: Scaffold(
          body: DashboardScreen(dependencies: null, loadData: load),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets(
    'renders Greek summary, cards, and recent expenses at reference width',
    (tester) async {
      tester.view.physicalSize = const Size(375, 812);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final data = DashboardData(
        month: month,
        expenses: [
          expense('Merchant A', 100, 'coffee', DateTime(2026, 11, 4)),
          expense('Merchant B', 90, 'supermarket', DateTime(2026, 11, 3)),
          expense('Merchant C', 110, 'food', DateTime(2026, 11, 2)),
          expense('Merchant D', 5, 'coffee', DateTime(2026, 11, 1)),
        ],
        budgets: [
          budget(null, 1000),
          budget('coffee', 200),
          budget('supermarket', 100),
          budget('food', 100),
        ],
      );
      await render(tester, () async => data);
      expect(find.text('Νοέμβριος'), findsOneWidget);
      expect(find.text('3,05 €'), findsOneWidget);
      expect(find.text('από 10 € όριο'), findsOneWidget);
      expect(find.text('Εντός'), findsOneWidget);
      expect(find.text('Κοντά'), findsOneWidget);
      expect(find.text('Ξεπέρασες'), findsOneWidget);
      final bars = tester
          .widgetList<LinearProgressIndicator>(
            find.byType(LinearProgressIndicator),
          )
          .toList();
      expect(bars.map((bar) => bar.color), [
        OvoloColors.success,
        OvoloColors.success,
        OvoloColors.warning,
        OvoloColors.danger,
      ]);
      expect(bars.map((bar) => bar.value), [0.305, 0.525, 0.9, 1.0]);
      expect(find.text('Merchant A'), findsOneWidget);
      await tester.scrollUntilVisible(find.text('Merchant C'), 100);
      expect(find.text('Merchant D'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('missing budget and empty expenses show honest empty states', (
    tester,
  ) async {
    await render(tester, () async => empty());
    expect(find.text('0 €'), findsOneWidget);
    expect(find.text('Δεν έχει οριστεί μηνιαίο όριο'), findsOneWidget);
    expect(
      find.text('Δεν έχουν οριστεί προϋπολογισμοί κατηγοριών.'),
      findsOneWidget,
    );
    expect(find.text('Δεν υπάρχουν καταχωρημένα έξοδα.'), findsOneWidget);
    expect(find.byType(LinearProgressIndicator), findsNothing);
  });

  testWidgets('loading, failed read and retry display correct states', (
    tester,
  ) async {
    final pending = Completer<DashboardData>();
    var calls = 0;
    await render(tester, () {
      calls++;
      return calls == 1 ? pending.future : Future.value(empty());
    });
    expect(find.text('Φόρτωση…'), findsOneWidget);
    pending.completeError(StateError('database read failed'));
    await tester.pumpAndSettle();
    expect(
      find.text('Αδυναμία φόρτωσης εξόδων και προϋπολογισμών.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Δοκιμή ξανά'));
    await tester.pumpAndSettle();
    expect(calls, 2);
    expect(find.text('0 €'), findsOneWidget);
  });
  testWidgets('returning to Dashboard reloads the shared database', (
    tester,
  ) async {
    final deps = await tester.runAsync(
      () => AppDependencies.open(
        factory: databaseFactoryFfi,
        path: inMemoryDatabasePath,
      ),
    );
    addTearDown(deps!.close);

    Future<void> waitForText(String text) async {
      await tester.runAsync(() async {
        for (var attempt = 0; attempt < 100; attempt++) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
          await tester.pump();
          if (find.text(text).evaluate().isNotEmpty) return;
        }
      });
      expect(find.text(text), findsOneWidget);
    }

    await tester.runAsync(() async {
      await tester.pumpWidget(
        MaterialApp(
          theme: OvoloTheme.light,
          home: AppShell(dependencies: deps),
        ),
      );
    });
    await waitForText('Δεν υπάρχουν καταχωρημένα έξοδα.');
    await tester.tap(find.widgetWithText(NavigationDestination, 'Expenses'));
    await tester.pumpAndSettle();
    await tester.runAsync(
      () => deps.expenses.insert(
        expense('New merchant', 1234, 'coffee', DateTime.now()),
      ),
    );
    await tester.tap(find.widgetWithText(NavigationDestination, 'Dashboard'));
    await tester.runAsync(() async {
      await tester.pump();
    });
    await waitForText('New merchant');
    expect(find.text('Δεν υπάρχουν καταχωρημένα έξοδα.'), findsNothing);
    expect(find.text('12,34 €'), findsNWidgets(2));
  });
}
