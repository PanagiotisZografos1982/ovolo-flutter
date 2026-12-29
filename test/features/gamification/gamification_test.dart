import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ovolo/core/app/app_dependencies.dart';
import 'package:ovolo/core/app/app_shell.dart';
import 'package:ovolo/core/models/budget.dart';
import 'package:ovolo/core/models/expense.dart';
import 'package:ovolo/core/models/expense_draft.dart';
import 'package:ovolo/core/models/expense_entry_method.dart';
import 'package:ovolo/core/theme/ovolo_theme.dart';
import 'package:ovolo/features/gamification/gamification_engine.dart';
import 'package:ovolo/features/gamification/monthly_overview_screen.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

final now = DateTime(2026, 12, 1);
final november = DateTime(2026, 11);
final october = DateTime(2026, 10);

Budget budget(String? category, int cents, {DateTime? month}) {
  final date = month ?? november;
  return Budget(
    id: '${date.year}-${date.month}-${category ?? 'total'}',
    year: date.year,
    month: date.month,
    categoryId: category,
    monthlyLimitCents: cents,
  );
}

Expense expense(String id, int cents, String category, {DateTime? date}) =>
    Expense.fromDraft(
      draft: ExpenseDraft(
        entryMethod: ExpenseEntryMethod.manual,
        amountCents: cents,
        merchant: id,
        categoryId: category,
        date: date ?? november,
      ),
      id: id,
      createdAt: DateTime.utc(2026, 11),
      updatedAt: DateTime.utc(2026, 11),
    );

MonthlyOverview calculate({
  DateTime? month,
  DateTime? asOf,
  List<Expense> expenses = const [],
  List<Budget> budgets = const [],
}) => MonthlyOverview.calculate(
  month: month ?? november,
  now: asOf ?? now,
  expenses: expenses,
  budgets: budgets,
);

