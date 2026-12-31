import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ovolo/core/theme/ovolo_colors.dart';
import 'package:ovolo/core/theme/ovolo_theme.dart';
import 'package:ovolo/features/expense_entry/widgets/expense_date_field.dart';

void main() {
  const placeholder = 'Επιλέξτε ημερομηνία';
  const error = 'Επιλέξτε την ημερομηνία του εξόδου.';
  final today = DateTime(2026, 6, 15, 18, 30);
  late List<DateTime> changes;

  setUp(() => changes = []);

  Future<void> mount(
    WidgetTester tester, {
    DateTime? value,
    String? errorText,
    bool enabled = true,
  }) => tester.pumpWidget(
    MaterialApp(
      theme: OvoloTheme.light,
      home: Scaffold(
        body: ExpenseDateField(
          value: value,
          onChanged: changes.add,
          today: today,
          errorText: errorText,
          enabled: enabled,
        ),
      ),
    ),
  );

  Future<void> openPicker(WidgetTester tester) async {
    await tester.tap(find.byType(InkWell));
    await tester.pumpAndSettle();
    expect(find.byType(DatePickerDialog), findsOneWidget);
  }

  // The label comes from the picker because Greek and Latin "OK" look alike.
  Future<void> confirm(WidgetTester tester) async {
    final context = tester.element(find.text('Ακύρωση'));
    await tester.tap(
      find.text(MaterialLocalizations.of(context).okButtonLabel),
    );
    await tester.pumpAndSettle();
    expect(find.byType(DatePickerDialog), findsNothing);
  }

  test('formats the day without leading zeros', () {
    expect(formatExpenseDate(DateTime(2026, 12, 31)), '31/12/2026');
    expect(formatExpenseDate(DateTime(2027, 1, 5)), '5/1/2027');
  });

  testWidgets('shows a prompt instead of today when empty', (tester) async {
    await mount(tester);
    expect(find.text('Ημερομηνία'), findsOneWidget);
    expect(find.text(placeholder), findsOneWidget);
    expect(find.text('15/6/2026'), findsNothing);
    expect(changes, isEmpty);
  });

  testWidgets('reports the picked day and leaves the value to the form', (
    tester,
  ) async {
    await mount(tester, value: DateTime(2026, 6, 10));
    await openPicker(tester);
    await tester.tap(find.text('5'));
    await confirm(tester);
    expect(changes, [DateTime(2026, 6, 5)]);
    expect(find.text('10/6/2026'), findsOneWidget);

    await mount(tester, value: changes.single);
    expect(find.text('5/6/2026'), findsOneWidget);
  });

  testWidgets('cancelling changes nothing', (tester) async {
    await mount(tester, value: DateTime(2026, 6, 10));
    await openPicker(tester);
    await tester.tap(find.text('5'));
    await tester.tap(find.text('Ακύρωση'));
    await tester.pumpAndSettle();
    expect(find.byType(DatePickerDialog), findsNothing);
    expect(changes, isEmpty);
    expect(find.text('10/6/2026'), findsOneWidget);
  });

  testWidgets('does not allow days after today', (tester) async {
    await mount(tester);
    await openPicker(tester);
    await tester.tap(find.text('16'), warnIfMissed: false);
    await confirm(tester);
    expect(changes, [DateTime(2026, 6, 15)]);
  });

  for (final (name, value, expected) in [
    ('before 2000', DateTime(1999, 12, 31), DateTime(2000)),
    ('after today', DateTime(2027, 1, 5), DateTime(2026, 6, 15)),
  ]) {
    testWidgets('opens within the limits for a value $name', (tester) async {
      await mount(tester, value: value);
      await openPicker(tester);
      expect(tester.takeException(), isNull);
      await confirm(tester);
      expect(changes, [expected]);
    });
  }

  testWidgets('shows the picker in Greek', (tester) async {
    await mount(tester);
    await openPicker(tester);
    expect(find.text('Ακύρωση'), findsOneWidget);
    expect(find.text('Cancel'), findsNothing);
    expect(find.textContaining('Ιουν'), findsWidgets);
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

  testWidgets('uses the primary border while focused', (tester) async {
    await mount(tester);
    InputDecorator decorator() => tester.widget(find.byType(InputDecorator));
    expect(decorator().isFocused, isFalse);

    Focus.of(tester.element(find.byType(InputDecorator))).requestFocus();
    await tester.pumpAndSettle();
    expect(decorator().isFocused, isTrue);
    expect(
      decorator().decoration.focusedBorder!.borderSide.color,
      OvoloColors.primary,
    );
  });

  testWidgets('does not open the picker when disabled', (tester) async {
    await mount(tester, enabled: false);
    await tester.tap(find.byType(InkWell), warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(find.byType(DatePickerDialog), findsNothing);
    expect(changes, isEmpty);
  });

  testWidgets('announces the label, value and error as one button', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    await mount(tester, value: DateTime(2026, 6, 10), errorText: error);
    await tester.pumpAndSettle();
    expect(
      tester.getSemantics(find.text('10/6/2026')),
      isSemantics(
        label: 'Ημερομηνία\n10/6/2026\n$error',
        isButton: true,
        hasEnabledState: true,
        isEnabled: true,
        hasTapAction: true,
      ),
    );

    await mount(tester, enabled: false);
    await tester.pumpAndSettle();
    expect(
      tester.getSemantics(find.text(placeholder)),
      isSemantics(
        label: 'Ημερομηνία\n$placeholder',
        isButton: true,
        hasEnabledState: true,
        isEnabled: false,
        hasTapAction: false,
      ),
    );
    semantics.dispose();
  });
}
