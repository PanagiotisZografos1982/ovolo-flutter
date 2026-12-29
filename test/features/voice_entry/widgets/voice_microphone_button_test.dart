import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ovolo/core/theme/ovolo_colors.dart';
import 'package:ovolo/core/theme/ovolo_theme.dart';
import 'package:ovolo/features/voice_entry/widgets/voice_microphone_button.dart';

void main() {
  final button = find.byType(VoiceMicrophoneButton);
  final surface = find.descendant(of: button, matching: find.byType(Material));

  Future<void> mount(
    WidgetTester tester, {
    required bool listening,
    required VoidCallback? onPressed,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: OvoloTheme.light,
        home: Scaffold(
          body: Center(
            child: VoiceMicrophoneButton(
              isListening: listening,
              onPressed: onPressed,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  for (final (listening, icon, label) in [
    (false, Icons.mic, 'Έναρξη ακρόασης'),
    (true, Icons.stop, 'Διακοπή ακρόασης'),
  ]) {
    testWidgets('$label renders and responds to a press', (tester) async {
      var taps = 0;
      await mount(tester, listening: listening, onPressed: () => taps++);
      final graphic = find.byIcon(icon);
      expect(tester.widget<Material>(surface).shape, isA<CircleBorder>());
      expect(tester.getSize(surface), const Size.square(100));
      expect(tester.getSize(graphic), const Size.square(24));
      expect(tester.getCenter(graphic), tester.getCenter(surface));
      expect(tester.widget<Material>(surface).color, OvoloColors.primary);
      expect(
        IconTheme.of(tester.element(graphic)).color,
        OvoloColors.onPrimary,
      );
      expect(
        tester.getSemantics(button),
        isSemantics(
          label: label,
          isButton: true,
          isEnabled: true,
          hasTapAction: true,
        ),
      );
      final gesture = await tester.startGesture(tester.getCenter(button));
      await tester.pumpAndSettle();
      expect(
        tester.widget<Material>(surface).color,
        OvoloColors.primaryPressed,
      );
      expect(taps, 0);
      await gesture.up();
      await tester.pumpAndSettle();
      expect(taps, 1);
      expect(graphic, findsOneWidget);
      expect(tester.widget<Material>(surface).color, OvoloColors.primary);
    });

    testWidgets('$label is disabled with a null callback', (tester) async {
      var taps = 0;
      await mount(tester, listening: listening, onPressed: () => taps++);
      await mount(tester, listening: listening, onPressed: null);
      expect(
        tester.getSemantics(button),
        isSemantics(
          label: label,
          isButton: true,
          hasEnabledState: true,
          isEnabled: false,
          hasTapAction: false,
        ),
      );
      expect(
        tester.widget<Material>(surface).color,
        OvoloColors.disabledBackground,
      );
      expect(
        IconTheme.of(tester.element(find.byIcon(icon))).color,
        OvoloColors.disabledText,
      );
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(taps, 0);
    });
  }

  testWidgets('parent updates change the icon and action label', (
    tester,
  ) async {
    await mount(tester, listening: false, onPressed: () {});
    await mount(tester, listening: true, onPressed: () {});
    expect(find.byIcon(Icons.mic), findsNothing);
    expect(find.byIcon(Icons.stop), findsOneWidget);
    expect(tester.getSemantics(button), isSemantics(label: 'Διακοπή ακρόασης'));
  });
}
