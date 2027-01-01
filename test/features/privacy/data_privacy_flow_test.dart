import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ovolo/core/app/app_dependencies.dart';
import 'package:ovolo/core/models/expense.dart';
import 'package:ovolo/core/models/expense_draft.dart';
import 'package:ovolo/core/models/expense_entry_method.dart';
import 'package:ovolo/core/widgets/ovolo_button.dart';
import 'package:ovolo/features/privacy/data_privacy_screen.dart';
import 'package:ovolo/main.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();

  /// Lets the real database work finish until [finder] matches.
  Future<void> waitFor(WidgetTester tester, Finder finder) async {
    await tester.runAsync(() async {
      for (var i = 0; i < 100 && finder.evaluate().isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
        await tester.pump();
      }
    });
    await tester.pumpAndSettle();
    expect(finder, findsOneWidget);
  }

  testWidgets('deleting all data empties the Dashboard behind the screen', (
    tester,
  ) async {
    final deps = await tester.runAsync(
      () => AppDependencies.open(
        factory: databaseFactoryFfi,
        path: inMemoryDatabasePath,
      ),
    );
    addTearDown(deps!.close);
    final now = DateTime.now();
    await tester.runAsync(() async {
      await deps.expenses.insert(
        Expense.fromDraft(
          draft: ExpenseDraft(
            entryMethod: ExpenseEntryMethod.manual,
            amountCents: 570,
            merchant: 'Καφέ Γωνία',
            categoryId: 'coffee',
            date: now,
          ),
          id: 'expense',
          createdAt: now.toUtc(),
          updatedAt: now.toUtc(),
        ),
      );
      await tester.pumpWidget(MyApp(dependencies: deps));
    });
    await waitFor(tester, find.text('Καφέ Γωνία'));

    await tester.tap(find.byTooltip('Δεδομένα και απόρρητο'));
    await tester.pumpAndSettle();
    expect(find.byType(DataPrivacyScreen), findsOneWidget);
    final delete = find.widgetWithText(OvoloButton, 'Διαγραφή δεδομένων');
    await tester.ensureVisible(delete);
    await tester.tap(delete);
    await tester.pumpAndSettle();
    await tester.runAsync(
      () => tester.tap(find.widgetWithText(TextButton, 'Διαγραφή')),
    );
    await waitFor(tester, find.text('Όλα τα δεδομένα διαγράφηκαν.'));

    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    await waitFor(tester, find.text('Δεν υπάρχουν καταχωρημένα έξοδα.'));
    expect(find.text('Καφέ Γωνία'), findsNothing);
    expect(await tester.runAsync(deps.expenses.getAll), isEmpty);
  });

  testWidgets('the button is disabled without a database', (tester) async {
    await tester.pumpWidget(const MyApp());

    final button = tester.widget<IconButton>(
      find.ancestor(
        of: find.byIcon(Icons.privacy_tip_outlined),
        matching: find.byType(IconButton),
      ),
    );
    expect(button.onPressed, isNull);
  });
}
