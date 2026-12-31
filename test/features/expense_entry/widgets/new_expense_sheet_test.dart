import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ovolo/core/theme/ovolo_theme.dart';
import 'package:ovolo/features/expense_entry/widgets/expense_action_tile.dart';
import 'package:ovolo/features/expense_entry/widgets/new_expense_sheet.dart';

void main() {
  const methods = ['Φωτογραφία', 'Φωνή', 'Χειροκίνητα'];
  const cancel = 'Ακύρωση';
  late List<String> calls;

  setUp(() => calls = []);

  Future<void> mount(
    WidgetTester tester, {
    Set<String> disabled = const {},
    double textScale = 1,
  }) {
    VoidCallback? callback(String label) =>
        disabled.contains(label) ? null : () => calls.add(label);
    return tester.pumpWidget(
      MaterialApp(
        theme: OvoloTheme.light,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: NewExpenseSheet(
              onPhoto: callback(methods[0]),
              onVoice: callback(methods[1]),
              onManual: callback(methods[2]),
              onCancel: () => calls.add(cancel),
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('shows the title and the entry methods in order', (tester) async {
    await mount(tester);
    expect(find.text('Νέο έξοδο'), findsOneWidget);
    expect(
      tester
          .widgetList<ExpenseActionTile>(find.byType(ExpenseActionTile))
          .map((tile) => tile.label),
      methods,
    );
  });

  for (final label in [...methods, cancel]) {
    testWidgets('tapping $label calls only its callback', (tester) async {
      await mount(tester);
      await tester.tap(find.text(label));
      expect(calls, [label]);
    });
  }

  for (final label in methods) {
    testWidgets('a null callback disables only $label', (tester) async {
      await mount(tester, disabled: {label});
      for (final other in [...methods, cancel]) {
        await tester.tap(find.text(other), warnIfMissed: false);
      }
      expect(calls, [...methods.where((m) => m != label), cancel]);
    });
  }

  testWidgets('announces a heading and separate buttons', (tester) async {
    final semantics = tester.ensureSemantics();
    await mount(tester, disabled: {methods[1]});
    expect(
      tester.getSemantics(find.text('Νέο έξοδο')),
      isSemantics(label: 'Νέο έξοδο', isHeader: true),
    );
    for (final label in [...methods, cancel]) {
      final enabled = label != methods[1];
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

  testWidgets('fits a 320 wide screen with double text size', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    addTearDown(tester.view.reset);

    await mount(tester, textScale: 2);
    expect(tester.takeException(), isNull);
    for (final label in [...methods, cancel]) {
      await tester.tap(find.text(label));
    }
    expect(calls, [...methods, cancel]);
  });
}
