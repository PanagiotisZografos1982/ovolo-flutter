import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ovolo/core/app/app_dependencies.dart';
import 'package:ovolo/core/models/expense.dart';
import 'package:ovolo/core/models/expense_draft.dart';
import 'package:ovolo/core/models/expense_entry_method.dart';
import 'package:ovolo/core/theme/ovolo_theme.dart';
import 'package:ovolo/core/widgets/ovolo_button.dart';
import 'package:ovolo/features/expense_entry/expense_form.dart';
import 'package:ovolo/features/expense_entry/expense_saver.dart';
import 'package:ovolo/features/receipt_scan/receipt_confirmation_screen.dart';
import 'package:ovolo/features/receipt_scan/widgets/suggestion_chip.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();

  final today = DateTime(2026, 12, 31);
  const merchant = 'ΤΟ ΣΤΕΚΙ';
  const date = '30/12/2026';
  const total = 'ΣΥΝΟΛΟ 12,50';
  const fullReceipt = '$merchant\nΑΦΜ 000000000\n$date\n$total';
  const checkMessage = 'Ελέγξτε τα στοιχεία πριν τα αποθηκεύσετε.';
  const failureMessage = 'Η αποθήκευση απέτυχε. Δοκιμάστε ξανά.';

  final screen = find.byType(ReceiptConfirmationScreen);
  final formFinder = find.byType(ExpenseForm);
  final amountInput = find.byType(TextField).at(0);
  final merchantInput = find.byType(TextField).at(1);
  final categoryDropdown = find.byType(DropdownButtonFormField<String>);
  // By position, because the label of the first one changes while saving.
  final submitButton = find.byType(OvoloButton).first;
  final retakeButton = find.widgetWithText(OvoloButton, 'Νέα φωτογραφία');
  final missingMessage = find.textContaining('Δεν διαβάσαμε');

  // Results of every time the screen closed.
  late List<bool?> results;
  // One entry per insert, completed by the test.
  late List<Completer<void>> gates;
  late List<Expense> inserted;
  late ExpenseSaver saver;
  late int retakes;

  setUp(() {
    results = [];
    gates = [];
    inserted = [];
    retakes = 0;
    saver = ExpenseSaver(
      insert: (expense) async {
        final gate = Completer<void>();
        gates.add(gate);
        await gate.future;
        inserted.add(expense);
      },
    );
  });

  Expense earlier(String categoryId) => Expense.fromDraft(
    draft: ExpenseDraft(
      entryMethod: ExpenseEntryMethod.manual,
      amountCents: 250,
      merchant: 'Το Στέκι',
      categoryId: categoryId,
      date: DateTime(2026, 12, 1),
    ),
    id: 'earlier',
    createdAt: DateTime.utc(2026, 12),
    updatedAt: DateTime.utc(2026, 12),
  );

  /// Opens the screen on top of a home page, as the app will.
  Future<void> open(
    WidgetTester tester, {
    String text = fullReceipt,
    Future<List<Expense>> Function()? loadExpenses,
    ExpenseSaver? otherSaver,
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
                    builder: (_) => ReceiptConfirmationScreen(
                      recognizedText: text,
                      saver: otherSaver ?? saver,
                      loadExpenses: loadExpenses ?? () async => [],
                      onRetake: () => retakes++,
                      today: today,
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

  Future<void> tapVisible(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> choose(WidgetTester tester, String category) async {
    await tapVisible(tester, categoryDropdown);
    await tester.tap(find.text(category).last);
    await tester.pumpAndSettle();
  }

  Finder inForm(String text) =>
      find.descendant(of: formFinder, matching: find.text(text));

  bool enabled(WidgetTester tester, Finder button) =>
      tester.widget<OvoloButton>(button).onPressed != null;

  testWidgets('a full receipt fills the form, except the category', (
    tester,
  ) async {
    await open(tester);

    expect(find.text('Επιβεβαίωση απόδειξης'), findsOneWidget);
    expect(find.text(checkMessage), findsOneWidget);
    expect(missingMessage, findsNothing);
    expect(inForm('12,50'), findsOneWidget);
    expect(inForm(date), findsOneWidget);
    expect(inForm(merchant), findsOneWidget);
    expect(inForm('Επιλέξτε κατηγορία'), findsOneWidget);
    expect(inForm('Αποθήκευση καταχώρησης'), findsOneWidget);
    expect(find.byType(SuggestionChip), findsNothing);
    expect(tester.widget<ExpenseForm>(formFinder).today, today);
  });

  testWidgets('nothing is stored without pressing save', (tester) async {
    await open(tester, loadExpenses: () async => [earlier('coffee')]);
    await tester.enterText(amountInput, '13');
    expect(gates, isEmpty);

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();

    expect(screen, findsNothing);
    expect(results, [null]);
    expect(gates, isEmpty);
  });

  testWidgets('a corrected amount is stored and closes with true', (
    tester,
  ) async {
    await open(tester);
    await tester.enterText(amountInput, '15,20');
    await choose(tester, 'Καφές');
    await tapVisible(tester, submitButton);

    gates.single.complete();
    await tester.pump();
    // The form is still locked while the screen closes.
    expect(tester.widget<ExpenseForm>(formFinder).saving, isTrue);
    await tester.pumpAndSettle();

    expect(screen, findsNothing);
    expect(results, [true]);
    expect(inserted.single.amountCents, 1520);
    expect(inserted.single.merchant, merchant);
    expect(inserted.single.categoryId, 'coffee');
    expect(inserted.single.date, DateTime(2026, 12, 30));
    expect(inserted.single.entryMethod, ExpenseEntryMethod.camera);
  });

  testWidgets('missing fields are named and must be filled', (tester) async {
    await open(tester, text: date);

    expect(
      find.text('Δεν διαβάσαμε: ποσό, κατάστημα. Συμπληρώστε ό,τι λείπει.'),
      findsOneWidget,
    );
    await choose(tester, 'Καφές');
    await tapVisible(tester, submitButton);

    expect(
      find.text('Συμπληρώστε έγκυρο ποσό πάνω από 0, π.χ. 5,70.'),
      findsOneWidget,
    );
    expect(find.text('Συμπληρώστε κατάστημα.'), findsOneWidget);
    expect(find.text('Επιλέξτε ημερομηνία.'), findsNothing);
    expect(gates, isEmpty);

    await tester.enterText(amountInput, '5,70');
    await tester.enterText(merchantInput, 'Καφενείο');
    await tapVisible(tester, submitButton);
    gates.single.complete();
    await tester.pumpAndSettle();

    expect(results, [true]);
    expect(inserted.single.amountCents, 570);
    expect(inserted.single.merchant, 'Καφενείο');
  });

  testWidgets('a missing date is named and stays empty', (tester) async {
    await open(tester, text: '$merchant\n$total');

    expect(
      find.text('Δεν διαβάσαμε: ημερομηνία. Συμπληρώστε ό,τι λείπει.'),
      findsOneWidget,
    );
    expect(inForm('Επιλέξτε ημερομηνία'), findsOneWidget);
  });

  testWidgets('unrelated text fills nothing', (tester) async {
    await open(
      tester,
      text: '~| 1l .; --\n12 34\n?',
      loadExpenses: () async => [earlier('coffee')],
    );

    expect(
      find.text(
        'Δεν διαβάσαμε: ποσό, ημερομηνία, κατάστημα. '
        'Συμπληρώστε ό,τι λείπει.',
      ),
      findsOneWidget,
    );
    expect(find.byType(SuggestionChip), findsNothing);
    final draft = tester.widget<ExpenseForm>(formFinder).initialDraft;
    expect(draft.amountCents, isNull);
    expect(draft.date, isNull);
    expect(draft.merchant, isNull);
    expect(draft.categoryId, isNull);
  });

  testWidgets('waits for the expenses and preselects the suggestion', (
    tester,
  ) async {
    final expenses = Completer<List<Expense>>();
    await open(tester, loadExpenses: () => expenses.future);
    expect(find.text('Φόρτωση…'), findsOneWidget);
    expect(formFinder, findsNothing);

    expenses.complete([earlier('supermarket'), earlier('supermarket')]);
    await tester.pumpAndSettle();

    expect(find.text('Φόρτωση…'), findsNothing);
    final chip = tester.widget<SuggestionChip>(find.byType(SuggestionChip));
    expect(chip.categoryId, 'supermarket');
    expect(chip.count, 2);
    expect(
      tester.getRect(find.byType(SuggestionChip)).bottom,
      lessThan(tester.getRect(formFinder).top),
    );
    expect(inForm('Σούπερ-Μάρκετ'), findsOneWidget);

    await tapVisible(tester, submitButton);
    gates.single.complete();
    await tester.pumpAndSettle();
    expect(inserted.single.categoryId, 'supermarket');
  });

  testWidgets('the suggested category can be changed', (tester) async {
    await open(tester, loadExpenses: () async => [earlier('supermarket')]);
    await choose(tester, 'Καφές');
    await tapVisible(tester, submitButton);
    gates.single.complete();
    await tester.pumpAndSettle();

    expect(inserted.single.categoryId, 'coffee');
  });

  testWidgets('continues without a suggestion when loading fails', (
    tester,
  ) async {
    await open(
      tester,
      loadExpenses: () async => throw StateError('database closed'),
    );

    expect(find.byType(SuggestionChip), findsNothing);
    expect(find.text(failureMessage), findsNothing);
    expect(inForm('12,50'), findsOneWidget);
    expect(inForm('Επιλέξτε κατηγορία'), findsOneWidget);
  });

  testWidgets('leaving while the expenses load is safe', (tester) async {
    final expenses = Completer<List<Expense>>();
    await open(tester, loadExpenses: () => expenses.future);
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();

    expenses.complete([]);
    await tester.pumpAndSettle();

    expect(screen, findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a failed save keeps the values and a retry succeeds', (
    tester,
  ) async {
    await open(tester);
    await tester.enterText(amountInput, '15,20');
    await tester.enterText(merchantInput, 'Καφενείο');
    await choose(tester, 'Καφές');
    await tapVisible(tester, submitButton);

    gates.single.completeError(StateError('disk full'));
    await tester.pumpAndSettle();

    expect(screen, findsOneWidget);
    expect(results, isEmpty);
    expect(inForm('15,20'), findsOneWidget);
    expect(inForm(date), findsOneWidget);
    expect(inForm('Καφενείο'), findsOneWidget);
    expect(inForm('Καφές'), findsOneWidget);
    expect(find.text(failureMessage), findsOneWidget);
    expect(
      tester.getSemantics(find.text(failureMessage)),
      isSemantics(isLiveRegion: true),
    );
    expect(enabled(tester, retakeButton), isTrue);

    await tapVisible(tester, submitButton);
    expect(find.text(failureMessage), findsNothing);
    gates.last.complete();
    await tester.pumpAndSettle();

    expect(screen, findsNothing);
    expect(results, [true]);
    expect(inserted, hasLength(1));
  });

  testWidgets('a double tap stores once and closes only this screen', (
    tester,
  ) async {
    await open(tester);
    await choose(tester, 'Καφές');
    await tester.ensureVisible(submitButton);
    await tester.pumpAndSettle();

    // No pump in between, so the button is still enabled for the second tap.
    await tester.tap(submitButton);
    await tester.tap(submitButton);
    await tester.pump();
    expect(gates, hasLength(1));

    gates.single.complete();
    await tester.pumpAndSettle();

    expect(inserted, hasLength(1));
    expect(results, [true]);
    expect(find.text('open'), findsOneWidget);
  });

  testWidgets('a new photo is requested without storing', (tester) async {
    await open(tester);
    await tapVisible(tester, retakeButton);

    expect(retakes, 1);
    expect(gates, isEmpty);
  });

  testWidgets('back and a new photo are blocked while saving', (tester) async {
    await open(tester);
    await choose(tester, 'Καφές');
    await tester.ensureVisible(retakeButton);
    await tester.pumpAndSettle();

    // No pump in between, so the second button is still enabled.
    await tester.tap(submitButton);
    await tester.tap(retakeButton);
    await tester.pumpAndSettle();
    expect(gates, hasLength(1));
    expect(retakes, 0);
    expect(enabled(tester, retakeButton), isFalse);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(screen, findsOneWidget);

    // After a failure the user can leave again.
    gates.single.completeError(StateError('disk full'));
    await tester.pumpAndSettle();
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(screen, findsNothing);
    expect(results, [null]);
  });

  testWidgets('stores a camera expense in a real database', (tester) async {
    final deps = (await tester.runAsync(
      () => AppDependencies.open(
        factory: databaseFactoryFfi,
        path: inMemoryDatabasePath,
      ),
    ))!;
    addTearDown(deps.close);
    await tester.runAsync(() => deps.expenses.insert(earlier('coffee')));

    /// Lets the real database work finish until [done].
    Future<void> waitUntil(bool Function() done) async {
      await tester.runAsync(() async {
        for (var attempt = 0; attempt < 100 && !done(); attempt++) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
          await tester.pump();
        }
      });
      expect(done(), isTrue);
      await tester.pumpAndSettle();
    }

    await tester.runAsync(
      () => open(
        tester,
        loadExpenses: deps.expenses.getAll,
        otherSaver: ExpenseSaver(insert: deps.expenses.insert),
      ),
    );
    await waitUntil(() => formFinder.evaluate().isNotEmpty);
    expect(find.byType(SuggestionChip), findsOneWidget);
    expect(await tester.runAsync(deps.expenses.getAll), hasLength(1));

    await tester.ensureVisible(submitButton);
    await tester.pumpAndSettle();
    await tester.runAsync(() => tester.tap(submitButton));
    await waitUntil(() => results.isNotEmpty);

    expect(results, [true]);
    final stored = await tester.runAsync(deps.expenses.getAll);
    expect(stored, hasLength(2));
    final expense = stored!.firstWhere((expense) => expense.id != 'earlier');
    expect(expense.entryMethod, ExpenseEntryMethod.camera);
    expect(expense.amountCents, 1250);
    expect(expense.merchant, merchant);
    expect(expense.categoryId, 'coffee');
    expect(expense.date, DateTime(2026, 12, 30));
  });

  testWidgets('fits 320x568 with double text size', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 568);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

    // With the missing message, the suggestion and both kinds of errors.
    await open(
      tester,
      text: merchant,
      loadExpenses: () async => [earlier('supermarket')],
    );
    expect(missingMessage, findsOneWidget);
    expect(find.byType(SuggestionChip), findsOneWidget);
    await tapVisible(tester, submitButton);
    expect(find.text('Επιλέξτε ημερομηνία.'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox());
    await open(tester, loadExpenses: () async => [earlier('supermarket')]);
    await tapVisible(tester, submitButton);
    gates.single.completeError(StateError('disk full'));
    await tester.pumpAndSettle();
    expect(find.text(failureMessage), findsOneWidget);

    await tapVisible(tester, retakeButton);
    expect(retakes, 1);
    expect(tester.takeException(), isNull);
  });
}
