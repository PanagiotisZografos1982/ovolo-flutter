import 'package:material_ui/material_ui.dart';

import '../../core/theme/ovolo_colors.dart';
import '../../core/theme/ovolo_typography.dart';
import 'spending_insights.dart';

/// A reusable factual guidance card for a loaded monthly snapshot.
class SpendingInsightsCard extends StatelessWidget {
  const SpendingInsightsCard({super.key, required this.insights});

  final SpendingInsights insights;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: OvoloColors.surface,
      border: Border.all(color: OvoloColors.border),
      borderRadius: BorderRadius.circular(16),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Row(
          children: [
            Icon(Icons.insights, size: 24, color: OvoloColors.primary),
            SizedBox(width: 8),
            Expanded(
              child: Text('Ανάλυση δαπανών', style: OvoloTypography.heading),
            ),
          ],
        ),
        const SizedBox(height: 12),
        for (var index = 0; index < insights.guidance.length; index++) ...[
          if (index > 0) const SizedBox(height: 8),
          Text(insights.guidance[index], style: OvoloTypography.body),
        ],
      ],
    ),
  );
}
