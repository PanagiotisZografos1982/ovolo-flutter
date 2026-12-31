import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ovolo/core/models/expense.dart';
import 'package:ovolo/core/models/expense_draft.dart';
import 'package:ovolo/core/models/expense_entry_method.dart';
import 'package:ovolo/core/theme/ovolo_theme.dart';
import 'package:ovolo/features/expense_history/widgets/expense_list_item.dart';

void main() {
  final item = find.byType(ExpenseListItem);

  // Created from local time so the tests pass in every time zone.
  Expense expense({
    String merchant = 'Coffee Lab',
    int amountCents = 570,
    String categoryId = 'coffee',
    DateTime? createdLocal,
  }) {
    final created = (createdLocal ?? DateTime(2026, 6, 15, 9, 5)).toUtc();
    return Expense.fromDraft(
      draft: ExpenseDraft(
        entryMethod: ExpenseEntryMethod.manual,
        amountCents: amountCents,
        merchant: merchant,
        categoryId: categoryId,
        date: DateTime(2026, 6, 15),
      ),
      id: 'id',
      createdAt: created,
      updatedAt: created,
    );
  }

  Future<void> mount(
    WidgetTester tester,
    Expense value, {
    VoidCallback? onTap,
    TextScaler textScaler = TextScaler.noScaling,
  }) => tester.pumpWidget(
    MaterialApp(
      theme: OvoloTheme.light,
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(textScaler: textScaler),
        child: child!,
      ),
      home: Scaffold(
        body: ListView(
          children: [ExpenseListItem(expense: value, onTap: onTap)],
        ),
      ),
    ),
  );

  testWidgets('shows the merchant, details and amount', (tester) async {
    await mount(tester, expense());
    expect(find.text('Coffee Lab'), findsOneWidget);
    expect(find.text('Καφές · 09:05'), findsOneWidget);
    expect(find.text('5,70 €'), findsOneWidget);
    expect(tester.getSize(item).height, greaterThanOrEqualTo(48));
  });

  testWidgets('shows the time only when created on the expense day', (
    tester,
  ) async {
    for (final created in [
      DateTime(2026, 6, 15, 0, 0),
      DateTime(2026, 6, 15, 23, 59),
    ]) {
      await mount(tester, expense(createdLocal: created));
      final time = created.hour == 0 ? '00:00' : '23:59';
      expect(find.text('Καφές · $time'), findsOneWidget);
    }

    for (final created in [
      DateTime(2026, 6, 14, 23, 59),
      DateTime(2026, 6, 16, 0, 0),
      DateTime(2026, 7, 15, 9, 5),
      DateTime(2027, 6, 15, 9, 5),
    ]) {
      await mount(tester, expense(createdLocal: created));
      expect(find.text('Καφές'), findsOneWidget, reason: '$created');
    }
  });

  testWidgets('has an icon for every category', (tester) async {
    for (final MapEntry(key: categoryId, value: icon) in {
      'coffee': Icons.local_cafe_outlined,
      'supermarket': Icons.shopping_cart_outlined,
      'food': Icons.restaurant,
      'transportation': Icons.directions_bus_outlined,
      'uncategorized': Icons.receipt_long_outlined,
    }.entries) {
      await mount(tester, expense(categoryId: categoryId));
      expect(find.byIcon(icon), findsOneWidget, reason: categoryId);
    }
  });

  testWidgets('calls onTap once', (tester) async {
    var taps = 0;
    await mount(tester, expense(), onTap: () => taps++);
    await tester.tap(item);
    expect(taps, 1);
  });

  testWidgets('is announced as one item, a button only with onTap', (
    tester,
  ) async {
    const label = 'Coffee Lab\nΚαφές · 09:05\n5,70 €';
    final semantics = tester.ensureSemantics();
    for (final tappable in [true, false]) {
      await mount(tester, expense(), onTap: tappable ? () {} : null);
      expect(find.semantics.byLabel(label), findsOne);
      expect(
        tester.getSemantics(find.text('Coffee Lab')),
        isSemantics(label: label, isButton: tappable, hasTapAction: tappable),
      );
    }
    semantics.dispose();
  });

  testWidgets('fits a long name and a large amount on a narrow screen', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const merchant =
        'Μεγάλο Σούπερ-Μάρκετ της Γειτονιάς με Πολύ Μακρύ Όνομα Καταστήματος';

    await mount(
      tester,
      expense(
        merchant: merchant,
        amountCents: 123456789,
        categoryId: 'supermarket',
      ),
      textScaler: const TextScaler.linear(2),
    );

    expect(tester.takeException(), isNull);
    final name = tester.widget<Text>(find.text(merchant));
    expect(name.maxLines, 2);
    expect(name.overflow, TextOverflow.ellipsis);

    // The amount is scaled down as a whole, inside the row.
    final amount = find.text('1234567,89 €');
    expect(tester.renderObject<RenderBox>(amount).size.height, 48);
    expect(tester.getRect(amount).left, greaterThanOrEqualTo(0));
    expect(
      tester.getRect(amount).right,
      lessThanOrEqualTo(tester.getRect(item).right - 16),
    );
  });
}
