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

/// Tests [PlaceRuleEditorPage] with the real editor, form, location widget,
/// mapper, and controller over deterministic in-memory callbacks.
///
/// All coordinates and labels are invented.
void main() {
  const createTitle = 'Νέα τοποθεσία';
  const editTitle = 'Επεξεργασία τοποθεσίας';
  const firstRequest = 'Λήψη τρέχουσας τοποθεσίας';
  const select = 'Χρήση αυτής της τοποθεσίας';
  const relocate = 'Αλλαγή γεωγραφικής θέσης';
  const save = 'Αποθήκευση';

  const discardTitle = 'Έξοδος χωρίς αποθήκευση;';
  const discardLeave = 'Έξοδος χωρίς αποθήκευση';
  const uncertainTitle = 'Μη επιβεβαιωμένη αποθήκευση';
  const uncertainLeave = 'Επιστροφή στη λίστα';
  const stay = 'Παραμονή';
  const savingNotice = 'Η αποθήκευση βρίσκεται σε εξέλιξη.';

  const parentMarker = 'Γονική οθόνη';

  final dialog = find.byType(AlertDialog);
  final nameField = find.byType(TextFormField).first;
  final backButton = find.byType(BackButton);

  late GlobalKey<NavigatorState> navigatorKey;
  late _Store store;
  late List<PlaceRuleEditorExit?> routeResults;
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

  PlaceRule makeRule({
    String id = 'saved-rule',
    String label = 'Καφετέρια δοκιμής',
    double radius = 75.5,
  }) => PlaceRule(
    id: id,
    placeLabel: label,
    latitude: 1.234567890123,
    longitude: 2.345678901234,
    radiusMeters: radius,
    categoryId: 'coffee',
    isEnabled: true,
  );

  Future<void> mountLauncher(
    WidgetTester tester, {
    PlaceRule? initialRule,
    Size size = const Size(400, 1400),
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        navigatorKey: navigatorKey,
        theme: OvoloTheme.light,
        home: Scaffold(
          body: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(parentMarker),
                TextButton(
                  onPressed: () async {
                    final result = await navigatorKey.currentState!
                        .push<PlaceRuleEditorExit>(
                          MaterialPageRoute<PlaceRuleEditorExit>(
                            builder: (_) => PlaceRuleEditorPage(
                              rulesController: store.controller,
                              readLocation: () {
                                locationReads++;
                                return readLocation();
                              },
                              initialRule: initialRule,
                              now: tester.binding.clock.now,
                              createId: () => 'id-${++createdIds}',
                            ),
                          ),
                        );
                    routeResults.add(result);
                  },
                  child: const Text('Άνοιγμα επεξεργαστή'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Runs route/dialog transitions without hanging on indeterminate spinners.
  Future<void> settleTransition(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
  }

  Future<void> openPage(
    WidgetTester tester, {
    PlaceRule? initialRule,
    bool loadController = true,
    Size size = const Size(400, 1400),
  }) async {
    if (initialRule != null && store.rules.isEmpty) {
      store.rules = [initialRule];
    }
    if (loadController) {
      await store.controller.load();
    }
    await mountLauncher(tester, initialRule: initialRule, size: size);
    await tester.tap(find.text('Άνοιγμα επεξεργαστή'));
    await settleTransition(tester);
    expect(find.byType(PlaceRuleEditorPage), findsOneWidget);
  }

  Finder button(String label) => find.widgetWithText(TextButton, label);

  Finder dialogChoice(String label) =>
      find.descendant(of: dialog, matching: find.text(label));

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.tap(finder);
    await tester.pump();
    await tester.pump();
  }

  Future<void> acquireAndSelect(WidgetTester tester) async {
    await tap(tester, button(firstRequest));
    await tap(tester, button(select));
  }

  Future<void> fillCreation(WidgetTester tester) async {
    await tester.enterText(nameField, 'Σπίτι δοκιμής');
    await acquireAndSelect(tester);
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
    addTearDown(store.controller.dispose);
    routeResults = [];
    locationReads = 0;
    createdIds = 0;
    readLocation = () => throw StateError('No reading was prepared');
  });

  group('page and ownership', () {
    testWidgets(
      'uses creation and editing titles with one scrollable scaffold',
      (tester) async {
        await openPage(tester);
        expect(find.widgetWithText(AppBar, createTitle), findsOneWidget);
        expect(find.byType(Scaffold), findsOneWidget);
        expect(find.byType(AppBar), findsOneWidget);
        expect(find.byType(SingleChildScrollView), findsOneWidget);

        await tester.tap(backButton);
        await settleTransition(tester);
        expect(find.text(parentMarker), findsOneWidget);

        await openPage(tester, initialRule: makeRule());
        expect(find.widgetWithText(AppBar, editTitle), findsOneWidget);
        expect(find.byType(Scaffold), findsOneWidget);
        expect(find.byType(AppBar), findsOneWidget);
      },
    );

    testWidgets(
      'does not load repository, acquire GPS, or dispose controller',
      (tester) async {
        await openPage(tester, loadController: false);

        expect((store.loads, store.writes, locationReads), (0, 0, 0));

        await tester.tap(backButton);
        await settleTransition(tester);

        expect(find.text(parentMarker), findsOneWidget);
        expect(routeResults, [null]);

        // Shared controller remains alive and usable after page disposal.
        store.rules = [makeRule()];
        await store.controller.load();
        expect(store.controller.rules, hasLength(1));
        expect(
          await store.controller.deleteRule('saved-rule'),
          PlaceRuleMutationResult.applied,
        );
      },
    );
  });

  group('pristine exit', () {
    testWidgets('AppBar back exits immediately without confirmation', (
      tester,
    ) async {
      await openPage(tester);

      await tester.tap(backButton);
      await settleTransition(tester);

      expect(dialog, findsNothing);
      expect(find.byType(PlaceRuleEditorPage), findsNothing);
      expect(find.text(parentMarker), findsOneWidget);
      expect(routeResults, [null]);
      expect(store.writes, 0);
    });

    testWidgets('system back exits immediately without confirmation', (
      tester,
    ) async {
      await openPage(tester, initialRule: makeRule());

      await tester.binding.handlePopRoute();
      await settleTransition(tester);

      expect(dialog, findsNothing);
      expect(find.byType(PlaceRuleEditorPage), findsNothing);
      expect(find.text(parentMarker), findsOneWidget);
      expect(routeResults, [null]);
    });

    testWidgets('restoring edited metadata exits without confirmation', (
      tester,
    ) async {
      final rule = makeRule();
      await openPage(tester, initialRule: rule);

      await tester.enterText(nameField, 'Προσωρινό όνομα');
      await tester.enterText(nameField, rule.placeLabel);
      await tester.tap(backButton);
      await settleTransition(tester);

      expect(dialog, findsNothing);
      expect(find.text(parentMarker), findsOneWidget);
      expect(routeResults, [null]);
    });

    testWidgets('GPS acquisition without selection stays pristine', (
      tester,
    ) async {
      readLocation = () async => LocationReadSuccess(makeFix(tester));
      await openPage(tester);

      await tap(tester, button(firstRequest));
      expect(locationReads, 1);

      await tester.tap(backButton);
      await settleTransition(tester);

      expect(dialog, findsNothing);
      expect(find.text(parentMarker), findsOneWidget);
      expect(routeResults, [null]);
    });
  });

  group('dirty exit', () {
    testWidgets('metadata edit confirms discard, cancels, and dismisses', (
      tester,
    ) async {
      await openPage(tester);
      await tester.enterText(nameField, 'Σπίτι δοκιμής');

      // Cancel button keeps page and values.
      await tester.tap(backButton);
      await settleTransition(tester);
      expect(dialog, findsOneWidget);
      expect(find.text(discardTitle), findsOneWidget);
      await tester.tap(dialogChoice(stay));
      await settleTransition(tester);
      expect(dialog, findsNothing);
      expect(find.byType(PlaceRuleEditorPage), findsOneWidget);
      expect(find.text('Σπίτι δοκιμής'), findsOneWidget);

      // System back dismissal keeps page and values.
      await tester.binding.handlePopRoute();
      await settleTransition(tester);
      expect(dialog, findsOneWidget);
      await tester.binding.handlePopRoute();
      await settleTransition(tester);
      expect(dialog, findsNothing);
      expect(find.text('Σπίτι δοκιμής'), findsOneWidget);

      // Outside tap dismissal keeps page and values.
      await tester.tap(backButton);
      await settleTransition(tester);
      expect(dialog, findsOneWidget);
      await tester.tapAt(const Offset(5, 5));
      await settleTransition(tester);
      expect(dialog, findsNothing);
      expect(find.text('Σπίτι δοκιμής'), findsOneWidget);

      // Confirm discard exits with null without writing.
      await tester.tap(backButton);
      await settleTransition(tester);
      await tester.tap(dialogChoice(discardLeave));
      await settleTransition(tester);

      expect(find.byType(PlaceRuleEditorPage), findsNothing);
      expect(find.text(parentMarker), findsOneWidget);
      expect(routeResults, [null]);
      expect(store.writes, 0);
    });

    testWidgets('explicit creation location selection requires confirmation', (
      tester,
    ) async {
      readLocation = () async => LocationReadSuccess(makeFix(tester));
      await openPage(tester);
      await acquireAndSelect(tester);

      await tester.tap(backButton);
      await settleTransition(tester);
      expect(find.text(discardTitle), findsOneWidget);

      await tester.tap(dialogChoice(discardLeave));
      await settleTransition(tester);
      expect(find.text(parentMarker), findsOneWidget);
      expect(routeResults, [null]);
      expect(store.writes, 0);
    });

    testWidgets('relocation intent in editing requires confirmation', (
      tester,
    ) async {
      await openPage(tester, initialRule: makeRule());
      await tap(tester, find.text(relocate));

      await tester.binding.handlePopRoute();
      await settleTransition(tester);
      expect(find.text(discardTitle), findsOneWidget);

      await tester.tap(dialogChoice(stay));
      await settleTransition(tester);
      expect(find.byType(PlaceRuleEditorPage), findsOneWidget);
    });

    testWidgets(
      'repeated back requests do not duplicate dialogs or pop parent',
      (tester) async {
        await openPage(tester);
        await tester.enterText(nameField, 'Σπίτι δοκιμής');

        // Rapid AppBar back taps before the dialog settles.
        await tester.tap(backButton);
        await tester.tap(backButton, warnIfMissed: false);
        await settleTransition(tester);
        expect(dialog, findsOneWidget);

        await tester.tap(dialogChoice(discardLeave));
        await settleTransition(tester);

        expect(find.text(parentMarker), findsOneWidget);
        expect(routeResults, [null]);
      },
    );
  });

  group('saving', () {
    testWidgets('blocks back during write and refresh, then returns saved', (
      tester,
    ) async {
      readLocation = () async => LocationReadSuccess(makeFix(tester));
      await openPage(tester);
      await fillCreation(tester);

      final writing = store.pendingWrite = Completer();
      final refreshing = store.pendingLoad = Completer();

      await tester.tap(button(save));
      await tester.pump();

      // Blocked during write (AppBar and system back).
      await tester.tap(backButton);
      await tester.pump();
      expect(dialog, findsNothing);
      expect(find.text(savingNotice), findsOneWidget);
      expect(find.byType(PlaceRuleEditorPage), findsOneWidget);

      await tester.binding.handlePopRoute();
      await tester.pump();
      expect(dialog, findsNothing);
      expect(find.byType(PlaceRuleEditorPage), findsOneWidget);

      // Blocked during post-write refresh.
      writing.complete();
      await tester.pump();
      await tester.tap(backButton);
      await tester.pump();
      expect(dialog, findsNothing);
      expect(find.text(savingNotice), findsOneWidget);
      expect(find.byType(PlaceRuleEditorPage), findsOneWidget);

      // Completing refresh automatically pops with saved exactly once.
      refreshing.complete();
      await settleTransition(tester);

      expect(find.byType(PlaceRuleEditorPage), findsNothing);
      expect(find.text(parentMarker), findsOneWidget);
      expect(routeResults, [PlaceRuleEditorExit.saved]);
      expect((store.writes, store.loads), (1, 2));
    });

    testWidgets(
      'returns savedNotRefreshed once without extra reload or generic failure',
      (tester) async {
        readLocation = () async => LocationReadSuccess(makeFix(tester));
        await openPage(tester);
        await fillCreation(tester);
        store.failsToLoad = true;

        await tester.tap(button(save));
        await settleTransition(tester);

        expect(find.byType(PlaceRuleEditorPage), findsNothing);
        expect(find.text(parentMarker), findsOneWidget);
        expect(routeResults, [PlaceRuleEditorExit.savedNotRefreshed]);
        expect((store.writes, store.loads), (1, 2));
      },
    );
  });

  group('uncertain outcome', () {
    testWidgets(
      'uses uncertainty-specific confirmation and returns uncertainWrite',
      (tester) async {
        readLocation = () async => LocationReadSuccess(makeFix(tester));
        await openPage(tester);
        await fillCreation(tester);
        store.failsToWrite = true;

        await tap(tester, button(save));

        // Does not close automatically on writeFailed.
        expect(find.byType(PlaceRuleEditorPage), findsOneWidget);
        expect(routeResults, isEmpty);

        // Back shows uncertainty-specific dialog, not generic discard wording.
        await tester.tap(backButton);
        await settleTransition(tester);
        expect(find.text(uncertainTitle), findsOneWidget);
        expect(find.text(discardTitle), findsNothing);
        expect(
          find.textContaining('μπορεί να έχει αποθηκευτεί'),
          findsOneWidget,
        );
        expect(find.textContaining('θα χαθούν'), findsNothing);

        // Staying keeps the read-only terminal form available for inspection.
        await tester.tap(dialogChoice(stay));
        await settleTransition(tester);
        expect(find.byType(PlaceRuleEditorPage), findsOneWidget);
        expect(find.text('Σπίτι δοκιμής'), findsOneWidget);
        expect(tester.widget<TextFormField>(nameField).enabled, isFalse);

        // Confirming returns uncertainWrite with no automatic retry or reload.
        await tester.binding.handlePopRoute();
        await settleTransition(tester);
        await tester.tap(dialogChoice(uncertainLeave));
        await settleTransition(tester);

        expect(find.byType(PlaceRuleEditorPage), findsNothing);
        expect(find.text(parentMarker), findsOneWidget);
        expect(routeResults, [PlaceRuleEditorExit.uncertainWrite]);
        expect((store.writes, store.loads), (1, 1));
      },
    );
  });

  group('terminal rejection', () {
    testWidgets(
      'dirty rejected session stays read-only and confirms abandoning edits',
      (tester) async {
        readLocation = () async => LocationReadSuccess(makeFix(tester));
        store.rules = [makeRule(id: 'id-1')];
        await openPage(tester);
        await fillCreation(tester);
        await tap(tester, button(save));

        expect(find.byType(PlaceRuleEditorPage), findsOneWidget);
        expect(find.textContaining('συγκρούεται'), findsOneWidget);
        expect(tester.widget<TextButton>(button(save)).enabled, isFalse);
        expect(
          tester.getSemantics(button(save)),
          isSemantics(
            label: save,
            isButton: true,
            isEnabled: false,
            hasTapAction: false,
          ),
        );
        expect(tester.widget<TextFormField>(nameField).enabled, isFalse);

        await tester.tap(backButton);
        await settleTransition(tester);
        expect(find.text(discardTitle), findsOneWidget);

        await tester.tap(dialogChoice(discardLeave));
        await settleTransition(tester);
        expect(find.text(parentMarker), findsOneWidget);
        expect(routeResults, [null]);
      },
    );
  });

  group('lifecycle and routing', () {
    testWidgets('late save after external route removal does not pop parent', (
      tester,
    ) async {
      await openPage(tester, initialRule: makeRule());
      final writing = store.pendingWrite = Completer();
      await tester.tap(button(save));
      await tester.pump();

      final editorRoute = ModalRoute.of(
        tester.element(find.byType(PlaceRuleEditorPage)),
      )!;
      navigatorKey.currentState!.removeRoute(editorRoute);
      await tester.pump();
      expect(find.text(parentMarker), findsOneWidget);

      writing.complete();
      await settleTransition(tester);

      expect(tester.takeException(), isNull);
      expect(find.text(parentMarker), findsOneWidget);
      expect(routeResults, [null]);
    });

    testWidgets(
      'covering route is not popped on save and back later returns saved',
      (tester) async {
        await openPage(tester, initialRule: makeRule());
        final writing = store.pendingWrite = Completer();
        await tester.tap(button(save));
        await tester.pump();

        // Push an unrelated covering route while the write is pending.
        unawaited(
          navigatorKey.currentState!.push(
            MaterialPageRoute<void>(
              builder: (_) =>
                  const Scaffold(body: Text('Επικαλυπτόμενη σελίδα')),
            ),
          ),
        );
        await settleTransition(tester);
        expect(find.text('Επικαλυπτόμενη σελίδα'), findsOneWidget);

        // Save completes while covered; the covering route stays open.
        writing.complete();
        await settleTransition(tester);
        expect(find.text('Επικαλυπτόμενη σελίδα'), findsOneWidget);
        expect(routeResults, isEmpty);

        // Pop the covering route, revealing the finished editor page.
        navigatorKey.currentState!.pop();
        await settleTransition(tester);
        expect(find.byType(PlaceRuleEditorPage), findsOneWidget);
        expect(find.text('Η τοποθεσία αποθηκεύτηκε.'), findsOneWidget);

        // Subsequent back returns saved without repeating write or reload.
        await tester.tap(backButton);
        await settleTransition(tester);
        expect(find.text(parentMarker), findsOneWidget);
        expect(routeResults, [PlaceRuleEditorExit.saved]);
        expect((store.writes, store.loads), (1, 2));
      },
    );

    testWidgets('late dialog confirmation does not pop a replacement route', (
      tester,
    ) async {
      await openPage(tester);
      await tester.enterText(nameField, 'Σπίτι δοκιμής');
      await tester.tap(backButton);
      await settleTransition(tester);
      expect(dialog, findsOneWidget);

      navigatorKey.currentState!.replaceRouteBelow(
        anchorRoute: ModalRoute.of(tester.element(dialog))!,
        newRoute: MaterialPageRoute<void>(
          builder: (_) => const Scaffold(body: Text('Νέα σελίδα')),
        ),
      );
      await tester.pump();

      await tester.tap(dialogChoice(discardLeave));
      await settleTransition(tester);

      expect(tester.takeException(), isNull);
      expect(find.text('Νέα σελίδα'), findsOneWidget);
    });

    testWidgets('a new editor route starts a fresh pristine session', (
      tester,
    ) async {
      await openPage(tester);
      await tester.enterText(nameField, 'Παλιό κείμενο');
      await tester.tap(backButton);
      await settleTransition(tester);
      await tester.tap(dialogChoice(discardLeave));
      await settleTransition(tester);

      // Open a second editor route from the same parent launcher.
      await tester.tap(find.text('Άνοιγμα επεξεργαστή'));
      await settleTransition(tester);
      expect(find.text('Παλιό κείμενο'), findsNothing);

      // Exits immediately as pristine without confirmation.
      await tester.tap(backButton);
      await settleTransition(tester);
      expect(dialog, findsNothing);
      expect(find.text(parentMarker), findsOneWidget);
      expect(routeResults, [null, null]);
    });

    testWidgets(
      'repeated and stale discard dialog callbacks do not pop underlying or covering routes',
      (tester) async {
        await openPage(tester);
        await tester.enterText(nameField, 'Σπίτι δοκιμής');
        await tester.tap(backButton);
        await settleTransition(tester);
        expect(dialog, findsOneWidget);

        final stayCallback = tester
            .widget<TextButton>(
              find.ancestor(
                of: dialogChoice(stay),
                matching: find.byType(TextButton),
              ),
            )
            .onPressed!;
        final leaveCallback = tester
            .widget<TextButton>(
              find.ancestor(
                of: dialogChoice(discardLeave),
                matching: find.byType(TextButton),
              ),
            )
            .onPressed!;

        // Rapid double-tap on cancel must not pop the editor page beneath it.
        stayCallback();
        stayCallback();
        await settleTransition(tester);
        expect(dialog, findsNothing);
        expect(find.byType(PlaceRuleEditorPage), findsOneWidget);

        // Stale confirm/cancel callbacks after dismissal have no effect.
        leaveCallback();
        stayCallback();
        await settleTransition(tester);
        expect(tester.takeException(), isNull);
        expect(find.byType(PlaceRuleEditorPage), findsOneWidget);
        expect(routeResults, isEmpty);

        // Open dialog again and cover it with an unrelated route.
        await tester.tap(backButton);
        await settleTransition(tester);
        final coveredLeaveCallback = tester
            .widget<TextButton>(
              find.ancestor(
                of: dialogChoice(discardLeave),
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
        await settleTransition(tester);
        expect(find.text('Άλλη σελίδα'), findsOneWidget);

        // Stale dialog callback must not pop the covering unrelated route.
        coveredLeaveCallback();
        await settleTransition(tester);
        expect(find.text('Άλλη σελίδα'), findsOneWidget);

        // Close covering route, then double-call confirm on the active dialog.
        navigatorKey.currentState!.pop();
        await settleTransition(tester);
        coveredLeaveCallback();
        coveredLeaveCallback();
        await settleTransition(tester);
        expect(find.byType(PlaceRuleEditorPage), findsNothing);
        expect(find.text(parentMarker), findsOneWidget);
        expect(routeResults, [null]);
        expect(store.writes, 0);
      },
    );

    testWidgets(
      'repeated uncertain-write dialog confirm returns uncertainWrite once without popping parent',
      (tester) async {
        readLocation = () async => LocationReadSuccess(makeFix(tester));
        await openPage(tester);
        await fillCreation(tester);
        store.failsToWrite = true;
        await tap(tester, button(save));

        await tester.tap(backButton);
        await settleTransition(tester);
        expect(find.text(uncertainTitle), findsOneWidget);

        final leaveCallback = tester
            .widget<TextButton>(
              find.ancestor(
                of: dialogChoice(uncertainLeave),
                matching: find.byType(TextButton),
              ),
            )
            .onPressed!;
        leaveCallback();
        leaveCallback();
        await settleTransition(tester);

        expect(find.byType(PlaceRuleEditorPage), findsNothing);
        expect(find.text(parentMarker), findsOneWidget);
        expect(routeResults, [PlaceRuleEditorExit.uncertainWrite]);
        expect((store.writes, store.loads), (1, 1));
      },
    );

    testWidgets(
      'removing editor route directly while discard dialog is open leaves parent intact',
      (tester) async {
        await openPage(tester);
        await tester.enterText(nameField, 'Σπίτι δοκιμής');
        await tester.tap(backButton);
        await settleTransition(tester);
        expect(dialog, findsOneWidget);

        final editorRoute = ModalRoute.of(
          tester.element(find.byType(PlaceRuleEditorPage)),
        )!;
        navigatorKey.currentState!.removeRoute(editorRoute);
        await tester.pump();

        await tester.tap(dialogChoice(discardLeave));
        await settleTransition(tester);

        expect(tester.takeException(), isNull);
        expect(find.text(parentMarker), findsOneWidget);
        expect(routeResults, [null]);
        expect(store.writes, 0);
      },
    );
  });

  group('accessibility and layout', () {
    testWidgets(
      'fits narrow width at 3x text scaling with accessible dialog and back',
      (tester) async {
        tester.platformDispatcher.textScaleFactorTestValue = 3;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

        await openPage(
          tester,
          initialRule: makeRule(),
          size: const Size(320, 640),
        );

        // Short viewport remains scrollable down to the save button.
        await tester.ensureVisible(button(save));
        expect(button(save).hitTestable(), findsOneWidget);
        expect(backButton.hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.ensureVisible(nameField);
        await tester.enterText(nameField, 'Μεγάλη αλλαγή ονόματος');
        await tester.tap(backButton);
        await settleTransition(tester);

        expect(dialog, findsOneWidget);
        expect(tester.takeException(), isNull);

        // Verify 3x text scaling is not artificially clamped and nothing clips.
        final dialogTexts = find.descendant(
          of: dialog,
          matching: find.byType(RichText),
        );
        expect(dialogTexts, findsAtLeast(4));
        for (final paragraph in tester.renderObjectList<RenderParagraph>(
          dialogTexts,
        )) {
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

        // Non-destructive action is preferred for initial focus.
        final stayButton = tester.widget<TextButton>(
          find.ancestor(
            of: dialogChoice(stay),
            matching: find.byType(TextButton),
          ),
        );
        expect(stayButton.autofocus, isTrue);

        await expectLater(tester, meetsGuideline(textContrastGuideline));
        await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
        await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));

        await tester.tap(dialogChoice(stay));
        await settleTransition(tester);
      },
    );
  });
}

/// In-memory storage behind a real [PlaceRulesController].
final class _Store {
  List<PlaceRule> rules = [];
  int writes = 0;
  int loads = 0;
  bool failsToWrite = false;
  bool failsToLoad = false;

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
