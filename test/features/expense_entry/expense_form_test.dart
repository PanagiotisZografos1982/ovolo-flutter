import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ovolo/core/models/expense_draft.dart';
import 'package:ovolo/core/models/expense_entry_method.dart';
import 'package:ovolo/core/theme/ovolo_theme.dart';
import 'package:ovolo/core/widgets/ovolo_button.dart';
import 'package:ovolo/features/expense_entry/expense_form.dart';
import 'package:ovolo/features/expense_entry/expense_validation_messages.dart';
import 'package:ovolo/features/expense_entry/widgets/expense_category_field.dart';
import 'package:ovolo/features/expense_entry/widgets/expense_date_field.dart';
import 'package:ovolo/features/expense_entry/widgets/expense_text_field.dart';

void main() {
  final today = DateTime(2026, 6, 15, 18, 30);
  late List<ExpenseDraft> submitted;

  final amountError = expenseValidationMessage(
    ExpenseValidationIssue.missingAmount,
  );
  final dateError = expenseValidationMessage(
    ExpenseValidationIssue.missingDate,
  );
  final merchantError = expenseValidationMessage(
    ExpenseValidationIssue.missingMerchant,
  );
  final categoryError = expenseValidationMessage(
    ExpenseValidationIssue.missingCategory,
  );
  final coordinatesError = expenseValidationMessage(
    ExpenseValidationIssue.incompleteCoordinates,
  );

  final amountField = find.ancestor(
    of: find.text('Ποσό'),
    matching: find.byType(ExpenseTextField),
  );
  final amountInput = find.descendant(
    of: amountField,
    matching: find.byType(TextField),
  );
  final merchantField = find.ancestor(
    of: find.text('Κατάστημα'),
    matching: find.byType(ExpenseTextField),
  );
  final merchantInput = find.descendant(
    of: merchantField,
    matching: find.byType(TextField),
  );
  final dateField = find.byType(ExpenseDateField);
  final categoryField = find.byType(ExpenseCategoryField);
  final categoryDropdown = find.byType(DropdownButtonFormField<String>);
  final submitButton = find.byType(OvoloButton);

  setUp(() => submitted = []);

  Future<void> mount(
    WidgetTester tester, {
    ExpenseDraft? initialDraft,
    bool saving = false,
    String submitLabel = 'Αποθήκευση καταχώρησης',
  }) => tester.pumpWidget(
    MaterialApp(
      theme: OvoloTheme.light,
      home: Scaffold(
        body: SingleChildScrollView(
          child: ExpenseForm(
            initialDraft:
                initialDraft ??
                ExpenseDraft(entryMethod: ExpenseEntryMethod.manual),
            onSubmit: submitted.add,
            saving: saving,
            today: today,
            submitLabel: submitLabel,
          ),
        ),
      ),
    ),
  );

  Future<void> pickDay(WidgetTester tester, int day) async {
    await tester.tap(
      find.descendant(of: dateField, matching: find.byType(InkWell)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('$day'));
    final context = tester.element(find.text('Ακύρωση'));
    await tester.tap(
      find.text(MaterialLocalizations.of(context).okButtonLabel),
    );
    await tester.pumpAndSettle();
  }

  Future<void> selectCategory(WidgetTester tester, String label) async {
    await tester.tap(categoryDropdown);
    await tester.pumpAndSettle();
    await tester.tap(find.text(label).last);
    await tester.pumpAndSettle();
  }

  testWidgets('empty form shows four validation errors and does not submit', (
    tester,
  ) async {
    await mount(tester);

    expect(find.text(amountError), findsNothing);
    expect(find.text(dateError), findsNothing);
    expect(find.text(merchantError), findsNothing);
    expect(find.text(categoryError), findsNothing);

    await tester.tap(submitButton);
    await tester.pumpAndSettle();

    expect(submitted, isEmpty);
    expect(tester.widget<ExpenseTextField>(amountField).errorText, amountError);
    expect(tester.widget<ExpenseDateField>(dateField).errorText, dateError);
    expect(
      tester.widget<ExpenseTextField>(merchantField).errorText,
      merchantError,
    );
    expect(
      tester.widget<ExpenseCategoryField>(categoryField).errorText,
      categoryError,
    );
    expect(find.text(amountError), findsOneWidget);
    expect(find.text(dateError), findsOneWidget);
    expect(find.text(merchantError), findsOneWidget);
    expect(find.text(categoryError), findsOneWidget);
  });

  testWidgets(
    'valid form submits parsed amount, trimmed merchant and unfocuses',
    (tester) async {
      await mount(tester);

      await tester.enterText(amountInput, '5,70');
      await pickDay(tester, 5);
      await tester.enterText(merchantInput, '  Καφενείο  ');
      await selectCategory(tester, 'Καφές');

      await tester.tap(merchantInput);
      await tester.pump();
      expect(tester.testTextInput.hasAnyClients, isTrue);

      await tester.tap(submitButton);
      await tester.pumpAndSettle();

      expect(tester.testTextInput.hasAnyClients, isFalse);
      expect(submitted, hasLength(1));
      final draft = submitted.single;
      expect(draft.entryMethod, ExpenseEntryMethod.manual);
      expect(draft.amountCents, 570);
      expect(draft.date, DateTime(2026, 6, 5));
      expect(draft.merchant, 'Καφενείο');
      expect(draft.categoryId, 'coffee');
      expect(draft.latitude, isNull);
      expect(draft.longitude, isNull);
    },
  );

  testWidgets('errors disappear as each field is corrected', (tester) async {
    await mount(tester);

    await tester.tap(submitButton);
    await tester.pumpAndSettle();
    expect(find.text(amountError), findsOneWidget);
    expect(find.text(dateError), findsOneWidget);
    expect(find.text(merchantError), findsOneWidget);
    expect(find.text(categoryError), findsOneWidget);

    await tester.enterText(amountInput, '5,70');
    await tester.pumpAndSettle();
    expect(find.text(amountError), findsNothing);
    expect(find.text(dateError), findsOneWidget);

    await pickDay(tester, 10);
    expect(find.text(dateError), findsNothing);
    expect(find.text(merchantError), findsOneWidget);

    await tester.enterText(merchantInput, 'Φούρνος');
    await tester.pumpAndSettle();
    expect(find.text(merchantError), findsNothing);
    expect(find.text(categoryError), findsOneWidget);

    await selectCategory(tester, 'Φαγητό');
    expect(find.text(categoryError), findsNothing);

    await tester.tap(submitButton);
    await tester.pumpAndSettle();
    expect(submitted, hasLength(1));
    expect(submitted.single.amountCents, 570);
    expect(submitted.single.date, DateTime(2026, 6, 10));
    expect(submitted.single.merchant, 'Φούρνος');
    expect(submitted.single.categoryId, 'food');
  });

  testWidgets('rejects zero and non-numeric amounts', (tester) async {
    await mount(
      tester,
      initialDraft: ExpenseDraft(
        entryMethod: ExpenseEntryMethod.manual,
        merchant: 'Καφενείο',
        categoryId: 'coffee',
        date: DateTime(2026, 6, 10),
      ),
    );

    await tester.enterText(amountInput, '0');
    await tester.tap(submitButton);
    await tester.pumpAndSettle();
    expect(submitted, isEmpty);
    expect(find.text(amountError), findsOneWidget);

    await tester.enterText(amountInput, 'abc');
    await tester.tap(submitButton);
    await tester.pumpAndSettle();
    expect(submitted, isEmpty);
    expect(find.text(amountError), findsOneWidget);

    await tester.enterText(amountInput, '12,50');
    await tester.pumpAndSettle();
    expect(find.text(amountError), findsNothing);

    await tester.tap(submitButton);
    await tester.pumpAndSettle();
    expect(submitted, hasLength(1));
    expect(submitted.single.amountCents, 1250);
  });

  testWidgets('prefills from initialDraft once and uses custom submitLabel', (
    tester,
  ) async {
    await mount(
      tester,
      initialDraft: ExpenseDraft(
        entryMethod: ExpenseEntryMethod.manual,
        amountCents: 570,
        merchant: 'Σούπερ',
        categoryId: 'supermarket',
        date: DateTime(2026, 6, 10),
      ),
      submitLabel: 'Αποθήκευση αλλαγών',
    );

    expect(find.text('5,70'), findsOneWidget);
    expect(find.text('10/6/2026'), findsOneWidget);
    expect(find.text('Σούπερ'), findsOneWidget);
    expect(find.text('Σούπερ-Μάρκετ'), findsOneWidget);
    expect(find.text('Αποθήκευση αλλαγών'), findsOneWidget);

    // Passing a different initialDraft on rebuild must not overwrite state.
    await mount(
      tester,
      initialDraft: ExpenseDraft(
        entryMethod: ExpenseEntryMethod.voice,
        amountCents: 999,
        merchant: 'Άλλο',
        categoryId: 'food',
        date: DateTime(2026, 6, 1),
      ),
      submitLabel: 'Αποθήκευση αλλαγών',
    );

    await tester.tap(submitButton);
    await tester.pumpAndSettle();
    expect(submitted, hasLength(1));
    expect(submitted.single.entryMethod, ExpenseEntryMethod.manual);
    expect(submitted.single.amountCents, 570);
    expect(submitted.single.merchant, 'Σούπερ');
    expect(submitted.single.categoryId, 'supermarket');
    expect(submitted.single.date, DateTime(2026, 6, 10));
  });

  testWidgets('preserves entryMethod and coordinates on submit', (
    tester,
  ) async {
    await mount(
      tester,
      initialDraft: ExpenseDraft(
        entryMethod: ExpenseEntryMethod.camera,
        latitude: 37.9838,
        longitude: 23.7275,
      ),
    );

    await tester.enterText(amountInput, '8,40');
    await pickDay(tester, 12);
    await tester.enterText(merchantInput, 'Εστιατόριο');
    await selectCategory(tester, 'Φαγητό');

    await tester.tap(submitButton);
    await tester.pumpAndSettle();

    expect(submitted, hasLength(1));
    final draft = submitted.single;
    expect(draft.entryMethod, ExpenseEntryMethod.camera);
    expect(draft.latitude, 37.9838);
    expect(draft.longitude, 23.7275);
    expect(draft.amountCents, 840);
  });

  testWidgets('shows coordinate error above button and blocks submit', (
    tester,
  ) async {
    await mount(
      tester,
      initialDraft: ExpenseDraft(
        entryMethod: ExpenseEntryMethod.camera,
        amountCents: 570,
        merchant: 'Καφενείο',
        categoryId: 'coffee',
        date: DateTime(2026, 6, 10),
        latitude: 37.9838,
      ),
    );

    expect(find.text(coordinatesError), findsNothing);

    await tester.tap(submitButton);
    await tester.pumpAndSettle();

    expect(submitted, isEmpty);
    expect(find.text(coordinatesError), findsOneWidget);
    expect(
      tester.getBottomLeft(find.text(coordinatesError)).dy,
      lessThan(tester.getTopLeft(submitButton).dy),
    );
  });

  testWidgets('treats unknown initial category as unselected', (tester) async {
    await mount(
      tester,
      initialDraft: ExpenseDraft(
        entryMethod: ExpenseEntryMethod.manual,
        amountCents: 570,
        merchant: 'Καφενείο',
        categoryId: 'unknown',
        date: DateTime(2026, 6, 10),
      ),
    );

    expect(tester.takeException(), isNull);
    expect(find.text('Επιλέξτε κατηγορία'), findsOneWidget);

    await tester.tap(submitButton);
    await tester.pumpAndSettle();
    expect(submitted, isEmpty);
    expect(find.text(categoryError), findsOneWidget);

    await selectCategory(tester, 'Καφές');
    expect(find.text(categoryError), findsNothing);

    await tester.tap(submitButton);
    await tester.pumpAndSettle();
    expect(submitted, hasLength(1));
    expect(submitted.single.categoryId, 'coffee');
  });

  testWidgets('saving disables all fields and preserves values afterwards', (
    tester,
  ) async {
    await mount(tester);

    await tester.enterText(amountInput, '5,70');
    await pickDay(tester, 5);
    await tester.enterText(merchantInput, 'Καφενείο');
    await selectCategory(tester, 'Καφές');

    await mount(tester, saving: true);
    await tester.pumpAndSettle();

    expect(find.text('Αποθήκευση…'), findsOneWidget);
    expect(tester.widget<OvoloButton>(submitButton).onPressed, isNull);
    expect(tester.widget<ExpenseTextField>(amountField).enabled, isFalse);
    expect(tester.widget<ExpenseDateField>(dateField).enabled, isFalse);
    expect(tester.widget<ExpenseTextField>(merchantField).enabled, isFalse);
    expect(
      tester.widget<ExpenseCategoryField>(categoryField).onChanged,
      isNull,
    );

    await tester.tap(submitButton, warnIfMissed: false);
    await tester.tap(
      find.descendant(of: dateField, matching: find.byType(InkWell)),
      warnIfMissed: false,
    );
    await tester.tap(categoryDropdown, warnIfMissed: false);
    await tester.pumpAndSettle();

    expect(submitted, isEmpty);
    expect(find.byType(DatePickerDialog), findsNothing);
    expect(find.text('Σούπερ-Μάρκετ'), findsNothing);
    expect(find.text('5,70'), findsOneWidget);
    expect(find.text('5/6/2026'), findsOneWidget);
    expect(find.text('Καφενείο'), findsOneWidget);
    expect(find.text('Καφές'), findsOneWidget);

    await mount(tester, saving: false);
    await tester.pumpAndSettle();

    expect(find.text('Αποθήκευση καταχώρησης'), findsOneWidget);
    expect(find.text('5,70'), findsOneWidget);
    expect(find.text('5/6/2026'), findsOneWidget);
    expect(find.text('Καφενείο'), findsOneWidget);
    expect(find.text('Καφές'), findsOneWidget);

    await tester.tap(submitButton);
    await tester.pumpAndSettle();

    expect(submitted, hasLength(1));
    final draft = submitted.single;
    expect(draft.amountCents, 570);
    expect(draft.date, DateTime(2026, 6, 5));
    expect(draft.merchant, 'Καφενείο');
    expect(draft.categoryId, 'coffee');
  });
}
