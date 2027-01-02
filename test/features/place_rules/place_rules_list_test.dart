import 'dart:async';

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ovolo/core/database/place_rule_mapper.dart';
import 'package:ovolo/core/models/place_rule.dart';
import 'package:ovolo/core/theme/ovolo_theme.dart';
import 'package:ovolo/features/place_rules/place_rules_controller.dart';
import 'package:ovolo/features/place_rules/place_rules_list.dart';
import 'package:ovolo/features/place_rules/place_rules_screen.dart';
import 'package:ovolo/features/place_rules/widgets/place_rule_card.dart';

/// Uses the real controller and screen with in-memory storage.
///
/// All coordinates and labels are invented.
void main() {
  const enabledMessage = 'Ο κανόνας ενεργοποιήθηκε.';
  const disabledMessage = 'Ο κανόνας απενεργοποιήθηκε.';
  const deletedMessage = 'Η τοποθεσία διαγράφηκε.';
  final changed = find.textContaining('άλλαξε ή δεν υπάρχει πλέον');
  final notDone = find.textContaining('Δεν έγινε καμία αλλαγή');
  final seeStatus = find.textContaining('Δες το μήνυμα στην αρχή');
  final dialog = find.byType(AlertDialog);
  final navigatorKey = GlobalKey<NavigatorState>();

  late _Store store;
  late int creates;
  late List<PlaceRule> edits;

  PlaceRule makeRule(String id, {String? label, bool isEnabled = true}) =>
      PlaceRule(
        id: id,
        placeLabel: label ?? 'Μέρος $id',
        latitude: 12.345678901234,
        longitude: -45.678901234567,
        radiusMeters: 75.5,
        categoryId: 'coffee',
        isEnabled: isEnabled,
      );

  Future<void> mount(
    WidgetTester tester, {
    PlaceRulesController? controller,
    bool hasCallbacks = true,
    String? editorMessage,
    VoidCallback? onEditorMessageCleared,
    Size size = const Size(400, 1400),
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigatorKey,
        theme: OvoloTheme.light,
        home: PlaceRulesList(
          rulesController: controller ?? store.controller,
          onCreatePressed: hasCallbacks ? () => creates++ : null,
          onEditPressed: hasCallbacks ? edits.add : null,
          editorMessage: editorMessage,
          onEditorMessageCleared: onEditorMessageCleared,
        ),
      ),
    );
  }

  /// Displays the loaded rules '1' and '2'.
  Future<void> open(WidgetTester tester) async {
    store.rules = [makeRule('1'), makeRule('2', isEnabled: false)];
    await store.controller.load();
    await mount(tester);
  }

  Finder item(String id) => find.byKey(ValueKey(id));
  Finder within(String id, Finder matching) =>
      find.descendant(of: item(id), matching: matching);
  Finder toggle(String id) => within(id, find.byType(Switch));
  Finder edit(String id) => within(id, find.text('Επεξεργασία'));
  Finder delete(String id) => within(id, find.text('Διαγραφή'));
  Finder listButton(String label) => find.widgetWithText(TextButton, label);
  final create = listButton('Νέα τοποθεσία');
  final refresh = listButton('Ανανέωση λίστας');
  final retry = listButton('Ανανέωση λίστας');
  Finder choice(String label) =>
      find.descendant(of: dialog, matching: find.text(label));

  /// Taps, lets the injected operations complete, then shows their result.
  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.tap(finder);
    await tester.pump();
    await tester.pump();
  }

  /// Runs a dialog transition, which no pending operation depends on.
  Future<void> settleDialog(WidgetTester tester) =>
      tester.pump(const Duration(seconds: 1));

  Future<void> askToDelete(WidgetTester tester, String id) async {
    await tap(tester, delete(id));
    await settleDialog(tester);
    expect(dialog, findsOneWidget);
  }

  Future<void> choose(WidgetTester tester, String label) async {
    await tap(tester, choice(label));
    await settleDialog(tester);
    expect(dialog, findsNothing);
  }

  PlaceRulesScreen screen(WidgetTester tester) =>
      tester.widget(find.byType(PlaceRulesScreen, skipOffstage: false));

  /// Every stored field, for comparing rules that have no value equality.
  List<Map<String, Object?>> fields(Iterable<PlaceRule> rules) =>
      rules.map(PlaceRuleMapper.toMap).toList();

  bool cardIsEnabled(WidgetTester tester, String id) => tester
      .widget<PlaceRuleCard>(within(id, find.byType(PlaceRuleCard)))
      .rule
      .isEnabled;

  /// Checks the display, then bypasses it to reach the guards behind it.
  Future<void> expectLocked(WidgetTester tester) async {
    final writes = store.writes;
    final loads = store.loads;
    final before = (creates, edits.length);
    final current = screen(tester);
    expect(current.canMutate, isFalse);

    final rule = current.rules.first;
    current.onCreatePressed!();
    current.onEditPressed!(rule);
    current.onEnabledChanged!(rule, !rule.isEnabled);
    current.onDeletePressed!(rule);
    await tester.pump();

    expect((store.writes, store.loads), (writes, loads));
    expect((creates, edits.length), before);
  }

  setUpAll(() async {
    // Real glyph widths are needed to check wrapping and clipping.
    final inter = FontLoader('Inter')
      ..addFont(rootBundle.load('assets/fonts/Inter-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Inter-SemiBold.ttf'));
    await inter.load();
  });

  setUp(() {
    store = _Store();
    addTearDown(store.controller.dispose);
    creates = 0;
    edits = [];
  });

  group('controller binding', () {
    testWidgets('loads only when asked and follows the controller', (
      tester,
    ) async {
      store.rules = [makeRule('1')];
      await mount(tester);
      expect((store.loads, store.writes), (0, 0));
      expect(find.byType(PlaceRuleCard), findsNothing);

      final loading = store.pendingLoad = Completer();
      await tap(tester, refresh);
      expect(store.loads, 1);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      loading.complete();
      await tester.pump();
      await tester.pump();
      expect(find.text('Μέρος 1'), findsOneWidget);

      store.rules = [makeRule('2')];
      await store.controller.load();
      await tester.pump();
      expect(find.text('Μέρος 1'), findsNothing);
      expect(find.text('Μέρος 2'), findsOneWidget);
      expect(store.writes, 0);
    });

    testWidgets('requests creation and passes the current rule to edit', (
      tester,
    ) async {
      await open(tester);
      final displayed = screen(tester);
      await tap(tester, create);
      await tap(tester, edit('2'));
      expect(creates, 1);
      expect(edits.single, same(store.controller.rules.last));

      // Equal values in new objects are still the same rule.
      store.rules = [makeRule('1'), makeRule('2', isEnabled: false)];
      await store.controller.load();
      displayed.onEditPressed!(displayed.rules.last);
      expect(edits.last, same(store.controller.rules.last));
      expect(edits.last, isNot(same(edits.first)));

      expect((store.writes, store.loads), (0, 2));
    });

    testWidgets('offers no creation or editing without callbacks', (
      tester,
    ) async {
      store.rules = [makeRule('1')];
      await store.controller.load();
      await mount(tester, hasCallbacks: false);

      expect(tester.widget<TextButton>(create).onPressed, isNull);
      expect(edit('1'), findsNothing);
      expect(delete('1'), findsOneWidget);
    });

    testWidgets('rejects every action on an outdated rule', (tester) async {
      await open(tester);
      final outdated = screen(tester);
      final values = PlaceRuleMapper.toMap(outdated.rules.first);

      // Each change is made to one field, and the last list is empty.
      for (final change in <Map<String, Object?>?>[
        {'place_label': 'Άλλο'},
        {'latitude': 1.5},
        {'longitude': 1.5},
        {'radius_meters': 80.0},
        {'category_id': null},
        {'is_enabled': 0},
        null,
      ]) {
        store.rules = [
          if (change != null) PlaceRuleMapper.fromMap({...values, ...change}),
        ];
        await store.controller.load();
        for (final act in <void Function(PlaceRule)>[
          outdated.onEditPressed!,
          (rule) => outdated.onEnabledChanged!(rule, false),
          outdated.onDeletePressed!,
        ]) {
          await tester.pump();
          act(outdated.rules.first);
          await tester.pump();
          expect(changed, findsOneWidget, reason: '$change');
          expect(dialog, findsNothing);
          await tap(tester, refresh);
          expect(changed, findsNothing);
        }
      }
      expect(edits, isEmpty);
      expect(store.writes, 0);
    });

    testWidgets('stops following a controller that was replaced', (
      tester,
    ) async {
      final other = _Store()..rules = [makeRule('1', label: 'Άλλη λίστα')];
      addTearDown(other.controller.dispose);
      await other.controller.load();
      await open(tester);

      // The confirmation was given for the first list.
      await askToDelete(tester, '1');
      await mount(tester, controller: other.controller);
      await choose(tester, 'Διαγραφή');
      expect(notDone, findsOneWidget);
      expect((store.writes, other.writes), (0, 0));

      // The outcome of a pending write also belongs to the first list.
      await mount(tester);
      final writing = store.pendingWrite = Completer();
      await tap(tester, toggle('1'));
      await mount(tester, controller: other.controller);
      writing.complete();
      await tester.pump();
      await tester.pump();
      expect(find.text(disabledMessage), findsNothing);
      expect(find.text('Άλλη λίστα'), findsOneWidget);
      expect(screen(tester).canMutate, isTrue);
      // ignore: invalid_use_of_protected_member
      expect(store.controller.hasListeners, isFalse);
    });
  });

  group('enablement', () {
    testWidgets('changes the card only after the refresh', (tester) async {
      await open(tester);
      final before = fields(store.rules);
      final writing = store.pendingWrite = Completer();
      final refreshing = store.pendingLoad = Completer();

      // Both taps happen before the next frame.
      await tester.tap(toggle('1'));
      await tester.tap(toggle('1'));
      for (final operation in [writing, refreshing]) {
        await tester.pump();
        await tester.pump();
        expect(cardIsEnabled(tester, '1'), isTrue);
        expect(find.text(disabledMessage), findsNothing);
        expect(screen(tester).onRefreshPressed, isNull);
        await expectLocked(tester);
        operation.complete();
      }
      await tester.pump();
      await tester.pump();

      expect(store.writes, 1);
      expect(cardIsEnabled(tester, '1'), isFalse);
      expect(find.text(disabledMessage), findsOneWidget);
      expect(fields(store.rules), [
        {...before.first, 'is_enabled': 0},
        before.last,
      ]);
      expect(screen(tester).canMutate, isTrue);

      await tap(tester, toggle('2'));
      expect(find.text(enabledMessage), findsOneWidget);
      expect(find.text(disabledMessage), findsNothing);
      expect(cardIsEnabled(tester, '2'), isTrue);

      // Feedback on an earlier action is removed by the next one.
      await tap(tester, edit('1'));
      expect(find.text(enabledMessage), findsNothing);
    });

    testWidgets('does not claim a change that was not needed', (tester) async {
      await open(tester);
      final current = screen(tester);
      current.onEnabledChanged!(current.rules.first, true);
      await tester.pump();
      await tester.pump();

      expect(find.textContaining('ισχύει ήδη'), findsOneWidget);
      expect((store.writes, store.loads), (0, 1));
      expect(screen(tester).canMutate, isTrue);
    });
  });

  group('delete confirmation', () {
    testWidgets('deletes only the confirmed rule, once', (tester) async {
      await open(tester);
      final kept = fields([store.rules.last]);

      // The second tap happens before the dialog is displayed.
      await tester.tap(delete('1'));
      await tester.tap(delete('2'));
      await tester.pump();
      await settleDialog(tester);
      expect(dialog, findsOneWidget);
      expect(choice('Διαγραφή τοποθεσίας;'), findsOneWidget);
      expect(find.textContaining('«Μέρος 1»; Η ενέργεια'), findsOneWidget);
      expect(
        choice('Τα καταχωρισμένα έξοδά σου δεν διαγράφονται.'),
        findsOneWidget,
      );
      expect(store.writes, 0);
      expect(screen(tester).onRefreshPressed, isNull);
      await expectLocked(tester);
      expect(dialog, findsOneWidget);

      final refreshing = store.pendingLoad = Completer();
      // The second tap must not close the page behind the dialog.
      await tester.tap(choice('Διαγραφή'));
      await tester.tap(choice('Διαγραφή'));
      await tester.pump();
      await settleDialog(tester);
      expect(dialog, findsNothing);
      expect(find.byType(PlaceRulesList), findsOneWidget);
      expect(find.text('Μέρος 1'), findsOneWidget);
      expect(find.text(deletedMessage), findsNothing);
      await expectLocked(tester);

      refreshing.complete();
      await tester.pump();
      await tester.pump();
      expect(store.deleted, ['1']);
      expect(fields(store.rules), kept);
      expect(find.text('Μέρος 1'), findsNothing);
      expect(find.text(deletedMessage), findsOneWidget);
      expect(screen(tester).canMutate, isTrue);
    });

    for (final (description, dismiss) in <(String, _Dismissal)>[
      ('cancel', (tester) => tester.tap(choice('Ακύρωση'))),
      ('back', (tester) => tester.binding.handlePopRoute()),
      ('a tap outside', (tester) => tester.tapAt(const Offset(5, 5))),
    ]) {
      testWidgets('is declined by $description', (tester) async {
        await open(tester);
        await askToDelete(tester, '1');
        await dismiss(tester);
        await tester.pump();
        await settleDialog(tester);

        expect(dialog, findsNothing);
        expect(find.byType(PlaceRulesList), findsOneWidget);
        expect((store.writes, store.loads), (0, 1));
        expect(screen(tester).actionMessage, isNull);

        // The lock was released.
        await askToDelete(tester, '2');
        await choose(tester, 'Διαγραφή');
        expect(store.deleted, ['2']);
      });
    }

    for (final isRemoved in [false, true]) {
      testWidgets(
        'does not apply to a rule that was ${isRemoved ? 'removed' : 'changed'}',
        (tester) async {
          await open(tester);
          await askToDelete(tester, '1');
          store.rules = [if (!isRemoved) makeRule('1', label: 'Νέο όνομα')];
          await store.controller.load();
          await choose(tester, 'Διαγραφή');

          expect(changed, findsOneWidget);
          expect(store.writes, 0);
          expect(store.controller.canMutate, isTrue);
          expect(screen(tester).canMutate, isTrue);
        },
      );
    }

    testWidgets('cannot bypass a busy or failed controller', (tester) async {
      await open(tester);
      await askToDelete(tester, '1');
      final loading = store.pendingLoad = Completer();
      unawaited(store.controller.load());
      await choose(tester, 'Διαγραφή');
      expect(notDone, findsOneWidget);
      loading.complete();
      await tester.pump();
      await tester.pump();
      // The user can still read why nothing was deleted.
      expect(notDone, findsOneWidget);

      await askToDelete(tester, '1');
      store.failsToLoad = true;
      await store.controller.load();
      await choose(tester, 'Διαγραφή');
      expect(notDone, findsOneWidget);
      expect(store.writes, 0);
    });

    testWidgets('has no effect after another page was opened', (tester) async {
      await open(tester);
      await askToDelete(tester, '1');

      // The page opens before the confirmed action could continue.
      tester
          .widget<TextButton>(
            find.ancestor(
              of: choice('Διαγραφή'),
              matching: find.byType(TextButton),
            ),
          )
          .onPressed!();
      unawaited(
        navigatorKey.currentState!.push(
          MaterialPageRoute<void>(builder: (_) => const Scaffold()),
        ),
      );
      await tester.pump();
      await settleDialog(tester);

      expect(store.writes, 0);
      expect(screen(tester).canMutate, isTrue);
    });
  });

  group('outcomes', () {
    testWidgets('a saved change that was not refreshed is not a failure', (
      tester,
    ) async {
      await open(tester);
      store.failsToLoad = true;
      await askToDelete(tester, '1');
      await choose(tester, 'Διαγραφή');

      expect(store.deleted, ['1']);
      expect(
        find.textContaining('Η αλλαγή αποθηκεύτηκε, αλλά η λίστα'),
        findsOneWidget,
      );
      expect(find.text(deletedMessage), findsNothing);
      expect(seeStatus, findsOneWidget);
      expect(find.text('Μέρος 1'), findsOneWidget);
      expect(
        find.textContaining('τελευταία διαθέσιμα δεδομένα'),
        findsOneWidget,
      );
      await expectLocked(tester);

      store.failsToLoad = false;
      await tap(tester, retry);
      expect(find.text('Μέρος 1'), findsNothing);
      expect(seeStatus, findsNothing);
      expect(store.deleted, ['1']);
      await tap(tester, toggle('2'));
      expect(find.text(enabledMessage), findsOneWidget);
    });

    testWidgets('an uncertain write is neither retried nor called undone', (
      tester,
    ) async {
      await open(tester);
      store.failsToWrite = true;
      await tap(tester, toggle('1'));

      expect(
        find.textContaining('Δεν ήταν δυνατό να επιβεβαιωθεί'),
        findsOneWidget,
      );
      expect(notDone, findsNothing);
      expect(find.textContaining('private'), findsNothing);
      expect(seeStatus, findsOneWidget);
      expect((store.writes, store.loads), (1, 1));
      await expectLocked(tester);

      store.failsToWrite = false;
      await tap(tester, retry);
      expect(store.writes, 1);
      await tap(tester, toggle('1'));
      expect(find.text(disabledMessage), findsOneWidget);
    });

    testWidgets('a rule missing from storage is reported, not recreated', (
      tester,
    ) async {
      await open(tester);
      store.rules = [];
      await askToDelete(tester, '1');
      await choose(tester, 'Διαγραφή');

      expect(find.textContaining('δεν υπάρχει πλέον'), findsOneWidget);
      expect(find.text(deletedMessage), findsNothing);
      expect(store.rules, isEmpty);
      await expectLocked(tester);

      await tap(tester, retry);
      expect(find.byType(PlaceRuleCard), findsNothing);
      expect(tester.widget<TextButton>(create).onPressed, isNotNull);
    });
  });

  group('lifecycle', () {
    testWidgets('closing the list ends a pending confirmation', (tester) async {
      await open(tester);
      await askToDelete(tester, '1');

      // Replaces the page below the dialog, which stays open.
      navigatorKey.currentState!.replaceRouteBelow(
        anchorRoute: ModalRoute.of(tester.element(dialog))!,
        newRoute: MaterialPageRoute<void>(builder: (_) => const Scaffold()),
      );
      await tester.pump();
      expect(find.byType(PlaceRulesList, skipOffstage: false), findsNothing);
      await choose(tester, 'Διαγραφή');

      expect(tester.takeException(), isNull);
      expect(store.writes, 0);
    });

    testWidgets('callbacks kept after closing have no effect', (tester) async {
      await open(tester);
      final closed = screen(tester);
      final rule = closed.rules.first;
      await tester.pumpWidget(const SizedBox());

      closed.onRefreshPressed!();
      closed.onCreatePressed!();
      closed.onEditPressed!(rule);
      closed.onEnabledChanged!(rule, false);
      closed.onDeletePressed!(rule);
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect((store.writes, store.loads), (0, 1));
      expect((creates, edits.length), (0, 0));
    });

    testWidgets('closing during a write leaves the controller usable', (
      tester,
    ) async {
      await open(tester);
      final writing = store.pendingWrite = Completer();
      await tap(tester, toggle('1'));
      await tester.pumpWidget(const SizedBox());
      // ignore: invalid_use_of_protected_member
      expect(store.controller.hasListeners, isFalse);
      writing.complete();
      await tester.pump();
      await tester.pump();

      expect(tester.takeException(), isNull);
      // The write was not cancelled.
      expect(store.writes, 1);
      expect(store.controller.rules.first.isEnabled, isFalse);
      expect(
        await store.controller.deleteRule('1'),
        PlaceRuleMutationResult.applied,
      );
    });
  });

  testWidgets('the confirmation fits a narrow screen with large text', (
    tester,
  ) async {
    tester.platformDispatcher.textScaleFactorTestValue = 3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    store.rules = [
      makeRule('1', label: 'Παραδοσιακό καφενείο της κεντρικής πλατείας'),
    ];
    await store.controller.load();
    await mount(tester, size: const Size(320, 640));
    screen(tester).onDeletePressed!(store.controller.rules.single);
    await tester.pump();
    await settleDialog(tester);

    expect(tester.takeException(), isNull);
    final texts = find.descendant(of: dialog, matching: find.byType(RichText));
    expect(texts, findsNWidgets(5));
    for (final paragraph in tester.renderObjectList<RenderParagraph>(texts)) {
      final text = paragraph.text.toPlainText();
      expect(paragraph.textScaler.scale(10), 30, reason: text);
      expect(
        paragraph.size.height,
        greaterThanOrEqualTo(
          paragraph.getMaxIntrinsicHeight(paragraph.size.width) - 0.01,
        ),
        reason: '"$text" is clipped',
      );
    }
    for (final label in ['Ακύρωση', 'Διαγραφή']) {
      expect(
        tester.getSemantics(choice(label)),
        isSemantics(label: label, isButton: true, hasTapAction: true),
      );
      expect(choice(label).hitTestable(), findsOneWidget);
    }
    await expectLater(tester, meetsGuideline(textContrastGuideline));
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));

    await choose(tester, 'Ακύρωση');
    expect(store.writes, 0);
  });

  group('editor feedback', () {
    const savedNotice = 'Η τοποθεσία αποθηκεύτηκε.';

    testWidgets(
      'persists across rebuilds and clears on every accepted explicit action',
      (tester) async {
        store.rules = [makeRule('1'), makeRule('2', isEnabled: false)];
        await store.controller.load();

        var clears = 0;
        String? currentMessage = savedNotice;
        Future<void> rebuild() => mount(
          tester,
          editorMessage: currentMessage,
          onEditorMessageCleared: () {
            clears++;
            currentMessage = null;
          },
        );

        await rebuild();
        expect(find.text(savedNotice), findsOneWidget);
        expect(clears, 0);

        // Ordinary rebuilds do not clear editor feedback.
        await rebuild();
        expect(find.text(savedNotice), findsOneWidget);
        expect(clears, 0);

        // Refresh clears it.
        await tap(tester, refresh);
        expect(clears, 1);
        await rebuild();
        expect(find.text(savedNotice), findsNothing);

        // Create clears it.
        currentMessage = savedNotice;
        await rebuild();
        await tap(tester, create);
        expect(clears, 2);

        // Edit clears it.
        currentMessage = savedNotice;
        await rebuild();
        await tap(tester, edit('1'));
        expect(clears, 3);

        // Toggle clears it and shows local mutation feedback.
        currentMessage = savedNotice;
        await rebuild();
        await tap(tester, toggle('1'));
        expect(clears, 4);
        expect(find.text(disabledMessage), findsOneWidget);
        expect(find.text(savedNotice), findsNothing);

        // Delete clears it.
        currentMessage = savedNotice;
        await rebuild();
        await askToDelete(tester, '2');
        expect(clears, 5);
        await choose(tester, 'Ακύρωση');
      },
    );

    testWidgets(
      'local mutation feedback supersedes obsolete editorMessage without callback',
      (tester) async {
        store.rules = [makeRule('1')];
        await store.controller.load();
        await mount(tester, editorMessage: savedNotice);
        expect(find.text(savedNotice), findsOneWidget);

        await tap(tester, toggle('1'));
        expect(find.text(disabledMessage), findsOneWidget);
        expect(find.text(savedNotice), findsNothing);

        // Refresh hides obsolete editorMessage even without a clear callback.
        await tap(tester, refresh);
        expect(find.text(savedNotice), findsNothing);

        // A new editorMessage value is displayed again.
        await mount(tester, editorMessage: 'Νέο μήνυμα επεξεργαστή.');
        expect(find.text('Νέο μήνυμα επεξεργαστή.'), findsOneWidget);
      },
    );

    testWidgets('does not mask authoritative controller errors', (
      tester,
    ) async {
      const refreshHint =
          'Η αλλαγή αποθηκεύτηκε, αλλά η λίστα χρειάζεται ανανέωση.';
      store.rules = [makeRule('1')];
      await store.controller.load();
      store.failsToLoad = true;
      await store.controller.createRule(makeRule('2'));

      await mount(tester, editorMessage: refreshHint);

      // Controller status panel retains its authoritative error once.
      expect(
        find.text(
          'Η αλλαγή αποθηκεύτηκε, αλλά η λίστα δεν ανανεώθηκε. '
          'Δοκίμασε ανανέωση.',
        ),
        findsOneWidget,
      );
      expect(find.text(refreshHint), findsOneWidget);
      expect(screen(tester).canMutate, isFalse);
    });
  });

  group('dialog and controller session safety', () {
    Future<void> pushListOntoParent(WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(400, 1400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      store.rules = [makeRule('1'), makeRule('2')];
      await store.controller.load();
      await tester.pumpWidget(
        MaterialApp(
          navigatorKey: navigatorKey,
          theme: OvoloTheme.light,
          home: Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () {
                  unawaited(
                    navigatorKey.currentState!.push<void>(
                      MaterialPageRoute<void>(
                        builder: (_) => PlaceRulesList(
                          rulesController: store.controller,
                          onCreatePressed: () => creates++,
                          onEditPressed: edits.add,
                        ),
                      ),
                    ),
                  );
                },
                child: const Text('Γονική σελίδα'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Γονική σελίδα'));
      await tester.pump();
      await settleDialog(tester);
      expect(find.byType(PlaceRulesList), findsOneWidget);
    }

    testWidgets(
      'repeated and stale delete dialog callbacks do not pop list or covering routes',
      (tester) async {
        await pushListOntoParent(tester);

        await askToDelete(tester, '1');
        final cancelCallback = tester
            .widget<TextButton>(
              find.ancestor(
                of: choice('Ακύρωση'),
                matching: find.byType(TextButton),
              ),
            )
            .onPressed!;
        final confirmCallback = tester
            .widget<TextButton>(
              find.ancestor(
                of: choice('Διαγραφή'),
                matching: find.byType(TextButton),
              ),
            )
            .onPressed!;

        // Rapid double-tap on cancel must not pop PlaceRulesList.
        cancelCallback();
        cancelCallback();
        await tester.pump();
        await settleDialog(tester);
        expect(dialog, findsNothing);
        expect(find.byType(PlaceRulesList), findsOneWidget);
        expect(store.writes, 0);

        // Stale callbacks after dismissal must have no effect.
        confirmCallback();
        cancelCallback();
        await tester.pump();
        await settleDialog(tester);
        expect(tester.takeException(), isNull);
        expect(find.byType(PlaceRulesList), findsOneWidget);
        expect(store.writes, 0);

        // Open dialog again, cover it with an unrelated route, invoke stale callback.
        await askToDelete(tester, '1');
        final coveredConfirm = tester
            .widget<TextButton>(
              find.ancestor(
                of: choice('Διαγραφή'),
                matching: find.byType(TextButton),
              ),
            )
            .onPressed!;
        unawaited(
          navigatorKey.currentState!.push(
            MaterialPageRoute<void>(
              builder: (_) => const Scaffold(body: Text('Άλλη σελίδα')),
            ),
          ),
        );
        await tester.pump();
        await settleDialog(tester);
        expect(find.text('Άλλη σελίδα'), findsOneWidget);

        coveredConfirm();
        await tester.pump();
        await settleDialog(tester);
        expect(find.text('Άλλη σελίδα'), findsOneWidget);
        expect(store.writes, 0);

        // Pop covering route, then double-call confirm on the active dialog.
        navigatorKey.currentState!.pop();
        await tester.pump();
        await settleDialog(tester);
        coveredConfirm();
        coveredConfirm();
        await tester.pump();
        await settleDialog(tester);
        await tester.pump();

        expect(find.byType(PlaceRulesList), findsOneWidget);
        expect(store.deleted, ['1']);
        expect(store.writes, 1);
      },
    );

    testWidgets(
      'removing list route while delete confirmation is open leaves parent intact',
      (tester) async {
        await pushListOntoParent(tester);
        await askToDelete(tester, '1');

        final listRoute = ModalRoute.of(
          tester.element(find.byType(PlaceRulesList)),
        )!;
        navigatorKey.currentState!.removeRoute(listRoute);
        await tester.pump();

        await choose(tester, 'Διαγραφή');
        expect(tester.takeException(), isNull);
        expect(find.text('Γονική σελίδα'), findsOneWidget);
        expect(store.writes, 0);
      },
    );

    testWidgets(
      'retained callbacks from an old controller cannot affect a replacement with identical rules',
      (tester) async {
        await open(tester);
        final oldScreen = screen(tester);
        final ruleFromOld = oldScreen.rules.first;

        // Replacement controller has identical rule IDs and field values.
        final other = _Store()
          ..rules = [makeRule('1'), makeRule('2', isEnabled: false)];
        addTearDown(other.controller.dispose);
        await other.controller.load();
        await mount(tester, controller: other.controller);

        oldScreen.onRefreshPressed!();
        oldScreen.onCreatePressed!();
        oldScreen.onEditPressed!(ruleFromOld);
        oldScreen.onEnabledChanged!(ruleFromOld, false);
        oldScreen.onDeletePressed!(ruleFromOld);
        await tester.pump();
        await settleDialog(tester);

        expect(dialog, findsNothing);
        expect((other.writes, other.loads), (0, 1));
        expect((store.writes, store.loads), (0, 1));
        expect((creates, edits.length), (0, 0));
      },
    );

    testWidgets(
      'restoring the original controller after replacement invalidates a pending confirmation',
      (tester) async {
        await open(tester);
        final other = _Store()..rules = [makeRule('1')];
        addTearDown(other.controller.dispose);
        await other.controller.load();

        await askToDelete(tester, '1');
        await mount(tester, controller: other.controller);
        await mount(tester, controller: store.controller);
        await choose(tester, 'Διαγραφή');

        expect(notDone, findsOneWidget);
        expect((store.writes, other.writes), (0, 0));
        expect(screen(tester).canMutate, isTrue);

        // Subsequent normal reload within the same controller session still works.
        store.rules = [makeRule('1'), makeRule('2', isEnabled: false)];
        await store.controller.load();
        await tester.pump();
        await tap(tester, edit('1'));
        expect(edits.single.id, '1');
      },
    );

    testWidgets(
      'clears local and unchanged editor feedback on controller replacement and A -> B -> A',
      (tester) async {
        const savedNotice = 'Η τοποθεσία αποθηκεύτηκε.';
        await open(tester);
        await tap(tester, toggle('1'));
        expect(find.text(disabledMessage), findsOneWidget);

        // Replacing with controller B must not display A's mutation feedback.
        final other = _Store()..rules = [makeRule('1', label: 'Άλλη λίστα')];
        addTearDown(other.controller.dispose);
        await other.controller.load();
        await mount(tester, controller: other.controller);
        expect(find.text(disabledMessage), findsNothing);
        expect(screen(tester).actionMessage, isNull);

        // Restoring controller A must not revive obsolete feedback from earlier.
        await mount(tester, controller: store.controller);
        expect(find.text(disabledMessage), findsNothing);
        expect(screen(tester).actionMessage, isNull);

        // An unchanged editorMessage from A must not leak onto B on replacement.
        await mount(
          tester,
          controller: store.controller,
          editorMessage: savedNotice,
        );
        expect(find.text(savedNotice), findsOneWidget);
        await mount(
          tester,
          controller: other.controller,
          editorMessage: savedNotice,
        );
        expect(find.text(savedNotice), findsNothing);

        // Clearing to null and later supplying the same wording shows it again.
        await mount(tester, controller: other.controller, editorMessage: null);
        await mount(
          tester,
          controller: other.controller,
          editorMessage: savedNotice,
        );
        expect(find.text(savedNotice), findsOneWidget);
      },
    );
  });
}

typedef _Dismissal = Future<void> Function(WidgetTester tester);

/// In-memory storage behind a real [PlaceRulesController].
final class _Store {
  List<PlaceRule> rules = [];

  /// Counts every attempted write, including writes that then fail.
  int writes = 0;
  int loads = 0;
  final deleted = <String>[];

  bool failsToWrite = false;
  bool failsToLoad = false;

  /// Each holds the next operation of its kind until it is completed.
  Completer<void>? pendingWrite;
  Completer<void>? pendingLoad;

  late final controller = PlaceRulesController(
    loadRules: () async {
      loads++;
      final pending = pendingLoad;
      pendingLoad = null;
      await pending?.future;
      if (failsToLoad) throw StateError('private details');
      return rules;
    },
    insertRule: (rule) async {
      await _write();
      rules = [...rules, rule];
    },
    updateRule: (rule) async {
      await _write();
      if (!rules.any((saved) => saved.id == rule.id)) return false;
      rules = [for (final saved in rules) saved.id == rule.id ? rule : saved];
      return true;
    },
    deleteRule: (id) async {
      await _write();
      if (!rules.any((saved) => saved.id == id)) return false;
      deleted.add(id);
      rules = [...rules.where((rule) => rule.id != id)];
      return true;
    },
  );

  Future<void> _write() async {
    writes++;
    final pending = pendingWrite;
    pendingWrite = null;
    await pending?.future;
    if (failsToWrite) throw StateError('private details');
  }
}
