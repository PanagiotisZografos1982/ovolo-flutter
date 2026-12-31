import 'package:material_ui/material_ui.dart';

import '../../../core/models/expense.dart';
import '../../../core/theme/ovolo_colors.dart';
import '../../../core/theme/ovolo_typography.dart';
import '../../dashboard/dashboard_data.dart';

/// One confirmed expense as a row of the history list.
class ExpenseListItem extends StatelessWidget {
  const ExpenseListItem({super.key, required this.expense, this.onTap});

  final Expense expense;
  final VoidCallback? onTap;

  static const _radius = BorderRadius.all(Radius.circular(8));

  IconData get _icon => switch (expense.categoryId) {
    'coffee' => Icons.local_cafe_outlined,
    'supermarket' => Icons.shopping_cart_outlined,
    'food' => Icons.restaurant,
    'transportation' => Icons.directions_bus_outlined,
    _ => Icons.receipt_long_outlined,
  };

  String get _details {
    final category = categoryLabel(expense.categoryId);
    final created = expense.createdAt.toLocal();
    // The creation time would mislead for an expense entered on another day.
    if (!DateUtils.isSameDay(created, expense.date)) return category;
    String two(int value) => value.toString().padLeft(2, '0');
    return '$category · ${two(created.hour)}:${two(created.minute)}';
  }

  @override
  Widget build(BuildContext context) {
    // Merged so that screen readers announce a single item.
    return MergeSemantics(
      child: Semantics(
        button: onTap != null,
        child: Material(
          color: OvoloColors.surface,
          borderRadius: _radius,
          child: InkWell(
            onTap: onTap,
            borderRadius: _radius,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48),
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                child: LayoutBuilder(
                  builder: (context, constraints) => Row(
                    children: [
                      Container(
                        width: 40,
                        height: 40,
                        decoration: const BoxDecoration(
                          color: OvoloColors.primaryTint,
                          shape: BoxShape.circle,
                        ),
                        child: Icon(
                          _icon,
                          size: 24,
                          color: OvoloColors.primary,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              expense.merchant,
                              style: OvoloTypography.body,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                            const SizedBox(height: 4),
                            Text(
                              _details,
                              style: OvoloTypography.caption.copyWith(
                                color: OvoloColors.textSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      // At most half the row, shrinking instead of cutting.
                      ConstrainedBox(
                        constraints: BoxConstraints(
                          maxWidth: constraints.maxWidth / 2,
                        ),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            euro(expense.amountCents),
                            style: OvoloTypography.body,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
