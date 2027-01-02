import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ovolo/core/theme/ovolo_theme.dart';
import 'package:ovolo/features/habits/domain/behavioral_insight.dart';
import 'package:ovolo/features/habits/domain/category_habit_summary.dart';
import 'package:ovolo/features/habits/domain/habit_comparison.dart';
import 'package:ovolo/features/habits/domain/habits_period.dart';
import 'package:ovolo/features/habits/domain/merchant_habit_summary.dart';
import 'package:ovolo/features/habits/domain/small_recurring_pattern.dart';
import 'package:ovolo/features/habits/domain/spending_habit_summary.dart';
import 'package:ovolo/features/habits/widgets/behavioral_insights_section.dart';
import 'package:ovolo/features/habits/widgets/category_habits_card.dart';
import 'package:ovolo/features/habits/widgets/habit_comparison_section.dart';
import 'package:ovolo/features/habits/widgets/habits_period_selector.dart';
import 'package:ovolo/features/habits/widgets/habits_state_views.dart';
import 'package:ovolo/features/habits/widgets/habits_summary_card.dart';
import 'package:ovolo/features/habits/widgets/recurring_patterns_card.dart';

Widget _wrap(Widget child) => MaterialApp(
  theme: OvoloTheme.light,
  home: Scaffold(
    body: SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: child,
    ),
  ),
);

