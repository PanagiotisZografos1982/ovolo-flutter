import '../../../core/models/expense.dart';
import '../domain/category_habit_summary.dart';
import '../domain/habits_period.dart';
import '../domain/habits_policy.dart';
import '../domain/merchant_habit_summary.dart';
import '../domain/small_recurring_pattern.dart';
import '../domain/spending_habit_summary.dart';
import 'habits_arithmetic.dart';
import 'habits_calculation_result.dart';
import 'habits_comparison_calculator.dart';
import 'merchant_name_normalizer.dart';

/// Pure, deterministic single-pass calculator for approved A8 metrics M1–M7.
///
/// Key guarantees:
/// - No `DateTime.now()`, randomness, Flutter, SQLite, or mutable static state.
/// - Does not mutate caller-owned collections or [Expense] instances.
/// - Rejects duplicate `Expense.id` values with [HabitsCalculationException]
///   rather than silently deduplicating conflicting records or double-counting.
/// - Preserves the complete [HabitsPeriod.selectedRange] for M1–M5 and M7 while
///   restricting M6 to `comparableCurrentRange` and `comparablePreviousRange`.
/// - Excludes future-dated expenses (`date > period.referenceDate`) across the
///   entire supplied snapshot and counts them in `excludedFutureExpenseCount`.
final class SpendingHabitsCalculator {
  const SpendingHabitsCalculator();

  static final BigInt _ten = BigInt.from(10);

  /// Calculates M1–M7 for [expenses] over [period] using [policy] heuristics.
  HabitsCalculationResult calculate({
    required Iterable<Expense> expenses,
    required HabitsPeriod period,
    HabitsPolicy? policy,
  }) {
    final effectivePolicy = policy ?? HabitsPolicy();
    final seenIds = <String>{};

    var excludedFutureCount = 0;

    // Selected-period accumulators (M1–M3).
    var selectedTotalBig = BigInt.zero;
    var selectedCount = 0;
    final selectedDayKeys = <int>{};

    // Category accumulators (M4).
    final categoryAccs = <String, _CategoryAccumulator>{};

    // Small recurring accumulators (M5).
    var smallTotalBig = BigInt.zero;
    var smallCount = 0;
    final smallDayKeys = <int>{};
    final smallByCategory = <String, _SmallCategoryAccumulator>{};

    // Comparison accumulators (M6).
    final comparableCurrent = period.comparableCurrentRange;
    final comparablePrevious = period.comparablePreviousRange;
    var compCurrentTotalBig = BigInt.zero;
    var compCurrentCount = 0;
    final compCurrentDayKeys = <int>{};
    var compPrevTotalBig = BigInt.zero;
    var compPrevCount = 0;

    // Merchant accumulators (M7).
    final merchantAccs = <String, _MerchantAccumulator>{};

    for (final expense in expenses) {
      if (!seenIds.add(expense.id)) {
        throw const HabitsCalculationException(
          HabitsCalculationFailureKind.duplicateExpenseId,
          'Duplicate expense ID encountered in habits input snapshot',
        );
      }

      final day = DateTime(
        expense.date.year,
        expense.date.month,
        expense.date.day,
      );
      if (day.isAfter(period.referenceDate)) {
        excludedFutureCount++;
        continue;
      }

      final amountBig = BigInt.from(expense.amountCents);

      if (period.selectedRange.contains(day)) {
        final dayKey = _dayKey(day);
        selectedTotalBig += amountBig;
        selectedCount++;
        selectedDayKeys.add(dayKey);

        final categoryAcc = categoryAccs.putIfAbsent(
          expense.categoryId,
          _CategoryAccumulator.new,
        );
        categoryAcc.add(amountBig, dayKey);

        if (expense.amountCents <= effectivePolicy.smallExpenseThresholdCents) {
          smallTotalBig += amountBig;
          smallCount++;
          smallDayKeys.add(dayKey);
          final smallCatAcc = smallByCategory.putIfAbsent(
            expense.categoryId,
            _SmallCategoryAccumulator.new,
          );
          smallCatAcc.add(amountBig);
        }

        final merchantKey = MerchantNameNormalizer.normalizeKey(
          expense.merchant,
        );
        if (merchantKey.isNotEmpty) {
          final merchantAcc = merchantAccs.putIfAbsent(
            merchantKey,
            _MerchantAccumulator.new,
          );
          merchantAcc.add(
            amountBig: amountBig,
            dayKey: dayKey,
            rawTrimmedDisplayName: expense.merchant.trim(),
            createdAtUs: expense.createdAt.microsecondsSinceEpoch,
            expenseId: expense.id,
          );
        }
      }

      if (comparableCurrent != null && comparableCurrent.contains(day)) {
        compCurrentTotalBig += amountBig;
        compCurrentCount++;
        compCurrentDayKeys.add(_dayKey(day));
      } else if (comparablePrevious != null &&
          comparablePrevious.contains(day)) {
        compPrevTotalBig += amountBig;
        compPrevCount++;
      }
    }

    final summary = _buildSummary(
      totalBig: selectedTotalBig,
      count: selectedCount,
      activeDays: selectedDayKeys.length,
      periodCalendarDays: period.selectedRange.dayCount,
    );

    final categories = _buildCategories(
      categoryAccs: categoryAccs,
      periodTotalBig: selectedTotalBig,
    );

    final smallRecurring = _buildSmallRecurring(
      period: period,
      policy: effectivePolicy,
      smallTotalBig: smallTotalBig,
      smallCount: smallCount,
      smallDistinctDays: smallDayKeys.length,
      smallByCategory: smallByCategory,
      periodTotalBig: selectedTotalBig,
      periodCount: selectedCount,
    );

    final comparison = HabitsComparisonCalculator.calculateFromAggregates(
      period: period,
      policy: effectivePolicy,
      currentSpentBig: compCurrentTotalBig,
      currentExpenseCount: compCurrentCount,
      previousSpentBig: compPrevTotalBig,
      previousExpenseCount: compPrevCount,
    );

    final (displayedMerchants, topInsightMerchant) = _buildMerchants(
      merchantAccs: merchantAccs,
      policy: effectivePolicy,
    );

    return HabitsCalculationResult(
      period: period,
      policy: effectivePolicy,
      summary: summary,
      categories: categories,
      smallRecurring: smallRecurring,
      recurringMerchants: displayedMerchants,
      topInsightEligibleMerchant: topInsightMerchant,
      comparison: comparison,
      comparableCurrentActiveDaysCount: comparableCurrent == null
          ? 0
          : compCurrentDayKeys.length,
      excludedFutureExpenseCount: excludedFutureCount,
    );
  }

