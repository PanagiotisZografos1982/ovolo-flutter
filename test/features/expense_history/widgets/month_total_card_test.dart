import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ovolo/core/theme/ovolo_theme.dart';
import 'package:ovolo/features/expense_history/widgets/month_total_card.dart';

void main() {
  Future<void> mount(
    WidgetTester tester, {
    DateTime? month,
    int totalCents = 4500,
    int count = 3,
    VoidCallback? onTap,
    double textScale = 1,
    double width = 320,
  }) => tester.pumpWidget(
    MaterialApp(
      theme: OvoloTheme.light,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context)
            .copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: Scaffold(
        body: Align(
          alignment: Alignment.topCenter,
          child: SizedBox(
            width: width,
            child: MonthTotalCard(
              month: month ?? DateTime(2026, 12),
              totalCents: totalCents,
              count: count,
              onTap: onTap,
            ),
          ),
        ),
      ),
    ),
  );

  testWidgets('shows the total caption, amount and expense count', (
    tester,
  ) async {
    for (final (count, label) in [
      (0, 'Κανένα έξοδο'),
      (1, '1 έξοδο'),
      (3, '3 έξοδα'),
    ]) {
      await mount(tester, totalCents: 12345, count: count);
      expect(find.text('Σύνολο · Δεκέμβριος'), findsOneWidget);
      expect(find.text('123,45 €'), findsOneWidget);
      expect(find.text(label), findsOneWidget);
    }
  });

  testWidgets('calls onTap once and shows the chevron only with onTap', (
    tester,
  ) async {
    var taps = 0;
    await mount(tester, onTap: () => taps++);
    expect(find.byIcon(Icons.chevron_right), findsOneWidget);
    await tester.tap(find.byType(MonthTotalCard));
    expect(taps, 1);

    await mount(tester);
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.chevron_right), findsNothing);
    await tester.tap(find.byType(MonthTotalCard), warnIfMissed: false);
    expect(taps, 1);
  });

  testWidgets('is one element and a button only when tappable', (tester) async {
    final semantics = tester.ensureSemantics();
    await mount(tester, onTap: () {});
    await tester.pumpAndSettle();
    expect(
      tester.getSemantics(find.byType(MonthTotalCard)),
      isSemantics(
        label: 'Σύνολο · Δεκέμβριος\n45 €\n3 έξοδα',
        isButton: true,
        hasTapAction: true,
      ),
    );

    await mount(tester);
    await tester.pumpAndSettle();
    expect(
      tester.getSemantics(find.byType(MonthTotalCard)),
      isSemantics(
        label: 'Σύνολο · Δεκέμβριος\n45 €\n3 έξοδα',
        isButton: false,
        hasTapAction: false,
      ),
    );
    semantics.dispose();
  });

  testWidgets('fits a 320 wide layout with double text size', (tester) async {
    await mount(
      tester,
      totalCents: 123456,
      count: 12,
      onTap: () {},
      textScale: 2,
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Σύνολο · Δεκέμβριος'), findsOneWidget);
    expect(find.byIcon(Icons.chevron_right), findsOneWidget);
  });
}
