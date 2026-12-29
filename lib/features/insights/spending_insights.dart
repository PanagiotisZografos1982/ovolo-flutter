import '../dashboard/dashboard_data.dart';

/// Rule-based insights derived from the same monthly snapshot as the Dashboard.
final class SpendingInsights {
  SpendingInsights.calculate({
    required DashboardData current,
    required DashboardData previous,
    required bool isCompleted,
  }) : purchaseFrequency = Map.unmodifiable(current.purchaseCountByCategory) {
    final ranked = current.spendingByCategory.entries.toList()
      ..sort((a, b) {
        final spending = b.value.compareTo(a.value);
        return spending != 0 ? spending : a.key.compareTo(b.key);
      });
    dominantCategoryId = ranked.firstOrNull?.key;
    dominantSpentCents = ranked.firstOrNull?.value;

    // Missing expenses do not establish zero spending; compare completed,
    // consecutive months with actual records and a positive denominator.
    final expectedPrevious = DateTime(
      current.month.year,
      current.month.month - 1,
    );
    comparisonPercent =
        isCompleted &&
            previous.month.year == expectedPrevious.year &&
            previous.month.month == expectedPrevious.month &&
            current.monthlyExpenseCount > 0 &&
            previous.monthlyExpenseCount > 0 &&
            previous.spentCents > 0
        ? (current.spentCents - previous.spentCents) / previous.spentCents * 100
        : null;

    budgetWarnings = Map.unmodifiable({
      for (final category in current.categoryBudgets)
        if (category.progress.status != BudgetStatus.ok)
          category.category.id: category.progress,
    });
    final messages = <String>[];
    if (dominantCategoryId case final id?) {
      messages.add(
        'Μεγαλύτερη δαπάνη: ${categoryLabel(id)} (${euro(dominantSpentCents!)}).',
      );
      messages.add('Ελέγξτε πρώτα αυτή την κατηγορία στις δαπάνες του μήνα.');
    } else {
      messages.add('Δεν υπάρχουν καταχωρήσεις για ανάλυση αυτόν τον μήνα.');
    }
    final categories = purchaseFrequency.keys.toList()..sort();
    for (final id in categories) {
      final count = purchaseFrequency[id]!;
      messages.add(
        '${categoryLabel(id)}: $count ${count == 1 ? 'καταχώρηση' : 'καταχωρήσεις'}.',
      );
    }
    if (current.categoryBudgets.isEmpty) {
      messages.add('Δεν έχουν οριστεί όρια ανά κατηγορία.');
    }
    for (final category in current.categoryBudgets) {
      final progress = category.progress;
      final label = categoryLabel(category.category.id);
      if (progress.limitCents == 0) {
        messages.add(
          progress.spentCents == 0
              ? '$label: μηδενικό όριο, χωρίς έξοδα.'
              : '$label: υπέρβαση μηδενικού ορίου κατά ${euro(progress.spentCents)}. Ελέγξτε το όριο.',
        );
      } else if (progress.status == BudgetStatus.over) {
        messages.add(
          '$label: υπέρβαση ορίου κατά ${euro(progress.spentCents - progress.limitCents)}. Ελέγξτε τις δαπάνες.',
        );
      } else if (progress.status == BudgetStatus.warning) {
        messages.add(
          '$label: ${euro(progress.spentCents)} από ${euro(progress.limitCents)}. Έχετε φτάσει τουλάχιστον το 80% του ορίου.',
        );
      }
    }
    guidance = List.unmodifiable(messages);
  }

  final Map<String, int> purchaseFrequency;
  late final String? dominantCategoryId;
  late final int? dominantSpentCents;
  late final double? comparisonPercent;
  late final Map<String, BudgetProgress> budgetWarnings;
  late final List<String> guidance;
}
