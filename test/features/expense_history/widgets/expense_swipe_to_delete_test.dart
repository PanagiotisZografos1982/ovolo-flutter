import 'dart:async';

import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ovolo/core/models/expense.dart';
import 'package:ovolo/core/models/expense_draft.dart';
import 'package:ovolo/core/models/expense_entry_method.dart';
import 'package:ovolo/core/theme/ovolo_colors.dart';
import 'package:ovolo/core/theme/ovolo_theme.dart';
import 'package:ovolo/features/expense_history/widgets/expense_swipe_to_delete.dart';

Expense _expense(String id, String merchant, int cents) => Expense.fromDraft(
  draft: ExpenseDraft(
    entryMethod: ExpenseEntryMethod.manual,
    amountCents: cents,
    merchant: merchant,
    categoryId: 'coffee',
    date: DateTime(2026, 6, 5),
  ),
  id: id,
  createdAt: DateTime.utc(2026, 6, 5),
  updatedAt: DateTime.utc(2026, 6, 5),
);

/// A small list that removes a row in onDeleted, as the history screen will.
class _TestList extends StatefulWidget {
  const _TestList({required this.onDelete, required this.onDeleted});

  final Future<void> Function(String id) onDelete;
  final void Function(String id) onDeleted;

  @override
  State<_TestList> createState() => _TestListState();
}

class _TestListState extends State<_TestList> {
  final _expenses = [
    _expense('a', 'Καφενείο', 570),
    _expense('b', 'Φούρνος', 300),
  ];

  @override
  Widget build(BuildContext context) => ListView(
    children: [
      for (final expense in _expenses)
        ExpenseSwipeToDelete(
          expense: expense,
          onDelete: () => widget.onDelete(expense.id),
          onDeleted: () {
            widget.onDeleted(expense.id);
            setState(() => _expenses.remove(expense));
          },
          child: SizedBox(height: 64, child: Text(expense.merchant)),
        ),
    ],
  );
}

