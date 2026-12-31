import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ovolo/core/theme/ovolo_colors.dart';
import 'package:ovolo/core/theme/ovolo_theme.dart';
import 'package:ovolo/features/expense_history/widgets/month_selector.dart';

void main() {
  const previous = 'Προηγούμενος μήνας';
  const next = 'Επόμενος μήνας';
  late List<DateTime> changes;

  setUp(() => changes = []);

  Future<void> mount(
    WidgetTester tester, {
    required DateTime month,
    DateTime? lastMonth,
    double textScale = 1,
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
            width: 320,
            child: MonthSelector(
              month: month,
              lastMonth: lastMonth ?? DateTime(2027, 12),
              onChanged: changes.add,
            ),
          ),
        ),
      ),
    ),
  );

  IconButton button(WidgetTester tester, IconData icon) =>
      tester.widget<IconButton>(find.widgetWithIcon(IconButton, icon));

  testWidgets('shows the month with previous and next buttons in order', (
    tester,
  ) async {
    await mount(tester, month: DateTime(2026, 12));
    expect(find.text('Δεκέμβριος 2026'), findsOneWidget);
    expect(find.byTooltip(previous), findsOneWidget);
    expect(find.byTooltip(next), findsOneWidget);

    final left = tester.getTopLeft(find.byIcon(Icons.chevron_left));
    final chip = tester.getTopLeft(find.text('Δεκέμβριος 2026'));
    final right = tester.getTopLeft(find.byIcon(Icons.chevron_right));
    expect(left.dx, lessThan(chip.dx));
    expect(chip.dx, lessThan(right.dx));

    final box = tester.widget<DecoratedBox>(
      find.ancestor(
        of: find.text('Δεκέμβριος 2026'),
        matching: find.byType(DecoratedBox),
      ),
    );
    final decoration = box.decoration as BoxDecoration;
    expect(decoration.color, OvoloColors.primaryTint);
    expect(decoration.borderRadius, BorderRadius.circular(999));
    expect(
      tester.widget<Text>(find.text('Δεκέμβριος 2026')).style?.color,
      OvoloColors.primary,
    );
  });

  testWidgets('steps across the year boundary in both directions', (
    tester,
  ) async {
    await mount(tester, month: DateTime(2026, 12));
    await tester.tap(find.byTooltip(next));
    expect(changes, [DateTime(2027, 1)]);

    await mount(tester, month: DateTime(2027, 1));
    await tester.tap(find.byTooltip(previous));
    expect(changes, [DateTime(2027, 1), DateTime(2026, 12)]);
  });

  testWidgets('reports the first day even when the month carries a day', (
    tester,
  ) async {
    await mount(tester, month: DateTime(2026, 12, 31, 23, 59));
    await tester.tap(find.byTooltip(previous));
    await tester.tap(find.byTooltip(next));
    expect(changes, [DateTime(2026, 11, 1), DateTime(2027, 1, 1)]);
  });

  testWidgets('disables going back at January 2000', (tester) async {
    await mount(tester, month: DateTime(2000, 1, 15, 12));
    expect(button(tester, Icons.chevron_left).onPressed, isNull);
    expect(button(tester, Icons.chevron_right).onPressed, isNotNull);

    await tester.tap(find.byTooltip(previous), warnIfMissed: false);
    expect(changes, isEmpty);

    await tester.tap(find.byTooltip(next));
    expect(changes, [DateTime(2000, 2, 1)]);
  });

  testWidgets('disables going forward at lastMonth by year and month only', (
    tester,
  ) async {
    await mount(
      tester,
      month: DateTime(2026, 12, 31, 23, 59),
      lastMonth: DateTime(2026, 12, 1, 0, 1),
    );
    expect(find.text('Δεκέμβριος 2026'), findsOneWidget);
    expect(button(tester, Icons.chevron_right).onPressed, isNull);
    expect(button(tester, Icons.chevron_left).onPressed, isNotNull);

    await tester.tap(find.byTooltip(next), warnIfMissed: false);
    expect(changes, isEmpty);

    await tester.tap(find.byTooltip(previous));
    expect(changes, [DateTime(2026, 11, 1)]);
  });

  testWidgets('labels the arrow buttons for screen readers', (tester) async {
    final semantics = tester.ensureSemantics();
    await mount(tester, month: DateTime(2027, 1), lastMonth: DateTime(2027, 1));
    expect(
      tester.getSemantics(find.byIcon(Icons.chevron_left)),
      isSemantics(tooltip: previous, isButton: true, hasTapAction: true),
    );
    expect(
      tester.getSemantics(find.byIcon(Icons.chevron_right)),
      isSemantics(tooltip: next, isButton: true, hasTapAction: false),
    );
    semantics.dispose();
  });

  testWidgets('fits a 320 wide layout with double text size', (tester) async {
    await mount(
      tester,
      month: DateTime(2026, 12),
      lastMonth: DateTime(2027, 1),
      textScale: 2,
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.byTooltip(previous), findsOneWidget);
    expect(find.byTooltip(next), findsOneWidget);
  });

  for (final textScale in [1.0, 2.0]) {
    testWidgets(
      'shows Σεπτέμβριος 2026 in full at 320 wide with text size $textScale',
      (tester) async {
        tester.view.devicePixelRatio = 1;
        tester.view.physicalSize = const Size(320, 568);
        tester.platformDispatcher.textScaleFactorTestValue = textScale;
        addTearDown(tester.view.reset);
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

        await tester.pumpWidget(
          MaterialApp(
            theme: OvoloTheme.light,
            home: Scaffold(
              body: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: Align(
                  alignment: Alignment.topCenter,
                  child: MonthSelector(
                    month: DateTime(2026, 9),
                    lastMonth: DateTime(2026, 12),
                    onChanged: changes.add,
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);

        final textFinder = find.text('Σεπτέμβριος 2026');
        expect(textFinder, findsOneWidget);
        final paragraph = tester.renderObject<RenderParagraph>(textFinder);
        expect(paragraph.didExceedMaxLines, isFalse);

        final chip = find
            .ancestor(of: textFinder, matching: find.byType(DecoratedBox))
            .first;
        final chipRect = tester.getRect(chip);
        final textRect = tester.getRect(textFinder);
        expect(textRect.left, greaterThanOrEqualTo(chipRect.left));
        expect(textRect.right, lessThanOrEqualTo(chipRect.right));
        expect(textRect.top, greaterThanOrEqualTo(chipRect.top));
        expect(textRect.bottom, lessThanOrEqualTo(chipRect.bottom));
      },
    );
  }
}
