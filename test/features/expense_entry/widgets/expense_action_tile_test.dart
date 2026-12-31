import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ovolo/core/theme/ovolo_colors.dart';
import 'package:ovolo/core/theme/ovolo_theme.dart';
import 'package:ovolo/features/expense_entry/widgets/expense_action_tile.dart';

void main() {
  const label = 'Φωνή';
  final tile = find.byType(ExpenseActionTile);

  Future<void> mount(WidgetTester tester, {VoidCallback? onTap}) =>
      tester.pumpWidget(
        MaterialApp(
          theme: OvoloTheme.light,
          home: Scaffold(
            body: Align(
              alignment: Alignment.topCenter,
              child: ExpenseActionTile(
                icon: Icons.mic_outlined,
                label: label,
                onTap: onTap,
              ),
            ),
          ),
        ),
      );

  Color? iconColor(WidgetTester tester) =>
      tester.widget<Icon>(find.byType(Icon)).color;
  Color? labelColor(WidgetTester tester) =>
      tester.widget<Text>(find.text(label)).style?.color;

  testWidgets('calls onTap once and is at least 48 high', (tester) async {
    var taps = 0;
    await mount(tester, onTap: () => taps++);
    await tester.tap(tile);
    expect(taps, 1);
    expect(tester.getSize(tile).height, greaterThanOrEqualTo(48));
    expect(iconColor(tester), OvoloColors.primary);
    expect(labelColor(tester), OvoloColors.textPrimary);
  });

  testWidgets('looks disabled without onTap', (tester) async {
    await mount(tester);
    expect(iconColor(tester), OvoloColors.disabledText);
    expect(labelColor(tester), OvoloColors.disabledText);
    expect(tester.widget<InkWell>(find.byType(InkWell)).onTap, isNull);
  });

  testWidgets('is announced as one button with its enabled state', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    for (final enabled in [true, false]) {
      await mount(tester, onTap: enabled ? () {} : null);
      expect(find.semantics.byLabel(label), findsOne);
      expect(
        tester.getSemantics(find.text(label)),
        isSemantics(
          label: label,
          isButton: true,
          hasEnabledState: true,
          isEnabled: enabled,
          hasTapAction: enabled,
        ),
      );
    }
    semantics.dispose();
  });
}
