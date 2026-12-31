import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ovolo/core/app/app_dependencies.dart';
import 'package:ovolo/core/app/app_shell.dart';
import 'package:ovolo/features/expense_entry/widgets/new_expense_sheet.dart';
import 'package:ovolo/features/expense_history/expense_history_screen.dart';
import 'package:ovolo/main.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();

  Future<void> select(WidgetTester tester, AppDestination destination) async {
    await tester.tap(
      find.widgetWithText(NavigationDestination, destination.label),
    );
    await tester.pumpAndSettle();
  }

  void expectDestination(WidgetTester tester, AppDestination destination) {
    final bar = tester.widget<NavigationBar>(find.byType(NavigationBar));
    expect(bar.selectedIndex, destination.index);
    expect(find.byKey(ValueKey(destination)), findsOneWidget);
    if (destination == AppDestination.dashboard) {
      expect(find.widgetWithText(AppBar, 'Αρχική'), findsOneWidget);
    } else if (destination == AppDestination.expenses) {
      expect(find.widgetWithText(AppBar, 'Ιστορικό'), findsOneWidget);
      expect(find.byType(ExpenseHistoryScreen), findsOneWidget);
    } else if (destination == AppDestination.budgets) {
      expect(
        find.widgetWithText(AppBar, 'Όρια και κατηγορίες'),
        findsOneWidget,
      );
    } else if (destination == AppDestination.addExpense) {
      expect(find.widgetWithText(AppBar, 'Καταχώρηση'), findsOneWidget);
      expect(find.byType(NewExpenseSheet), findsOneWidget);
    } else {
      expect(find.text('${destination.label} placeholder'), findsOneWidget);
      expect(find.widgetWithText(AppBar, destination.label), findsOneWidget);
    }
  }

  testWidgets('renders the Ovolo shell with Dashboard selected', (
    tester,
  ) async {
    await tester.pumpWidget(const MyApp());
    expect(find.byType(AppShell), findsOneWidget);
    expect(tester.widget<MaterialApp>(find.byType(MaterialApp)).title, 'Ovolo');
    expectDestination(tester, AppDestination.dashboard);
    expect(find.byType(NavigationDestination), findsNWidgets(5));
  });

  testWidgets('selects every destination and displays its placeholder', (
    tester,
  ) async {
    await tester.pumpWidget(const MyApp());
    for (final destination in AppDestination.values.reversed) {
      await select(tester, destination);
      expectDestination(tester, destination);
      for (final other in AppDestination.values.where(
        (value) => value != destination,
      )) {
        expect(find.byKey(ValueKey(other)), findsNothing);
      }
    }
  });

  testWidgets('system back returns to Dashboard from each other destination', (
    tester,
  ) async {
    await tester.pumpWidget(const MyApp());
    for (final destination in AppDestination.values.skip(1)) {
      await select(tester, destination);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expectDestination(tester, AppDestination.dashboard);
    }
    expect(
      tester.widget<PopScope<Object?>>(find.byType(PopScope<Object?>)).canPop,
      isTrue,
    );
  });

  testWidgets('visible back button returns to Dashboard', (tester) async {
    await tester.pumpWidget(const MyApp());
    await select(tester, AppDestination.addExpense);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expectDestination(tester, AppDestination.dashboard);
    expect(find.byType(BackButton), findsNothing);
  });

  testWidgets('startup passes initialized dependencies to the normal app', (
    tester,
  ) async {
    final deps = await tester.runAsync(
      () => AppDependencies.open(
        factory: databaseFactoryFfi,
        path: inMemoryDatabasePath,
      ),
    );
    addTearDown(deps!.close);
    var calls = 0;
    final app = await initializeApp(
      openDependencies: () async {
        calls++;
        return deps;
      },
    );
    expect(calls, 1);
    expect((app as MyApp).dependencies, same(deps));
    await tester.pumpWidget(app);
    expectDestination(tester, AppDestination.dashboard);
    expect(
      tester.widget<AppShell>(find.byType(AppShell)).dependencies,
      same(deps),
    );
    // The history also reads the database, so the Dashboard must finish first.
    final loaded = find.text('Δεν υπάρχουν καταχωρημένα έξοδα.');
    await tester.runAsync(() async {
      for (var i = 0; i < 100 && loaded.evaluate().isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
        await tester.pump();
      }
    });
    expect(loaded, findsOneWidget);
    await select(tester, AppDestination.expenses);
    await select(tester, AppDestination.habits);
    expect(
      tester.widget<AppShell>(find.byType(AppShell)).dependencies,
      same(deps),
    );
    expect(calls, 1);
    expect(find.textContaining('Unable to start Ovolo'), findsNothing);
  });

  testWidgets('startup failure displays an error instead of the shell', (
    tester,
  ) async {
    final failure = StateError('Simulated database failure');
    final app = await initializeApp(
      openDependencies: () async => throw failure,
    );
    expect(tester.takeException(), same(failure));
    await tester.pumpWidget(app);
    expect(find.textContaining('Unable to start Ovolo'), findsOneWidget);
    expect(find.byType(AppShell), findsNothing);
  });
}
