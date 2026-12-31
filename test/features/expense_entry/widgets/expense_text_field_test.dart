import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ovolo/core/theme/ovolo_theme.dart';
import 'package:ovolo/features/expense_entry/widgets/expense_text_field.dart';

void main() {
  const error = 'Συμπλήρωσε το κατάστημα.';
  late TextEditingController controller;

  setUp(() => controller = TextEditingController());
  tearDown(() => controller.dispose());

  Future<void> mount(
    WidgetTester tester, {
    String? errorText,
    bool enabled = true,
  }) => tester.pumpWidget(
    MaterialApp(
      theme: OvoloTheme.light,
      home: Scaffold(
        body: ExpenseTextField(
          label: 'Κατάστημα',
          controller: controller,
          errorText: errorText,
          enabled: enabled,
        ),
      ),
    ),
  );

  testWidgets('shows the label and passes typed text to the controller', (
    tester,
  ) async {
    await mount(tester);
    expect(find.text('Κατάστημα'), findsOneWidget);
    await tester.enterText(find.byType(TextField), 'Καφενείο');
    expect(controller.text, 'Καφενείο');
  });

  testWidgets('shows the error only while errorText is set', (tester) async {
    await mount(tester);
    expect(find.text(error), findsNothing);
    await mount(tester, errorText: error);
    await tester.pumpAndSettle();
    expect(find.text(error), findsOneWidget);
    await mount(tester);
    await tester.pumpAndSettle();
    expect(find.text(error), findsNothing);
  });

  testWidgets('does not take focus when disabled', (tester) async {
    await mount(tester, enabled: false);
    await tester.tap(find.byType(TextField), warnIfMissed: false);
    await tester.pump();
    expect(tester.testTextInput.hasAnyClients, isFalse);

    await mount(tester);
    await tester.tap(find.byType(TextField));
    await tester.pump();
    expect(tester.testTextInput.hasAnyClients, isTrue);
  });
}
