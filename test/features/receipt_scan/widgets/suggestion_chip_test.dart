import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ovolo/core/theme/ovolo_colors.dart';
import 'package:ovolo/core/theme/ovolo_theme.dart';
import 'package:ovolo/core/theme/ovolo_typography.dart';
import 'package:ovolo/features/receipt_scan/widgets/suggestion_chip.dart';

void main() {
  final chip = find.byType(SuggestionChip);

  Future<void> mount(
    WidgetTester tester, {
    String categoryId = 'supermarket',
    int count = 4,
    double width = 320,
    TextScaler? textScaler,
  }) async {
    Widget child = SuggestionChip(categoryId: categoryId, count: count);
    if (textScaler != null) {
      child = MediaQuery(
        data: MediaQueryData(textScaler: textScaler),
        child: child,
      );
    }
    await tester.pumpWidget(
      MaterialApp(
        theme: OvoloTheme.light,
        home: Scaffold(
          body: Align(
            alignment: Alignment.topCenter,
            child: SizedBox(width: width, child: child),
          ),
        ),
      ),
    );
  }

  Color? backgroundColor(WidgetTester tester) {
    final box = tester.widget<DecoratedBox>(
      find.descendant(of: chip, matching: find.byType(DecoratedBox)),
    );
    final decoration = box.decoration as BoxDecoration;
    expect(decoration.borderRadius, BorderRadius.circular(16));
    return decoration.color;
  }

  testWidgets('shows the category and plural count for 4', (tester) async {
    await mount(tester, count: 4);
    expect(find.text('Σούπερ-Μάρκετ'), findsOneWidget);
    expect(find.text('από 4 προηγούμενες καταχωρήσεις'), findsOneWidget);
    expect(backgroundColor(tester), OvoloColors.primaryTint);
    final name = tester.widget<Text>(find.text('Σούπερ-Μάρκετ'));
    expect(name.style?.color, OvoloColors.primary);
    expect(name.style?.fontSize, OvoloTypography.body.fontSize);
    final caption = tester.widget<Text>(
      find.text('από 4 προηγούμενες καταχωρήσεις'),
    );
    expect(caption.style?.fontSize, OvoloTypography.caption.fontSize);
    final padding = tester.widget<Padding>(
      find.descendant(of: chip, matching: find.byType(Padding)).first,
    );
    expect(padding.padding, const EdgeInsets.all(12));
  });

  testWidgets('shows the singular count for 1', (tester) async {
    await mount(tester, count: 1);
    expect(find.text('από 1 προηγούμενη καταχώρηση'), findsOneWidget);
    expect(find.text('από 1 προηγούμενες καταχωρήσεις'), findsNothing);
  });

  testWidgets('is announced as one non-button element', (tester) async {
    final semantics = tester.ensureSemantics();
    await mount(tester, count: 4);
    const label =
        'Πρόταση κατηγορίας: Σούπερ-Μάρκετ, από 4 προηγούμενες καταχωρήσεις';
    expect(find.semantics.byLabel(label), findsOne);
    expect(
      tester.getSemantics(chip),
      isSemantics(label: label, isButton: false, hasTapAction: false),
    );
    semantics.dispose();
  });

  testWidgets('wraps instead of cutting and fits at 320 with textScaler 2', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 1200);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await mount(
      tester,
      count: 4,
      width: 320,
      textScaler: const TextScaler.linear(2),
    );
    expect(tester.takeException(), isNull);
    final captionFinder = find.text('από 4 προηγούμενες καταχωρήσεις');
    final caption = tester.widget<Text>(captionFinder);
    expect(caption.maxLines, isNull);
    expect(caption.overflow, isNull);
    final captionRect = tester.getRect(captionFinder);
    expect(captionRect.width, lessThanOrEqualTo(320 - 24));
    expect(captionRect.height, greaterThan(32));
    expect(tester.getSize(chip).width, 320);
  });
}