  SpendingHabitSummary _buildSummary({
    required BigInt totalBig,
    required int count,
    required int activeDays,
    required int periodCalendarDays,
  }) {
    if (count == 0) {
      return SpendingHabitSummary.empty(periodCalendarDays: periodCalendarDays);
    }

    final totalSpentCents = HabitsArithmetic.requireRepresentableInt(
      totalBig,
      metric: 'selected period total',
    );
    final countBig = BigInt.from(count);
    final activeDaysBig = BigInt.from(activeDays);
    final calendarDaysBig = BigInt.from(periodCalendarDays);

    return SpendingHabitSummary(
      totalSpentCents: totalSpentCents,
      recordedExpenseCount: count,
      activeDaysCount: activeDays,
      periodCalendarDays: periodCalendarDays,
      activeDaysShareBasisPoints: HabitsArithmetic.shareBasisPoints(
        activeDaysBig,
        calendarDaysBig,
      ),
      averageExpensesPerActiveDayTenths:
          HabitsArithmetic.roundHalfUpNonNegativeInt(
            countBig * _ten,
            activeDaysBig,
            metric: 'average expenses per active day',
          ),
      averagePerExpenseCents: HabitsArithmetic.roundHalfUpNonNegativeInt(
        totalBig,
        countBig,
        metric: 'average cents per expense',
      ),
      averagePerActiveDayCents: HabitsArithmetic.roundHalfUpNonNegativeInt(
        totalBig,
        activeDaysBig,
        metric: 'average cents per active day',
      ),
      averagePerCalendarDayCents: HabitsArithmetic.roundHalfUpNonNegativeInt(
        totalBig,
        calendarDaysBig,
        metric: 'average cents per calendar day',
      ),
    );
  }

