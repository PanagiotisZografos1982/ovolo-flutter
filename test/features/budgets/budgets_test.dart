import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ovolo/core/app/app_dependencies.dart';
import 'package:ovolo/core/app/app_shell.dart';
import 'package:ovolo/core/models/budget.dart';
import 'package:ovolo/core/theme/ovolo_theme.dart';
import 'package:ovolo/features/budgets/budget_editor.dart';
import 'package:ovolo/features/budgets/budgets_screen.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();

  Future<AppDependencies> open([String path = inMemoryDatabasePath]) async {
    final deps = await AppDependencies.open(
      factory: databaseFactoryFfi,
      path: path,
    );
    addTearDown(deps.close);
    return deps;
  }

  test('parses exact cents, decimal separators, zero and blank values', () {
    for (final (input, cents) in [
      ('', null),
      ('  ', null),
      ('0', 0),
      ('1', 100),
      (' 01,05 ', 105),
      ('1.5', 150),
      ('0,01', 1),
      ('90071992547409,93', 9007199254740993),
      ('92233720368547758,07', 9223372036854775807),
    ]) {
      expect(parseBudgetAmount(input), cents);
      if (cents != null) {
        expect(parseBudgetAmount(formatBudgetAmount(cents)), cents);
      }
    }
  });

  test('rejects invalid, negative, excess precision and overflow input', () {
    for (final input in [
      '-1',
      '+1',
      '1,',
      '.5',
      '1,234',
      '1.2.3',
      '1 000',
      'NaN',
      '1e2',
      '1 €',
      '92233720368547758,08',
    ]) {
      expect(
        () => parseBudgetAmount(input),
        throwsFormatException,
        reason: input,
      );
    }
  });

  test('creates missing budgets and updates existing identities without duplicates', () async {
    final deps = await open();
    final editor = BudgetEditor(deps.budgets, DateTime(2026, 11));
    expect(await editor.load(), isEmpty);
    await deps.budgets.insert(
      Budget(
        id: 'existing-food',
        year: 2026,
        month: 11,
        categoryId: 'food',
        monthlyLimitCents: 500,
      ),
    );
    final saved = await editor.save({
      null: 12345,
      'food': 0,
      'uncategorized': 50,
    });
    expect(saved, hasLength(3));
    expect(saved.first.isTotal, isTrue);
    expect(saved.first.monthlyLimitCents, 12345);
    expect(
      saved.singleWhere((b) => b.categoryId == 'food').id,
      'existing-food',
    );
    expect(
      saved.singleWhere((b) => b.categoryId == 'food').monthlyLimitCents,
      0,
    );
    expect(
      saved
          .singleWhere((b) => b.categoryId == 'uncategorized')
          .monthlyLimitCents,
      50,
    );
    final second = await editor.save({
      null: 12345,
      'food': 0,
      'uncategorized': 50,
    });
    expect(second.map((b) => b.id), saved.map((b) => b.id));
    expect(await editor.save({}), hasLength(3));
  });

  test('validates all changes before saving and isolates months', () async {
    final deps = await open();
    final editor = BudgetEditor(deps.budgets, DateTime(2026, 11));
    final other = BudgetEditor(deps.budgets, DateTime(2026, 12));
    await other.save({null: 500});
    await expectLater(
      editor.save({null: 100, 'food': -1}),
      throwsArgumentError,
    );
    await expectLater(
      editor.save({null: 100, 'unknown': 200}),
      throwsArgumentError,
    );
    expect(await editor.load(), isEmpty);
    expect((await other.load()).single.monthlyLimitCents, 500);
  });

  test('saved limits persist after reopening file database', () async {
    final directory = await Directory.systemTemp.createTemp('ovolo_budget_ui_');
    addTearDown(() => directory.delete(recursive: true));
    final path = p.join(directory.path, 'ovolo.db');
    final first = await open(path);
    final period = DateTime(2026, 11);
    await BudgetEditor(first.budgets, period).save({null: 999, 'coffee': 0});
    await first.close();
    final second = await open(path);
    final saved = await BudgetEditor(second.budgets, period).load();
    expect(saved.map((b) => b.monthlyLimitCents), [999, 0]);
  });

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

  Finder field(String id) => find.byKey(ValueKey('budget-$id'));

  Future<void> show(WidgetTester tester, AppDependencies deps) async {
    await tester.runAsync(
      () => tester.pumpWidget(
        MaterialApp(
          theme: OvoloTheme.light,
          home: Scaffold(body: BudgetsScreen(dependencies: deps)),
        ),
      ),
    );
    await waitFor(tester, field('total'));
  }

  testWidgets(
    'loads initial fields, validates offscreen inputs and saves changes',
    (tester) async {
      tester.view.physicalSize = const Size(375, 812);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final deps = (await tester.runAsync(open))!;
      final editor = BudgetEditor(deps.budgets, DateTime.now());
      await tester.runAsync(() => editor.save({null: 500, 'food': 150}));
      await show(tester, deps);
      expect(
        tester.widget<TextFormField>(field('total')).controller!.text,
        '5',
      );
      expect(
        tester.widget<TextFormField>(field('food')).controller!.text,
        '1,50',
      );
      expect(
        tester.widget<TextFormField>(field('coffee')).controller!.text,
        '',
      );
      await tester.enterText(field('total'), '-1');
      await tester.ensureVisible(find.text('Αποθήκευση αλλαγών'));
      await tester.tap(find.text('Αποθήκευση αλλαγών'));
      await tester.pumpAndSettle();
      expect(
        find.text('Εισάγετε έγκυρο ποσό έως δύο δεκαδικά.'),
        findsOneWidget,
      );
      expect(
        (await tester.runAsync(editor.load))!.first.monthlyLimitCents,
        500,
      );
      await tester.ensureVisible(field('total'));
      await tester.enterText(field('total'), '12,34');
      await tester.ensureVisible(field('food'));
      await tester.enterText(field('food'), '');
      await tester.ensureVisible(field('coffee'));
      await tester.enterText(field('coffee'), '0');
      await tester.ensureVisible(find.text('Αποθήκευση αλλαγών'));
      await tester.runAsync(() async {
        await tester.tap(find.text('Αποθήκευση αλλαγών'));
        await tester.pump();
      });
      await waitFor(tester, find.text('Οι αλλαγές αποθηκεύτηκαν.'));
      final saved = (await tester.runAsync(editor.load))!;
      expect(saved.map((b) => b.monthlyLimitCents), [1234, 0, 150]);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('load failure shows retry without an editable form', (
    tester,
  ) async {
    final deps = (await tester.runAsync(open))!;
    await tester.runAsync(deps.close);
    await tester.runAsync(
      () => tester.pumpWidget(
        MaterialApp(
          home: Scaffold(body: BudgetsScreen(dependencies: deps)),
        ),
      ),
    );
    await waitFor(tester, find.text('Αδυναμία φόρτωσης ορίων.'));
    expect(find.byType(TextFormField), findsNothing);
    await tester.runAsync(() async {
      await tester.tap(find.text('Δοκιμή ξανά'));
      await tester.pump();
    });
    await waitFor(tester, find.text('Αδυναμία φόρτωσης ορίων.'));
  });

  testWidgets('saved budget appears when navigating back to Dashboard', (
    tester,
  ) async {
    final deps = (await tester.runAsync(open))!;
    await tester.runAsync(
      () => tester.pumpWidget(
        MaterialApp(
          theme: OvoloTheme.light,
          home: AppShell(dependencies: deps),
        ),
      ),
    );
    await waitFor(tester, find.text('Δεν έχει οριστεί μηνιαίο όριο'));
    await tester.runAsync(() async {
      await tester.tap(find.widgetWithText(NavigationDestination, 'Budgets'));
      await tester.pump();
    });
    await waitFor(tester, field('total'));
    await tester.enterText(field('total'), '42');
    await tester.ensureVisible(find.text('Αποθήκευση αλλαγών'));
    await tester.runAsync(() async {
      await tester.tap(find.text('Αποθήκευση αλλαγών'));
      await tester.pump();
    });
    await waitFor(tester, find.text('Οι αλλαγές αποθηκεύτηκαν.'));
    await tester.runAsync(() async {
      await tester.tap(find.widgetWithText(NavigationDestination, 'Dashboard'));
      await tester.pump();
    });
    await waitFor(tester, find.text('από 42 € όριο'));
  });
  testWidgets('save failures retain edits and permit a retry', (tester) async {
    final deps = (await tester.runAsync(open))!;
    await show(tester, deps);
    await tester.enterText(field('total'), '12,34');
    await tester.runAsync(deps.close);
    await tester.ensureVisible(find.text('Αποθήκευση αλλαγών'));
    await tester.runAsync(() async {
      await tester.tap(find.text('Αποθήκευση αλλαγών'));
      await tester.pump();
    });
    final failure = find.textContaining('Η αποθήκευση απέτυχε.');
    await waitFor(tester, failure);
    expect(
      tester.widget<TextFormField>(field('total')).controller!.text,
      '12,34',
    );
    expect(find.text('Οι αλλαγές αποθηκεύτηκαν.'), findsNothing);
    expect(find.text('Αποθήκευση αλλαγών'), findsOneWidget);
    await tester.ensureVisible(find.text('Αποθήκευση αλλαγών'));
    await tester.pumpAndSettle();
    await tester.runAsync(() async {
      await tester.tap(find.text('Αποθήκευση αλλαγών'));
      await tester.pump();
    });
    await waitFor(tester, failure);
    expect(
      tester.widget<TextFormField>(field('total')).controller!.text,
      '12,34',
    );
  });
}
