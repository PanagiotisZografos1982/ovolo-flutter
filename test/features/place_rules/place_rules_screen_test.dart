import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ovolo/core/models/place_rule.dart';
import 'package:ovolo/core/theme/ovolo_theme.dart';
import 'package:ovolo/features/place_rules/place_rules_controller.dart';
import 'package:ovolo/features/place_rules/place_rules_screen.dart';
import 'package:ovolo/features/place_rules/widgets/place_rule_card.dart';

void main() {
  const status = 'Κατάσταση δοκιμής';
  const error = 'Μήνυμα σφάλματος δοκιμής';
  const refresh = 'Ανανέωση λίστας';
  const create = 'Νέα τοποθεσία';

  final cards = find.byType(PlaceRuleCard);
  final progress = find.byType(CircularProgressIndicator);
  final staleNote = find.textContaining('τελευταία διαθέσιμα δεδομένα');
  final emptyHint = find.textContaining('για να ξεκινήσεις');

  late int refreshes;
  late int creates;

  PlaceRule makeRule(String id, {String? label, bool isEnabled = true}) =>
      PlaceRule(
        id: 'id-$id',
        placeLabel: label ?? 'Μέρος $id',
        latitude: 12.345678,
        longitude: -45.678901,
        radiusMeters: 100,
        categoryId: 'coffee',
        isEnabled: isEnabled,
      );

  Widget app(Widget home) => MaterialApp(theme: OvoloTheme.light, home: home);

  Future<void> useSize(WidgetTester tester, Size size) async {
    await tester.binding.setSurfaceSize(size);
    addTearDown(() => tester.binding.setSurfaceSize(null));
  }

  /// Mounts the screen with working callbacks and permission to create.
  Future<void> mount(
    WidgetTester tester,
    PlaceRulesState state, {
    List<PlaceRule> rules = const [],
    String? errorMessage,
    bool canMutate = true,
    bool hasCallbacks = true,
    Size size = const Size(400, 1200),
  }) async {
    await useSize(tester, size);
    await tester.pumpWidget(
      app(
        PlaceRulesScreen(
          rules: List.unmodifiable(rules),
          state: state,
          statusText: status,
          errorMessage: errorMessage,
          canMutate: canMutate,
          onRefreshPressed: hasCallbacks ? () => refreshes++ : null,
          onCreatePressed: hasCallbacks ? () => creates++ : null,
        ),
      ),
    );
  }

  Finder button(String label) => find.widgetWithText(TextButton, label);

  /// Checks what assistive technology sees, then taps the button.
  Future<void> tapButton(
    WidgetTester tester,
    String label, {
    required bool isEnabled,
  }) async {
    expect(
      tester.getSemantics(button(label)),
      isSemantics(
        label: label,
        isButton: true,
        isEnabled: isEnabled,
        hasTapAction: isEnabled,
      ),
    );
    await tester.tap(button(label));
    await tester.pump();
  }

  List<String> cardLabels(WidgetTester tester) => [
    for (final card in tester.widgetList<PlaceRuleCard>(cards))
      card.rule.placeLabel,
  ];

  setUpAll(() async {
    // Real glyph widths are needed to check wrapping and clipping.
    final inter = FontLoader('Inter')
      ..addFont(rootBundle.load('assets/fonts/Inter-Regular.ttf'));
    await inter.load();
  });

  setUp(() {
    refreshes = 0;
    creates = 0;
  });

  testWidgets('idle offers loading without claiming an empty list', (
    tester,
  ) async {
    await mount(tester, PlaceRulesState.idle);

    expect(find.text('Οι τοποθεσίες μου'), findsOneWidget);
    expect(find.text(status), findsOneWidget);
    expect(emptyHint, findsNothing);
    expect(progress, findsNothing);
    expect((refreshes, creates), (0, 0));

    await tapButton(tester, create, isEnabled: false);
    await tapButton(tester, refresh, isEnabled: true);
    expect((refreshes, creates), (1, 0));
  });

  for (final state in [PlaceRulesState.loading, PlaceRulesState.mutating]) {
    testWidgets('${state.name} shows progress and blocks actions', (
      tester,
    ) async {
      await mount(tester, state);

      expect(progress, findsOneWidget);
      expect(find.text(status), findsOneWidget);
      expect(staleNote, findsNothing);
      expect(emptyHint, findsNothing);

      await tapButton(tester, refresh, isEnabled: false);
      await tapButton(tester, create, isEnabled: false);
      expect((refreshes, creates), (0, 0));
    });

    testWidgets('${state.name} marks the previous list as stale', (
      tester,
    ) async {
      await mount(tester, state, rules: [makeRule('1')]);

      expect(progress, findsOneWidget);
      expect(cards, findsOneWidget);
      expect(staleNote, findsOneWidget);
    });
  }

  testWidgets('success displays every rule in the supplied order', (
    tester,
  ) async {
    await mount(
      tester,
      PlaceRulesState.success,
      rules: [makeRule('3'), makeRule('1', isEnabled: false), makeRule('2')],
      errorMessage: error,
    );

    expect(cardLabels(tester), ['Μέρος 3', 'Μέρος 1', 'Μέρος 2']);
    expect(find.text('Ανενεργή'), findsOneWidget);
    expect(staleNote, findsNothing);
    expect(emptyHint, findsNothing);
    expect(progress, findsNothing);
    expect(find.text(error), findsNothing);
  });

  testWidgets('success invokes each callback once per tap', (tester) async {
    await mount(tester, PlaceRulesState.success, rules: [makeRule('1')]);
    expect((refreshes, creates), (0, 0));

    await tapButton(tester, refresh, isEnabled: true);
    expect((refreshes, creates), (1, 0));

    await tapButton(tester, create, isEnabled: true);
    expect((refreshes, creates), (1, 1));
  });

  testWidgets('success without rules offers creation', (tester) async {
    await mount(tester, PlaceRulesState.success);

    expect(find.text(status), findsOneWidget);
    expect(emptyHint, findsOneWidget);
    expect(find.byIcon(Icons.info_outline), findsNothing);
    expect(cards, findsNothing);

    await tapButton(tester, create, isEnabled: true);
    expect(creates, 1);
  });

  testWidgets('disables creation without permission to change rules', (
    tester,
  ) async {
    await mount(tester, PlaceRulesState.success, canMutate: false);

    expect(emptyHint, findsNothing);
    await tapButton(tester, create, isEnabled: false);
    await tapButton(tester, refresh, isEnabled: true);
    expect((refreshes, creates), (1, 0));
  });

  testWidgets('disables actions without callbacks', (tester) async {
    await mount(tester, PlaceRulesState.success, hasCallbacks: false);

    expect(emptyHint, findsNothing);
    await tapButton(tester, refresh, isEnabled: false);
    await tapButton(tester, create, isEnabled: false);
  });

  for (final rules in [
    <PlaceRule>[],
    [makeRule('1'), makeRule('2')],
  ]) {
    final description = rules.isEmpty ? 'without' : 'with';

    testWidgets('failure $description a previous list offers a retry', (
      tester,
    ) async {
      await mount(
        tester,
        PlaceRulesState.failure,
        rules: rules,
        errorMessage: error,
      );

      expect(find.text(status), findsOneWidget);
      expect(find.text(error), findsOneWidget);
      expect(find.byIcon(Icons.info_outline), findsOneWidget);
      expect(cards, findsNWidgets(rules.length));
      expect(staleNote, rules.isEmpty ? findsNothing : findsOneWidget);
      expect(emptyHint, findsNothing);
      expect(find.text('Δοκίμασε ξανά'), findsNothing);

      await tapButton(tester, create, isEnabled: false);
      await tapButton(tester, refresh, isEnabled: true);
      expect((refreshes, creates), (1, 0));
    });
  }

  testWidgets('follows a real controller through a failed refresh', (
    tester,
  ) async {
    await useSize(tester, const Size(400, 1200));
    final stored = [makeRule('1')];
    var failLoad = false;
    final controller = PlaceRulesController(
      loadRules: () async => failLoad ? throw StateError('failed') : stored,
      insertRule: (rule) async => stored.add(rule),
      updateRule: (_) async => false,
      deleteRule: (_) async => false,
    );
    addTearDown(controller.dispose);
    await controller.load();
    await tester.pumpWidget(
      app(
        ListenableBuilder(
          listenable: controller,
          builder: (context, _) => PlaceRulesScreen(
            rules: controller.rules,
            state: controller.state,
            statusText: controller.statusText,
            errorMessage: controller.errorMessage,
            canMutate: controller.canMutate,
            onRefreshPressed: controller.load,
            onCreatePressed: () => controller.createRule(makeRule('2')),
          ),
        ),
      ),
    );

    const savedNotRefreshed =
        'Η αλλαγή αποθηκεύτηκε, αλλά η λίστα δεν ανανεώθηκε. '
        'Δοκίμασε ανανέωση.';
    failLoad = true;
    await tapButton(tester, create, isEnabled: true);
    await tester.pump();

    expect(controller.state, PlaceRulesState.failure);
    expect(find.text(savedNotRefreshed), findsOneWidget);
    expect(find.textContaining('απέτυχε'), findsNothing);
    expect(cardLabels(tester), ['Μέρος 1']);
    expect(staleNote, findsOneWidget);

    failLoad = false;
    await tapButton(tester, refresh, isEnabled: true);
    await tester.pump();

    expect(find.text(savedNotRefreshed), findsNothing);
    expect(staleNote, findsNothing);
    expect(cardLabels(tester), ['Μέρος 1', 'Μέρος 2']);
  });

  testWidgets('scrolls a long list to its end and back to the actions', (
    tester,
  ) async {
    await mount(
      tester,
      PlaceRulesState.success,
      rules: [for (var i = 1; i <= 30; i++) makeRule('$i')],
      size: const Size(320, 480),
    );
    final last = find.text('Μέρος 30');
    expect(last, findsNothing);

    await tester.scrollUntilVisible(last, 400);
    expect(last.hitTestable(), findsOneWidget);
    expect(button(create), findsNothing);

    await tester.scrollUntilVisible(button(create), -400);
    await tapButton(tester, create, isEnabled: true);
    expect(creates, 1);
    expect(tester.takeException(), isNull);
  });

  for (final (width, scale) in [(280.0, 1.0), (280.0, 2.0), (320.0, 3.0)]) {
    testWidgets('fits a width of $width with text scaled to $scale', (
      tester,
    ) async {
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      for (final state in PlaceRulesState.values) {
        await mount(
          tester,
          state,
          rules: [
            makeRule('1', label: 'Παραδοσιακό καφενείο της κεντρικής πλατείας'),
          ],
          errorMessage: error,
          size: Size(width, 5000),
        );

        expect(tester.takeException(), isNull);
        expect(cards, findsOneWidget);
        // The app bar limits its own text scaling; all list Text widgets must
        // honor the user's chosen text scale without clipping.
        final texts = find.descendant(
          of: find.descendant(
            of: find.byType(ListView),
            matching: find.byType(Text),
          ),
          matching: find.byType(RichText),
        );
        expect(texts, findsAtLeast(4));
        for (final paragraph in tester.renderObjectList<RenderParagraph>(
          texts,
        )) {
          final text = paragraph.text.toPlainText();
          expect(paragraph.textScaler.scale(10), 10 * scale, reason: text);
          expect(
            paragraph.size.height,
            greaterThanOrEqualTo(
              paragraph.getMaxIntrinsicHeight(paragraph.size.width) - 0.01,
            ),
            reason: '"$text" is clipped',
          );
        }
      }
    });
  }

  testWidgets(
    'scrolls a short narrow viewport at 3x text scaling without clamping buttons',
    (tester) async {
      tester.platformDispatcher.textScaleFactorTestValue = 3;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);

      await mount(
        tester,
        PlaceRulesState.success,
        rules: [makeRule('1'), makeRule('2')],
        size: const Size(320, 480),
      );

      for (final label in [refresh, create]) {
        await tester.scrollUntilVisible(button(label), 200);
        final paragraph = tester.renderObject<RenderParagraph>(
          find.descendant(
            of: find.descendant(of: button(label), matching: find.byType(Text)),
            matching: find.byType(RichText),
          ),
        );
        expect(paragraph.textScaler.scale(10), 30, reason: label);
        expect(
          paragraph.size.height,
          greaterThanOrEqualTo(
            paragraph.getMaxIntrinsicHeight(paragraph.size.width) - 0.01,
          ),
          reason: '"$label" is clipped',
        );
      }

      await tester.scrollUntilVisible(find.text('Μέρος 2'), 200);
      expect(find.text('Μέρος 2').hitTestable(), findsOneWidget);
      await tester.scrollUntilVisible(button(refresh), -200);
      await tapButton(tester, refresh, isEnabled: true);
      expect(refreshes, 1);
      expect(tester.takeException(), isNull);
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    },
  );

  testWidgets('announces the whole status once in a live region', (
    tester,
  ) async {
    await mount(
      tester,
      PlaceRulesState.failure,
      rules: [makeRule('1')],
      errorMessage: error,
    );
    final note = tester.widget<Text>(staleNote).data;

    expect(
      tester.getSemantics(find.text(status)),
      isSemantics(label: '$status\n$error\n$note', isLiveRegion: true),
    );

    await mount(tester, PlaceRulesState.loading);

    expect(
      tester.getSemantics(find.text(status)),
      isSemantics(label: status, isLiveRegion: true),
    );
  });

  for (final state in PlaceRulesState.values) {
    testWidgets('${state.name} meets contrast and tap target guidelines', (
      tester,
    ) async {
      await mount(tester, state, rules: [makeRule('1')], errorMessage: error);

      await expectLater(tester, meetsGuideline(textContrastGuideline));
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    });
  }

  testWidgets('explains enablement and hides internal values', (tester) async {
    await mount(tester, PlaceRulesState.success, rules: [makeRule('1')]);

    expect(find.textContaining('Δεν δίνει άδεια τοποθεσίας'), findsOneWidget);
    for (final hidden in ['id-1', 'coffee', '12.3', '12,3', '45.6', '45,6']) {
      expect(find.textContaining(hidden), findsNothing);
    }
  });

  group('rule actions', () {
    const edit = 'Επεξεργασία';
    const delete = 'Διαγραφή';
    const toggle = 'Ενεργός κανόνας';
    const message = 'Αποτέλεσμα δοκιμής';

    late List<(String, PlaceRule, bool?)> calls;

    setUp(() => calls = []);

    Future<void> mountActions(
      WidgetTester tester, {
      PlaceRulesState state = PlaceRulesState.success,
      required List<PlaceRule> rules,
      bool canMutate = true,
      bool hasEdit = true,
      bool hasToggle = true,
      bool hasDelete = true,
      String? actionMessage,
      Size size = const Size(400, 1600),
    }) async {
      await useSize(tester, size);
      await tester.pumpWidget(
        app(
          PlaceRulesScreen(
            rules: rules,
            state: state,
            statusText: status,
            errorMessage: error,
            canMutate: canMutate,
            onEditPressed: hasEdit
                ? (rule) => calls.add((edit, rule, null))
                : null,
            onEnabledChanged: hasToggle
                ? (rule, isEnabled) => calls.add((toggle, rule, isEnabled))
                : null,
            onDeletePressed: hasDelete
                ? (rule) => calls.add((delete, rule, null))
                : null,
            actionMessage: actionMessage,
          ),
        ),
      );
    }

    /// Finds an action by its visible label, within the item of [rule].
    Finder action(PlaceRule rule, String label) => find.descendant(
      of: find.byKey(ValueKey(rule.id)),
      matching: label == toggle
          ? find.byType(SwitchListTile)
          : find.widgetWithText(TextButton, label),
    );

    testWidgets('target the rule that they belong to', (tester) async {
      final first = makeRule('1');
      final second = makeRule('2', isEnabled: false);
      await mountActions(tester, rules: [first, second]);
      expect(calls, isEmpty);

      await tester.tap(action(second, edit));
      await tester.tap(action(first, delete));
      await tester.tap(action(first, toggle));
      await tester.tap(action(second, toggle));

      expect(calls, [
        (edit, second, null),
        (delete, first, null),
        (toggle, first, false),
        (toggle, second, true),
      ]);
    });

    for (final (description, state, canMutate) in [
      ('while idle', PlaceRulesState.idle, true),
      ('while loading', PlaceRulesState.loading, true),
      ('while mutating', PlaceRulesState.mutating, true),
      ('after a failure', PlaceRulesState.failure, true),
      ('without permission', PlaceRulesState.success, false),
    ]) {
      testWidgets('are visible but unavailable $description', (tester) async {
        final rule = makeRule('1');
        await mountActions(
          tester,
          state: state,
          rules: [rule],
          canMutate: canMutate,
        );

        expect(cards, findsOneWidget);
        for (final label in [edit, delete, toggle]) {
          expect(
            tester.getSemantics(action(rule, label)),
            isSemantics(isEnabled: false, hasTapAction: false),
            reason: label,
          );
          await tester.tap(action(rule, label));
        }
        expect(calls, isEmpty);
      });
    }

    testWidgets('are displayed only when they are supplied', (tester) async {
      final rule = makeRule('1');
      for (final supplied in [edit, delete, toggle]) {
        await mountActions(
          tester,
          rules: [rule],
          hasEdit: supplied == edit,
          hasDelete: supplied == delete,
          hasToggle: supplied == toggle,
        );
        for (final label in [edit, delete, toggle]) {
          expect(
            action(rule, label),
            label == supplied ? findsOneWidget : findsNothing,
          );
        }
      }

      await mount(tester, PlaceRulesState.success, rules: [rule]);
      expect(cards, findsOneWidget);
      for (final label in [edit, delete, toggle]) {
        expect(action(rule, label), findsNothing);
      }
    });

    testWidgets('name their rule once for assistive technology', (
      tester,
    ) async {
      final rules = [makeRule('1'), makeRule('2', isEnabled: false)];
      await mountActions(tester, rules: rules);

      for (final rule in rules) {
        for (final label in [edit, delete]) {
          expect(
            tester.getSemantics(action(rule, label)),
            isSemantics(
              label: '$label: ${rule.placeLabel}',
              isButton: true,
              isEnabled: true,
              hasTapAction: true,
            ),
          );
        }
        expect(
          tester.getSemantics(action(rule, toggle)),
          isSemantics(
            label: '$toggle: ${rule.placeLabel}',
            hasToggledState: true,
            isToggled: rule.isEnabled,
            hasTapAction: true,
          ),
        );
      }
      await expectLater(tester, meetsGuideline(textContrastGuideline));
      await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
      await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    });

    testWidgets('show their message apart from the status of the list', (
      tester,
    ) async {
      await mountActions(
        tester,
        rules: [for (var i = 1; i <= 30; i++) makeRule('$i')],
        actionMessage: message,
        size: const Size(320, 640),
      );
      expect(
        tester.getSemantics(find.text(status)),
        isSemantics(label: status, isLiveRegion: true),
      );

      await tester.scrollUntilVisible(
        find.text('Μέρος 30'),
        400,
        scrollable: find.byType(Scrollable).first,
      );
      expect(find.text(status), findsNothing);
      expect(find.text(message).hitTestable(), findsOneWidget);
      expect(
        tester.getSemantics(find.text(message)),
        isSemantics(label: message, isLiveRegion: true),
      );
    });

    for (final (width, scale) in [(280.0, 1.0), (280.0, 2.0), (320.0, 3.0)]) {
      testWidgets('fit a width of $width with text scaled to $scale', (
        tester,
      ) async {
        tester.platformDispatcher.textScaleFactorTestValue = scale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        final rule = makeRule(
          '1',
          label: 'Παραδοσιακό καφενείο της κεντρικής πλατείας',
        );
        await mountActions(
          tester,
          rules: [rule],
          actionMessage: message,
          size: Size(width, 5000),
        );

        expect(tester.takeException(), isNull);
        for (final finder in [
          action(rule, edit),
          action(rule, delete),
          action(rule, toggle),
          find.text(message),
        ]) {
          final paragraph = tester.renderObject<RenderParagraph>(
            find
                .descendant(
                  of: finder,
                  matching: find.byWidgetPredicate(
                    (widget) =>
                        widget is RichText &&
                        widget.text.toPlainText().length > 1,
                  ),
                )
                .first,
          );
          final text = paragraph.text.toPlainText();
          expect(paragraph.textScaler.scale(10), 10 * scale, reason: text);
          expect(
            paragraph.size.height,
            greaterThanOrEqualTo(
              paragraph.getMaxIntrinsicHeight(paragraph.size.width) - 0.01,
            ),
            reason: '"$text" is clipped',
          );
        }
      });
    }
  });
}
