import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ovolo/core/theme/ovolo_colors.dart';
import 'package:ovolo/core/theme/ovolo_theme.dart';
import 'package:ovolo/core/theme/ovolo_typography.dart';
import 'package:ovolo/features/receipt_scan/widgets/scan_viewfinder.dart';

void main() {
  const defaultHint = 'Βάλτε την απόδειξη μέσα στο πλαίσιο';
  const previewKey = Key('preview');
  final viewfinder = find.byType(ScanViewfinder);
  final frame = find.descendant(
    of: viewfinder,
    matching: find.byType(AspectRatio),
  );

  Future<void> mount(
    WidgetTester tester, {
    double width = 400,
    double height = 560,
    Widget? preview,
    String? hint,
    TextScaler? textScaler,
  }) async {
    Widget child = ScanViewfinder(preview: preview, hint: hint ?? defaultHint);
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
          body: Center(
            child: SizedBox(width: width, height: height, child: child),
          ),
        ),
      ),
    );
  }

  BoxDecoration borderDecoration(WidgetTester tester) {
    final boxes = tester.widgetList<DecoratedBox>(
      find.descendant(of: viewfinder, matching: find.byType(DecoratedBox)),
    );
    return boxes
        .map((box) => box.decoration)
        .whereType<BoxDecoration>()
        .firstWhere((decoration) => decoration.border != null);
  }

  void expectRatio(WidgetTester tester, Size size) {
    expect(size.width / size.height, closeTo(3 / 4, 0.001));
  }

  testWidgets('keeps a 3:4 frame capped at 360 wide in a large space', (
    tester,
  ) async {
    await mount(tester, width: 600, height: 560);
    final size = tester.getSize(frame);
    expect(size, const Size(360, 480));
    expectRatio(tester, size);
    final decoration = borderDecoration(tester);
    expect(decoration.borderRadius, BorderRadius.circular(16));
    final border = decoration.border! as Border;
    expect(border.top.color, OvoloColors.primary);
    expect(border.top.width, 2);
    final clip = tester.widget<ClipRRect>(
      find.descendant(of: viewfinder, matching: find.byType(ClipRRect)),
    );
    expect(clip.borderRadius, BorderRadius.circular(16));
  });

  testWidgets('shrinks the frame with the same ratio in a narrow space', (
    tester,
  ) async {
    await mount(tester, width: 200, height: 400);
    final size = tester.getSize(frame);
    expect(size.width, 200);
    expectRatio(tester, size);
  });

  testWidgets('shrinks the frame with the same ratio in a short space', (
    tester,
  ) async {
    await mount(tester, width: 300, height: 300);
    final size = tester.getSize(frame);
    expect(size.height, lessThan(300));
    expectRatio(tester, size);
  });

  for (final withPreview in [false, true]) {
    testWidgets('fills the frame with and without a preview ($withPreview)', (
      tester,
    ) async {
      final preview = ColoredBox(key: previewKey, color: OvoloColors.surface);
      await mount(
        tester,
        width: 600,
        height: 560,
        preview: withPreview ? preview : null,
      );
      final frameRect = tester.getRect(frame);
      if (withPreview) {
        final previewFinder = find.byKey(previewKey);
        expect(previewFinder, findsOneWidget);
        expect(tester.getRect(previewFinder), frameRect);
      } else {
        expect(find.byKey(previewKey), findsNothing);
        final background = find.descendant(
          of: frame,
          matching: find.byType(ColoredBox),
        );
        expect(background, findsOneWidget);
        expect(tester.widget<ColoredBox>(background).color, OvoloColors.border);
      }
      final decoration = borderDecoration(tester);
      expect(decoration.border, isNotNull);
      expect(borderDecoration(tester).borderRadius, BorderRadius.circular(16));
    });
  }

  testWidgets('shows the hint below the frame, centered and wrapping', (
    tester,
  ) async {
    await mount(tester, width: 320, height: 800);
    final hintFinder = find.text(defaultHint);
    expect(hintFinder, findsOneWidget);
    final frameRect = tester.getRect(frame);
    final hintRect = tester.getRect(hintFinder);
    expect(hintRect.top, frameRect.bottom + 16);
    expect(hintRect.center.dx, closeTo(frameRect.center.dx, 0.01));
    final text = tester.widget<Text>(hintFinder);
    expect(text.style, OvoloTypography.body);
    expect(text.textAlign, TextAlign.center);
    expect(text.maxLines, isNull);
  });

  testWidgets('shows a custom hint', (tester) async {
    await mount(tester, hint: 'Δοκιμή');
    expect(find.text('Δοκιμή'), findsOneWidget);
    expect(find.text(defaultHint), findsNothing);
  });

  testWidgets('fits at 320 wide with textScaler 2 without overflow', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await mount(
      tester,
      width: 320,
      height: 800,
      textScaler: const TextScaler.linear(2),
    );
    expect(tester.takeException(), isNull);
    final hintRect = tester.getRect(find.text(defaultHint));
    expect(hintRect.width, lessThanOrEqualTo(320));
    expect(hintRect.height, greaterThan(48));
    expectRatio(tester, tester.getSize(frame));
  });
}
