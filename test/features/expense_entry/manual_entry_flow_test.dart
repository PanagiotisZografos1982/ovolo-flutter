import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ovolo/core/app/app_dependencies.dart';
import 'package:ovolo/core/app/app_shell.dart';
import 'package:ovolo/core/widgets/ovolo_button.dart';
import 'package:ovolo/features/expense_entry/manual_entry_screen.dart';
import 'package:ovolo/features/expense_entry/widgets/expense_action_tile.dart';
import 'package:ovolo/features/expense_entry/widgets/expense_date_field.dart';
import 'package:ovolo/features/expense_entry/widgets/new_expense_sheet.dart';
import 'package:ovolo/main.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();

  const emptyMessage = 'Δεν υπάρχουν καταχωρημένα έξοδα.';
  final sheet = find.byType(NewExpenseSheet);
  final screen = find.byType(ManualEntryScreen);

  /// Lets the real database work finish until [finder] matches.
  Future<void> waitFor(WidgetTester tester, Finder finder) async {
    await tester.runAsync(() async {
      for (var attempt = 0; attempt < 100; attempt++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
        await tester.pump();
        if (finder.evaluate().isNotEmpty) return;
      }
    });
    expect(finder, findsOneWidget);
  }

  /// Starts the app on an empty in-memory database.
  Future<AppDependencies> start(WidgetTester tester) async {
    final deps = await tester.runAsync(
      () => AppDependencies.open(
        factory: databaseFactoryFfi,
        path: inMemoryDatabasePath,
      ),
    );
    addTearDown(deps!.close);
    await tester.runAsync(() => tester.pumpWidget(MyApp(dependencies: deps)));
    await waitFor(tester, find.text(emptyMessage));
    return deps;
  }

  Future<void> openSheet(WidgetTester tester) async {
    await tester.tap(
      find.widgetWithText(
        NavigationDestination,
        AppDestination.addExpense.label,
      ),
    );
    await tester.pumpAndSettle();
    expect(sheet, findsOneWidget);
  }

  Future<void> tapVisible(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  int selectedIndex(WidgetTester tester) =>
      tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex;

  testWidgets('a saved coffee appears on the Dashboard', (tester) async {
    final deps = await start(tester);
    await openSheet(tester);
    await tester.tap(find.text('Χειροκίνητα'));
    await tester.pumpAndSettle();
    expect(screen, findsOneWidget);

    await tester.enterText(find.byType(TextField).at(0), '5,70');
    await tester.enterText(find.byType(TextField).at(1), 'Καφενείο');
    await tapVisible(
      tester,
      find.descendant(
        of: find.byType(ExpenseDateField),
        matching: find.byType(InkWell),
      ),
    );
    // Accepts the current day.
    final picker = tester.element(find.byType(DatePickerDialog));
    await tester.tap(
      find.descendant(
        of: find.byType(DatePickerDialog),
        matching: find.text(MaterialLocalizations.of(picker).okButtonLabel),
      ),
    );
    await tester.pumpAndSettle();
    await tapVisible(tester, find.byType(DropdownButtonFormField<String>));
    await tester.tap(find.text('Καφές').last);
    await tester.pumpAndSettle();

    final submit = find.widgetWithText(OvoloButton, 'Αποθήκευση καταχώρησης');
    await tester.ensureVisible(submit);
    await tester.pumpAndSettle();
    await tester.runAsync(() => tester.tap(submit));
    // Only the Dashboard shows the category together with the date.
    await waitFor(tester, find.textContaining('Καφές · '));
    await tester.pumpAndSettle();

    expect(screen, findsNothing);
    expect(sheet, findsNothing);
    expect(selectedIndex(tester), AppDestination.dashboard.index);
    expect(find.text('Καφενείο'), findsOneWidget);
    // The monthly total and the expense itself.
    expect(find.text('5,70 €'), findsNWidgets(2));
    expect(find.text(emptyMessage), findsNothing);
    final stored = await tester.runAsync(deps.expenses.getAll);
    expect(stored!.single.amountCents, 570);
    expect(stored.single.categoryId, 'coffee');
  });

  testWidgets('back without saving stays on the new expense sheet', (
    tester,
  ) async {
    final deps = await start(tester);
    await openSheet(tester);
    await tester.tap(find.text('Χειροκίνητα'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).at(0), '5,70');

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();

    expect(screen, findsNothing);
    expect(sheet, findsOneWidget);
    expect(selectedIndex(tester), AppDestination.addExpense.index);
    expect(await tester.runAsync(deps.expenses.getAll), isEmpty);
  });

  testWidgets('cancel returns to the Dashboard', (tester) async {
    await start(tester);
    await openSheet(tester);

    await tester.runAsync(() async {
      await tester.tap(find.text('Ακύρωση'));
      await tester.pump();
    });
    await waitFor(tester, find.text(emptyMessage));

    expect(sheet, findsNothing);
    expect(selectedIndex(tester), AppDestination.dashboard.index);
  });

  testWidgets('only connected entry methods are enabled', (tester) async {
    Map<String, bool> enabledTiles() => {
      for (final tile in tester.widgetList<ExpenseActionTile>(
        find.byType(ExpenseActionTile),
      ))
        tile.label: tile.onTap != null,
    };

    await start(tester);
    await openSheet(tester);
    expect(enabledTiles(), {
      'Φωτογραφία': false,
      'Φωνή': false,
      'Χειροκίνητα': true,
    });

    // Without a database there is nowhere to save.
    await tester.pumpWidget(const MyApp());
    expect(enabledTiles().values, everyElement(isFalse));
    await tester.tap(find.text('Χειροκίνητα'));
    await tester.pumpAndSettle();
    expect(screen, findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the sheet sits right above the navigation bar', (tester) async {
    await tester.pumpWidget(const MyApp());
    await openSheet(tester);

    final bar = tester.getRect(find.byType(NavigationBar));
    final rect = tester.getRect(sheet);
    expect(rect.bottom, bar.top);
    expect(rect.width, bar.width);
    expect(rect.top, greaterThan(tester.getRect(find.byType(AppBar)).bottom));
  });

  testWidgets('scrolls to cancel on 320x568 with double text size', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 568);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    await tester.pumpWidget(const MyApp());
    await openSheet(tester);
    expect(tester.takeException(), isNull);
    // The sheet does not fit, so cancel starts below the visible part.
    final cancel = find.text('Ακύρωση');
    expect(cancel.hitTestable(), findsNothing);

    await tester.drag(sheet, const Offset(0, -400));
    await tester.pumpAndSettle();
    expect(cancel.hitTestable(), findsOneWidget);
    expect(
      tester.getRect(cancel).bottom,
      lessThanOrEqualTo(tester.getRect(find.byType(NavigationBar)).top),
    );

    await tester.tap(cancel);
    await tester.pumpAndSettle();
    expect(selectedIndex(tester), AppDestination.dashboard.index);
    expect(tester.takeException(), isNull);
  });
}