void main() {
  sqfliteFfiInit();

  test('total budget earns 100 points at or below limit', () {
    final result = calculate(
      expenses: [expense('one', 100, 'food')],
      budgets: [budget(null, 100)],
    );
    expect(result.points, 100);
    expect(result.badges, {Achievement.consistent});
    expect(result.configuredGoals, 1);
    expect(result.respectedGoals, 1);
    expect(result.goalProgress, 1);
  });

  test('each respected category earns 50 and three earn steady', () {
    final result = calculate(
      expenses: [
        expense('coffee', 100, 'coffee'),
        expense('food', 100, 'food'),
        expense('transport', 100, 'transportation'),
        expense('over', 101, 'supermarket'),
      ],
      budgets: [
        budget('coffee', 100),
        budget('food', 100),
        budget('transportation', 100),
        budget('supermarket', 100),
        budget(null, 400),
      ],
    );
    expect(result.points, 150);
    expect(result.badges, {Achievement.steady});
    expect(result.respectedGoals, 3);
    expect(result.configuredGoals, 5);
  });

  test('all configured limits earn both badges and additive rewards', () {
    final result = calculate(
      budgets: [
        budget(null, 0),
        budget('coffee', 0),
        budget('food', 0),
        budget('uncategorized', 0),
      ],
    );
    expect(result.points, 250);
    expect(result.badges, {Achievement.steady, Achievement.consistent});
    expect(result.dashboard.categoryBudgets.map((c) => c.progress.fraction), [
      0,
      0,
      0,
    ]);
  });

  test('missing budgets never earn rewards or vacuous badges', () {
    final result = calculate(
      expenses: [expense('one', 10, 'food')],
      budgets: [budget('food', 100, month: october)],
    );
    expect(result.points, 0);
    expect(result.badges, isEmpty);
    expect(result.configuredGoals, 0);
    expect(result.goalProgress, 0);
  });

  test('category-only consistency and zero limits respect exact scope', () {
    final result = calculate(
      expenses: [expense('food', 10, 'food')],
      budgets: [budget('coffee', 0)],
    );
    expect(result.points, 50);
    expect(result.badges, {Achievement.consistent});
    final over = calculate(
      expenses: [expense('coffee', 1, 'coffee')],
      budgets: [budget(null, 0), budget('coffee', 0)],
    );
    expect(over.points, 0);
    expect(over.badges, isEmpty);
    expect(over.dashboard.categoryBudgets.single.progress.fraction, 1);
  });

  test('current and future months do not award points or badges', () {
    for (final month in [now, DateTime(2027, 1)]) {
      final result = calculate(
        month: month,
        budgets: [
          budget(null, 0, month: month),
          budget('food', 0, month: month),
        ],
      );
      expect(result.isCompleted, isFalse);
      expect(result.points, 0);
      expect(result.badges, isEmpty);
      expect(result.respectedGoals, 2);
    }
    expect(
      calculate(month: DateTime(2025, 12), asOf: DateTime(2026, 1)).isCompleted,
      isTrue,
    );
  });

  test('repeat calculations return identical rewards without accumulation', () {
    final budgets = [budget(null, 500), budget('coffee', 100)];
    final expenses = [expense('one', 50, 'coffee')];
    final first = calculate(budgets: budgets, expenses: expenses);
    final second = calculate(
      budgets: budgets.reversed.toList(),
      expenses: expenses,
    );
    expect(first.points, 150);
    expect(second.points, first.points);
    expect(second.badges, first.badges);
  });

  test(
    'comparison uses actual completed month expenses and requires both months',
    () {
      final expenses = [
        expense('current', 75, 'coffee'),
        expense('previous', 100, 'food', date: october),
      ];
      expect(calculate(expenses: expenses).comparisonPercent, -25);
      expect(calculate(expenses: [expenses.first]).comparisonPercent, isNull);
      expect(calculate(expenses: [expenses.last]).comparisonPercent, isNull);
      expect(
        calculate(
          expenses: expenses,
          asOf: DateTime(2026, 11, 30),
        ).comparisonPercent,
        isNull,
      );
      final january = DateTime(2026, 1);
      expect(
        calculate(
          month: january,
          expenses: [
            expense('jan', 150, 'food', date: january),
            expense('dec', 100, 'food', date: DateTime(2025, 12)),
          ],
        ).comparisonPercent,
        50,
      );
    },
  );

  Future<void> render(
    WidgetTester tester,
    Future<MonthlyOverview> Function(DateTime, DateTime) loader,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: OvoloTheme.light,
        home: MonthlyOverviewScreen(
          dependencies: null,
          now: now,
          loadOverview: loader,
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('renders completed month goals, points, categories and badges', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(375, 812);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await render(
      tester,
      (month, now) async => calculate(
        month: month,
        asOf: now,
        expenses: [
          expense('current', 90, 'supermarket'),
          expense('old', 100, 'food', date: october),
        ],
        budgets: [
          budget(null, 100),
          budget('supermarket', 100),
          budget('food', 0),
          budget('coffee', 0),
        ],
      ),
    );
    expect(find.text('Μηνιαία σύνοψη'), findsOneWidget);
    expect(find.text('4 από 4 στόχους'), findsOneWidget);
    expect(find.text('Πόντοι μήνα: 250'), findsOneWidget);
    expect(find.text('Σταθερός'), findsOneWidget);
    expect(find.text('Συνεπής'), findsOneWidget);
    expect(find.text('Κατακτήθηκε'), findsNWidgets(2));
    await tester.scrollUntilVisible(
      find.text('-10% σε σχέση με τον Οκτώβριο'),
      150,
    );
    expect(find.text('-10% σε σχέση με τον Οκτώβριο'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('empty and current-month states show no rewards', (tester) async {
    await render(
      tester,
      (month, now) async => calculate(month: month, asOf: now),
    );
    expect(find.text('0 από 0 στόχους'), findsOneWidget);
    expect(find.text('Πόντοι μήνα: 0'), findsOneWidget);
    expect(find.text('Κλειδωμένο'), findsNWidgets(2));
    expect(
      find.text('Δεν έχουν οριστεί προϋπολογισμοί για αυτόν τον μήνα.'),
      findsOneWidget,
    );
    expect(
      find.text('Δεν υπάρχουν καταχωρημένα έξοδα για αυτόν τον μήνα.'),
      findsOneWidget,
    );
    await tester.tap(find.byTooltip('Επόμενος μήνας'));
    await tester.pumpAndSettle();
    expect(find.text('Δεκέμβριος 2026'), findsOneWidget);
    expect(
      find.text('Οι επιβραβεύσεις υπολογίζονται μετά τη λήξη του μήνα.'),
      findsOneWidget,
    );
    expect(
      tester
          .widget<IconButton>(
            find.widgetWithIcon(IconButton, Icons.chevron_right),
          )
          .onPressed,
      isNull,
    );
  });

  testWidgets('loading failure supports retry', (tester) async {
    final pending = Completer<MonthlyOverview>();
    var calls = 0;
    await render(tester, (month, now) {
      calls++;
      return calls == 1
          ? pending.future
          : Future.value(calculate(month: month, asOf: now));
    });
    expect(find.text('Φόρτωση…'), findsOneWidget);
    pending.completeError(StateError('database unavailable'));
    await tester.pumpAndSettle();
    expect(find.text('Αδυναμία φόρτωσης μηνιαίας σύνοψης.'), findsOneWidget);
    await tester.tap(find.text('Δοκιμή ξανά'));
    await tester.pumpAndSettle();
    expect(calls, 2);
    expect(find.text('Πόντοι μήνα: 0'), findsOneWidget);
  });

  testWidgets(
    'Dashboard action opens overview using real SQLite and back returns',
    (tester) async {
      final deps = (await tester.runAsync(
        () => AppDependencies.open(
          factory: databaseFactoryFfi,
          path: inMemoryDatabasePath,
        ),
      ))!;
      addTearDown(deps.close);
      final today = DateTime.now();
      final month = DateTime(today.year, today.month - 1);
      await tester.runAsync(() async {
        await deps.expenses.insert(
          expense('recent', 100, 'coffee', date: month),
        );
        await deps.budgets.insert(budget(null, 100, month: month));
        await tester.pumpWidget(
          MaterialApp(
            theme: OvoloTheme.light,
            home: AppShell(dependencies: deps),
          ),
        );
        await tester.pump();
        await tester.tap(find.byTooltip('Μηνιαία σύνοψη'));
        await tester.pump();
        for (var attempt = 0; attempt < 100; attempt++) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
          await tester.pump();
          if (find.text('Πόντοι μήνα: 100').evaluate().isNotEmpty) break;
        }
      });
      await tester.pumpAndSettle();
      expect(find.byType(MonthlyOverviewScreen), findsOneWidget);
      expect(find.text('Πόντοι μήνα: 100'), findsOneWidget);
      expect(find.text('Συνεπής'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byType(MonthlyOverviewScreen), findsNothing);
      expect(find.byType(AppShell), findsOneWidget);
      expect(
        tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex,
        0,
      );
    },
  );
}
