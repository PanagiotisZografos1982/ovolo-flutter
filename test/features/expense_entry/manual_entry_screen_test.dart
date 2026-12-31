import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ovolo/core/models/expense.dart';
import 'package:ovolo/core/models/expense_entry_method.dart';
import 'package:ovolo/core/theme/ovolo_theme.dart';
import 'package:ovolo/core/widgets/ovolo_button.dart';
import 'package:ovolo/features/expense_entry/expense_form.dart';
import 'package:ovolo/features/expense_entry/expense_saver.dart';
import 'package:ovolo/features/expense_entry/manual_entry_screen.dart';
import 'package:ovolo/features/expense_entry/widgets/expense_date_field.dart';

void main() {
  final today = DateTime(2026, 6, 15);
  const failureMessage = 'Η αποθήκευση απέτυχε. Δοκιμάστε ξανά.';

  final screen = find.byType(ManualEntryScreen);
  final amountInput = find.byType(TextField).at(0);
  final merchantInput = find.byType(TextField).at(1);
  final dateTap = find.descendant(
    of: find.byType(ExpenseDateField),
    matching: find.byType(InkWell),
  );
  final categoryDropdown = find.byType(DropdownButtonFormField<String>);
  final submitButton = find.byType(OvoloButton);

  // Results of every time the screen closed.
  late List<bool?> results;
  // One entry per insert, completed by the test.
  late List<Completer<void>> gates;
  late List<Expense> inserted;
  late ExpenseSaver saver;

  setUp(() {
    results = [];
    gates = [];
    inserted = [];
    saver = ExpenseSaver(
      insert: (expense) async {
        final gate = Completer<void>();
        gates.add(gate);
        await gate.future;
        inserted.add(expense);
      },
    );
  });

  /// Opens the screen on top of a home page, as the app will.
  Future<void> open(WidgetTester tester) async {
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
                    builder: (_) =>
                        ManualEntryScreen(saver: saver, today: today),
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

  Future<void> fill(WidgetTester tester) async {
    await tester.enterText(amountInput, '5,70');
    await tester.enterText(merchantInput, 'Καφενείο');
    await tapVisible(tester, dateTap);
    await tester.tap(find.text('5'));
    final context = tester.element(find.text('Ακύρωση'));
    await tester.tap(
      find.text(MaterialLocalizations.of(context).okButtonLabel),
    );
    await tester.pumpAndSettle();
    await tapVisible(tester, categoryDropdown);
    await tester.tap(find.text('Καφές').last);
    await tester.pumpAndSettle();
  }

  void expectFilled() {
    expect(find.text('5,70'), findsOneWidget);
    expect(find.text('5/6/2026'), findsOneWidget);
    expect(find.text('Καφενείο'), findsOneWidget);
    expect(find.text('Καφές'), findsOneWidget);
  }

  testWidgets('starts as an empty manual entry with the fixed day', (
    tester,
  ) async {
    await open(tester);

    expect(find.text('Καταχώρηση απόδειξης'), findsOneWidget);
    expect(find.byIcon(Icons.receipt_long_outlined), findsOneWidget);
    expect(find.text('Επιλέξτε ημερομηνία'), findsOneWidget);
    expect(find.text(failureMessage), findsNothing);
    final form = tester.widget<ExpenseForm>(find.byType(ExpenseForm));
    expect(form.initialDraft.entryMethod, ExpenseEntryMethod.manual);
    expect(form.initialDraft.date, isNull);
    expect(form.today, today);
  });

  testWidgets('a successful save closes with true', (tester) async {
    await open(tester);
    await fill(tester);
    await tapVisible(tester, submitButton);

    gates.single.complete();
    await tester.pump();
    // The form is still locked while the screen closes.
    expect(tester.widget<ExpenseForm>(find.byType(ExpenseForm)).saving, isTrue);
    await tester.pumpAndSettle();

    expect(screen, findsNothing);
    expect(results, [true]);
    expect(inserted.single.amountCents, 570);
    expect(inserted.single.merchant, 'Καφενείο');
    expect(inserted.single.categoryId, 'coffee');
    expect(inserted.single.date, DateTime(2026, 6, 5));
    expect(inserted.single.entryMethod, ExpenseEntryMethod.manual);
  });

  testWidgets('a failed save keeps the values and a retry succeeds', (
    tester,
  ) async {
    await open(tester);
    await fill(tester);
    await tapVisible(tester, submitButton);

    gates.single.completeError(StateError('disk full'));
    await tester.pumpAndSettle();

    expect(screen, findsOneWidget);
    expect(results, isEmpty);
    expectFilled();
    expect(find.text(failureMessage), findsOneWidget);
    expect(
      tester.getSemantics(find.text(failureMessage)),
      isSemantics(isLiveRegion: true),
    );
    expect(tester.widget<OvoloButton>(submitButton).onPressed, isNotNull);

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
    await fill(tester);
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

  testWidgets('back without saving does not return true', (tester) async {
    await open(tester);
    await tester.enterText(amountInput, '5,70');

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();

    expect(screen, findsNothing);
    expect(results, [null]);
    expect(gates, isEmpty);
  });

  testWidgets('back is blocked while saving', (tester) async {
    await open(tester);
    await fill(tester);
    await tapVisible(tester, submitButton);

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

  testWidgets('fits 320x568 with the keyboard open', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 568);
    addTearDown(tester.view.reset);

    await open(tester);
    await fill(tester);
    // Set after filling, because the date picker closes the keyboard.
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    await tester.pumpAndSettle();
    await tapVisible(tester, submitButton);
    gates.single.completeError(StateError('disk full'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text(failureMessage));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    // Above the keyboard.
    expect(
      tester.getBottomLeft(find.text(failureMessage)).dy,
      lessThanOrEqualTo(268),
    );
  });
}