void main() {
  const dialogTitle = 'Διαγραφή εξόδου;';
  const failureMessage = 'Η διαγραφή απέτυχε. Δοκιμάστε ξανά.';
  const leftSwipe = Offset(-600, 0);

  final firstRow = find.text('Καφενείο');
  final secondRow = find.text('Φούρνος');
  final dialog = find.byType(AlertDialog);
  final cancelButton = find.widgetWithText(TextButton, 'Ακύρωση');
  final deleteButton = find.widgetWithText(TextButton, 'Διαγραφή');

  // Every callback in the order it ran.
  late List<String> calls;
  late Future<void> Function() delete;

  setUp(() {
    calls = [];
    delete = () async {};
  });

  Future<void> mount(WidgetTester tester, {double textScale = 1}) =>
      tester.pumpWidget(
        MaterialApp(
          theme: OvoloTheme.light,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context)
                .copyWith(textScaler: TextScaler.linear(textScale)),
            child: child!,
          ),
          home: Scaffold(
            body: _TestList(
              onDelete: (id) {
                calls.add('delete $id');
                return delete();
              },
              onDeleted: (id) => calls.add('deleted $id'),
            ),
          ),
        ),
      );

  Future<void> swipe(
    WidgetTester tester,
    Finder row, [
    Offset offset = leftSwipe,
  ]) async {
    await tester.fling(row, offset, 1000);
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  void performDeleteAction(WidgetTester tester, Finder row) {
    final node = tester.getSemantics(row);
    tester.binding.performSemanticsAction(
      SemanticsActionEvent(
        type: SemanticsAction.customAction,
        viewId: tester.view.viewId,
        nodeId: node.id,
        arguments: CustomSemanticsAction.getIdentifier(
          const CustomSemanticsAction(label: 'Διαγραφή'),
        ),
      ),
    );
  }

  testWidgets('a swipe shows the background and asks first', (tester) async {
    await mount(tester);
    final rowRight = tester.getTopRight(find.byType(Dismissible).first).dx;
    await swipe(tester, firstRow);

    expect(find.text(dialogTitle), findsOneWidget);
    expect(
      find.text('Καφενείο · 5,70 €\nΗ διαγραφή δεν αναιρείται.'),
      findsOneWidget,
    );
    expect(
      tester
          .widget<TextButton>(deleteButton)
          .style!
          .foregroundColor!
          .resolve({}),
      OvoloColors.dangerText,
    );
    expect(find.byIcon(Icons.delete_outline), findsOneWidget);
    final label = find.descendant(
      of: find.byType(Dismissible),
      matching: find.text('Διαγραφή'),
    );
    expect(tester.getTopRight(label).dx, rowRight - 16);
    expect(calls, isEmpty);
  });

  final dismissals = <String, Future<void> Function(WidgetTester)>{
    'cancel': (tester) => tester.tap(cancelButton),
    'back': (tester) => tester.binding.handlePopRoute(),
    'a tap outside': (tester) => tester.tapAt(const Offset(5, 5)),
  };
  for (final MapEntry(key: name, value: dismiss) in dismissals.entries) {
    testWidgets('$name keeps the row and allows another swipe', (tester) async {
      await mount(tester);
      final position = tester.getTopLeft(firstRow);
      await swipe(tester, firstRow);
      await dismiss(tester);
      await tester.pumpAndSettle();

      expect(dialog, findsNothing);
      expect(tester.getTopLeft(firstRow), position);
      expect(calls, isEmpty);

      await swipe(tester, firstRow);
      expect(dialog, findsOneWidget);
    });
  }

  testWidgets('confirming deletes, then removes the row once', (tester) async {
    final gate = Completer<void>();
    delete = () => gate.future;
    await mount(tester);
    await swipe(tester, firstRow);
    await tap(tester, deleteButton);

    // The row waits for the database.
    expect(calls, ['delete a']);

    gate.complete();
    await tester.pumpAndSettle();
    expect(calls, ['delete a', 'deleted a']);
    expect(firstRow, findsNothing);
    expect(secondRow, findsOneWidget);
    expect(find.text(failureMessage), findsNothing);
  });

  testWidgets('the next row can be deleted after the first', (tester) async {
    await mount(tester);
    for (final row in [firstRow, secondRow]) {
      await swipe(tester, row);
      await tap(tester, deleteButton);
    }
    expect(calls, ['delete a', 'deleted a', 'delete b', 'deleted b']);
    expect(find.byType(ExpenseSwipeToDelete), findsNothing);
  });

  testWidgets('a failure keeps the row and a retry succeeds', (tester) async {
    delete = () async => throw StateError('disk full');
    await mount(tester);
    final position = tester.getTopLeft(firstRow);
    await swipe(tester, firstRow);
    await tap(tester, deleteButton);

    expect(find.text(failureMessage), findsOneWidget);
    expect(tester.getTopLeft(firstRow), position);
    expect(calls, ['delete a']);

    delete = () async {};
    await swipe(tester, firstRow);
    await tap(tester, deleteButton);

    expect(calls, ['delete a', 'delete a', 'deleted a']);
    expect(firstRow, findsNothing);
  });

  testWidgets('a swipe to the right does nothing', (tester) async {
    await mount(tester);
    final position = tester.getTopLeft(firstRow);
    await swipe(tester, firstRow, const Offset(600, 0));

    expect(dialog, findsNothing);
    expect(tester.getTopLeft(firstRow), position);
    expect(calls, isEmpty);
  });

  testWidgets('leaving the screen while deleting is safe', (tester) async {
    for (final fails in [false, true]) {
      final gate = Completer<void>();
      delete = () => gate.future;
      calls.clear();
      await mount(tester);
      await swipe(tester, firstRow);
      await tap(tester, deleteButton);
      await tester.pumpWidget(const SizedBox());

      fails ? gate.completeError(StateError('disk full')) : gate.complete();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(calls, ['delete a']);
    }
  });

  testWidgets('the TalkBack action asks, then deletes once', (tester) async {
    final semantics = tester.ensureSemantics();
    final gate = Completer<void>();
    delete = () => gate.future;
    await mount(tester);
    // The action sits on the same node as the row text.
    expect(
      tester.getSemantics(firstRow),
      isSemantics(
        label: 'Καφενείο',
        customActions: [const CustomSemanticsAction(label: 'Διαγραφή')],
      ),
    );

    performDeleteAction(tester, firstRow);
    await tester.pumpAndSettle();
    expect(find.text(dialogTitle), findsOneWidget);
    await tap(tester, cancelButton);
    expect(calls, isEmpty);
    expect(firstRow, findsOneWidget);

    performDeleteAction(tester, firstRow);
    await tester.pumpAndSettle();
    await tap(tester, deleteButton);

    // A second request during the deletion is ignored.
    performDeleteAction(tester, firstRow);
    await tester.pumpAndSettle();
    expect(dialog, findsNothing);

    gate.complete();
    await tester.pumpAndSettle();
    expect(calls, ['delete a', 'deleted a']);
    expect(firstRow, findsNothing);
    expect(secondRow, findsOneWidget);
    semantics.dispose();
  });

  testWidgets('a failed TalkBack deletion keeps the row', (tester) async {
    final semantics = tester.ensureSemantics();
    delete = () async => throw StateError('disk full');
    await mount(tester);
    performDeleteAction(tester, firstRow);
    await tester.pumpAndSettle();
    await tap(tester, deleteButton);

    expect(find.text(failureMessage), findsOneWidget);
    expect(firstRow, findsOneWidget);
    expect(calls, ['delete a']);
    semantics.dispose();
  });

  testWidgets('fits a 320 wide screen with double text size', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 568);
    addTearDown(tester.view.reset);

    await mount(tester, textScale: 2);
    await swipe(tester, firstRow, const Offset(-250, 0));
    expect(dialog, findsOneWidget);
    expect(tester.takeException(), isNull);

    await tap(tester, deleteButton);
    expect(tester.takeException(), isNull);
    expect(calls, ['delete a', 'deleted a']);
  });
}
