import 'package:material_ui/material_ui.dart';

import '../../../core/theme/ovolo_colors.dart';
import '../../../core/theme/ovolo_typography.dart';
import 'habits_card_chrome.dart';

/// Accessible loading state card announced via a semantic live region.
class HabitsLoadingState extends StatelessWidget {
  const HabitsLoadingState({super.key, required this.message});

  final String message;

  @override
  Widget build(BuildContext context) => Semantics(
    container: true,
    liveRegion: true,
    child: HabitsCardContainer(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          const ExcludeSemantics(
            child: CircularProgressIndicator(color: OvoloColors.primary),
          ),
          const SizedBox(height: 12),
          Text(
            message,
            style: OvoloTypography.body,
            textAlign: TextAlign.center,
            softWrap: true,
          ),
        ],
      ),
    ),
  );
}

/// Accessible empty-period state distinguishing missing records from zero
/// actual real-world spending.
class HabitsEmptyState extends StatelessWidget {
  const HabitsEmptyState({super.key});

  @override
  Widget build(BuildContext context) => HabitsCardContainer(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: const Text(
            'Χωρίς καταγραφές για την περίοδο',
            style: OvoloTypography.heading,
          ),
        ),
        const SizedBox(height: 8),
        const Text(
          'Δεν υπάρχουν καταγεγραμμένες δαπάνες για την επιλεγμένη περίοδο. '
          'Αυτό δεν σημαίνει απαραίτητα ότι δεν έγιναν πραγματικές δαπάνες.',
          style: OvoloTypography.body,
          softWrap: true,
        ),
        const SizedBox(height: 8),
        Text(
          'Μπορείς να επιλέξεις διαφορετική χρονική περίοδο ή να πατήσεις '
          '«Ανανέωση» αφού καταχωρίσεις νέες δαπάνες.',
          style: OvoloTypography.caption.copyWith(
            color: OvoloColors.textSecondary,
          ),
          softWrap: true,
        ),
      ],
    ),
  );
}

/// Accessible error state displaying only the controller's sanitized Greek
/// message and a dynamic-height retry action when permitted.
class HabitsErrorState extends StatelessWidget {
  const HabitsErrorState({
    super.key,
    required this.message,
    required this.canRetry,
    required this.onRetry,
  });

  final String message;
  final bool canRetry;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => HabitsCardContainer(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: const Text(
            'Αδυναμία εμφάνισης συνηθειών',
            style: OvoloTypography.heading,
          ),
        ),
        const SizedBox(height: 12),
        HabitsNoticeBanner(
          icon: Icons.error_outline,
          message: message,
          backgroundColor: OvoloColors.dangerBackground,
          borderColor: OvoloColors.danger,
          foregroundColor: OvoloColors.dangerText,
          liveRegion: true,
        ),
        if (canRetry) ...[
          const SizedBox(height: 12),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: HabitsActionButton(
              key: const ValueKey('habits_retry_button'),
              label: 'Δοκιμή ξανά',
              variant: HabitsActionVariant.primary,
              leadingIcon: Icons.refresh,
              onPressed: onRetry,
            ),
          ),
        ],
      ],
    ),
  );
}

/// Neutral Greek disclosure shown when future-dated records existed in the
/// loaded expense history and were excluded from current observations.
class HabitsFutureRecordsNotice extends StatelessWidget {
  const HabitsFutureRecordsNotice({super.key, required this.excludedCount});

  final int excludedCount;

  @override
  Widget build(BuildContext context) {
    if (excludedCount <= 0) return const SizedBox.shrink();

    final text = excludedCount == 1
        ? 'Εξαιρέθηκε 1 μελλοντική καταχώρηση από το φορτωμένο ιστορικό '
              'δαπανών (με ημερομηνία μετά την ημερομηνία αναφοράς).'
        : 'Εξαιρέθηκαν $excludedCount μελλοντικές καταχωρήσεις από το φορτωμένο '
              'ιστορικό δαπανών (με ημερομηνία μετά την ημερομηνία αναφοράς).';

    return HabitsNoticeBanner(
      key: const ValueKey('habits_future_records_notice'),
      icon: Icons.schedule_outlined,
      message: text,
      backgroundColor: OvoloColors.surface,
      borderColor: OvoloColors.border,
      foregroundColor: OvoloColors.textSecondary,
    );
  }
}
