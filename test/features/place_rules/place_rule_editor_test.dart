import 'dart:async';
import 'dart:io';

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ovolo/core/app/app_dependencies.dart';
import 'package:ovolo/core/models/place_rule.dart';
import 'package:ovolo/core/theme/ovolo_theme.dart';
import 'package:ovolo/features/location/services/location_service.dart';
import 'package:ovolo/features/place_rules/place_rule_editor.dart';
import 'package:ovolo/features/place_rules/place_rules_controller.dart';
import 'package:ovolo/features/place_rules/widgets/place_rule_form.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Uses the real controllers, mapper, form and location widget.
///
/// Location readings are simulated. All coordinates and labels are invented.
void main() {
  const firstRequest = 'Λήψη τρέχουσας τοποθεσίας';
  const newRequest = 'Νέα μέτρηση GPS';
  const select = 'Χρήση αυτής της τοποθεσίας';
  const clear = 'Αφαίρεση επιλογής';
  const keep = 'Διατήρηση υπάρχουσας θέσης';
  const relocate = 'Αλλαγή γεωγραφικής θέσης';
  const save = 'Αποθήκευση';

  final selected = find.text('Έχεις επιλέξει αυτή την τοποθεσία.');
  final stale = find.text('Η μέτρηση είναι παλιά. Ζήτησε νέα τοποθεσία.');
  final saved = find.text('Η τοποθεσία αποθηκεύτηκε.');
  final notSaved = find.textContaining('Δεν αποθηκεύτηκε καμία αλλαγή');
  final missingRule = find.textContaining('Η τοποθεσία δεν υπάρχει πλέον.');
  final selectionChanged = find.textContaining('άλλαξε μετά την επιλογή σου');
  final locationUnavailable = find.text(
    'Δεν υπάρχει κατάλληλη τοποθεσία. Ζήτησε νέα τοποθεσία.',
  );
  final uncertainWrite = find.textContaining(
    'Δεν ήταν δυνατό να επιβεβαιωθεί αν η αλλαγή αποθηκεύτηκε.',
  );

  final nameField = find.byType(TextFormField).first;
  final radiusField = find.byType(TextFormField).last;

  late _Store store;
  late List<PlaceRuleMutationResult> results;
  late List<PlaceRuleEditorSessionState> sessionStates;
  late int createdIds;
  late int locationReads;
  late int clockReads;

  /// Added to the test clock to pass time without running any timer.
  late Duration clockOffset;

  /// Replaced by tests that need another reading.
  late Future<LocationReadResult> Function() readLocation;

  DateTime now(WidgetTester tester) =>
      tester.binding.clock.now().add(clockOffset);

  LocationFix makeFix(
    WidgetTester tester, {
    double accuracy = 25,
    LocationPrecision precision = LocationPrecision.precise,
    bool isMocked = false,
  }) => LocationFix(
    latitude: 12.345678901234,
    longitude: -45.678901234567,
    accuracyMeters: accuracy,
    timestamp: now(tester),
    precision: precision,
    isMocked: isMocked,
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

  Future<void> mount(
    WidgetTester tester, {
    Key? key,
    PlaceRule? rule,
    PlaceRulesController? controller,
    ValueChanged<PlaceRuleMutationResult>? onSaved,
    ValueChanged<PlaceRuleEditorSessionState>? onSessionStateChanged,
    String Function()? createId,
    bool useDefaultId = false,
    Size size = const Size(400, 2000),
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: OvoloTheme.light,
        home: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: PlaceRuleEditor(
              key: key,
              rulesController: controller ?? store.controller,
              readLocation: () {
                locationReads++;
                return readLocation();
              },
              onSaved: onSaved ?? results.add,
              onSessionStateChanged: onSessionStateChanged ?? sessionStates.add,
              initialRule: rule,
              now: () {
                clockReads++;
                return now(tester);
              },
              createId: useDefaultId
                  ? null
                  : createId ?? () => 'id-${++createdIds}',
            ),
          ),
        ),
      ),
    );
  }

  Finder button(String label) => find.widgetWithText(TextButton, label);

  bool isEnabled(WidgetTester tester, String label) =>
      tester.widget<TextButton>(button(label)).enabled;

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.tap(finder);
    // Lets the injected operations complete, then shows their result.
    await tester.pump();
    await tester.pump();
  }

  Future<void> acquire(WidgetTester tester) => tap(
    tester,
    button(firstRequest).evaluate().isEmpty
        ? button(newRequest)
        : button(firstRequest),
  );

  Future<void> acquireAndSelect(WidgetTester tester) async {
    await acquire(tester);
    await tap(tester, button(select));
    expect(selected, findsOneWidget);
  }

  /// Leaves a new rule that only needs to be saved.
  Future<void> fillCreation(WidgetTester tester) async {
    await tester.enterText(nameField, 'Σπίτι δοκιμής');
    await acquireAndSelect(tester);
  }

  /// Opens a loaded list and an editor for [rule], or for a new rule.
  Future<void> openEditor(WidgetTester tester, {PlaceRule? rule}) async {
    if (rule != null) store.rules = [rule];
    await store.controller.load();
    await mount(tester, rule: rule);
  }

  void expectNoWrite() {
    expect(store.inserted, isEmpty);
    expect(store.updated, isEmpty);
    expect(results, isEmpty);
  }

  /// Expects that nothing can be saved from this session any more.
  Future<void> expectFinished(WidgetTester tester) async {
    final writes = store.inserted.length + store.updated.length;
    final reported = results.length;
    expect(isEnabled(tester, save), isFalse);
    await tap(tester, button(save));
    // Also bypass the disabled button.
    tester.widget<PlaceRuleForm>(find.byType(PlaceRuleForm)).onSubmit!(
      const PlaceRuleFormInput(
        placeLabel: 'Άλλο',
        radiusMeters: 100,
        categoryId: null,
        isEnabled: true,
        selectedFix: null,
      ),
    );
    await tester.pump();
    expect(store.inserted.length + store.updated.length, writes);
    expect(results, hasLength(reported));
  }

  setUpAll(() async {
    // Real glyph widths are needed to check clipping.
    final inter = FontLoader('Inter')
      ..addFont(rootBundle.load('assets/fonts/Inter-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Inter-SemiBold.ttf'));
    await inter.load();
  });

  setUp(() {
    store = _Store();
    addTearDown(store.controller.dispose);
    results = [];
    sessionStates = [];
    createdIds = 0;
    locationReads = 0;
    clockReads = 0;
    clockOffset = Duration.zero;
    readLocation = () => throw StateError('No reading was prepared');
  });

  group('creation', () {
    testWidgets('writes once, only after an explicit selection and save', (
      tester,
    ) async {
      final fix = makeFix(tester);
      readLocation = () async => LocationReadSuccess(fix);
      await openEditor(tester);
      expect((locationReads, store.loads, createdIds), (0, 1, 0));

      await tester.enterText(nameField, ' Σπίτι δοκιμής ');
      await tester.enterText(radiusField, '80,25');
      await tap(tester, find.text('Φαγητό'));
      await tap(tester, find.byType(Switch));

      await acquire(tester);
      expect(locationReads, 1);
      expect(selected, findsNothing);
      expect(isEnabled(tester, save), isFalse);
      expectNoWrite();

      await tap(tester, button(select));
      expect(selected, findsOneWidget);
      final form = tester.widget<PlaceRuleForm>(find.byType(PlaceRuleForm));
      expect(form.usableSelectedFix, same(fix));
      expect(createdIds, 0);
      expectNoWrite();

      await tap(tester, button(save));
      final rule = store.inserted.single;
      expect(rule.id, 'id-1');
      expect(rule.placeLabel, 'Σπίτι δοκιμής');
      expect(rule.latitude, fix.latitude);
      expect(rule.longitude, fix.longitude);
      expect(rule.radiusMeters, 80.25);
      expect(rule.categoryId, 'food');
      expect(rule.isEnabled, isFalse);

      expect(store.loads, 2);
      expect(store.controller.rules, [rule]);
      expect(results, [PlaceRuleMutationResult.applied]);
      expect(saved, findsOneWidget);
      expect(find.textContaining('id-1'), findsNothing);
      await expectFinished(tester);
    });

    testWidgets('cannot save before the list has been loaded', (tester) async {
      readLocation = () async => LocationReadSuccess(makeFix(tester));
      await mount(tester);
      expect(store.loads, 0);
      await fillCreation(tester);
      expect(isEnabled(tester, save), isFalse);

      await store.controller.load();
      await tester.pump();
      await tap(tester, button(save));
      expect(results, [PlaceRuleMutationResult.applied]);
    });
  });

  group('editing', () {
    testWidgets('keeps the ID and coordinates without a measurement', (
      tester,
    ) async {
      // Smaller than any accepted ratio, which must not apply here.
      final rule = makeRule(radius: 0.5);
      await openEditor(tester, rule: rule);
      await tester.enterText(nameField, 'Νέο όνομα');
      await tap(tester, find.text('Χωρίς συσχέτιση κατηγορίας'));
      await tap(tester, button(save));

      final updated = store.updated.single;
      expect(updated.id, rule.id);
      expect(updated.placeLabel, 'Νέο όνομα');
      expect(updated.latitude, rule.latitude);
      expect(updated.longitude, rule.longitude);
      expect(updated.radiusMeters, 0.5);
      expect(updated.categoryId, isNull);
      expect(updated.isEnabled, isTrue);
      expect(store.inserted, isEmpty);
      expect((locationReads, createdIds), (0, 0));
      expect(results, [PlaceRuleMutationResult.applied]);
      await expectFinished(tester);
    });

    testWidgets('relocates to the selected fix with the submitted radius', (
      tester,
    ) async {
      final fix = makeFix(tester);
      readLocation = () async => LocationReadSuccess(fix);
      final rule = makeRule();
      await openEditor(tester, rule: rule);
      await tap(tester, find.text(relocate));
      expect(locationReads, 0);
      await acquire(tester);
      expect(isEnabled(tester, save), isFalse);
      await tap(tester, button(select));

      // The saved radius of 75.5 would pass, but 40 is below 2 x 25.
      await tester.enterText(radiusField, '40');
      await tap(tester, button(save));
      expect(find.textContaining('Η ακτίνα είναι μικρή'), findsOneWidget);
      expectNoWrite();

      await tester.enterText(radiusField, '50');
      await tap(tester, button(save));
      final updated = store.updated.single;
      expect(updated.id, rule.id);
      expect(updated.latitude, fix.latitude);
      expect(updated.longitude, fix.longitude);
      expect(updated.radiusMeters, 50);
      expect(updated.placeLabel, rule.placeLabel);
      expect(store.rules, hasLength(1));
      expect((store.inserted.length, createdIds), (0, 0));
    });

    testWidgets('returning to the saved location discards the new one', (
      tester,
    ) async {
      readLocation = () async => LocationReadSuccess(makeFix(tester));
      final rule = makeRule();
      await openEditor(tester, rule: rule);
      await tester.enterText(nameField, 'Νέο όνομα');
      await tap(tester, find.text(relocate));
      await acquireAndSelect(tester);

      await tap(tester, find.text(keep));
      await tap(tester, find.text(relocate));
      expect(selected, findsNothing);
      expect(button(firstRequest), findsOneWidget);
      expect(isEnabled(tester, save), isFalse);

      await tap(tester, find.text(keep));
      await tap(tester, button(save));
      final updated = store.updated.single;
      expect(updated.placeLabel, 'Νέο όνομα');
      expect(updated.latitude, rule.latitude);
      expect(updated.longitude, rule.longitude);
      expect(locationReads, 1);
    });

    for (final isDeleted in [false, true]) {
      testWidgets(
        'does not overwrite a ${isDeleted ? 'deleted' : 'changed'} rule',
        (tester) async {
          final rule = makeRule();
          await openEditor(tester, rule: rule);
          await tester.enterText(nameField, 'Νέο όνομα');

          store.rules = [if (!isDeleted) rule.copyWith(isEnabled: false)];
          await store.controller.load();
          await tester.pump();
          await tap(tester, button(save));

          expect(
            isDeleted ? missingRule : find.textContaining('άλλαξε αφότου'),
            findsOneWidget,
          );
          expect(find.text('Νέο όνομα'), findsOneWidget);
          expectNoWrite();
          await expectFinished(tester);
        },
      );
    }
  });

  group('freshness and validation', () {
    testWidgets('shows the expiry of a fix and accepts a new one', (
      tester,
    ) async {
      readLocation = () async => LocationReadSuccess(makeFix(tester));
      await openEditor(tester);
      await fillCreation(tester);

      await tester.pump(const Duration(seconds: 59));
      expect(stale, findsNothing);
      expect(isEnabled(tester, save), isTrue);
      await tester.pump(const Duration(seconds: 2));
      expect(stale, findsOneWidget);
      expect(selected, findsNothing);
      expect(isEnabled(tester, save), isFalse);
      expect((locationReads, store.loads), (1, 1));

      // The expired fix needs no further checks.
      final reads = clockReads;
      await tester.pump(const Duration(minutes: 1));
      expect(clockReads, reads);

      // A new measurement does not replace the selection by itself.
      await acquire(tester);
      expect(find.textContaining('δεν ισχύει για τη νέα'), findsOneWidget);
      expect(isEnabled(tester, save), isFalse);
      await tap(tester, button(select));
      await tap(tester, button(save));
      expect(store.inserted.single.placeLabel, 'Σπίτι δοκιμής');
      expect(locationReads, 2);
    });

    testWidgets('pauses while hidden and checks again after resuming', (
      tester,
    ) async {
      void change(List<AppLifecycleState> states) =>
          states.forEach(tester.binding.handleAppLifecycleStateChanged);
      readLocation = () async => LocationReadSuccess(makeFix(tester));
      await openEditor(tester);
      await fillCreation(tester);

      change([
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
      ]);
      final reads = clockReads;
      await tester.pump(const Duration(seconds: 61));
      expect(clockReads, reads);

      change([
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]);
      await tester.pump();
      expect(stale, findsOneWidget);
      expect(isEnabled(tester, save), isFalse);
      expect(locationReads, 1);
    });

    testWidgets('rechecks a fix that expired before the display changed', (
      tester,
    ) async {
      readLocation = () async => LocationReadSuccess(makeFix(tester));
      await openEditor(tester);
      await tester.enterText(nameField, 'Σπίτι δοκιμής');
      await acquire(tester);

      expect(isEnabled(tester, select), isTrue);
      clockOffset += const Duration(seconds: 61);
      await tap(tester, button(select));
      expect(selected, findsNothing);
      expect(button(clear), findsNothing);
      expect(stale, findsOneWidget);

      await acquireAndSelect(tester);
      expect(isEnabled(tester, save), isTrue);
      clockOffset += const Duration(seconds: 61);
      await tap(tester, button(save));
      expect(locationUnavailable, findsOneWidget);
      expect(find.text('Σπίτι δοκιμής'), findsOneWidget);
      expectNoWrite();

      await acquireAndSelect(tester);
      expect(locationUnavailable, findsNothing);
      await tap(tester, button(save));
      // The corrected attempt belongs to the same session.
      expect(store.inserted.single.id, 'id-1');
      expect(createdIds, 1);
    });

    testWidgets('rejects a selection cleared since the form was built', (
      tester,
    ) async {
      readLocation = () async => LocationReadSuccess(makeFix(tester));
      await openEditor(tester);
      await fillCreation(tester);

      // Both taps happen before the next frame.
      await tester.tap(button(clear));
      await tester.tap(button(save));
      await tester.pump();

      expect(selectionChanged, findsOneWidget);
      expect(createdIds, 0);
      expectNoWrite();
    });

    testWidgets('rejects a location mode changed since the form was built', (
      tester,
    ) async {
      readLocation = () async => LocationReadSuccess(makeFix(tester));
      await openEditor(tester, rule: makeRule());

      await tester.tap(find.text(relocate));
      await tester.tap(button(save));
      await tester.pump();
      expect(selectionChanged, findsOneWidget);

      await acquireAndSelect(tester);
      expect(selectionChanged, findsNothing);
      await tester.tap(find.text(keep));
      await tester.tap(button(save));
      await tester.pump();
      expect(selectionChanged, findsOneWidget);
      expectNoWrite();
    });

    testWidgets('rejects details that the model does not accept', (
      tester,
    ) async {
      await openEditor(tester, rule: makeRule());

      // The form prevents this, but the editor must not rely on it.
      tester.widget<PlaceRuleForm>(find.byType(PlaceRuleForm)).onSubmit!(
        const PlaceRuleFormInput(
          placeLabel: 'Σπίτι δοκιμής',
          radiusMeters: -1,
          categoryId: null,
          isEnabled: true,
          selectedFix: null,
        ),
      );
      await tester.pump();

      expect(find.textContaining('δεν είναι έγκυρα'), findsOneWidget);
      expect(isEnabled(tester, save), isTrue);
      expectNoWrite();
    });

    testWidgets('cannot select unsuitable or failed measurements', (
      tester,
    ) async {
      await openEditor(tester);
      await tester.enterText(nameField, 'Σπίτι δοκιμής');

      for (final result in [
        LocationReadSuccess(
          makeFix(tester, precision: LocationPrecision.approximate),
        ),
        LocationReadSuccess(makeFix(tester, accuracy: 50.1)),
        const LocationReadFailure(LocationFailureReason.permissionDenied),
      ]) {
        readLocation = () async => result;
        await acquire(tester);
        expect(isEnabled(tester, select), isFalse);
        expect(isEnabled(tester, save), isFalse);
      }
      expect(
        find.text('Δεν δόθηκε άδεια πρόσβασης στην τοποθεσία.'),
        findsOneWidget,
      );
      expectNoWrite();
    });

    testWidgets('keeps the warning of a mocked fix, which can be saved', (
      tester,
    ) async {
      final warning = find.text(
        'Η τοποθεσία έχει επισημανθεί ως προσομοιωμένη.',
      );
      readLocation = () async =>
          LocationReadSuccess(makeFix(tester, isMocked: true));
      await openEditor(tester);
      await fillCreation(tester);
      expect(warning, findsOneWidget);

      await tap(tester, button(save));
      expect(warning, findsOneWidget);
      expect(results, [PlaceRuleMutationResult.applied]);
    });
  });

  group('new IDs', () {
    testWidgets('are different random UUIDs by default', (tester) async {
      readLocation = () async => LocationReadSuccess(makeFix(tester));
      await store.controller.load();
      for (var i = 0; i < 2; i++) {
        await mount(tester, key: ValueKey(i), useDefaultId: true);
        await fillCreation(tester);
        await tap(tester, button(save));
      }

      final ids = store.inserted.map((rule) => rule.id);
      expect(ids.toSet(), hasLength(2));
      expect(
        ids,
        everyElement(
          matches(
            r'^[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-'
            r'[0-9a-f]{12}$',
          ),
        ),
      );
    });

    testWidgets('that cannot be created stop the save safely', (tester) async {
      readLocation = () async => LocationReadSuccess(makeFix(tester));
      final outcomes = <String Function()>[
        () => throw UnsupportedError('private details'),
        () => ' ',
        () => 'id-valid',
      ].iterator;
      await store.controller.load();
      await mount(tester, createId: () => (outcomes..moveNext()).current());
      await fillCreation(tester);

      for (var i = 0; i < 2; i++) {
        await tap(tester, button(save));
        expect(notSaved, findsOneWidget);
        expect(find.textContaining('private'), findsNothing);
        expectNoWrite();
      }
      await tap(tester, button(save));
      expect(store.inserted.single.id, 'id-valid');
    });
  });

  group('outcomes', () {
    testWidgets('repeated saves write once and lock every control', (
      tester,
    ) async {
      readLocation = () async => LocationReadSuccess(makeFix(tester));
      final rule = makeRule();
      await openEditor(tester, rule: rule);
      await tap(tester, find.text(relocate));
      await acquireAndSelect(tester);
      final writing = store.pendingWrite = Completer();
      final refreshing = store.pendingLoad = Completer();

      // Both taps happen before the next frame.
      await tester.tap(button(save));
      await tester.tap(button(save));

      for (final operation in [writing, refreshing]) {
        await tester.pump();
        expect(find.text('Γίνεται αποθήκευση…'), findsOneWidget);
        for (final label in [newRequest, select, clear, save]) {
          expect(isEnabled(tester, label), isFalse, reason: label);
          await tester.tap(button(label), warnIfMissed: false);
        }
        await tester.tap(find.text(keep));
        // The fix no longer needs to be checked.
        final reads = clockReads;
        await tester.pump(const Duration(minutes: 2));
        expect(clockReads, reads);
        expect(store.updated, hasLength(1));
        expect(results, isEmpty);
        operation.complete();
      }
      await tester.pump();
      await tester.pump();

      expect(results, [PlaceRuleMutationResult.applied]);
      expect((locationReads, store.loads), (1, 2));
      await expectFinished(tester);
    });

    testWidgets('a saved change that was not refreshed is not a failure', (
      tester,
    ) async {
      await openEditor(tester, rule: makeRule());
      store.failsToLoad = true;
      await tap(tester, button(save));

      expect(results, [PlaceRuleMutationResult.appliedNotRefreshed]);
      final message = store.controller.errorMessage!;
      expect(message, startsWith('Η αλλαγή αποθηκεύτηκε, αλλά'));
      expect(
        tester.getSemantics(find.text(message)),
        isSemantics(label: message, isLiveRegion: true),
      );
      expect(find.byIcon(Icons.error_outline), findsNothing);

      store.failsToLoad = false;
      await store.controller.load();
      await tester.pump();
      expect(find.text(message), findsOneWidget);
      await expectFinished(tester);
    });

    testWidgets('an uncertain write ends the session, even after a reload', (
      tester,
    ) async {
      readLocation = () async => LocationReadSuccess(makeFix(tester));
      await openEditor(tester);
      await fillCreation(tester);
      store.failsToWrite = true;
      await tap(tester, button(save));

      expect(uncertainWrite, findsOneWidget);
      expect(find.textContaining('private'), findsNothing);
      expect(find.text('Σπίτι δοκιμής'), findsOneWidget);
      expect(store.inserted, hasLength(1));
      expect(results, isEmpty);

      store.failsToWrite = false;
      await store.controller.load();
      await tester.pump();
      expect(store.controller.canMutate, isTrue);
      expect(uncertainWrite, findsOneWidget);
      expect(isEnabled(tester, newRequest), isFalse);
      await expectFinished(tester);
      expect(createdIds, 1);
    });

    testWidgets('a duplicate ID neither overwrites nor retries', (
      tester,
    ) async {
      readLocation = () async => LocationReadSuccess(makeFix(tester));
      store.rules = [makeRule(id: 'id-1')];
      await openEditor(tester);
      await fillCreation(tester);
      await tap(tester, button(save));

      expect(find.textContaining('συγκρούεται'), findsOneWidget);
      expect(find.textContaining('id-1'), findsNothing);
      expect(createdIds, 1);
      expectNoWrite();
      await expectFinished(tester);
    });

    testWidgets('a rule missing from storage is not created again', (
      tester,
    ) async {
      await openEditor(tester, rule: makeRule());
      store.rules = [];
      await tap(tester, button(save));

      expect(missingRule, findsOneWidget);
      expect(store.updated, hasLength(1));
      expect(store.inserted, isEmpty);
      expect(results, isEmpty);
      await expectFinished(tester);
    });

    testWidgets('a controller that became busy can be used again later', (
      tester,
    ) async {
      readLocation = () async => LocationReadSuccess(makeFix(tester));
      await store.controller.load();
      await mount(
        tester,
        createId: () {
          // Makes the controller busy after the first check has passed.
          unawaited(store.controller.load());
          return 'id-${++createdIds}';
        },
      );
      await fillCreation(tester);
      await tap(tester, button(save));
      expect(notSaved, findsOneWidget);
      expectNoWrite();

      // It is also checked when the form has not been rebuilt yet.
      final loading = store.pendingLoad = Completer();
      unawaited(store.controller.load());
      await tester.tap(button(save));
      await tester.pump();
      expectNoWrite();
      loading.complete();
      await tester.pump();
      await tester.pump();

      await tap(tester, button(save));
      expect(notSaved, findsNothing);
      expect(store.inserted.single.id, 'id-1');
      expect(createdIds, 1);
    });
  });

  group('lifecycle', () {
    testWidgets('closing during an acquisition ignores its result', (
      tester,
    ) async {
      final reading = Completer<LocationReadResult>();
      readLocation = () => reading.future;
      await openEditor(tester, rule: makeRule());
      await tap(tester, find.text(relocate));
      await acquire(tester);
      // The pending result must not appear in the other mode.
      await tap(tester, find.text(keep));
      expect(button(select), findsOneWidget);

      await tester.pumpWidget(const SizedBox());
      reading.complete(LocationReadSuccess(makeFix(tester)));
      await tester.pump();

      expect(tester.takeException(), isNull);
      expectNoWrite();
    });

    testWidgets('closing during a write reports nothing later', (tester) async {
      await openEditor(tester, rule: makeRule());
      final writing = store.pendingWrite = Completer();
      await tap(tester, button(save));
      await tester.pumpWidget(const SizedBox());
      writing.complete();
      await tester.pump();
      await tester.pump();

      expect(tester.takeException(), isNull);
      expect(results, isEmpty);
      // The write was not cancelled, and the shared controller still works.
      expect(store.updated, hasLength(1));
      expect(store.controller.canMutate, isTrue);
      expect(
        await store.controller.deleteRule('saved-rule'),
        PlaceRuleMutationResult.applied,
      );
    });

    testWidgets('a new key starts a new session and stops the old timer', (
      tester,
    ) async {
      readLocation = () async => LocationReadSuccess(makeFix(tester));
      await store.controller.load();
      await mount(tester, key: const ValueKey('a'));
      await fillCreation(tester);

      await mount(tester, key: const ValueKey('b'));
      expect(find.text('Σπίτι δοκιμής'), findsNothing);
      expect(selected, findsNothing);
      final reads = clockReads;
      await tester.pump(const Duration(seconds: 10));
      expect(clockReads, reads);

      // The test framework also fails if a timer outlives this last editor.
      await fillCreation(tester);
    });

    testWidgets('rejects another rule or controller without a new key', (
      tester,
    ) async {
      final other = _Store();
      addTearDown(other.controller.dispose);
      await openEditor(tester, rule: makeRule());

      await mount(tester, rule: makeRule(id: 'other-rule'));
      expect(tester.takeException(), isAssertionError);

      await tester.pumpWidget(const SizedBox());
      await mount(tester, rule: makeRule());
      await mount(tester, rule: makeRule(), controller: other.controller);
      expect(tester.takeException(), isAssertionError);
    });
  });

  testWidgets('messages fit a narrow screen with large text', (tester) async {
    tester.platformDispatcher.textScaleFactorTestValue = 3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    store.rules = [makeRule()];

    for (final isSaved in [true, false]) {
      store.failsToWrite = !isSaved;
      await store.controller.load();
      await mount(
        tester,
        key: ValueKey(isSaved),
        rule: store.controller.rules.single,
        size: const Size(320, 640),
      );
      await tap(tester, button(save));

      expect(tester.takeException(), isNull);
      final paragraph = tester.renderObject<RenderParagraph>(
        find.descendant(
          of: isSaved ? saved : uncertainWrite,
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
    }
  });

  testWidgets('saves a new rule to a real SQLite file', (tester) async {
    sqfliteFfiInit();
    late Directory directory;
    late AppDependencies dependencies;
    late PlaceRulesController controller;
    late String path;

    // Real file access needs real asynchronous time. Register each teardown
    // immediately after resource creation (LIFO order: reopened DB close ->
    // controller dispose -> initial DB close -> temporary directory deletion).
    await tester.runAsync(() async {
      directory = await Directory.systemTemp.createTemp('ovolo_editor_');
      addTearDown(() async {
        if (directory.existsSync()) {
          await directory.delete(recursive: true);
        }
      });
      path = p.join(directory.path, 'ovolo.db');
      final initialDependencies = await AppDependencies.open(
        factory: databaseFactoryFfi,
        path: path,
      );
      dependencies = initialDependencies;
      addTearDown(initialDependencies.close);
      controller = PlaceRulesController.fromRepository(dependencies.placeRules);
      addTearDown(controller.dispose);
      await controller.load();
    });

    final fix = makeFix(tester);
    readLocation = () async => LocationReadSuccess(fix);
    await mount(tester, controller: controller);
    await fillCreation(tester);
    await tap(tester, find.text('Μετακινήσεις'));

    await tester.runAsync(() async {
      expect(await dependencies.placeRules.getAll(), isEmpty);

      final completed = Completer<void>();
      void complete() {
        if (!controller.isBusy && !completed.isCompleted) {
          completed.complete();
        }
      }

      controller.addListener(complete);
      try {
        await tester.tap(button(save));
        await completed.future.timeout(const Duration(seconds: 10));
      } finally {
        controller.removeListener(complete);
      }

      // Reopening proves that the row was written to the file.
      await dependencies.close();
      final reopenedDependencies = await AppDependencies.open(
        factory: databaseFactoryFfi,
        path: path,
      );
      dependencies = reopenedDependencies;
      addTearDown(reopenedDependencies.close);
      final rule = (await dependencies.placeRules.getAll()).single;
      expect(rule.id, 'id-1');
      expect(rule.placeLabel, 'Σπίτι δοκιμής');
      expect(rule.latitude, fix.latitude);
      expect(rule.longitude, fix.longitude);
      expect(rule.radiusMeters, 100);
      expect(rule.categoryId, 'transportation');
      expect(rule.isEnabled, isTrue);
    });
    await tester.pump();
    expect(results, [PlaceRuleMutationResult.applied]);
    expect(saved, findsOneWidget);
  });

  group('session state', () {
    const dirty = PlaceRuleEditorSessionState(
      hasLocalEdits: true,
      isSubmitting: false,
      isFinished: false,
    );
    const busyDirty = PlaceRuleEditorSessionState(
      hasLocalEdits: true,
      isSubmitting: true,
      isFinished: false,
    );

    void expectFormReadOnly(WidgetTester tester) {
      expect(find.text('Γίνεται αποθήκευση…'), findsNothing);
      expect(isEnabled(tester, save), isFalse);
      for (final field in [nameField, radiusField]) {
        expect(tester.widget<TextFormField>(field).enabled, isFalse);
      }
      expect(tester.widget<Switch>(find.byType(Switch)).onChanged, isNull);
    }

    testWidgets(
      'initial creation and editing start pristine without emitting',
      (tester) async {
        await store.controller.load();
        await mount(tester, key: const ValueKey('create'));
        expect(sessionStates, isEmpty);

        final rule = makeRule();
        store.rules = [rule];
        await store.controller.load();
        await mount(tester, key: const ValueKey('edit'), rule: rule);
        expect(sessionStates, isEmpty);
      },
    );

    testWidgets(
      'tracks metadata, selection, clearing, and expiry in creation',
      (tester) async {
        readLocation = () async => LocationReadSuccess(makeFix(tester));
        await openEditor(tester);

        // Acquiring without selecting keeps the session pristine.
        await acquire(tester);
        expect(sessionStates, isEmpty);

        // Explicit selection marks the session dirty.
        await tap(tester, button(select));
        expect(sessionStates, [dirty]);

        // Expiry must not silently erase local edits.
        await tester.pump(const Duration(seconds: 61));
        expect(stale, findsOneWidget);
        expect(sessionStates, [dirty]);

        // A failed replacement measurement must not erase local edits either.
        readLocation = () async =>
            const LocationReadFailure(LocationFailureReason.timeout);
        await acquire(tester);
        expect(sessionStates, [dirty]);

        // Clearing selection restores the location portion to pristine.
        await tap(tester, button(clear));
        expect(sessionStates, [dirty, PlaceRuleEditorSessionState.pristine]);

        // Combining metadata edits with location selection avoids duplicates.
        await tester.enterText(nameField, 'Σπίτι δοκιμής');
        expect(sessionStates, [
          dirty,
          PlaceRuleEditorSessionState.pristine,
          dirty,
        ]);
        readLocation = () async => LocationReadSuccess(makeFix(tester));
        await acquireAndSelect(tester);
        expect(sessionStates, hasLength(3));
        await tap(tester, button(clear));
        expect(sessionStates, hasLength(3));

        await tester.enterText(nameField, '');
        expect(sessionStates.last, PlaceRuleEditorSessionState.pristine);
      },
    );

    testWidgets('tracks metadata and relocation independently in editing', (
      tester,
    ) async {
      readLocation = () async => LocationReadSuccess(makeFix(tester));
      final rule = makeRule();
      await openEditor(tester, rule: rule);

      await tap(tester, find.text(relocate));
      expect(sessionStates, [dirty]);

      // Acquisition, selection, and expiry do not emit duplicate or false states.
      await acquireAndSelect(tester);
      await tester.pump(const Duration(seconds: 61));
      expect(sessionStates, [dirty]);

      // Returning to original coordinates clears only the relocation portion.
      await tap(tester, find.text(keep));
      expect(sessionStates, [dirty, PlaceRuleEditorSessionState.pristine]);

      // Remaining metadata changes keep the session dirty after cancelling relocation.
      await tester.enterText(nameField, 'Νέο όνομα');
      expect(sessionStates, [
        dirty,
        PlaceRuleEditorSessionState.pristine,
        dirty,
      ]);
      await tap(tester, find.text(relocate));
      await tap(tester, find.text(keep));
      expect(sessionStates, hasLength(3));

      await tester.enterText(nameField, rule.placeLabel);
      expect(sessionStates.last, PlaceRuleEditorSessionState.pristine);
    });

    for (final (description, failsRefresh, expected) in [
      ('applied', false, PlaceRuleMutationResult.applied),
      (
        'appliedNotRefreshed',
        true,
        PlaceRuleMutationResult.appliedNotRefreshed,
      ),
    ]) {
      testWidgets(
        'publishes busy through refresh and terminal $description before onSaved',
        (tester) async {
          final events = <String>[];
          readLocation = () async => LocationReadSuccess(makeFix(tester));
          await store.controller.load();
          await mount(
            tester,
            onSessionStateChanged: (state) {
              sessionStates.add(state);
              events.add(
                'state:${state.hasLocalEdits}:${state.isSubmitting}:'
                '${state.isFinished}:${state.mutationResult?.name}',
              );
            },
            onSaved: (result) {
              results.add(result);
              events.add('saved:${result.name}');
            },
          );
          await fillCreation(tester);
          expect(sessionStates, [dirty]);

          final writing = store.pendingWrite = Completer();
          final refreshing = store.pendingLoad = Completer();
          store.failsToLoad = failsRefresh;

          // Busy state is published synchronously before the write completes.
          await tester.tap(button(save));
          expect(sessionStates, [dirty, busyDirty]);
          expect(results, isEmpty);

          await tester.pump();
          writing.complete();
          await tester.pump();
          // Still busy while post-write refresh is pending.
          expect(sessionStates, [dirty, busyDirty]);
          expect(results, isEmpty);

          refreshing.complete();
          await tester.pump();
          await tester.pump();

          final terminal = PlaceRuleEditorSessionState(
            hasLocalEdits: false,
            isSubmitting: false,
            isFinished: true,
            mutationResult: expected,
          );
          expect(sessionStates, [dirty, busyDirty, terminal]);
          expect(terminal.isSaved, isTrue);
          expect(terminal.hasUncertainOutcome, isFalse);
          expect(results, [expected]);
          expect(events.sublist(events.length - 2), [
            'state:false:false:true:${expected.name}',
            'saved:${expected.name}',
          ]);
          expectFormReadOnly(tester);
          expect(find.text('Σπίτι δοκιμής'), findsOneWidget);
          await expectFinished(tester);
        },
      );
    }

    testWidgets('keeps the session editable after recoverable rejections', (
      tester,
    ) async {
      readLocation = () async => LocationReadSuccess(makeFix(tester));
      await store.controller.load();
      await mount(
        tester,
        createId: () {
          // Makes the controller busy right before createRule executes.
          unawaited(store.controller.load());
          return 'id-${++createdIds}';
        },
      );
      await fillCreation(tester);
      expect(sessionStates, [dirty]);

      // Post-submit recoverable notReady transitions busy -> editable dirty.
      await tap(tester, button(save));
      expect(notSaved, findsOneWidget);
      expect(sessionStates, [dirty, busyDirty, dirty]);
      expect(tester.widget<TextFormField>(nameField).enabled, isTrue);

      // Pre-write mapper failure does not emit duplicate state or lock form.
      await tester.enterText(radiusField, '40');
      await tap(tester, button(save));
      expect(find.textContaining('Η ακτίνα είναι μικρή'), findsOneWidget);
      expect(sessionStates, [dirty, busyDirty, dirty]);
      expect(tester.widget<TextFormField>(nameField).enabled, isTrue);

      // Retrying with a valid radius succeeds and reuses the session ID.
      await tester.enterText(radiusField, '100');
      await tap(tester, button(save));
      expect(sessionStates.last.isSaved, isTrue);
      expect(
        sessionStates.last.mutationResult,
        PlaceRuleMutationResult.applied,
      );
      expect(store.inserted.single.id, 'id-1');
    });

    testWidgets(
      'publishes terminal uncertain state on writeFailed and locks controls',
      (tester) async {
        readLocation = () async => LocationReadSuccess(makeFix(tester));
        await openEditor(tester);
        await fillCreation(tester);
        store.failsToWrite = true;

        await tap(tester, button(save));

        const terminal = PlaceRuleEditorSessionState(
          hasLocalEdits: true,
          isSubmitting: false,
          isFinished: true,
          mutationResult: PlaceRuleMutationResult.writeFailed,
        );
        expect(sessionStates, [dirty, busyDirty, terminal]);
        expect(terminal.hasUncertainOutcome, isTrue);
        expect(terminal.isSaved, isFalse);
        expect(results, isEmpty);
        expect(uncertainWrite, findsOneWidget);
        expect(find.text('Σπίτι δοκιμής'), findsOneWidget);
        expectFormReadOnly(tester);
        expect(isEnabled(tester, newRequest), isFalse);

        // Even after a controller reload, the session stays locked and read-only.
        store.failsToWrite = false;
        await store.controller.load();
        await tester.pump();
        expectFormReadOnly(tester);
        await expectFinished(tester);
      },
    );

    testWidgets(
      'publishes terminal rejected states and locks controls for conflicts',
      (tester) async {
        // Duplicate ID on creation.
        readLocation = () async => LocationReadSuccess(makeFix(tester));
        store.rules = [makeRule(id: 'id-1')];
        await store.controller.load();
        await mount(tester, key: const ValueKey('dup'));
        await fillCreation(tester);
        await tap(tester, button(save));
        expect(
          sessionStates.last,
          const PlaceRuleEditorSessionState(
            hasLocalEdits: true,
            isSubmitting: false,
            isFinished: true,
            mutationResult: PlaceRuleMutationResult.duplicateId,
          ),
        );
        expect(sessionStates.last.isSaved, isFalse);
        expect(sessionStates.last.hasUncertainOutcome, isFalse);
        expectFormReadOnly(tester);

        // Missing rule from storage during update.
        sessionStates.clear();
        final rule = makeRule(id: 'r-missing');
        store.rules = [rule];
        await store.controller.load();
        await mount(tester, key: const ValueKey('missing'), rule: rule);
        await tester.enterText(nameField, 'Νέο όνομα');
        store.rules = [];
        await tap(tester, button(save));
        expect(
          sessionStates.last,
          const PlaceRuleEditorSessionState(
            hasLocalEdits: true,
            isSubmitting: false,
            isFinished: true,
            mutationResult: PlaceRuleMutationResult.notFound,
          ),
        );
        expectFormReadOnly(tester);

        // Pre-write stale original rule changed in loaded list.
        sessionStates.clear();
        final original = makeRule(id: 'r-stale');
        store.rules = [original];
        await store.controller.load();
        await mount(tester, key: const ValueKey('stale'), rule: original);
        await tester.enterText(nameField, 'Νέο όνομα');
        store.rules = [original.copyWith(isEnabled: false)];
        await store.controller.load();
        await tester.pump();
        await tap(tester, button(save));
        expect(
          sessionStates.last,
          const PlaceRuleEditorSessionState(
            hasLocalEdits: true,
            isSubmitting: false,
            isFinished: true,
            mutationResult: null,
          ),
        );
        expect(find.text('Νέο όνομα'), findsOneWidget);
        expectFormReadOnly(tester);
      },
    );

    testWidgets(
      'does not emit late session state after disposal during write',
      (tester) async {
        await openEditor(tester, rule: makeRule());
        final writing = store.pendingWrite = Completer();
        await tester.enterText(nameField, 'Νέο όνομα');
        await tester.tap(button(save));
        expect(sessionStates, [dirty, busyDirty]);

        await tester.pumpWidget(const SizedBox());
        writing.complete();
        await tester.pump();
        await tester.pump();

        expect(tester.takeException(), isNull);
        expect(sessionStates, [dirty, busyDirty]);
        expect(results, isEmpty);
      },
    );

    testWidgets(
      'does not reinterpret a parent callback error as a write failure',
      (tester) async {
        final parentError = StateError('parent callback bug');
        await store.controller.load();
        await mount(tester, onSessionStateChanged: (_) => throw parentError);

        await tester.enterText(nameField, 'Σπίτι δοκιμής');
        expect(tester.takeException(), same(parentError));
        expect(store.controller.state, PlaceRulesState.success);
        expect(uncertainWrite, findsNothing);
        expectNoWrite();
      },
    );
  });
}

/// In-memory storage behind a real [PlaceRulesController].
final class _Store {
  List<PlaceRule> rules = [];

  /// Every rule passed to a write, including writes that then fail.
  final inserted = <PlaceRule>[];
  final updated = <PlaceRule>[];
  int loads = 0;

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
      rules = [...rules.where((rule) => rule.id != id)];
      return true;
    },
  );

  Future<void> _write() async {
    final pending = pendingWrite;
    pendingWrite = null;
    await pending?.future;
    if (failsToWrite) throw StateError('private details');
  }
}
