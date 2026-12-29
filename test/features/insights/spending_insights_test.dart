import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ovolo/core/app/app_dependencies.dart';
import 'package:ovolo/core/models/budget.dart';
import 'package:ovolo/core/models/expense.dart';
import 'package:ovolo/core/models/expense_draft.dart';
import 'package:ovolo/core/models/expense_entry_method.dart';
import 'package:ovolo/core/theme/ovolo_theme.dart';
import 'package:ovolo/features/dashboard/dashboard_data.dart';
import 'package:ovolo/features/gamification/gamification_engine.dart';
import 'package:ovolo/features/gamification/monthly_overview_screen.dart';
import 'package:ovolo/features/insights/spending_insights.dart';
import 'package:ovolo/features/insights/spending_insights_card.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

final november = DateTime(2026, 11);
final october = DateTime(2026, 10);
final now = DateTime(2026, 12, 1);

Expense expense(String id, String category, int cents, {DateTime? date}) =>
    Expense.fromDraft(
      draft: ExpenseDraft(
        entryMethod: ExpenseEntryMethod.manual,
        amountCents: cents,
        merchant: id,
        categoryId: category,
        date: date ?? november,
      ),
      id: id,
      createdAt: DateTime.utc(2026, 11, 1),
      updatedAt: DateTime.utc(2026, 11, 1),
    );

Budget budget(String category, int cents) => Budget(
  id: category,
  year: 2026,
  month: 11,
  categoryId: category,
  monthlyLimitCents: cents,
);

SpendingInsights calculate({
  List<Expense> expenses = const [],
  List<Budget> budgets = const [],
  bool completed = true,
  DateTime? previous,
}) => SpendingInsights.calculate(
  current: DashboardData(month: november, expenses: expenses, budgets: budgets),
  previous: DashboardData(
    month: previous ?? october,
    expenses: expenses,
    budgets: const [],
  ),
  isCompleted: completed,
);

