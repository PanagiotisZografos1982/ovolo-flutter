import 'dart:async';

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ovolo/core/models/place_rule.dart';
import 'package:ovolo/core/theme/ovolo_theme.dart';
import 'package:ovolo/features/location/services/location_service.dart';
import 'package:ovolo/features/place_rules/place_rule_editor_page.dart';
import 'package:ovolo/features/place_rules/place_rules_controller.dart';
import 'package:ovolo/features/place_rules/place_rules_list.dart';
import 'package:ovolo/features/place_rules/place_rules_page.dart';
import 'package:ovolo/features/place_rules/place_rules_screen.dart';
import 'package:ovolo/features/place_rules/widgets/place_rule_card.dart';

/// Tests [PlaceRulesPage] with the real list, screen, editor page, editor,
/// form, location widget, mapper, and controller over deterministic callbacks.
///
/// All coordinates and labels are invented.
void main() {
  const createButtonLabel = 'Νέα τοποθεσία';
  const refreshLabel = 'Ανανέωση λίστας';
  const retryLabel = 'Ανανέωση λίστας';
  const firstRequest = 'Λήψη τρέχουσας τοποθεσίας';
  const selectLocation = 'Χρήση αυτής της τοποθεσίας';
  const saveLabel = 'Αποθήκευση';
  const savedFeedback = 'Η τοποθεσία αποθηκεύτηκε.';
  const savedNotRefreshedFeedback =
      'Η αλλαγή αποθηκεύτηκε, αλλά η λίστα χρειάζεται ανανέωση.';
  const uncertainFeedback =
      'Δεν ήταν δυνατό να επιβεβαιωθεί η αποθήκευση. Ανανέωσε τη λίστα και '
      'έλεγξε τα αποθηκευμένα δεδομένα πριν επιχειρήσεις νέα καταχώριση.';
  const mutationNotice =
      'Γίνεται ενημέρωση των τοποθεσιών. Περίμενε να ολοκληρωθεί.';

  final nameField = find.byType(TextFormField).first;
  final createButton = find.widgetWithText(TextButton, createButtonLabel);
  final refreshButton = find.widgetWithText(TextButton, refreshLabel);
  final retryButton = find.widgetWithText(TextButton, retryLabel);

  late GlobalKey<NavigatorState> navigatorKey;
  late _Store store;
  late int controllerCreations;
  late int locationReads;
  late int createdIds;
  late Future<LocationReadResult> Function() readLocation;

  LocationFix makeFix(WidgetTester tester) => LocationFix(
    latitude: 12.345678901234,
    longitude: -45.678901234567,
    accuracyMeters: 25,
    timestamp: tester.binding.clock.now(),
    precision: LocationPrecision.precise,
    isMocked: false,
  );

  PlaceRule makeRule(
    String id, {
    String? label,
    double radius = 75.5,
    bool isEnabled = true,
  }) => PlaceRule(
    id: id,
    placeLabel: label ?? 'Μέρος $id',
    latitude: 1.234567890123,
    longitude: 2.345678901234,
    radiusMeters: radius,
    categoryId: 'coffee',
    isEnabled: isEnabled,
  );

  PlaceRulesPage buildPage(WidgetTester tester, {Key? key}) => PlaceRulesPage(
    key: key,
    createController: () {
      controllerCreations++;
      return store.createController();
    },
    readLocation: () {
      locationReads++;
      return readLocation();
    },
    now: tester.binding.clock.now,
    createId: () => 'id-${++createdIds}',
  );

  Future<void> mountPage(
    WidgetTester tester, {
    Key? key,
    Size size = const Size(400, 1400),
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigatorKey,
        theme: OvoloTheme.light,
        home: buildPage(tester, key: key),
      ),
    );
  }

  Future<void> settleTransition(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  Finder editorButton(String label) => find.widgetWithText(TextButton, label);

  Finder editAction(String id) => find.descendant(
    of: find.byKey(ValueKey(id)),
    matching: find.text('Επεξεργασία'),
  );

  Finder toggleAction(String id) => find.descendant(
    of: find.byKey(ValueKey(id)),
    matching: find.byType(Switch),
  );

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.tap(finder);
    await tester.pump();
    await tester.pump();
  }

  Future<void> fillCreation(
    WidgetTester tester, {
    String name = 'Καφέ Α',
  }) async {
    await tester.enterText(nameField, name);
    await tap(tester, editorButton(firstRequest));
    await tap(tester, editorButton(selectLocation));
  }

  setUpAll(() async {
    final inter = FontLoader('Inter')
      ..addFont(rootBundle.load('assets/fonts/Inter-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Inter-SemiBold.ttf'));
    await inter.load();
  });

  setUp(() {
    navigatorKey = GlobalKey<NavigatorState>();
    store = _Store();
    controllerCreations = 0;
    locationReads = 0;
    createdIds = 0;
    readLocation = () => throw StateError('No reading was prepared');
  });

  group('initial loading and ownership', () {
    testWidgets(
      'creates one controller, loads once, shows progress, and ignores rebuilds',
      (tester) async {
        store.rules = [makeRule('1')];
        final loading = store.pendingLoad = Completer();

        await mountPage(tester);
        expect(controllerCreations, 1);
        expect((store.loads, store.writes, locationReads), (1, 0, 0));
        expect(find.byType(Scaffold), findsOneWidget);
        expect(find.byType(AppBar), findsOneWidget);
        expect(find.byType(CircularProgressIndicator), findsOneWidget);

        loading.complete();
        await tester.pump();
        await tester.pump();
        expect(find.text('Μέρος 1'), findsOneWidget);

        // Ordinary rebuild does not recreate controller or repeat load.
        await mountPage(tester);
        expect(controllerCreations, 1);
        expect((store.loads, locationReads), (1, 0));
      },
    );

    testWidgets('recovers from initial load failure via explicit refresh', (
      tester,
    ) async {
      store.rules = [makeRule('1')];
      store.failsToLoad = true;

      await mountPage(tester);
      await tester.pump();
      expect(store.loads, 1);
      expect(
        find.text('Παρουσιάστηκε πρόβλημα. Δοκίμασε ξανά.'),
        findsOneWidget,
      );
      expect(find.byType(PlaceRuleCard), findsNothing);

      // No automatic retry; explicit refresh recovers.
      store.failsToLoad = false;
      await tap(tester, retryButton);
      expect(store.loads, 2);
      expect(find.text('Μέρος 1'), findsOneWidget);
    });

    testWidgets(
      'disposes owned controller once on removal and ignores late load',
      (tester) async {
        final loading = store.pendingLoad = Completer();
        await mountPage(tester);
        final owned = store.createdControllers.single;
        expect(owned.canLoad, isFalse);

        await tester.pumpWidget(const SizedBox());
        loading.complete();
        await tester.pump();

        expect(tester.takeException(), isNull);
        expect(controllerCreations, 1);
        // Disposed controller rejects further loads cleanly.
        expect(owned.canLoad, isFalse);
        await owned.load();
        expect(store.loads, 1);
      },
    );
  });

  group('creation navigation', () {
    testWidgets(
      'opens editor, creates a rule with simulated GPS, and updates list once',
      (tester) async {
        final fix = makeFix(tester);
        readLocation = () async => LocationReadSuccess(fix);

        await mountPage(tester);
        await tester.pump();
        expect(store.loads, 1);

        await tester.tap(createButton);
        await settleTransition(tester);
        expect(find.byType(PlaceRuleEditorPage), findsOneWidget);
        expect(find.widgetWithText(AppBar, 'Νέα τοποθεσία'), findsOneWidget);

        await fillCreation(tester, name: 'Νέο Καφέ');
        await tester.tap(editorButton(saveLabel));
        await settleTransition(tester);

        expect(find.byType(PlaceRuleEditorPage), findsNothing);
        expect(find.byType(PlaceRulesList), findsOneWidget);
        expect(find.text('Νέο Καφέ'), findsOneWidget);
        expect(find.text(savedFeedback), findsOneWidget);
        expect(find.byType(SnackBar), findsNothing);

        final inserted = store.inserted.single;
        expect(inserted.id, 'id-1');
        expect(inserted.placeLabel, 'Νέο Καφέ');
        expect(inserted.latitude, fix.latitude);
        expect(inserted.longitude, fix.longitude);
        // 1 initial load + 1 post-write refresh; no third load after return.
        expect((store.loads, store.writes, locationReads), (2, 1, 1));
      },
    );
  });

  group('editing navigation', () {
    testWidgets(
      'edits current rule with shared controller without GPS and starts fresh on reopen',
      (tester) async {
        final original = makeRule('rule-1', label: 'Παλιό Καφέ');
        store.rules = [original];
        await mountPage(tester);
        await tester.pump();

        final listController = tester
            .widget<PlaceRulesList>(find.byType(PlaceRulesList))
            .rulesController;

        await tester.tap(editAction('rule-1'));
        await settleTransition(tester);
        expect(find.byType(PlaceRuleEditorPage), findsOneWidget);
        expect(
          find.widgetWithText(AppBar, 'Επεξεργασία τοποθεσίας'),
          findsOneWidget,
        );

        final editorController = tester
            .widget<PlaceRuleEditorPage>(find.byType(PlaceRuleEditorPage))
            .rulesController;
        expect(editorController, same(listController));

        await tester.enterText(nameField, 'Ανανεωμένο Καφέ');
        await tester.tap(editorButton(saveLabel));
        await settleTransition(tester);

        expect(find.byType(PlaceRuleEditorPage), findsNothing);
        expect(find.text('Ανανεωμένο Καφέ'), findsOneWidget);
        expect(find.text(savedFeedback), findsOneWidget);
        expect(locationReads, 0);
        expect((store.loads, store.writes), (2, 1));

        final updated = store.updated.single;
        expect(updated.id, original.id);
        expect(updated.placeLabel, 'Ανανεωμένο Καφέ');
        expect(updated.latitude, original.latitude);
        expect(updated.longitude, original.longitude);

        // Reopening edit starts a fresh editor session with updated values.
        await tester.tap(editAction('rule-1'));
        await settleTransition(tester);
        expect(find.byType(PlaceRuleEditorPage), findsOneWidget);
        expect(find.text('Ανανεωμένο Καφέ'), findsOneWidget);
        expect(tester.widget<TextFormField>(nameField).enabled, isTrue);
      },
    );
  });

  group('navigation safety', () {
    testWidgets(
      'rapid create and overlapping create/edit taps open only one editor',
      (tester) async {
        store.rules = [makeRule('1')];
        await mountPage(tester);
        await tester.pump();

        // Rapid double-tap on create before transition finishes.
        await tester.tap(createButton);
        await tester.tap(createButton, warnIfMissed: false);
        await settleTransition(tester);
        expect(find.byType(PlaceRuleEditorPage), findsOneWidget);

        // Dismiss back to list.
        await tester.tap(find.byType(BackButton));
        await settleTransition(tester);
        expect(find.byType(PlaceRulesList), findsOneWidget);

        // Overlapping create + edit invocations on the same frame.
        final screenWidget = tester.widget<PlaceRulesScreen>(
          find.byType(PlaceRulesScreen),
        );
        screenWidget.onCreatePressed!();
        screenWidget.onEditPressed!(store.rules.single);
        await settleTransition(tester);
        expect(find.byType(PlaceRuleEditorPage), findsOneWidget);

        // One back returns straight to the list (only one route was pushed).
        await tester.tap(find.byType(BackButton));
        await settleTransition(tester);
        expect(find.byType(PlaceRuleEditorPage), findsNothing);
        expect(find.byType(PlaceRulesList), findsOneWidget);
      },
    );

    testWidgets(
      'stale list action cannot open editor and discard causes no extra load',
      (tester) async {
        store.rules = [makeRule('1')];
        await mountPage(tester);
        await tester.pump();

        final staleRule = makeRule('1', label: 'Άλλο όνομα');
        tester
            .widget<PlaceRulesScreen>(find.byType(PlaceRulesScreen))
            .onEditPressed!(staleRule);
        await tester.pump();
        expect(find.byType(PlaceRuleEditorPage), findsNothing);
        expect(
          find.textContaining('άλλαξε ή δεν υπάρχει πλέον'),
          findsOneWidget,
        );

        // Open create, edit text, then confirm discard.
        await tester.tap(createButton);
        await settleTransition(tester);
        await tester.enterText(nameField, 'Μη αποθηκευμένο');
        await tester.tap(find.byType(BackButton));
        await settleTransition(tester);
        await tester.tap(find.text('Έξοδος χωρίς αποθήκευση'));
        await settleTransition(tester);

        expect(find.byType(PlaceRuleEditorPage), findsNothing);
        expect(find.text(savedFeedback), findsNothing);
        expect((store.loads, store.writes), (1, 0));
      },
    );

    testWidgets(
      'late editor route completion after parent disposal does not throw',
      (tester) async {
        await mountPage(tester);
        await tester.pump();

        await tester.tap(createButton);
        await settleTransition(tester);
        expect(find.byType(PlaceRuleEditorPage), findsOneWidget);

        // Replace the PlaceRulesPage route beneath the open editor route.
        navigatorKey.currentState!.replaceRouteBelow(
          anchorRoute: ModalRoute.of(
            tester.element(find.byType(PlaceRuleEditorPage)),
          )!,
          newRoute: MaterialPageRoute<void>(
            builder: (_) => const Scaffold(body: Text('Αντικατεστημένη')),
          ),
        );
        await tester.pump();

        await tester.tap(find.byType(BackButton));
        await settleTransition(tester);

        expect(tester.takeException(), isNull);
        expect(find.text('Αντικατεστημένη'), findsOneWidget);
      },
    );
  });

  group('outcome integration', () {
    testWidgets(
      'savedNotRefreshed preserves controller warning and recovers on refresh',
      (tester) async {
        readLocation = () async => LocationReadSuccess(makeFix(tester));
        store.rules = [makeRule('1')];
        await mountPage(tester);
        await tester.pump();

        await tester.tap(createButton);
        await settleTransition(tester);
        await fillCreation(tester, name: 'Νέο Μέρος');
        store.failsToLoad = true;
        await tester.tap(editorButton(saveLabel));
        await settleTransition(tester);

        expect(find.byType(PlaceRuleEditorPage), findsNothing);
        expect(find.byType(PlaceRulesList), findsOneWidget);
        // Authoritative controller error appears once in status panel.
        expect(
          find.text(
            'Η αλλαγή αποθηκεύτηκε, αλλά η λίστα δεν ανανεώθηκε. '
            'Δοκίμασε ανανέωση.',
          ),
          findsOneWidget,
        );
        // Distinct pinned summary remains visible for scrolled lists.
        expect(find.text(savedNotRefreshedFeedback), findsOneWidget);
        // Writes stay disabled until explicit refresh.
        expect(
          tester
              .widget<PlaceRulesScreen>(find.byType(PlaceRulesScreen))
              .canMutate,
          isFalse,
        );
        expect((store.loads, store.writes), (2, 1));

        // Explicit refresh clears the stale warning and reveals the saved rule.
        store.failsToLoad = false;
        await tap(tester, retryButton);
        expect(find.text('Νέο Μέρος'), findsOneWidget);
        expect(find.text(savedNotRefreshedFeedback), findsNothing);
        expect(
          tester
              .widget<PlaceRulesScreen>(find.byType(PlaceRulesScreen))
              .canMutate,
          isTrue,
        );
        expect((store.loads, store.writes), (3, 1));
      },
    );

    testWidgets(
      'uncertainWrite shows uncertainty guidance without retry or reload',
      (tester) async {
        readLocation = () async => LocationReadSuccess(makeFix(tester));
        store.rules = [makeRule('1')];
        await mountPage(tester);
        await tester.pump();

        await tester.tap(createButton);
        await settleTransition(tester);
        await fillCreation(tester, name: 'Αβέβαιο Μέρος');
        store.failsToWrite = true;
        await tap(tester, editorButton(saveLabel));

        await tester.tap(find.byType(BackButton));
        await settleTransition(tester);
        await tester.tap(find.text('Επιστροφή στη λίστα'));
        await settleTransition(tester);

        expect(find.byType(PlaceRuleEditorPage), findsNothing);
        expect(find.text(uncertainFeedback), findsOneWidget);
        expect(find.text(savedFeedback), findsNothing);
        expect(
          find.text(
            'Δεν ήταν δυνατό να επιβεβαιωθεί αν η αλλαγή αποθηκεύτηκε. '
            'Ανανέωσε τη λίστα για να ελέγξεις.',
          ),
          findsOneWidget,
        );
        expect(
          tester
              .widget<PlaceRulesScreen>(find.byType(PlaceRulesScreen))
              .canMutate,
          isFalse,
        );
        expect((store.loads, store.writes), (1, 1));
      },
    );

    testWidgets('null exit shows no success or rollback message', (
      tester,
    ) async {
      await mountPage(tester);
      await tester.pump();

      await tester.tap(createButton);
      await settleTransition(tester);
      await tester.tap(find.byType(BackButton));
      await settleTransition(tester);

      expect(find.text(savedFeedback), findsNothing);
      expect(find.text(savedNotRefreshedFeedback), findsNothing);
      expect(find.text(uncertainFeedback), findsNothing);
      expect(
        tester
            .widget<PlaceRulesScreen>(find.byType(PlaceRulesScreen))
            .actionMessage,
        isNull,
      );
      expect((store.loads, store.writes), (1, 0));
    });
  });

  group('feedback lifecycle', () {
    testWidgets(
      'persists across rebuilds and clears on refresh or list mutation',
      (tester) async {
        readLocation = () async => LocationReadSuccess(makeFix(tester));
        store.rules = [makeRule('1')];
        await mountPage(tester);
        await tester.pump();

        await tester.tap(createButton);
        await settleTransition(tester);
        await fillCreation(tester, name: 'Νέο Μέρος');
        await tester.tap(editorButton(saveLabel));
        await settleTransition(tester);
        expect(find.text(savedFeedback), findsOneWidget);

        // Ordinary parent rebuild keeps editor feedback.
        await mountPage(tester);
        expect(find.text(savedFeedback), findsOneWidget);

        // Explicit refresh clears editor feedback.
        await tap(tester, refreshButton);
        expect(find.text(savedFeedback), findsNothing);

        // Save again, then replace editor feedback with a list toggle mutation.
        await tester.tap(editAction('1'));
        await settleTransition(tester);
        await tester.enterText(nameField, 'Μέρος 1β');
        await tester.tap(editorButton(saveLabel));
        await settleTransition(tester);
        expect(find.text(savedFeedback), findsOneWidget);

        await tap(tester, toggleAction('1'));
        expect(find.text('Ο κανόνας απενεργοποιήθηκε.'), findsOneWidget);
        expect(find.text(savedFeedback), findsNothing);
      },
    );

    testWidgets(
      'displays identical saved feedback again on a second consecutive save',
      (tester) async {
        readLocation = () async => LocationReadSuccess(makeFix(tester));
        await mountPage(tester);
        await tester.pump();

        for (final name in ['Καφέ 1', 'Καφέ 2']) {
          await tester.tap(createButton);
          await settleTransition(tester);
          await fillCreation(tester, name: name);
          await tester.tap(editorButton(saveLabel));
          await settleTransition(tester);
          expect(find.text(name), findsOneWidget);
          expect(find.text(savedFeedback), findsOneWidget);
        }
        expect((store.writes, store.loads), (2, 3));
      },
    );
  });

  group('pending list mutation exit protection', () {
    testWidgets(
      'blocks AppBar and system back while mutating and allows leaving afterward',
      (tester) async {
        store.rules = [makeRule('1')];
        await tester.binding.setSurfaceSize(const Size(400, 1400));
        addTearDown(() => tester.binding.setSurfaceSize(null));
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
                          builder: (_) => buildPage(tester),
                        ),
                      ),
                    );
                  },
                  child: const Text('Άνοιγμα τοποθεσιών'),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Άνοιγμα τοποθεσιών'));
        await settleTransition(tester);
        expect(find.text('Μέρος 1'), findsOneWidget);

        final writing = store.pendingWrite = Completer();
        await tester.tap(toggleAction('1'));
        await tester.pump();

        // AppBar back is blocked while mutating.
        await tester.tap(find.byType(BackButton));
        await tester.pump();
        expect(find.byType(PlaceRulesPage), findsOneWidget);
        expect(find.text(mutationNotice), findsOneWidget);

        // System back is also blocked while mutating.
        await tester.binding.handlePopRoute();
        await tester.pump();
        expect(find.byType(PlaceRulesPage), findsOneWidget);

        // Completing the mutation clears the notice and restores exit.
        writing.complete();
        await tester.pump();
        await tester.pump();
        expect(find.text(mutationNotice), findsNothing);
        expect(find.text('Ο κανόνας απενεργοποιήθηκε.'), findsOneWidget);

        await tester.tap(find.byType(BackButton));
        await settleTransition(tester);
        expect(find.byType(PlaceRulesPage), findsNothing);
        expect(find.text('Άνοιγμα τοποθεσιών'), findsOneWidget);
      },
    );

    for (final (description, triggerBack)
        in <(String, Future<void> Function(WidgetTester))>[
          ('AppBar back', (tester) => tester.tap(find.byType(BackButton))),
          ('system back', (tester) => tester.binding.handlePopRoute()),
        ]) {
      testWidgets(
        'blocks pre-frame $description immediately after starting a toggle mutation',
        (tester) async {
          store.rules = [makeRule('1')];
          await tester.binding.setSurfaceSize(const Size(400, 1400));
          addTearDown(() => tester.binding.setSurfaceSize(null));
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
                            builder: (_) => buildPage(tester),
                          ),
                        ),
                      );
                    },
                    child: const Text('Άνοιγμα τοποθεσιών'),
                  ),
                ),
              ),
            ),
          );

          await tester.tap(find.text('Άνοιγμα τοποθεσιών'));
          await settleTransition(tester);
          expect(find.text('Μέρος 1'), findsOneWidget);

          final writing = store.pendingWrite = Completer();
          final refreshing = store.pendingLoad = Completer();

          // Start mutation and request back BEFORE pumping another frame.
          await tester.tap(toggleAction('1'));
          await triggerBack(tester);
          await settleTransition(tester);

          expect(find.byType(PlaceRulesPage), findsOneWidget);
          expect(find.text(mutationNotice), findsOneWidget);

          // Remains protected through post-write refresh as well.
          writing.complete();
          await tester.pump();
          await triggerBack(tester);
          await settleTransition(tester);
          expect(find.byType(PlaceRulesPage), findsOneWidget);

          // After refresh finishes, exit succeeds cleanly once.
          refreshing.complete();
          await tester.pump();
          await tester.pump();
          expect(find.text(mutationNotice), findsNothing);
          await triggerBack(tester);
          await settleTransition(tester);
          expect(find.byType(PlaceRulesPage), findsNothing);
          expect(find.text('Άνοιγμα τοποθεσιών'), findsOneWidget);
          expect((store.writes, store.loads), (1, 2));
        },
      );
    }

    testWidgets(
      'parent disposal while editor is mounted prevents writes through disposed controller',
      (tester) async {
        store.rules = [makeRule('1')];
        await mountPage(tester);
        await tester.pump();

        await tester.tap(editAction('1'));
        await settleTransition(tester);
        expect(find.byType(PlaceRuleEditorPage), findsOneWidget);

        // Replace PlaceRulesPage below the open editor, disposing its controller.
        navigatorKey.currentState!.replaceRouteBelow(
          anchorRoute: ModalRoute.of(
            tester.element(find.byType(PlaceRuleEditorPage)),
          )!,
          newRoute: MaterialPageRoute<void>(
            builder: (_) => const Scaffold(body: Text('Αντικατεστημένη')),
          ),
        );
        await tester.pump();

        // Attempting to save through the disposed controller writes nothing.
        await tester.enterText(nameField, 'Νέο όνομα');
        await tester.tap(editorButton(saveLabel));
        await tester.pump();
        expect(store.writes, 0);
        expect(tester.takeException(), isNull);

        // Abandoning the editor returns cleanly to the replacement route.
        await tester.tap(find.byType(BackButton));
        await settleTransition(tester);
        await tester.tap(find.text('Έξοδος χωρίς αποθήκευση'));
        await settleTransition(tester);

        expect(tester.takeException(), isNull);
        expect(find.text('Αντικατεστημένη'), findsOneWidget);
        expect(store.writes, 0);
      },
    );

    testWidgets(
      'parent disposal during pending editor write finishes without crash or false rollback',
      (tester) async {
        store.rules = [makeRule('1')];
        await mountPage(tester);
        await tester.pump();

        await tester.tap(editAction('1'));
        await settleTransition(tester);
        await tester.enterText(nameField, 'Ενημερωμένο');

        final writing = store.pendingWrite = Completer();
        await tester.tap(editorButton(saveLabel));
        await tester.pump();

        // Dispose parent PlaceRulesPage (and its controller) while write is in flight.
        navigatorKey.currentState!.replaceRouteBelow(
          anchorRoute: ModalRoute.of(
            tester.element(find.byType(PlaceRuleEditorPage)),
          )!,
          newRoute: MaterialPageRoute<void>(
            builder: (_) => const Scaffold(body: Text('Αντικατεστημένη')),
          ),
        );
        await tester.pump();

        // In-flight write completes; editor pops itself without crashing or popping parent.
        writing.complete();
        await settleTransition(tester);

        expect(tester.takeException(), isNull);
        expect(find.byType(PlaceRuleEditorPage), findsNothing);
        expect(find.text('Αντικατεστημένη'), findsOneWidget);
        // The already-started write ran once and no refresh ran on the disposed controller.
        expect((store.writes, store.loads), (1, 1));
      },
    );
  });

  group('layout and accessibility', () {
    testWidgets(
      'keeps editor feedback accessible at narrow width and 3x text scaling',
      (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = 3;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

        readLocation = () async => LocationReadSuccess(makeFix(tester));
        store.rules = [makeRule('1')];
        await mountPage(tester, size: const Size(320, 640));
        await tester.pump();

        await tester.scrollUntilVisible(createButton, 200);
        await Scrollable.ensureVisible(
          tester.element(createButton),
          alignment: 0.5,
        );
        await tester.pump();
        await tester.tap(createButton);
        await settleTransition(tester);
        await fillCreation(tester, name: 'Σπίτι');
        await tester.ensureVisible(editorButton(saveLabel));
        await tester.tap(editorButton(saveLabel));
        await settleTransition(tester);

        expect(tester.takeException(), isNull);
        expect(find.text(savedFeedback), findsOneWidget);

        final paragraph = tester.renderObject<RenderParagraph>(
          find.descendant(
            of: find.text(savedFeedback),
            matching: find.byType(RichText),
          ),
        );
        expect(paragraph.textScaler.scale(10), 30);
        expect(
          paragraph.size.height,
          greaterThanOrEqualTo(
            paragraph.getMaxIntrinsicHeight(paragraph.size.width) - 0.01,
          ),
        );
        expect(
          tester.getSemantics(find.text(savedFeedback)),
          isSemantics(label: savedFeedback, isLiveRegion: true),
        );
        await expectLater(tester, meetsGuideline(textContrastGuideline));
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      },
    );
  });
}

