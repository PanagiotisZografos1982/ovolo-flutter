import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ovolo/core/theme/ovolo_colors.dart';
import 'package:ovolo/core/theme/ovolo_theme.dart';
import 'package:ovolo/features/receipt_scan/widgets/shutter_button.dart';

void main() {
  const label = 'Λήψη φωτογραφίας';
  final button = find.byType(ShutterButton);

  Future<void> mount(WidgetTester tester, {VoidCallback? onPressed}) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: OvoloTheme.light,
        home: Scaffold(
          body: Center(child: ShutterButton(onPressed: onPressed)),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  List<BoxDecoration> circles(WidgetTester tester) => tester
      .widgetList<DecoratedBox>(
        find.descendant(of: button, matching: find.byType(DecoratedBox)),
      )
      .map((box) => box.decoration)
      .whereType<BoxDecoration>()
      .where((decoration) => decoration.shape == BoxShape.circle)
      .toList();

  BoxDecoration ring(WidgetTester tester) =>
      circles(tester).firstWhere((decoration) => decoration.border != null);
  BoxDecoration fill(WidgetTester tester) =>
      circles(tester).firstWhere((decoration) => decoration.color != null);
  String? tooltipMessage(WidgetTester tester) =>
      tester.widget<Tooltip>(find.byType(Tooltip)).message;

  testWidgets('renders a 72 circle with a primary ring and fill', (
    tester,
  ) async {
    var taps = 0;
    await mount(tester, onPressed: () => taps++);
    expect(tester.getSize(button), const Size.square(72));
    expect(tooltipMessage(tester), label);
    final ringBorder = ring(tester).border! as Border;
    expect(ringBorder.top.color, OvoloColors.primary);
    expect(ringBorder.top.width, greaterThan(0));
    expect(fill(tester).color, OvoloColors.primary);
    expect(
      tester.getSemantics(find.bySemanticsLabel(label)),
      isSemantics(
        label: label,
        isButton: true,
        hasEnabledState: true,
        isEnabled: true,
        hasTapAction: true,
      ),
    );
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(taps, 1);
  });

  testWidgets('is disabled with a null callback', (tester) async {
    await mount(tester, onPressed: null);
    expect(tooltipMessage(tester), label);
    expect(
      tester.getSemantics(find.bySemanticsLabel(label)),
      isSemantics(
        label: label,
        isButton: true,
        hasEnabledState: true,
        isEnabled: false,
        hasTapAction: false,
      ),
    );
    final ringBorder = ring(tester).border! as Border;
    expect(ringBorder.top.color, OvoloColors.disabledBackground);
    expect(fill(tester).color, OvoloColors.disabledBackground);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('parent updates change enabled state and colours', (
    tester,
  ) async {
    await mount(tester, onPressed: () {});
    expect(fill(tester).color, OvoloColors.primary);
    await mount(tester, onPressed: null);
    expect(fill(tester).color, OvoloColors.disabledBackground);
    expect(
      tester.getSemantics(find.bySemanticsLabel(label)),
      isSemantics(
        label: label,
        isButton: true,
        hasEnabledState: true,
        isEnabled: false,
        hasTapAction: false,
      ),
    );
  });
}