  List<CategoryHabitSummary> _buildCategories({
    required Map<String, _CategoryAccumulator> categoryAccs,
    required BigInt periodTotalBig,
  }) {
    if (categoryAccs.isEmpty) return const [];

    final result = <CategoryHabitSummary>[];
    for (final entry in categoryAccs.entries) {
      final acc = entry.value;
      final spentCents = HabitsArithmetic.requireRepresentableInt(
        acc.spentBig,
        metric: 'category total',
      );
      final avgCents = HabitsArithmetic.roundHalfUpNonNegativeInt(
        acc.spentBig,
        BigInt.from(acc.count),
        metric: 'category average per expense',
      );
      result.add(
        CategoryHabitSummary(
          categoryId: entry.key,
          spentCents: spentCents,
          expenseCount: acc.count,
          activeDaysCount: acc.dayKeys.length,
          averagePerExpenseCents: avgCents,
          shareBasisPoints: HabitsArithmetic.shareBasisPoints(
            acc.spentBig,
            periodTotalBig,
          ),
        ),
      );
    }
    result.sort(CategoryHabitSummary.compareDeterministic);
    return result;
  }

  SmallRecurringPattern _buildSmallRecurring({
    required HabitsPeriod period,
    required HabitsPolicy policy,
    required BigInt smallTotalBig,
    required int smallCount,
    required int smallDistinctDays,
    required Map<String, _SmallCategoryAccumulator> smallByCategory,
    required BigInt periodTotalBig,
    required int periodCount,
  }) {
    if (smallCount == 0) {
      return SmallRecurringPattern.empty(
        thresholdCents: policy.smallExpenseThresholdCents,
      );
    }

    final smallTotalCents = HabitsArithmetic.requireRepresentableInt(
      smallTotalBig,
      metric: 'small recurring total',
    );

    String? dominantCategoryId;
    _SmallCategoryAccumulator? dominantAcc;
    for (final entry in smallByCategory.entries) {
      final current = entry.value;
      if (dominantAcc == null ||
          current.count > dominantAcc.count ||
          (current.count == dominantAcc.count &&
              current.spentBig > dominantAcc.spentBig) ||
          (current.count == dominantAcc.count &&
              current.spentBig == dominantAcc.spentBig &&
              entry.key.compareTo(dominantCategoryId!) < 0)) {
        dominantCategoryId = entry.key;
        dominantAcc = current;
      }
    }

    final minCount = policy.minSmallRecurringCountFor(period.kind);
    final minTotal = BigInt.from(
      policy.minSmallRecurringTotalCentsFor(period.kind),
    );
    final qualifies =
        smallCount >= minCount &&
        smallDistinctDays >= policy.minSmallRecurringDistinctDays &&
        smallTotalBig >= minTotal;

    return SmallRecurringPattern(
      thresholdCents: policy.smallExpenseThresholdCents,
      expenseCount: smallCount,
      distinctDaysCount: smallDistinctDays,
      totalSpentCents: smallTotalCents,
      shareOfTotalSpentBasisPoints: HabitsArithmetic.shareBasisPoints(
        smallTotalBig,
        periodTotalBig,
      ),
      shareOfTotalCountBasisPoints: HabitsArithmetic.shareBasisPoints(
        BigInt.from(smallCount),
        BigInt.from(periodCount),
      ),
      dominantCategoryId: dominantCategoryId,
      qualifiesAsRecurringPattern: qualifies,
    );
  }

  (List<MerchantHabitSummary>, MerchantHabitSummary?) _buildMerchants({
    required Map<String, _MerchantAccumulator> merchantAccs,
    required HabitsPolicy policy,
  }) {
    if (merchantAccs.isEmpty) return (const [], null);

    final recurring = <MerchantHabitSummary>[];
    for (final entry in merchantAccs.entries) {
      final acc = entry.value;
      if (acc.count < policy.minRecurringMerchantListExpenseCount ||
          acc.dayKeys.length < policy.minRecurringMerchantListActiveDays) {
        continue;
      }
      final totalCents = HabitsArithmetic.requireRepresentableInt(
        acc.spentBig,
        metric: 'merchant total',
      );
      final avgCents = HabitsArithmetic.roundHalfUpNonNegativeInt(
        acc.spentBig,
        BigInt.from(acc.count),
        metric: 'merchant average per expense',
      );
      recurring.add(
        MerchantHabitSummary(
          normalizedKey: entry.key,
          displayName: acc.selectDisplayName(),
          expenseCount: acc.count,
          activeDaysCount: acc.dayKeys.length,
          totalSpentCents: totalCents,
          averagePerExpenseCents: avgCents,
        ),
      );
    }

    recurring.sort(MerchantHabitSummary.compareDeterministic);

    MerchantHabitSummary? topInsightMerchant;
    for (final merchant in recurring) {
      if (merchant.expenseCount >=
              policy.minRecurringMerchantInsightExpenseCount &&
          merchant.activeDaysCount >=
              policy.minRecurringMerchantInsightActiveDays) {
        topInsightMerchant = merchant;
        break;
      }
    }

    final displayed = recurring.length <= policy.maxDisplayedRecurringMerchants
        ? recurring
        : recurring.sublist(0, policy.maxDisplayedRecurringMerchants);

    return (displayed, topInsightMerchant);
  }