void main() {
  group('HabitsPeriodSelector', () {
    testWidgets('renders Greek labels, enforces 48dp targets, selection semantics, and suppresses stale ranges', (tester) async {
      HabitsPeriodKind? picked;
      var refreshed = 0;
      final marchPeriod = HabitsPeriod.resolve(
        kind: HabitsPeriodKind.currentMonth,
        referenceDate: DateTime(2026, 3, 15),
      );

      await tester.pumpWidget(
        _wrap(
          HabitsPeriodSelector(
            selectedPeriodKind: HabitsPeriodKind.currentMonth,
            resolvedPeriod: marchPeriod,
            canSelectPeriod: true,
            canRefresh: true,
            onPeriodSelected: (k) => picked = k,
            onRefresh: () => refreshed++,
          ),
        ),
      );

      expect(find.text('Τρέχων μήνας'), findsOneWidget);
      expect(find.text('30 ημέρες'), findsOneWidget);
      expect(find.text('7 ημέρες'), findsOneWidget);
      expect(
        find.text('Διάστημα: 1/3/2026 – 15/3/2026 (15 ημέρες)'),
        findsOneWidget,
      );

      // Verify minimum 48dp interactive targets.
      for (final kind in HabitsPeriodKind.values) {
        final size = tester.getSize(find.byKey(ValueKey('habits_period_${kind.name}')));
        expect(size.height, greaterThanOrEqualTo(48));
        expect(size.width, greaterThanOrEqualTo(48));
      }
      final refreshSize = tester.getSize(find.byKey(const ValueKey('habits_refresh_button')));
      expect(refreshSize.height, greaterThanOrEqualTo(48));

      // Verify selected semantics on active chip.
      final selectedSemantics = tester.getSemantics(
        find.byKey(const ValueKey('habits_period_currentMonth')),
      );
      expect(selectedSemantics.flagsCollection.isSelected, isNotNull);

      await tester.tap(find.text('7 ημέρες'));
      expect(picked, HabitsPeriodKind.last7Days);
      await tester.tap(find.text('Ανανέωση'));
      expect(refreshed, 1);

      // Mismatched resolvedPeriod must NOT show outdated range under newly selected kind.
      await tester.pumpWidget(
        _wrap(
          HabitsPeriodSelector(
            selectedPeriodKind: HabitsPeriodKind.last7Days,
            resolvedPeriod: marchPeriod,
            canSelectPeriod: true,
            canRefresh: false,
            onPeriodSelected: (_) {},
            onRefresh: () => refreshed++,
          ),
        ),
      );
      expect(find.byKey(const ValueKey('habits_selected_range_label')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('habits_refresh_button')));
      expect(refreshed, 1); // Disabled while canRefresh == false.
    });
  });

  group('HabitsSummaryCard', () {
    testWidgets('shows explicit denominators, omits null averages, and never implies zero real-world spending', (tester) async {
      final summary = SpendingHabitSummary(
        totalSpentCents: 4700,
        recordedExpenseCount: 5,
        activeDaysCount: 4,
        periodCalendarDays: 10,
        activeDaysShareBasisPoints: 4000,
        averageExpensesPerActiveDayTenths: 13,
        averagePerExpenseCents: 940,
        averagePerActiveDayCents: 1175,
        averagePerCalendarDayCents: 470,
      );

      await tester.pumpWidget(_wrap(HabitsSummaryCard(summary: summary)));
      expect(find.text('47 €'), findsOneWidget);
      expect(find.text('5 καταχωρήσεις'), findsOneWidget);
      expect(find.text('4 από 10 ημέρες'), findsOneWidget);
      expect(find.text('9,40 €'), findsOneWidget);
      expect(find.text('11,75 €'), findsOneWidget);
      expect(find.text('4,70 €'), findsOneWidget);
      expect(find.text('Με παρονομαστή 10 ημέρες περιόδου'), findsOneWidget);
      expect(find.text('1,3 καταχωρήσεις ανά ενεργή ημέρα'), findsOneWidget);

      // Empty summary omits null averages instead of rendering 0 €.
      await tester.pumpWidget(
        _wrap(
          HabitsSummaryCard(
            summary: SpendingHabitSummary.empty(periodCalendarDays: 7),
          ),
        ),
      );
      expect(find.text('Μέσος όρος ανά καταχώρηση'), findsNothing);
      expect(find.text('0 από 7 ημέρες'), findsOneWidget);

      // Exact 1.0 expense/active day uses Greek singular "1 καταχώρηση ανά ενεργή ημέρα".
      await tester.pumpWidget(
        _wrap(
          HabitsSummaryCard(
            summary: SpendingHabitSummary(
              totalSpentCents: 600,
              recordedExpenseCount: 2,
              activeDaysCount: 2,
              periodCalendarDays: 7,
              activeDaysShareBasisPoints: 2857,
              averageExpensesPerActiveDayTenths: 10,
              averagePerExpenseCents: 300,
              averagePerActiveDayCents: 300,
              averagePerCalendarDayCents: 86,
            ),
          ),
        ),
      );
      expect(find.text('1 καταχώρηση ανά ενεργή ημέρα'), findsOneWidget);
    });
  });

  group('HabitComparisonSection', () {
    final currentWindow = HabitsDateRange(
      start: DateTime(2026, 3, 1),
      end: DateTime(2026, 3, 28),
    );
    final previousWindow = HabitsDateRange(
      start: DateTime(2026, 2, 1),
      end: DateTime(2026, 2, 28),
    );

    testWidgets('avoids double rounding on +20.4996% and shows truncated month explanation', (tester) async {
      // Exact +20.4996% -> changeBasisPoints == 2050, MUST display "περίπου +20%", NOT "+21%".
      final comparison = HabitComparison(
        status: HabitComparisonStatus.available,
        currentWindow: currentWindow,
        previousWindow: previousWindow,
        isTruncatedForEqualDuration: true,
        currentSpentCents: 1204996,
        currentExpenseCount: 4,
        previousSpentCents: 1000000,
        previousExpenseCount: 4,
        deltaCents: 204996,
        deltaExpenseCount: 0,
        changeBasisPoints: 2050,
      );

      await tester.pumpWidget(
        _wrap(HabitComparisonSection(comparison: comparison)),
      );
      expect(
        find.textContaining('Αύξηση καταγεγραμμένων δαπανών: +2049,96 € (περίπου +20%)'),
        findsOneWidget,
      );
      expect(find.textContaining('21%'), findsNothing);
      expect(
        find.byKey(const ValueKey('habits_truncated_comparison_note')),
        findsOneWidget,
      );
      expect(find.textContaining('1/3/2026 – 28/3/2026'), findsOneWidget);
      expect(find.textContaining('1/2/2026 – 28/2/2026'), findsOneWidget);
    });

    testWidgets('renders zero change and all five unavailable comparison statuses honestly', (tester) async {
      final zeroChange = HabitComparison(
        status: HabitComparisonStatus.available,
        currentWindow: currentWindow,
        previousWindow: previousWindow,
        isTruncatedForEqualDuration: false,
        currentSpentCents: 5000,
        currentExpenseCount: 3,
        previousSpentCents: 5000,
        previousExpenseCount: 3,
        deltaCents: 0,
        deltaExpenseCount: 0,
        changeBasisPoints: 0,
      );
      await tester.pumpWidget(
        _wrap(HabitComparisonSection(comparison: zeroChange)),
      );
      expect(find.text('Καμία μεταβολή στο σύνολο (0 € · 0%)'), findsOneWidget);

      for (final comparison in [
        HabitComparison.periodOutOfRange(),
        HabitComparison(
          status: HabitComparisonStatus.insufficientElapsedDays,
          currentWindow: HabitsDateRange(
            start: DateTime(2026, 4, 1),
            end: DateTime(2026, 4, 2),
          ),
          previousWindow: HabitsDateRange(
            start: DateTime(2026, 3, 1),
            end: DateTime(2026, 3, 2),
          ),
          isTruncatedForEqualDuration: false,
          currentSpentCents: 1000,
          currentExpenseCount: 2,
          previousSpentCents: 1000,
          previousExpenseCount: 2,
          deltaCents: null,
          deltaExpenseCount: null,
          changeBasisPoints: null,
        ),
        HabitComparison(
          status: HabitComparisonStatus.missingCurrentData,
          currentWindow: currentWindow,
          previousWindow: previousWindow,
          isTruncatedForEqualDuration: false,
          currentSpentCents: 0,
          currentExpenseCount: 0,
          previousSpentCents: 1000,
          previousExpenseCount: 1,
          deltaCents: null,
          deltaExpenseCount: null,
          changeBasisPoints: null,
        ),
        HabitComparison(
          status: HabitComparisonStatus.missingPreviousData,
          currentWindow: currentWindow,
          previousWindow: previousWindow,
          isTruncatedForEqualDuration: false,
          currentSpentCents: 1000,
          currentExpenseCount: 1,
          previousSpentCents: 0,
          previousExpenseCount: 0,
          deltaCents: null,
          deltaExpenseCount: null,
          changeBasisPoints: null,
        ),
        HabitComparison(
          status: HabitComparisonStatus.unrepresentable,
          currentWindow: currentWindow,
          previousWindow: previousWindow,
          isTruncatedForEqualDuration: false,
          currentSpentCents: 9223372036854775807,
          currentExpenseCount: 1,
          previousSpentCents: 1,
          previousExpenseCount: 1,
          deltaCents: null,
          deltaExpenseCount: null,
          changeBasisPoints: null,
        ),
      ]) {
        await tester.pumpWidget(
          _wrap(HabitComparisonSection(comparison: comparison)),
        );
        expect(find.textContaining('NaN'), findsNothing);
        expect(find.textContaining('Infinity'), findsNothing);
        expect(tester.takeException(), isNull);
      }
    });
  });

  group('BehavioralInsightsSection, CategoryHabitsCard, RecurringPatternsCard, and FutureNotice', () {
    testWidgets('renders all four insight availability states without hardcoded thresholds or healthy claims', (tester) async {
      for (final availability in [
        HabitsInsightAvailability.empty,
        HabitsInsightAvailability.insufficientData,
        HabitsInsightAvailability.noNotablePatterns,
      ]) {
        await tester.pumpWidget(
          _wrap(
            BehavioralInsightsSection(
              availability: availability,
              insights: const [],
            ),
          ),
        );
        expect(find.textContaining('υγι'), findsNothing);
        expect(find.textContaining('ισορροπημ'), findsNothing);
        expect(tester.takeException(), isNull);
      }

      final insight = BehavioralInsight(
        type: BehavioralInsightType.categoryConcentration,
        priority: 4,
        observation: 'Η κατηγορία «Καφές» συγκεντρώνει το 60% του συνολικού καταγεγραμμένου ποσού.',
        suggestion: 'Αν θέλεις, δες αν αυτή η κατανομή ταιριάζει με τις προτεραιότητές σου για την περίοδο.',
        evidence: InsightEvidence(
          periodRange: HabitsDateRange(
            start: DateTime(2026, 4, 1),
            end: DateTime(2026, 4, 15),
          ),
          expenseCount: 3,
          distinctDaysCount: 2,
          amountCents: 3000,
          categoryId: 'coffee',
          percentageBasisPoints: 6000,
        ),
      );
      await tester.pumpWidget(
        _wrap(
          BehavioralInsightsSection(
            availability: HabitsInsightAvailability.available,
            insights: [insight],
          ),
        ),
      );
      expect(find.text('Παρατήρηση'), findsOneWidget);
      expect(find.text('Πρόταση'), findsOneWidget);
      expect(find.text(insight.observation), findsOneWidget);
      expect(find.text(insight.suggestion), findsOneWidget);
    });

    testWidgets('renders CategoryHabitsCard safely for unknown, uncategorized, and tiny shares without raw IDs or double rounding', (tester) async {
      // Total 1,000,000c: food 504,996c (50.4996% -> "περίπου 50%", NOT 51%),
      // unknown raw_legacy_xyz 494,994c ("Άλλη κατηγορία"), uncategorized 10c (< 1% -> "κάτω από 1%").
      await tester.pumpWidget(
        _wrap(
          CategoryHabitsCard(
            totalSpentCents: 1000000,
            categories: [
              CategoryHabitSummary(
                categoryId: 'food',
                spentCents: 504996,
                expenseCount: 2,
                activeDaysCount: 2,
                averagePerExpenseCents: 252498,
                shareBasisPoints: 5050,
              ),
              CategoryHabitSummary(
                categoryId: 'raw_legacy_xyz',
                spentCents: 494994,
                expenseCount: 2,
                activeDaysCount: 2,
                averagePerExpenseCents: 247497,
                shareBasisPoints: 4950,
              ),
              CategoryHabitSummary(
                categoryId: 'uncategorized',
                spentCents: 10,
                expenseCount: 1,
                activeDaysCount: 1,
                averagePerExpenseCents: 10,
                shareBasisPoints: 0,
              ),
            ],
          ),
        ),
      );

      expect(find.text('Φαγητό'), findsOneWidget);
      expect(find.text('5049,96 € (περίπου 50%)'), findsOneWidget);
      expect(find.textContaining('51%'), findsNothing);
      expect(find.text('Άλλη κατηγορία'), findsOneWidget);
      expect(find.textContaining('raw_legacy_xyz'), findsNothing);
      expect(find.text('Χωρίς κατηγορία'), findsOneWidget);
      expect(find.text('0,10 € (κάτω από 1%)'), findsOneWidget);
    });

    testWidgets('renders RecurringPatternsCard with custom threshold, long merchant name, and future-records singular/plural notices', (tester) async {
      const longMerchant =
          'Πολύ Μεγάλη Ελληνική Επωνυμία Παραδοσιακού Αρτοποιείου και Καφεκοπτείου Πλατείας Συντάγματος';

      await tester.pumpWidget(
        _wrap(
          Column(
            children: [
              RecurringPatternsCard(
                smallRecurring: SmallRecurringPattern(
                  thresholdCents: 500,
                  expenseCount: 2,
                  distinctDaysCount: 2,
                  totalSpentCents: 750,
                  shareOfTotalSpentBasisPoints: 3000,
                  shareOfTotalCountBasisPoints: 5000,
                  dominantCategoryId: 'coffee',
                  qualifiesAsRecurringPattern: false,
                ),
                recurringMerchants: [
                  MerchantHabitSummary(
                    normalizedKey: 'long',
                    displayName: longMerchant,
                    expenseCount: 3,
                    activeDaysCount: 3,
                    totalSpentCents: 1200,
                    averagePerExpenseCents: 400,
                  ),
                ],
              ),
              const HabitsFutureRecordsNotice(excludedCount: 1),
              const HabitsFutureRecordsNotice(excludedCount: 3),
            ],
          ),
        ),
      );

      expect(find.text('Μικρές καταγεγραμμένες δαπάνες (έως 5 €)'), findsOneWidget);
      expect(find.textContaining('δεν πληρούν ακόμη τα κριτήρια'), findsOneWidget);
      expect(find.text(longMerchant), findsOneWidget);
      expect(find.textContaining('δεν αποδεικνύει επισκέψεις'), findsOneWidget);
      expect(find.textContaining('Εξαιρέθηκε 1 μελλοντική καταχώρηση'), findsOneWidget);
      expect(find.textContaining('Εξαιρέθηκαν 3 μελλοντικές καταχωρήσεις'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
