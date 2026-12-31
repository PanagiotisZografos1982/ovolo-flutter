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
import 'package:ovolo/features/expense_entry/expense_form.dart';
import 'package:ovolo/features/expense_history/edit_expense_screen.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();

  final today = DateTime(2026, 6, 15);
  final createdAt = DateTime.utc(2026, 6, 5, 8);
  final updatedAt = DateTime.utc(2026, 6, 6, 9);
  final later = DateTime.utc(2026, 6, 15, 10);
  const failureMessage = 'Η αποθήκευση απέτυχε. Δοκιμάστε ξανά.';
  const missingMessage = 'Το έξοδο δεν υπάρχει πια.';

  // Not manual and with coordinates, so that losing either one is visible.
  final expense = Expense.fromDraft(
    draft: ExpenseDraft(
      entryMethod: ExpenseEntryMethod.voice,
      amountCents: 570,
      merchant: 'Καφενείο',
      categoryId: 'coffee',
      date: DateTime(2026, 6, 5),
      latitude: 37.98,
      longitude: 23.73,
    ),
    id: 'exp-1',
    createdAt: createdAt,
    updatedAt: updatedAt,
  );

  final screen = find.byType(EditExpenseScreen);
  final amountInput = find.byType(TextField).at(0);
  final merchantInput = find.byType(TextField).at(1);
  final submitButton = find.byType(OvoloButton);

  // Results of every time the screen closed.
  late List<bool?> results;
  // One entry per update, completed by the test.
  late List<Completer<bool>> gates;
  late List<Expense> updates;

  setUp(() {
    results = [];
    gates = [];
    updates = [];
  });

  Future<bool> gatedUpdate(Expense expense) {
    updates.add(expense);
    gates.add(Completer<bool>());
    return gates.last.future;
  }

  /// Opens the screen on top of a home page, as the app will.
  Future<void> open(
    WidgetTester tester, {
    Future<bool> Function(Expense)? update,
    DateTime? clock,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: OvoloTheme.light,
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () async => results.add(
                await Navigator.push<bool>(
                  context,
                  MaterialPageRoute(
                    builder: (_) => EditExpenseScreen(
                      expense: expense,
                      update: update ?? gatedUpdate,
                      today: today,
                      now: () => clock ?? later,
                    ),
                  ),
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  Future<void> submit(WidgetTester tester) async {
    await tester.ensureVisible(submitButton);
    await tester.pumpAndSettle();
    await tester.tap(submitButton);
    await tester.pumpAndSettle();
  }

  void expectValues(WidgetTester tester, String amount, String merchant) {
    String? textOf(Finder input) =>
        tester.widget<TextField>(input).controller?.text;
    expect(textOf(amountInput), amount);
    expect(textOf(merchantInput), merchant);
    expect(find.text('5/6/2026'), findsOneWidget);
    expect(find.text('Καφές'), findsOneWidget);
  }

  void expectError(WidgetTester tester, String message) {
    expect(find.text(message), findsOneWidget);
    expect(
      tester.widget<Text>(find.text(message)).style?.color,
      OvoloColors.dangerText,
    );
    expect(
      tester.getSemantics(find.text(message)),
      isSemantics(isLiveRegion: true),
    );
    expect(tester.widget<OvoloButton>(submitButton).onPressed, isNotNull);
  }

  testWidgets('starts with the values of the expense', (tester) async {
    await open(tester);

    expect(find.text('Επεξεργασία εξόδου'), findsOneWidget);
    expect(find.text('Αποθήκευση αλλαγών'), findsOneWidget);
    expect(find.byIcon(Icons.receipt_long_outlined), findsNothing);
    expectValues(tester, '5,70', 'Καφενείο');
    expect(find.text(failureMessage), findsNothing);
    expect(find.text(missingMessage), findsNothing);
    final form = tester.widget<ExpenseForm>(find.byType(ExpenseForm));
    expect(form.initialDraft.entryMethod, ExpenseEntryMethod.voice);
    expect(form.initialDraft.latitude, 37.98);
    expect(form.initialDraft.longitude, 23.73);
    expect(form.today, today);
  });

  testWidgets('a new amount keeps everything else and closes with true', (
    tester,
  ) async {
    // A local clock must still be stored as UTC.
    await open(tester, clock: later.toLocal());
    await tester.enterText(amountInput, '6,20');
    await submit(tester);

    gates.single.complete(true);
    await tester.pump();
    // The form is still locked while the screen closes.
    expect(tester.widget<ExpenseForm>(find.byType(ExpenseForm)).saving, isTrue);
    await tester.pumpAndSettle();

    expect(screen, findsNothing);
    expect(results, [true]);
    final updated = updates.single;
    expect(updated.amountCents, 620);
    expect(updated.id, 'exp-1');
    expect(updated.createdAt, createdAt);
    expect(updated.entryMethod, ExpenseEntryMethod.voice);
    expect(updated.latitude, 37.98);
    expect(updated.longitude, 23.73);
    expect(updated.merchant, 'Καφενείο');
    expect(updated.categoryId, 'coffee');
    expect(updated.date, DateTime(2026, 6, 5));
    expect(updated.updatedAt, later);
  });

  testWidgets('updatedAt never goes back when the clock is behind', (
    tester,
  ) async {
    await open(tester, clock: updatedAt.subtract(const Duration(days: 1)));
    await submit(tester);

    expect(updates.single.updatedAt, updatedAt);
    gates.single.complete(true);
    await tester.pumpAndSettle();
    expect(results, [true]);
  });

  testWidgets('a missing expense keeps the screen and the values', (
    tester,
  ) async {
    await open(tester);
    await tester.enterText(amountInput, '6,20');
    await tester.enterText(merchantInput, 'Φούρνος');
    await submit(tester);

    gates.single.complete(false);
    await tester.pumpAndSettle();

    expect(screen, findsOneWidget);
    expect(results, isEmpty);
    expectValues(tester, '6,20', 'Φούρνος');
    expectError(tester, missingMessage);
    expect(find.text(failureMessage), findsNothing);
  });

  testWidgets('a failed save keeps the values and a retry succeeds', (
    tester,
  ) async {
    await open(tester);
    await tester.enterText(amountInput, '6,20');
    await tester.enterText(merchantInput, 'Φούρνος');
    await submit(tester);

    gates.single.completeError(StateError('disk full'));
    await tester.pumpAndSettle();

    expect(screen, findsOneWidget);
    expect(results, isEmpty);
    expectValues(tester, '6,20', 'Φούρνος');
    expectError(tester, failureMessage);

    await submit(tester);
    expect(find.text(failureMessage), findsNothing);
    gates.last.complete(true);
    await tester.pumpAndSettle();

    expect(screen, findsNothing);
    expect(results, [true]);
    expect(updates, hasLength(2));
    expect(updates.last.amountCents, 620);
    expect(updates.last.merchant, 'Φούρνος');
  });

  testWidgets('a double tap updates once and closes only this screen', (
    tester,
  ) async {
    await open(tester);
    await tester.ensureVisible(submitButton);
    await tester.pumpAndSettle();

    // No pump in between, so the button is still enabled for the second tap.
    await tester.tap(submitButton);
    await tester.tap(submitButton);
    await tester.pump();
    expect(updates, hasLength(1));

    gates.single.complete(true);
    await tester.pumpAndSettle();

    expect(updates, hasLength(1));
    expect(results, [true]);
    expect(find.text('open'), findsOneWidget);
  });

  testWidgets('back without saving does not return true', (tester) async {
    await open(tester);
    await tester.enterText(amountInput, '6,20');

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();

    expect(screen, findsNothing);
    expect(results, [null]);
    expect(updates, isEmpty);
  });

  testWidgets('back is blocked while saving', (tester) async {
    await open(tester);
    await submit(tester);

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(screen, findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(screen, findsOneWidget);
    expect(results, isEmpty);

    // After a failure the user can leave again.
    gates.single.completeError(StateError('disk full'));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(screen, findsNothing);
    expect(results, [null]);
  });

  testWidgets('stores the changes in a real database', (tester) async {
    final deps = await tester.runAsync(
      () => AppDependencies.open(
        factory: databaseFactoryFfi,
        path: inMemoryDatabasePath,
      ),
    );
    addTearDown(deps!.close);
    await tester.runAsync(() => deps.expenses.insert(expense));

    await open(tester, update: deps.expenses.update);
    await tester.enterText(amountInput, '6,20');
    await tester.ensureVisible(submitButton);
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(submitButton);
      // Lets the real database work finish.
      for (var attempt = 0; attempt < 100 && results.isEmpty; attempt++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
        await tester.pump();
      }
    });
    await tester.pumpAndSettle();

    expect(results, [true]);
    expect(screen, findsNothing);
    final stored = (await tester.runAsync(deps.expenses.getAll))!.single;
    expect(stored.id, 'exp-1');
    expect(stored.amountCents, 620);
    expect(stored.merchant, 'Καφενείο');
    expect(stored.entryMethod, ExpenseEntryMethod.voice);
    expect(stored.latitude, 37.98);
    expect(stored.longitude, 23.73);
    expect(stored.createdAt, createdAt);
    expect(stored.updatedAt, later);
  });
}
