import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ovolo/core/models/expense.dart';
import 'package:ovolo/core/models/expense_draft.dart';
import 'package:ovolo/core/models/expense_entry_method.dart';
import 'package:ovolo/core/theme/ovolo_theme.dart';
import 'package:ovolo/core/widgets/ovolo_button.dart';
import 'package:ovolo/features/privacy/data_privacy_screen.dart';

void main() {
  final timestamp = DateTime.utc(2027);
  final expense = Expense.fromDraft(
    draft: ExpenseDraft(
      entryMethod: ExpenseEntryMethod.manual,
      amountCents: 570,
      merchant: 'Καφέ Γωνία',
      categoryId: 'coffee',
      date: DateTime(2027, 1, 2),
    ),
    id: 'expense',
    createdAt: timestamp,
    updatedAt: timestamp,
  );

  final export = find.widgetWithText(OvoloButton, 'Εξαγωγή ιστορικού');
  final location = find.widgetWithText(OvoloButton, 'Διαχείριση τοποθεσίας');
  final delete = find.widgetWithText(OvoloButton, 'Διαγραφή δεδομένων');

  Future<void> pumpScreen(
    WidgetTester tester, {
    Future<List<Expense>> Function()? loadExpenses,
    Future<void> Function()? deleteAllData,
    Future<bool> Function({required String name, required String csv})?
    saveFile,
    Future<void> Function()? openSettings,
  }) => tester.pumpWidget(
    MaterialApp(
      theme: OvoloTheme.light,
      home: DataPrivacyScreen(
        loadExpenses: loadExpenses ?? () async => [expense],
        deleteAllData: deleteAllData ?? () async => fail('Must not delete'),
        saveFile:
            saveFile ??
            ({required name, required csv}) async => fail('Must not save'),
        openSettings: openSettings ?? () async => fail('Must not open'),
        now: () => DateTime(2027, 1, 5, 23, 59),
      ),
    ),
  );

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  group('export', () {
    testWidgets('saves the expenses in a dated file', (tester) async {
      final files = <String, String>{};
      await pumpScreen(
        tester,
        saveFile: ({required name, required csv}) async {
          files[name] = csv;
          return true;
        },
      );

      await tap(tester, export);

      expect(files.keys, ['ovolo-2027-01-05.csv']);
      expect(files.values.single, contains('Καφέ Γωνία;Καφές;5,70'));
      expect(find.text('Το ιστορικό αποθηκεύτηκε.'), findsOneWidget);
    });

    testWidgets('says when there is nothing to export', (tester) async {
      await pumpScreen(tester, loadExpenses: () async => []);

      await tap(tester, export);

      expect(find.text('Δεν υπάρχουν έξοδα για εξαγωγή.'), findsOneWidget);
    });

    testWidgets('stays silent when the user cancels', (tester) async {
      await pumpScreen(
        tester,
        saveFile: ({required name, required csv}) async => false,
      );

      await tap(tester, export);

      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('reports a failure and can run again', (tester) async {
      var calls = 0;
      await pumpScreen(
        tester,
        saveFile: ({required name, required csv}) async {
          if (++calls == 1) throw StateError('disk full');
          return true;
        },
      );

      await tap(tester, export);
      expect(find.text('Η εξαγωγή απέτυχε. Δοκίμασε ξανά.'), findsOneWidget);

      await tap(tester, export);
      expect(find.text('Το ιστορικό αποθηκεύτηκε.'), findsOneWidget);
    });
  });

  group('deletion', () {
    testWidgets('runs only after confirmation', (tester) async {
      var calls = 0;
      await pumpScreen(tester, deleteAllData: () async => calls++);

      await tap(tester, delete);
      expect(calls, 0);
      await tap(tester, find.widgetWithText(TextButton, 'Διαγραφή'));

      expect(calls, 1);
      expect(find.text('Όλα τα δεδομένα διαγράφηκαν.'), findsOneWidget);
    });

    testWidgets('does nothing when cancelled or dismissed', (tester) async {
      await pumpScreen(tester);

      await tap(tester, delete);
      await tap(tester, find.widgetWithText(TextButton, 'Ακύρωση'));
      await tap(tester, delete);
      await tester.tapAt(const Offset(5, 5));
      await tester.pumpAndSettle();

      expect(find.byType(AlertDialog), findsNothing);
      expect(find.byType(SnackBar), findsNothing);
    });

    testWidgets('reports a failure', (tester) async {
      await pumpScreen(
        tester,
        deleteAllData: () async => throw StateError('locked'),
      );

      await tap(tester, delete);
      await tap(tester, find.widgetWithText(TextButton, 'Διαγραφή'));

      expect(find.text('Η διαγραφή απέτυχε. Δοκίμασε ξανά.'), findsOneWidget);
    });
  });

  testWidgets('opens the device settings or says it could not', (tester) async {
    var calls = 0;
    await pumpScreen(
      tester,
      openSettings: () async {
        if (++calls == 2) throw StateError('no settings');
      },
    );

    await tap(tester, location);
    expect(find.byType(SnackBar), findsNothing);

    await tap(tester, location);
    expect(
      find.text('Οι ρυθμίσεις δεν άνοιξαν. Δοκίμασε ξανά.'),
      findsOneWidget,
    );
  });

  testWidgets('locks the buttons while an action runs', (tester) async {
    final saving = Completer<bool>();
    await pumpScreen(
      tester,
      saveFile: ({required name, required csv}) => saving.future,
    );

    await tap(tester, export);
    for (final button in [export, location, delete]) {
      expect(tester.widget<OvoloButton>(button).onPressed, isNull);
    }

    saving.complete(false);
    await tester.pumpAndSettle();
    expect(tester.widget<OvoloButton>(delete).onPressed, isNotNull);
  });

  testWidgets('fits a small screen with large text', (tester) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await pumpScreen(tester, deleteAllData: () async {});

    await tap(tester, delete);

    expect(find.byType(AlertDialog), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
