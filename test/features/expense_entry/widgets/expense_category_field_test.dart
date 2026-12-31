import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ovolo/core/theme/ovolo_theme.dart';
import 'package:ovolo/features/expense_entry/widgets/expense_category_field.dart';

void main() {
  const hint = 'Επιλέξτε κατηγορία';
  const error = 'Επιλέξτε μία κατηγορία.';
  final field = find.byType(DropdownButtonFormField<String>);

  Future<void> mount(
    WidgetTester tester, {
    String? initialCategoryId,
    ValueChanged<String?>? onChanged,
    String? errorText,
  }) => tester.pumpWidget(
    MaterialApp(
      theme: OvoloTheme.light,
      home: Scaffold(
        body: ExpenseCategoryField(
          initialCategoryId: initialCategoryId,
          onChanged: onChanged ?? (_) {},
          errorText: errorText,
        ),
      ),
    ),
  );

  testWidgets('shows the hint and offers all five categories', (tester) async {
    await mount(tester);
    expect(find.text(hint), findsOneWidget);

    await tester.tap(field);
    await tester.pumpAndSettle();

    for (final label in [
      'Καφές',
      'Σούπερ-Μάρκετ',
      'Φαγητό',
      'Μετακινήσεις',
      'Χωρίς κατηγορία',
    ]) {
      expect(find.text(label), findsOneWidget);
    }
  });

  testWidgets('passes the selected category id to onChanged', (tester) async {
    final selected = <String?>[];
    await mount(tester, onChanged: selected.add);

    await tester.tap(field);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Καφές').last);
    await tester.pumpAndSettle();

    expect(selected, ['coffee']);
  });

  testWidgets('shows the initial category instead of the hint', (tester) async {
    await mount(tester, initialCategoryId: 'supermarket');
    expect(find.text('Σούπερ-Μάρκετ'), findsOneWidget);
    expect(find.text(hint), findsNothing);
  });

  testWidgets('treats an unknown initial id as no selection', (tester) async {
    await mount(tester, initialCategoryId: 'unknown');
    expect(tester.takeException(), isNull);
    expect(find.text(hint), findsOneWidget);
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

  testWidgets('announces the label together with the dropdown', (tester) async {
    final semantics = tester.ensureSemantics();
    await mount(tester, initialCategoryId: 'coffee');

    expect(
      tester.getSemantics(field),
      isSemantics(
        label: 'Κατηγορία\nΚαφές',
        isButton: true,
        hasTapAction: true,
      ),
    );
    semantics.dispose();
  });
}