/// Deterministic in-memory storage backing [PlaceRulesController].
final class _Store {
  List<PlaceRule> rules = [];
  final inserted = <PlaceRule>[];
  final updated = <PlaceRule>[];
  final createdControllers = <PlaceRulesController>[];
  int loads = 0;
  int writes = 0;
  bool failsToLoad = false;
  bool failsToWrite = false;

  Completer<void>? pendingLoad;
  Completer<void>? pendingWrite;

  PlaceRulesController createController() {
    final controller = PlaceRulesController(
      loadRules: () async {
        loads++;
        final pending = pendingLoad;
        pendingLoad = null;
        await pending?.future;
        if (failsToLoad) throw StateError('private details');
        return rules;
      },
      insertRule: (rule) async {
        inserted.add(rule);
        await _write();
        rules = [...rules, rule];
      },
      updateRule: (rule) async {
        updated.add(rule);
        await _write();
        if (!rules.any((saved) => saved.id == rule.id)) return false;
        rules = [for (final saved in rules) saved.id == rule.id ? rule : saved];
        return true;
      },
      deleteRule: (id) async {
        await _write();
        if (!rules.any((saved) => saved.id == id)) return false;
        rules = [...rules.where((rule) => rule.id != id)];
        return true;
      },
    );
    createdControllers.add(controller);
    return controller;
  }

  Future<void> _write() async {
    writes++;
    final pending = pendingWrite;
    pendingWrite = null;
    await pending?.future;
    if (failsToWrite) throw StateError('private details');
  }
}
