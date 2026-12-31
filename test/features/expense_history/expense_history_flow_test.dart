import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ovolo/core/app/app_dependencies.dart';
import 'package:ovolo/core/app/app_shell.dart';
import 'package:ovolo/core/models/expense.dart';
import 'package:ovolo/core/models/expense_draft.dart';
import 'package:ovolo/core/models/expense_entry_method.dart';
import 'package:ovolo/core/widgets/ovolo_button.dart';
import 'package:ovolo/features/dashboard/dashboard_screen.dart';
import 'package:ovolo/features/expense_history/edit_expense_screen.dart';
import 'package:ovolo/features/expense_history/expense_history_screen.dart';
import 'package:ovolo/features/expense_history/widgets/expense_list_item.dart';
import 'package:ovolo/features/expense_history/widgets/month_total_card.dart';
import 'package:ovolo/main.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();

  final dashboard = find.byType(DashboardScreen);
  final history = find.byType(ExpenseHistoryScreen);

  /// The shell reads the real clock, so the expenses belong to today.
  Expense expense(String id, String merchant, int cents, String category) {
    final now = DateTime.now();
    return Expense.fromDraft(
      draft: ExpenseDraft(
        entryMethod: ExpenseEntryMethod.manual,
        amountCents: cents,
        merchant: merchant,
        categoryId: category,
        date: now,
      ),
      id: id,
      createdAt: now.toUtc(),
      updatedAt: now.toUtc(),
    );
  }

  /// Lets the real database work finish until [finder] matches.
  Future<void> waitFor(WidgetTester tester, Finder finder) async {
    await tester.runAsync(() async {
      for (var attempt = 0; attempt < 100; attempt++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
        await tester.pump();
        if (finder.evaluate().isNotEmpty) return;
      }
    });
    await tester.pumpAndSettle();
    expect(finder, findsOneWidget);
  }

  Finder within(Finder parent, String text) =>
      find.descendant(of: parent, matching: find.text(text));

  Finder historyTotal(String total) =>
      within(find.byType(MonthTotalCard), total);

  Future<void> select(WidgetTester tester, AppDestination destination) =>
      tester.runAsync(
        () => tester.tap(
          find.widgetWithText(NavigationDestination, destination.label),
        ),
      );

  testWidgets('an edit and a deletion reach the history and the Dashboard', (
    tester,
  ) async {
    final deps = await tester.runAsync(
      () => AppDependencies.open(
        factory: databaseFactoryFfi,
        path: inMemoryDatabasePath,
      ),
    );
    addTearDown(deps!.close);
    await tester.runAsync(() async {
      await deps.expenses.insert(expense('a', 'Καφενείο', 570, 'coffee'));
      await deps.expenses.insert(expense('b', 'Αγορά', 3240, 'supermarket'));
      await deps.expenses.insert(expense('c', 'Ταβέρνα', 1200, 'food'));
      await tester.pumpWidget(MyApp(dependencies: deps));
    });
    await waitFor(tester, within(dashboard, '50,10 €'));

    await select(tester, AppDestination.expenses);
    await waitFor(tester, historyTotal('50,10 €'));
    expect(find.widgetWithText(AppBar, 'Ιστορικό'), findsOneWidget);
    expect(find.byType(ExpenseListItem), findsNWidgets(3));

    // Changes the coffee from 5,70 € to 6,20 €.
    await tester.tap(find.text('Καφενείο'));
    await tester.pumpAndSettle();
    expect(find.byType(EditExpenseScreen), findsOneWidget);
    await tester.enterText(find.byType(TextField).at(0), '6,20');
    final submit = find.widgetWithText(OvoloButton, 'Αποθήκευση αλλαγών');
    await tester.ensureVisible(submit);
    await tester.pumpAndSettle();
    await tester.runAsync(() => tester.tap(submit));
    await waitFor(tester, historyTotal('50,60 €'));
    expect(find.byType(EditExpenseScreen), findsNothing);
    expect(within(history, '6,20 €'), findsOneWidget);

    // Deletes the taverna.
    await tester.fling(find.text('Ταβέρνα'), const Offset(-600, 0), 1000);
    await tester.pumpAndSettle();
    await tester.runAsync(
      () => tester.tap(find.widgetWithText(TextButton, 'Διαγραφή')),
    );
    await waitFor(tester, historyTotal('38,60 €'));
    expect(find.text('Ταβέρνα'), findsNothing);
    expect(find.byType(ExpenseListItem), findsNWidgets(2));

    await select(tester, AppDestination.dashboard);
    await waitFor(tester, within(dashboard, '38,60 €'));
    expect(history, findsNothing);
    expect(within(dashboard, '6,20 €'), findsOneWidget);
    expect(find.text('Ταβέρνα'), findsNothing);

    final stored = await tester.runAsync(deps.expenses.getAll);
    expect(
      {for (final expense in stored!) expense.id: expense.amountCents},
      {'a': 620, 'b': 3240},
    );
    expect(tester.takeException(), isNull);
  });
}