  static int _dayKey(DateTime day) =>
      day.year * 10000 + day.month * 100 + day.day;
}

final class _CategoryAccumulator {
  BigInt spentBig = BigInt.zero;
  int count = 0;
  final Set<int> dayKeys = <int>{};

  void add(BigInt amountBig, int dayKey) {
    spentBig += amountBig;
    count++;
    dayKeys.add(dayKey);
  }
}

final class _SmallCategoryAccumulator {
  BigInt spentBig = BigInt.zero;
  int count = 0;

  void add(BigInt amountBig) {
    spentBig += amountBig;
    count++;
  }
}

final class _DisplayNameStats {
  _DisplayNameStats({
    required this.latestDayKey,
    required this.latestCreatedAtUs,
    required this.bestExpenseId,
  });

  int count = 1;
  int latestDayKey;
  int latestCreatedAtUs;
  String bestExpenseId;

  void record({
    required int dayKey,
    required int createdAtUs,
    required String expenseId,
  }) {
    count++;
    if (_isMoreRecent(
      dayKey: dayKey,
      createdAtUs: createdAtUs,
      expenseId: expenseId,
    )) {
      latestDayKey = dayKey;
      latestCreatedAtUs = createdAtUs;
      bestExpenseId = expenseId;
    }
  }

  bool _isMoreRecent({
    required int dayKey,
    required int createdAtUs,
    required String expenseId,
  }) {
    if (dayKey != latestDayKey) return dayKey > latestDayKey;
    if (createdAtUs != latestCreatedAtUs) return createdAtUs > latestCreatedAtUs;
    return expenseId.compareTo(bestExpenseId) < 0;
  }
}

final class _MerchantAccumulator {
  BigInt spentBig = BigInt.zero;
  int count = 0;
  final Set<int> dayKeys = <int>{};
  final Map<String, _DisplayNameStats> displayNames = {};

  void add({
    required BigInt amountBig,
    required int dayKey,
    required String rawTrimmedDisplayName,
    required int createdAtUs,
    required String expenseId,
  }) {
    spentBig += amountBig;
    count++;
    dayKeys.add(dayKey);

    final existing = displayNames[rawTrimmedDisplayName];
    if (existing == null) {
      displayNames[rawTrimmedDisplayName] = _DisplayNameStats(
        latestDayKey: dayKey,
        latestCreatedAtUs: createdAtUs,
        bestExpenseId: expenseId,
      );
    } else {
      existing.record(
        dayKey: dayKey,
        createdAtUs: createdAtUs,
        expenseId: expenseId,
      );
    }
  }

  /// Selects the most frequent original spelling; breaks ties deterministically
  /// by most recent expense `(dayKey DESC, createdAtUs DESC, expenseId ASC)`.
  String selectDisplayName() {
    String? bestName;
    _DisplayNameStats? bestStats;
    for (final entry in displayNames.entries) {
      final stats = entry.value;
      if (bestStats == null || _outranks(stats, bestStats)) {
        bestName = entry.key;
        bestStats = stats;
      }
    }
    return bestName!;
  }

  static bool _outranks(_DisplayNameStats a, _DisplayNameStats b) {
    if (a.count != b.count) return a.count > b.count;
    if (a.latestDayKey != b.latestDayKey) {
      return a.latestDayKey > b.latestDayKey;
    }
    if (a.latestCreatedAtUs != b.latestCreatedAtUs) {
      return a.latestCreatedAtUs > b.latestCreatedAtUs;
    }
    return a.bestExpenseId.compareTo(b.bestExpenseId) < 0;
  }
}