void main() {
  sqfliteFfiInit();

  test(
    'dominant category uses total spending and frequency counts records',
    () {
      final data = calculate(
        expenses: [
          expense('a', 'food', 100),
          expense('b', 'coffee', 20),
          expense('c', 'coffee', 30),
          expense('old', 'coffee', 1000, date: october),
        ],
      );
      expect(data.dominantCategoryId, 'food');
      expect(data.dominantSpentCents, 100);
      expect(data.purchaseFrequency, {'food': 1, 'coffee': 2});
      expect(data.guidance, contains('Καφές: 2 καταχωρήσεις.'));
      expect(data.guidance, contains('Φαγητό: 1 καταχώρηση.'));
    },
  );

  test(
    'equal spending chooses ascending stable ID independent of input order',
    () {
      final values = [expense('a', 'food', 100), expense('b', 'coffee', 100)];
      final first = calculate(expenses: values);
      final second = calculate(expenses: values.reversed.toList());
      expect(first.dominantCategoryId, 'coffee');
      expect(second.dominantCategoryId, 'coffee');
      expect(first.guidance, second.guidance);
      expect(first.guidance.first, 'Μεγαλύτερη δαπάνη: Καφές (1 €).');
    },
  );

  test('monthly comparison requires consecutive completed months with positive previous spending', () {
    final values = [
      expense('a', 'food', 80),
      expense('b', 'food', 100, date: october),
    ];
    expect(calculate(expenses: values).comparisonPercent, -20);
    expect(calculate(expenses: [values.first]).comparisonPercent, isNull);
    expect(calculate(expenses: [values.last]).comparisonPercent, isNull);
    expect(
      calculate(expenses: values, completed: false).comparisonPercent,
      isNull,
    );
    expect(
      calculate(
        expenses: values,
        previous: DateTime(2026, 9),
      ).comparisonPercent,
      isNull,
    );
    expect(
      calculate(expenses: [expense('a', 'food', 125), values.last])
          .comparisonPercent,
      25,
    );
  });

  test('warning begins at 80 percent and over begins above limit', () {
    for (final (amount, expected) in [
      (79, null),
      (80, BudgetStatus.warning),
      (100, BudgetStatus.warning),
      (101, BudgetStatus.over),
    ]) {
      final result = calculate(
        expenses: [expense('a', 'coffee', amount)],
        budgets: [budget('coffee', 100)],
      );
      expect(result.budgetWarnings['coffee']?.status, expected);
    }
    final over = calculate(
      expenses: [expense('a', 'coffee', 101)],
      budgets: [budget('coffee', 100)],
    );
    expect(
      over.guidance,
      contains('Καφές: υπέρβαση ορίου κατά 0,01 €. Ελέγξτε τις δαπάνες.'),
    );
    final warning = calculate(
      expenses: [expense('a', 'coffee', 80)],
      budgets: [budget('coffee', 100)],
    );
    expect(
      warning.guidance,
      contains(
        'Καφές: 0,80 € από 1 €. Έχετε φτάσει τουλάχιστον το 80% του ορίου.',
      ),
    );
    expect(
      calculate(
        expenses: [expense('a', 'coffee', 2)],
        budgets: [budget('coffee', 3)],
      ).budgetWarnings,
      isEmpty,
    );
  });

  test('zero limits explicitly distinguish no spending and over-limit', () {
    final empty = calculate(budgets: [budget('coffee', 0)]);
    expect(empty.budgetWarnings, isEmpty);
    expect(empty.guidance, contains('Καφές: μηδενικό όριο, χωρίς έξοδα.'));
    final over = calculate(
      expenses: [expense('a', 'coffee', 1)],
      budgets: [budget('coffee', 0)],
    );
    expect(over.budgetWarnings['coffee']!.status, BudgetStatus.over);
    expect(
      over.guidance,
      contains('Καφές: υπέρβαση μηδενικού ορίου κατά 0,01 €. Ελέγξτε το όριο.'),
    );
  });

  test('empty data and missing budgets produce honest messages and immutable results', () {
    final result = calculate();
    expect(result.dominantCategoryId, isNull);
    expect(result.dominantSpentCents, isNull);
    expect(result.comparisonPercent, isNull);
    expect(result.purchaseFrequency, isEmpty);
    expect(result.budgetWarnings, isEmpty);
    expect(result.guidance, [
      'Δεν υπάρχουν καταχωρήσεις για ανάλυση αυτόν τον μήνα.',
      'Δεν έχουν οριστεί όρια ανά κατηγορία.',
    ]);
    expect(() => result.guidance.add('x'), throwsUnsupportedError);
    expect(
      () => result.purchaseFrequency['coffee'] = 1,
      throwsUnsupportedError,
    );
  });

  testWidgets('renders the reusable card at narrow width', (tester) async {
    tester.view.physicalSize = const Size(375, 812);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final insights = calculate(
      expenses: [expense('a', 'coffee', 80)],
      budgets: [budget('coffee', 100)],
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: OvoloTheme.light,
        home: Scaffold(
          body: ListView(
            padding: const EdgeInsets.all(24),
            children: [SpendingInsightsCard(insights: insights)],
          ),
        ),
      ),
    );
    expect(find.text('Ανάλυση δαπανών'), findsOneWidget);
    expect(find.text('Μεγαλύτερη δαπάνη: Καφές (0,80 €).'), findsOneWidget);
    expect(find.text('Καφές: 1 καταχώρηση.'), findsOneWidget);
    expect(find.textContaining('80% του ορίου'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'overview hides guidance during load failure and restores it on retry',
    (tester) async {
      final pending = Completer<MonthlyOverview>();
      var calls = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: MonthlyOverviewScreen(
            dependencies: null,
            now: now,
            loadOverview: (month, now) => ++calls == 1
                ? pending.future
                : Future.value(
                    MonthlyOverview.calculate(
                      month: month,
                      now: now,
                      expenses: [],
                      budgets: [],
                    ),
                  ),
          ),
        ),
      );
      expect(find.text('Φόρτωση…'), findsOneWidget);
      expect(find.byType(SpendingInsightsCard), findsNothing);
      pending.completeError(StateError('read failed'));
      await tester.pumpAndSettle();
      expect(find.text('Αδυναμία φόρτωσης μηνιαίας σύνοψης.'), findsOneWidget);
      expect(find.byType(SpendingInsightsCard), findsNothing);
      await tester.tap(find.text('Δοκιμή ξανά'));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(find.text('Ανάλυση δαπανών'), 100);
      expect(
        find.text('Δεν υπάρχουν καταχωρήσεις για ανάλυση αυτόν τον μήνα.'),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'overview refreshes insights after real SQLite expense and budget changes',
    (tester) async {
      final deps = (await tester.runAsync(
        () => AppDependencies.open(
          factory: databaseFactoryFfi,
          path: inMemoryDatabasePath,
        ),
      ))!;
      addTearDown(deps.close);
      await tester.runAsync(() async {
        await deps.expenses.insert(expense('a', 'coffee', 80));
        await deps.budgets.insert(budget('coffee', 100));
        await tester.pumpWidget(
          MaterialApp(
            theme: OvoloTheme.light,
            home: MonthlyOverviewScreen(dependencies: deps, now: now),
          ),
        );
      });

      Future<void> waitForCard() async {
        await tester.runAsync(() async {
          for (var attempt = 0; attempt < 100; attempt++) {
            await Future<void>.delayed(const Duration(milliseconds: 10));
            await tester.pump();
            if (find.text('Νοέμβριος').evaluate().isNotEmpty) return;
          }
        });
        await tester.scrollUntilVisible(find.text('Ανάλυση δαπανών'), 120);
      }

      await waitForCard();
      expect(find.text('Μεγαλύτερη δαπάνη: Καφές (0,80 €).'), findsOneWidget);
      await tester.runAsync(() async {
        await deps.expenses.insert(expense('b', 'food', 200));
        await deps.budgets.update(budget('coffee', 50));
        await tester.tap(find.byTooltip('Ανανέωση σύνοψης'));
        await tester.pump();
      });
      await waitForCard();
      expect(find.text('Μεγαλύτερη δαπάνη: Φαγητό (2 €).'), findsOneWidget);
      expect(
        find.text('Καφές: υπέρβαση ορίου κατά 0,30 €. Ελέγξτε τις δαπάνες.'),
        findsOneWidget,
      );
    },
  );
}
