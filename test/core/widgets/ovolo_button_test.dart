import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ovolo/core/theme/ovolo_colors.dart';
import 'package:ovolo/core/theme/ovolo_theme.dart';
import 'package:ovolo/core/widgets/ovolo_button.dart';

void main() {
  const outline = BorderSide(color: OvoloColors.primary, width: 1);
  final button = find.byType(OvoloButton);
  final label = find.text('Save');
  final icon = find.byIcon(Icons.add);
  final surface = find.descendant(of: button, matching: find.byType(Material));

  Future<void> mount(
    WidgetTester tester,
    OvoloButtonType type,
    VoidCallback? onPressed, {
    bool withIcon = true,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: OvoloTheme.light,
        home: Scaffold(
          body: Center(
            child: OvoloButton(
              label: 'Save',
              type: type,
              onPressed: onPressed,
              leadingIcon: withIcon ? Icons.add : null,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  void checkAppearance(
    WidgetTester tester,
    Color background,
    Color foreground,
    BorderSide side,
  ) {
    final material = tester.widget<Material>(surface);
    expect(material.color, background);
    expect(material.elevation, 0);
    expect(material.shadowColor, Colors.transparent);
    final shape = material.shape! as RoundedRectangleBorder;
    expect(shape.side, side);
    expect(shape.borderRadius, BorderRadius.circular(16));
    expect(DefaultTextStyle.of(tester.element(label)).style.color, foreground);
    expect(IconTheme.of(tester.element(icon)).color, foreground);
  }

  for (final (type, normal, pressed, foreground, border) in [
    (
      OvoloButtonType.primary,
      OvoloColors.primary,
      OvoloColors.primaryPressed,
      OvoloColors.onPrimary,
      BorderSide.none,
    ),
    (
      OvoloButtonType.secondary,
      Colors.transparent,
      OvoloColors.primaryTint,
      OvoloColors.primary,
      outline,
    ),
    (
      OvoloButtonType.text,
      Colors.transparent,
      OvoloColors.primaryTint,
      OvoloColors.primary,
      BorderSide.none,
    ),
    (
      OvoloButtonType.danger,
      Colors.transparent,
      OvoloColors.dangerBackground,
      OvoloColors.dangerText,
      const BorderSide(color: OvoloColors.danger),
    ),
  ]) {
    testWidgets('$type default, held press and release', (tester) async {
      var taps = 0;
      await mount(tester, type, () => taps++);
      checkAppearance(tester, normal, foreground, border);
      expect(
        tester.getSemantics(button),
        isSemantics(
          label: 'Save',
          isButton: true,
          isEnabled: true,
          hasTapAction: true,
        ),
      );
      final gesture = await tester.startGesture(tester.getCenter(button));
      await tester.pumpAndSettle();
      checkAppearance(tester, pressed, foreground, border);
      expect(taps, 0);
      await gesture.up();
      await tester.pumpAndSettle();
      checkAppearance(tester, normal, foreground, border);
      expect(taps, 1);
    });

    testWidgets('$type disabled ignores taps and exposes no tap action', (
      tester,
    ) async {
      var taps = 0;
      await mount(tester, type, () => taps++);
      await mount(tester, type, null);
      expect(
        tester.getSemantics(button),
        isSemantics(
          label: 'Save',
          isButton: true,
          hasEnabledState: true,
          isEnabled: false,
          hasTapAction: false,
        ),
      );
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(taps, 0);
      checkAppearance(
        tester,
        OvoloColors.disabledBackground,
        OvoloColors.disabledText,
        BorderSide.none,
      );
    });
  }

  testWidgets('Tab focuses the button and Enter activates it', (tester) async {
    var taps = 0;
    await mount(tester, OvoloButtonType.primary, () => taps++);
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    expect(tester.getSemantics(button), isSemantics(isFocused: true));
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pumpAndSettle();
    expect(taps, 1);
  });

  testWidgets('content width, padding, label typography and optional icon', (
    tester,
  ) async {
    await mount(tester, OvoloButtonType.primary, () {}, withIcon: false);
    expect(icon, findsNothing);
    final bounds = tester.getRect(surface);
    final text = tester.getRect(label);
    expect(bounds.height, 48);
    expect(text.left - bounds.left, 24);
    expect(bounds.right - text.right, 24);
    expect(text.top - bounds.top, 12);
    expect(bounds.bottom - text.bottom, 12);
    final style = DefaultTextStyle.of(tester.element(label)).style;
    expect(style.fontFamily, 'Inter');
    expect(style.fontSize, 16);
    expect(style.height, 24 / 16);
    expect(style.fontWeight, FontWeight.w400);

    await mount(tester, OvoloButtonType.primary, () {});
    final graphic = tester.getRect(icon);
    expect(graphic.size, const Size.square(24));
    expect(tester.getRect(label).left - graphic.right, 8);
    expect(tester.getSize(surface), Size(bounds.width + 32, 48));
  });
}
