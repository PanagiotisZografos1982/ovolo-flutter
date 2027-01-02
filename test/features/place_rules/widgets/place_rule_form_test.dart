import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ovolo/core/models/expense_category.dart';
import 'package:ovolo/core/models/place_rule.dart';
import 'package:ovolo/core/theme/ovolo_theme.dart';
import 'package:ovolo/features/dashboard/dashboard_data.dart';
import 'package:ovolo/features/location/location_controller.dart';
import 'package:ovolo/features/location/services/location_service.dart';
import 'package:ovolo/features/place_rules/widgets/location_selection_widget.dart';
import 'package:ovolo/features/place_rules/widgets/place_rule_form.dart';

void main() {
  const nameLabel = 'Όνομα τοποθεσίας';
  const radiusLabel = 'Ακτίνα περιοχής (μέτρα)';
  const noAssociation = 'Χωρίς συσχέτιση κατηγορίας';
  const enabledLabel = 'Ενεργός κανόνας';
  const keep = 'Διατήρηση υπάρχουσας θέσης';
  const relocate = 'Αλλαγή γεωγραφικής θέσης';
  const save = 'Αποθήκευση';
  const slotText = 'Επιλογή τοποθεσίας δοκιμής';

  const labelError = 'Συμπλήρωσε ένα όνομα για την τοποθεσία.';
  const radiusEmpty = 'Συμπλήρωσε την ακτίνα σε μέτρα.';
  const radiusInvalid =
      'Γράψε θετικό αριθμό σε μέτρα χωρίς διαχωριστικά χιλιάδων '
      '(με κόμμα ή τελεία για δεκαδικά), π.χ. 100, 100,5 ή 1000.';
  const radiusAmbiguous =
      'Η τιμή αυτή είναι αμφίσημη: μπορεί να δηλώνει χιλιάδες ή δεκαδικά. '
      'Γράψε π.χ. 1000 για χίλια μέτρα ή 100,5 για εκατό και μισό μέτρο, '
      'χωρίς διαχωριστικά χιλιάδων.';
  const unavailable = 'Η αποθήκευση δεν είναι διαθέσιμη αυτή τη στιγμή.';
  const locationMissing =
      'Για να αποθηκεύσεις, επίλεξε πρώτα μια κατάλληλη τοποθεσία.';

  final form = find.byType(PlaceRuleForm);
  final nameField = find.byType(TextFormField).first;
  final radiusField = find.byType(TextFormField).last;
  final saveButton = find.widgetWithText(TextButton, save);

  late List<PlaceRuleFormInput> submissions;
  late List<bool> relocations;
  late List<bool> dirtyChanges;
  late int slotTaps;

  // Not a constant, so that equal values are still different measurements.
  LocationFix makeFix() => LocationFix(
    latitude: 12.345678901,
    longitude: -45.678901234,
    accuracyMeters: 25,
    timestamp: DateTime.utc(2026, 12, 31, 12),
    precision: LocationPrecision.precise,
    isMocked: false,
  );

  PlaceRule makeRule({
    String id = 'rule-1',
    String label = 'Καφετέρια δοκιμής',
    double radius = 75.5,
    String? categoryId = 'coffee',
    bool isEnabled = false,
  }) => PlaceRule(
    id: id,
    placeLabel: label,
    latitude: 1.5,
    longitude: 2.5,
    radiusMeters: radius,
    categoryId: categoryId,
    isEnabled: isEnabled,
  );

  /// Mounts the form, or rebuilds it when it is already displayed.
  Future<void> mount(
    WidgetTester tester, {
    Key? key,
    PlaceRule? rule,
    Widget? slot,
    LocationFix? fix,
    bool isRelocating = false,
    bool canSubmit = true,
    bool isSubmitting = false,
    bool isReadOnly = false,
    String? error,
    bool hasCallbacks = true,
    Size size = const Size(400, 1600),
  }) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        theme: OvoloTheme.light,
        home: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: PlaceRuleForm(
              key: key,
              initialRule: rule,
              locationSelection:
                  slot ??
                  TextButton(
                    onPressed: () => slotTaps++,
                    child: const Text(slotText),
                  ),
              usableSelectedFix: fix,
              isRelocating: isRelocating,
              onRelocationChanged: hasCallbacks ? relocations.add : null,
              canSubmit: canSubmit,
              isSubmitting: isSubmitting,
              isReadOnly: isReadOnly,
              submissionError: error,
              onDirtyChanged: hasCallbacks ? dirtyChanges.add : null,
              onSubmit: hasCallbacks ? submissions.add : null,
            ),
          ),
        ),
      ),
    );
  }

  String textOf(WidgetTester tester, Finder field) => tester
      .widget<EditableText>(
        find.descendant(of: field, matching: find.byType(EditableText)),
      )
      .controller
      .text;

  Finder option(String title) =>
      find.ancestor(of: find.text(title), matching: find.byType(ListTile));

  void expectChecked(WidgetTester tester, String title, {bool checked = true}) {
    expect(
      tester.getSemantics(option(title)),
      isSemantics(isChecked: checked, isInMutuallyExclusiveGroup: true),
      reason: title,
    );
  }

  void expectSwitch(WidgetTester tester, {required bool isOn}) {
    expect(tester.widget<Switch>(find.byType(Switch)).value, isOn);
  }

  void expectSaveEnabled(WidgetTester tester, {required bool isEnabled}) {
    expect(
      tester.getSemantics(saveButton),
      isSemantics(
        label: save,
        isButton: true,
        isEnabled: isEnabled,
        hasTapAction: isEnabled,
      ),
    );
  }

  Future<void> tapSave(WidgetTester tester) async {
    await tester.ensureVisible(saveButton);
    await tester.tap(saveButton);
    await tester.pump();
  }

  /// Changes every field to a value that no test starts with.
  Future<void> enterEverything(WidgetTester tester) async {
    await tester.enterText(nameField, 'Νέο όνομα');
    await tester.enterText(radiusField, '120,25');
    await tester.tap(option('Φαγητό'));
    await tester.tap(find.byType(SwitchListTile));
    await tester.pump();
  }

  void expectEverythingEntered(WidgetTester tester, {required bool isOn}) {
    expect(textOf(tester, nameField), 'Νέο όνομα');
    expect(textOf(tester, radiusField), '120,25');
    expectChecked(tester, 'Φαγητό');
    expectSwitch(tester, isOn: isOn);
  }

  setUpAll(() async {
    // Real glyph widths are needed to check wrapping and clipping.
    final inter = FontLoader('Inter')
      ..addFont(rootBundle.load('assets/fonts/Inter-Regular.ttf'))
      ..addFont(rootBundle.load('assets/fonts/Inter-SemiBold.ttf'));
    await inter.load();
  });

  setUp(() {
    submissions = [];
    relocations = [];
    dirtyChanges = [];
    slotTaps = 0;
  });

  group('creation', () {
    testWidgets('starts with defaults and requires a selected location', (
      tester,
    ) async {
      // Relocation does not apply to a rule without saved coordinates.
      await mount(tester, isRelocating: true);

      expect(textOf(tester, nameField), isEmpty);
      expect(textOf(tester, radiusField), '100');
      expectChecked(tester, noAssociation);
      expectChecked(tester, 'Χωρίς κατηγορία', checked: false);
      expectSwitch(tester, isOn: true);
      expect(find.text(slotText), findsOneWidget);
      expect(find.text(keep), findsNothing);
      expect(find.text(relocate), findsNothing);

      await tester.enterText(nameField, 'Σπίτι δοκιμής');
      expect(find.text(locationMissing), findsOneWidget);
      expectSaveEnabled(tester, isEnabled: false);
      await tapSave(tester);
      expect(submissions, isEmpty);
      expect(relocations, isEmpty);
      expect(slotTaps, 0);
    });

    testWidgets('submits the exact selected fix only when asked', (
      tester,
    ) async {
      final fix = makeFix();
      await mount(tester, fix: fix);
      await tester.enterText(nameField, '  Σπίτι δοκιμής ');
      await tester.testTextInput.receiveAction(TextInputAction.next);
      await tester.pump();
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(submissions, isEmpty);

      await tapSave(tester);
      final input = submissions.single;
      expect(input.placeLabel, 'Σπίτι δοκιμής');
      expect(input.radiusMeters, 100);
      expect(input.categoryId, isNull);
      expect(input.isEnabled, isTrue);
      expect(input.useNewLocation, isTrue);
      expect(input.selectedFix, same(fix));

      // The form neither clears its fields nor claims success.
      expect(textOf(tester, nameField), '  Σπίτι δοκιμής ');
      expect(form, findsOneWidget);
      expect(find.textContaining('αποθηκεύτηκε'), findsNothing);
      expectSaveEnabled(tester, isEnabled: true);
    });
  });

  group('editing', () {
    testWidgets('returns an untouched rule exactly, without a location', (
      tester,
    ) async {
      await mount(
        tester,
        rule: makeRule(label: ' Παλιό όνομα '),
        // An unused candidate must not move the rule.
        fix: makeFix(),
      );

      expect(textOf(tester, nameField), ' Παλιό όνομα ');
      expect(textOf(tester, radiusField), '75,5');
      expectChecked(tester, 'Καφές');
      expectSwitch(tester, isOn: false);
      expectChecked(tester, keep);
      expectChecked(tester, relocate, checked: false);
      expect(find.text(slotText), findsNothing);

      await tapSave(tester);
      final input = submissions.single;
      expect(input.placeLabel, ' Παλιό όνομα ');
      expect(input.radiusMeters, 75.5);
      expect(input.categoryId, 'coffee');
      expect(input.isEnabled, isFalse);
      expect(input.useNewLocation, isFalse);
      expect(input.selectedFix, isNull);
    });

    for (final (radius, text) in [
      (100.125, '100,125'),
      (33.333333333333336, '33,333333333333336'),
      (1.5e-7, '1,5e-7'),
      (1e21, '1e+21'),
    ]) {
      testWidgets('keeps an unchanged radius of $radius', (tester) async {
        await mount(tester, rule: makeRule(radius: radius));
        expect(textOf(tester, radiusField), text);

        await tester.enterText(nameField, 'Νέο όνομα');
        await tapSave(tester);

        expect(submissions.single.placeLabel, 'Νέο όνομα');
        expect(submissions.single.radiusMeters, radius);
      });
    }

    testWidgets('keeps no association and uncategorized distinct', (
      tester,
    ) async {
      await mount(
        tester,
        key: const ValueKey('uncategorized'),
        rule: makeRule(categoryId: 'uncategorized'),
      );
      expectChecked(tester, 'Χωρίς κατηγορία');
      expectChecked(tester, noAssociation, checked: false);
      await tapSave(tester);

      await tester.tap(option(noAssociation));
      await tester.pump();
      expectChecked(tester, noAssociation);
      expectChecked(tester, 'Χωρίς κατηγορία', checked: false);
      await tapSave(tester);

      await mount(
        tester,
        key: const ValueKey('none'),
        rule: makeRule(categoryId: null),
      );
      expectChecked(tester, noAssociation);
      await tapSave(tester);

      expect(submissions.map((input) => input.categoryId), [
        'uncategorized',
        null,
        null,
      ]);
    });

    testWidgets('relocation requires and submits the exact selected fix', (
      tester,
    ) async {
      final rule = makeRule();
      final fix = makeFix();
      await mount(tester, rule: rule);
      await enterEverything(tester);

      await tester.tap(option(relocate));
      await tester.pump();
      expect(relocations, [true]);
      // The parent owns this choice, so nothing changes until it rebuilds.
      expectChecked(tester, keep);

      await mount(tester, rule: rule, isRelocating: true);
      expectChecked(tester, relocate);
      expectEverythingEntered(tester, isOn: true);
      expect(find.text(slotText), findsOneWidget);
      expect(find.text(locationMissing), findsOneWidget);
      await tapSave(tester);
      expect(submissions, isEmpty);

      await mount(tester, rule: rule, isRelocating: true, fix: fix);
      await tapSave(tester);
      expect(submissions.single.useNewLocation, isTrue);
      expect(submissions.single.selectedFix, same(fix));

      // The measurement expired or was replaced.
      await mount(tester, rule: rule, isRelocating: true);
      expectSaveEnabled(tester, isEnabled: false);
      await tapSave(tester);
      expect(submissions, hasLength(1));

      await tester.tap(option(keep));
      expect(relocations, [true, false]);
      await mount(tester, rule: rule, fix: fix);
      expectEverythingEntered(tester, isOn: true);
      await tapSave(tester);
      expect(submissions.last.useNewLocation, isFalse);
      expect(submissions.last.placeLabel, 'Νέο όνομα');
      expect(submissions.last.radiusMeters, 120.25);
      expect(submissions.last.categoryId, 'food');
      expect(submissions.last.isEnabled, isTrue);
    });
  });

  group('validation', () {
    testWidgets('rejects blank names and clears the error when fixed', (
      tester,
    ) async {
      await mount(tester, fix: makeFix());
      expect(find.text(labelError), findsNothing);

      for (final name in ['', '   ']) {
        await tester.enterText(nameField, name);
        await tapSave(tester);
        expect(find.text(labelError), findsOneWidget);
      }
      expect(submissions, isEmpty);

      await tester.enterText(nameField, 'Σπίτι δοκιμής');
      await tester.pump();
      expect(find.text(labelError), findsNothing);
    });

    testWidgets('accepts decimal radii without rounding', (tester) async {
      await mount(tester, rule: makeRule());
      const radii = {
        '100': 100.0,
        '75,5': 75.5,
        '75.5': 75.5,
        '100,05': 100.05,
        ' 0,125 ': 0.125,
        '100,1234567': 100.1234567,
        '1000': 1000.0,
        '1000,125': 1000.125,
      };

      for (final text in radii.keys) {
        await tester.enterText(radiusField, text);
        await tapSave(tester);
      }

      expect(submissions.map((input) => input.radiusMeters), radii.values);
    });

    testWidgets('rejects invalid radii with a specific error', (tester) async {
      await mount(tester, rule: makeRule());
      final radii = {
        '': radiusEmpty,
        '  ': radiusEmpty,
        for (final text in [
          '0', '0,0', '-5', '+5', 'NaN', 'Infinity', '1e3', '1,5e-7', //
          '1,2,3', '1.2.3', '1.000,5', '1,000.5', '1.000.000', '1 000', //
          '5,', ',5', '0x10', '100μ', '٣', '9' * 400, '0,${'0' * 400}1', //
        ])
          text: radiusInvalid,
        for (final text in ['1.000', '1,000', '12.500', '100,125'])
          text: radiusAmbiguous,
      };

      for (final MapEntry(key: text, value: error) in radii.entries) {
        await tester.enterText(radiusField, text);
        await tapSave(tester);
        expect(find.text(error), findsOneWidget, reason: '"$text"');
        // The entered text is never corrected silently.
        expect(textOf(tester, radiusField), text);
      }
      expect(submissions, isEmpty);
    });

    testWidgets('submits every official category and the enabled choice', (
      tester,
    ) async {
      await mount(tester, rule: makeRule(categoryId: null));
      expect(
        find.byType(RadioListTile<String?>),
        findsNWidgets(ExpenseCategoryCatalog.all.length + 1),
      );

      for (final category in ExpenseCategoryCatalog.all) {
        await tester.tap(option(categoryLabel(category.id)));
        await tester.tap(find.byType(SwitchListTile));
        await tester.pump();
        await tapSave(tester);
        expect(submissions.last.categoryId, category.id);
        expect(submissions.last.isEnabled, submissions.length.isOdd);
      }
    });

    testWidgets('brings the first invalid field into view', (tester) async {
      await mount(tester, rule: makeRule(), size: const Size(400, 400));
      await tester.enterText(nameField, '');
      await tester.enterText(radiusField, '0');

      Future<void> expectRevealed(Finder field) async {
        await tapSave(tester);
        await tester.pump();
        final rect = tester.getRect(field);
        expect(rect.top, greaterThanOrEqualTo(0));
        expect(rect.bottom, lessThanOrEqualTo(400));
        expect(
          tester
              .widget<EditableText>(
                find.descendant(of: field, matching: find.byType(EditableText)),
              )
              .focusNode
              .hasFocus,
          isTrue,
        );
      }

      await expectRevealed(nameField);
      // The field is revealed again, although it already has the focus.
      await expectRevealed(nameField);
      await tester.enterText(nameField, 'Σπίτι δοκιμής');
      await expectRevealed(radiusField);
      expect(submissions, isEmpty);
    });
  });

  group('submission and lifecycle', () {
    testWidgets('explains why saving is unavailable', (tester) async {
      final rule = makeRule();

      await mount(tester, rule: rule, hasCallbacks: false);
      expect(find.text(unavailable), findsOneWidget);
      expectSaveEnabled(tester, isEnabled: false);
      await tester.tap(option(relocate));
      await tapSave(tester);

      await mount(tester, rule: rule, canSubmit: false);
      expect(find.text(unavailable), findsOneWidget);
      expectSaveEnabled(tester, isEnabled: false);
      await tapSave(tester);

      await mount(tester, rule: rule);
      expect(find.text(unavailable), findsNothing);
      expectSaveEnabled(tester, isEnabled: true);
      expect(submissions, isEmpty);
      expect(relocations, isEmpty);
    });

    testWidgets('blocks every control while submitting', (tester) async {
      final rule = makeRule();
      final fix = makeFix();
      await mount(tester, rule: rule, isRelocating: true, fix: fix);
      await enterEverything(tester);
      await mount(
        tester,
        rule: rule,
        isRelocating: true,
        fix: fix,
        isSubmitting: true,
      );

      expect(find.text('Γίνεται αποθήκευση…'), findsOneWidget);
      expectSaveEnabled(tester, isEnabled: false);
      for (final field in [nameField, radiusField]) {
        expect(tester.widget<TextFormField>(field).enabled, isFalse);
      }
      await tester.tap(option('Καφές'));
      await tester.tap(find.byType(SwitchListTile));
      await tester.tap(option(keep));
      await tester.tap(find.text(slotText), warnIfMissed: false);
      expect(
        tester.getSemantics(find.widgetWithText(TextButton, slotText)),
        isSemantics(label: slotText, hasTapAction: false),
      );
      await tapSave(tester);
      expect(submissions, isEmpty);
      expect(relocations, isEmpty);
      expect(slotTaps, 0);

      await mount(tester, rule: rule, isRelocating: true, fix: fix);
      expectEverythingEntered(tester, isOn: true);
      await tester.tap(find.text(slotText));
      expect(slotTaps, 1);
    });

    testWidgets('a submission error stays visible and keeps the fields', (
      tester,
    ) async {
      const error = 'Η ακτίνα είναι μικρή για την ακρίβεια της μέτρησης.';
      // The parent can rebuild with a reloaded copy of the same rule.
      await mount(tester, rule: makeRule());
      await enterEverything(tester);
      await mount(
        tester,
        rule: makeRule(label: 'Άλλο'),
        error: error,
      );

      expectEverythingEntered(tester, isOn: true);
      expect(
        tester.getSemantics(find.text(error)),
        isSemantics(label: error, isLiveRegion: true),
      );
      await tapSave(tester);
      expect(submissions, hasLength(1));
      expect(find.text(error), findsOneWidget);

      await mount(tester, rule: makeRule(), error: '  ');
      expect(find.byIcon(Icons.error_outline), findsNothing);
      expectEverythingEntered(tester, isOn: true);
    });

    testWidgets('a new key starts a new session', (tester) async {
      await mount(tester, key: const ValueKey('a'), rule: makeRule());
      await enterEverything(tester);

      await mount(
        tester,
        key: const ValueKey('b'),
        rule: makeRule(id: 'rule-2', label: 'Δεύτερη'),
      );
      expect(textOf(tester, nameField), 'Δεύτερη');
      expect(textOf(tester, radiusField), '75,5');

      await mount(tester, key: const ValueKey('c'));
      expect(textOf(tester, nameField), isEmpty);
      expect(textOf(tester, radiusField), '100');
      expectChecked(tester, noAssociation);

      await tester.pumpWidget(const SizedBox());
      expect(tester.takeException(), isNull);
    });

    testWidgets('rejects another rule without a new key', (tester) async {
      await mount(tester, rule: makeRule());
      await mount(tester, rule: makeRule(id: 'rule-2'));

      expect(tester.takeException(), isAssertionError);
    });

    testWidgets('works with the real location selection widget', (
      tester,
    ) async {
      LocationFix? selected;
      final first = makeFix();
      final second = makeFix();

      Future<void> show(LocationState state, LocationFix? current) => mount(
        tester,
        slot: LocationSelectionWidget(
          state: state,
          statusText: 'Κατάσταση δοκιμής',
          fix: current,
          selectedFix: selected,
          canRequestLocation: true,
          canUseFix: current != null,
          onRequestPressed: () {},
          onSelectPressed: (fix) => selected = fix,
          onClearSelectionPressed: () => selected = null,
        ),
        fix: identical(selected, current) ? selected : null,
      );

      await show(LocationState.idle, null);
      await enterEverything(tester);
      await show(LocationState.loading, null);
      await show(LocationState.success, first);
      expectSaveEnabled(tester, isEnabled: false);

      await tester.tap(find.text('Χρήση αυτής της τοποθεσίας'));
      expect(selected, same(first));
      await show(LocationState.success, first);
      expectEverythingEntered(tester, isOn: false);
      await tapSave(tester);
      expect(submissions.single.selectedFix, same(first));

      await show(LocationState.success, second);
      expectSaveEnabled(tester, isEnabled: false);
      expectEverythingEntered(tester, isOn: false);
    });
  });

  group('accessibility and layout', () {
    for (final (width, scale) in [(280.0, 1.0), (280.0, 2.0), (320.0, 3.0)]) {
      testWidgets('fits a width of $width with text scaled to $scale', (
        tester,
      ) async {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

        await mount(
          tester,
          rule: makeRule(label: 'Μια πολύ μεγάλη ονομασία τοποθεσίας δοκιμής'),
          isRelocating: true,
          fix: makeFix(),
          error: 'Ένα μεγάλο μήνυμα σφάλματος για τη δοκιμή της διάταξης.',
          size: Size(width, 640),
        );

        // Every control stays usable inside the page of the parent.
        await tester.ensureVisible(option('Μετακινήσεις'));
        await tester.tap(find.text('Μετακινήσεις'));
        await tester.pump();
        expectChecked(tester, 'Μετακινήσεις');

        for (final (name, radius, error) in [
          ('', '0', radiusInvalid),
          ('', '1.000', radiusAmbiguous),
        ]) {
          await tester.enterText(nameField, name);
          await tester.enterText(radiusField, radius);
          await tapSave(tester);
          await tester.pump(const Duration(seconds: 1));

          expect(tester.takeException(), isNull);
          expect(find.text(labelError), findsOneWidget);
          expect(find.text(error), findsOneWidget);
          final texts = find.descendant(
            of: find.descendant(of: form, matching: find.byType(Text)),
            matching: find.byType(RichText),
          );
          expect(texts, findsAtLeast(20));
          for (final paragraph in tester.renderObjectList<RenderParagraph>(
            texts,
          )) {
            final text = paragraph.text.toPlainText();
            expect(paragraph.textScaler.scale(10), 10 * scale, reason: text);
            expect(paragraph.didExceedMaxLines, isFalse, reason: text);
            expect(
              paragraph.size.height,
              greaterThanOrEqualTo(
                paragraph.getMaxIntrinsicHeight(paragraph.size.width) - 0.01,
              ),
              reason: '"$text" is clipped',
            );
          }
        }

        await tester.enterText(nameField, 'Σπίτι δοκιμής');
        await tester.enterText(radiusField, '100');
        await tapSave(tester);
        expect(submissions.single.categoryId, 'transportation');
      });
    }

    testWidgets('fields and choices describe themselves', (tester) async {
      await mount(tester, rule: makeRule());

      for (final (field, label, value) in [
        (nameField, nameLabel, 'Καφετέρια δοκιμής'),
        (radiusField, radiusLabel, '75,5'),
      ]) {
        expect(
          tester.getSemantics(
            find.descendant(of: field, matching: find.byType(EditableText)),
          ),
          isSemantics(
            label: label,
            value: value,
            isTextField: true,
            isEnabled: true,
          ),
        );
        // The visible label is not announced a second time.
        expect(find.semantics.byLabel(label), findsOne);
      }
      expect(
        tester.getSemantics(find.byType(SwitchListTile)),
        isSemantics(
          label:
              '$enabledLabel\nΑποθηκεύεται ως προτίμηση. Δεν δίνει άδεια '
              'τοποθεσίας και δεν σημαίνει ότι η περιοχή παρακολουθείται.',
          hasToggledState: true,
          isToggled: false,
          isEnabled: true,
        ),
      );
      for (final title in ['Κατηγορία εξόδων', 'Γεωγραφική θέση']) {
        expect(
          tester.getSemantics(find.text(title)),
          isSemantics(label: title, isHeader: true),
        );
      }
    });

    for (final isSubmitting in [false, true]) {
      testWidgets(
        'meets the guidelines ${isSubmitting ? 'while submitting' : 'with errors'}',
        (tester) async {
          await mount(tester, rule: makeRule());
          await tester.enterText(nameField, '');
          await tapSave(tester);
          await tester.pump(const Duration(seconds: 1));
          await mount(
            tester,
            rule: makeRule(),
            isSubmitting: isSubmitting,
            error: 'Σφάλμα δοκιμής',
          );
          await tester.pump(const Duration(seconds: 1));

          await expectLater(tester, meetsGuideline(textContrastGuideline));
          await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
          await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
        },
      );
    }
  });

  group('dirty state and read-only mode', () {
    testWidgets(
      'initial creation and editing start pristine without emitting',
      (tester) async {
        await mount(tester, key: const ValueKey('create'));
        expect(dirtyChanges, isEmpty);

        await mount(
          tester,
          key: const ValueKey('edit'),
          rule: makeRule(label: ' Παλιό ', radius: 1.5e-7),
        );
        expect(dirtyChanges, isEmpty);
      },
    );

    testWidgets(
      'reports dirty on each metadata change and pristine on restore',
      (tester) async {
        await mount(tester, key: const ValueKey('create'));

        // Name (including conservative whitespace-only edits).
        await tester.enterText(nameField, ' ');
        expect(dirtyChanges, [true]);
        await tester.enterText(nameField, '');
        expect(dirtyChanges, [true, false]);

        // Radius text.
        await tester.enterText(radiusField, '75,5');
        expect(dirtyChanges, [true, false, true]);
        await tester.enterText(radiusField, '100');
        expect(dirtyChanges, [true, false, true, false]);

        // Category (null vs official uncategorized remain distinct).
        await tester.tap(option('Χωρίς κατηγορία'));
        await tester.pump();
        expect(dirtyChanges, [true, false, true, false, true]);
        await tester.tap(option(noAssociation));
        await tester.pump();
        expect(dirtyChanges, [true, false, true, false, true, false]);

        // Enabled preference.
        await tester.tap(find.byType(SwitchListTile));
        await tester.pump();
        expect(dirtyChanges, [true, false, true, false, true, false, true]);
        await tester.tap(find.byType(SwitchListTile));
        await tester.pump();
        expect(dirtyChanges, [
          true,
          false,
          true,
          false,
          true,
          false,
          true,
          false,
        ]);

        // Editing baseline with a new key.
        dirtyChanges.clear();
        await mount(tester, key: const ValueKey('edit'), rule: makeRule());
        expect(dirtyChanges, isEmpty);

        await tester.enterText(nameField, 'Καφετέρια δοκιμής ');
        expect(dirtyChanges, [true]);
        await tester.enterText(nameField, 'Καφετέρια δοκιμής');
        expect(dirtyChanges, [true, false]);

        await tester.tap(option(noAssociation));
        await tester.pump();
        expect(dirtyChanges, [true, false, true]);
        await tester.tap(option('Καφές'));
        await tester.pump();
        expect(dirtyChanges, [true, false, true, false]);
      },
    );

    testWidgets(
      'counts unfinished invalid input as dirty without parsing away',
      (tester) async {
        await mount(tester, key: const ValueKey('create'));

        for (final text in ['0', '1.000', 'abc', '100,0', '']) {
          await tester.enterText(radiusField, text);
        }
        expect(dirtyChanges, [true]);

        await tester.enterText(radiusField, '100');
        expect(dirtyChanges, [true, false]);

        dirtyChanges.clear();
        await mount(tester, key: const ValueKey('edit'), rule: makeRule());
        await tester.enterText(nameField, '');
        expect(dirtyChanges, [true]);
        await tester.enterText(nameField, 'Καφετέρια δοκιμής');
        expect(dirtyChanges, [true, false]);
      },
    );

    testWidgets('ignores focus and cursor-only changes', (tester) async {
      await mount(tester, rule: makeRule());

      await tester.tap(nameField);
      await tester.pump();
      final nameController = tester
          .widget<EditableText>(
            find.descendant(of: nameField, matching: find.byType(EditableText)),
          )
          .controller;
      nameController.selection = const TextSelection.collapsed(offset: 0);
      nameController.selection = const TextSelection(
        baseOffset: 0,
        extentOffset: 5,
      );
      await tester.tap(radiusField);
      await tester.pump();
      expect(dirtyChanges, isEmpty);

      await tester.enterText(nameField, 'Άλλο');
      expect(dirtyChanges, [true]);
      nameController.selection = const TextSelection.collapsed(offset: 2);
      await tester.tap(radiusField);
      await tester.pump();
      expect(dirtyChanges, [true]);
    });

    testWidgets('preserves dirty state across location and status rebuilds', (
      tester,
    ) async {
      final rule = makeRule();
      final fix = makeFix();
      await mount(tester, rule: rule);
      await tester.enterText(nameField, 'Νέο όνομα');
      expect(dirtyChanges, [true]);

      await mount(tester, rule: rule, isRelocating: true);
      await mount(tester, rule: rule, isRelocating: true, fix: fix);
      await mount(tester, rule: rule, isRelocating: true, fix: null);
      await mount(tester, rule: rule, error: 'Σφάλμα δοκιμής');
      await mount(tester, rule: rule, canSubmit: false);
      await mount(tester, rule: rule, isSubmitting: true);
      await mount(tester, rule: rule);
      expect(dirtyChanges, [true]);

      await tester.enterText(nameField, rule.placeLabel);
      expect(dirtyChanges, [true, false]);
    });

    testWidgets('emits only on transitions and resets baseline on a new key', (
      tester,
    ) async {
      await mount(tester, key: const ValueKey('a'), rule: makeRule());
      await tester.enterText(nameField, 'Νέο όνομα');
      await tester.enterText(radiusField, '200');
      expect(dirtyChanges, [true]);

      await tester.enterText(nameField, 'Καφετέρια δοκιμής');
      expect(dirtyChanges, [true]);

      await tester.enterText(radiusField, '75,5');
      expect(dirtyChanges, [true, false]);

      await tester.enterText(nameField, 'Νέο όνομα');
      expect(dirtyChanges, [true, false, true]);

      await mount(
        tester,
        key: const ValueKey('b'),
        rule: makeRule(id: 'rule-2', label: 'Άλλη'),
      );
      expect(dirtyChanges, [true, false, true]);
      await tester.enterText(nameField, 'Άλλη αλλαγή');
      expect(dirtyChanges, [true, false, true, true]);
    });

    testWidgets('isReadOnly locks all controls without a saving message', (
      tester,
    ) async {
      final rule = makeRule();
      final fix = makeFix();
      await mount(tester, rule: rule, isRelocating: true, fix: fix);
      await enterEverything(tester);
      dirtyChanges.clear();

      await mount(
        tester,
        rule: rule,
        isRelocating: true,
        fix: fix,
        canSubmit: false,
        isReadOnly: true,
      );

      expectEverythingEntered(tester, isOn: true);
      expect(find.text('Γίνεται αποθήκευση…'), findsNothing);
      expect(find.text(unavailable), findsNothing);
      expectSaveEnabled(tester, isEnabled: false);
      for (final field in [nameField, radiusField]) {
        expect(tester.widget<TextFormField>(field).enabled, isFalse);
      }

      await tester.tap(option('Καφές'));
      await tester.tap(find.byType(SwitchListTile));
      await tester.tap(option(keep));
      await tester.tap(find.text(slotText), warnIfMissed: false);
      await tapSave(tester);

      expectEverythingEntered(tester, isOn: true);
      expect(submissions, isEmpty);
      expect(relocations, isEmpty);
      expect(dirtyChanges, isEmpty);
      expect(slotTaps, 0);

      await expectLater(tester, meetsGuideline(textContrastGuideline));
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    });

    testWidgets(
      'radius instructions show accepted examples and warn against thousands separators',
      (tester) async {
        await mount(tester, rule: makeRule());

        expect(
          find.text(
            'Πόσο μακριά σε μέτρα φτάνει η περιοχή. Γράψε θετικό αριθμό '
            'χωρίς διαχωριστικά χιλιάδων, π.χ. 100, 100,5 ή 1000 '
            '(όχι 1.000).',
          ),
          findsOneWidget,
        );

        // Every suggested positive example is accepted by the preserved parser.
        for (final (text, expected) in [
          ('100', 100.0),
          ('100,5', 100.5),
          ('1000', 1000.0),
        ]) {
          await tester.enterText(radiusField, text);
          await tapSave(tester);
          expect(submissions.last.radiusMeters, expected);
        }

        // The discouraged example is rejected with the specific ambiguity error.
        final countBefore = submissions.length;
        await tester.enterText(radiusField, '1.000');
        await tapSave(tester);
        expect(find.text(radiusAmbiguous), findsOneWidget);
        expect(submissions, hasLength(countBefore));
      },
    );
  });
}
