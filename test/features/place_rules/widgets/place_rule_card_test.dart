import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ovolo/core/models/expense_category.dart';
import 'package:ovolo/core/models/place_rule.dart';
import 'package:ovolo/core/theme/ovolo_colors.dart';
import 'package:ovolo/core/theme/ovolo_theme.dart';
import 'package:ovolo/features/place_rules/widgets/place_rule_card.dart';

void main() {
  const noAssociation = 'Χωρίς συσχέτιση κατηγορίας';
  const longLabel =
      'Παραδοσιακό καφενείο και ζαχαροπλαστείο της κεντρικής πλατείας';

  final card = find.byType(PlaceRuleCard);

  PlaceRule makeRule({
    String label = 'Στέκι Δοκιμής',
    double radius = 100,
    String? categoryId = 'coffee',
    bool isEnabled = true,
  }) => PlaceRule(
    id: 'internal-id',
    placeLabel: label,
    latitude: 12.345678,
    longitude: -45.678901,
    radiusMeters: radius,
    categoryId: categoryId,
    isEnabled: isEnabled,
  );

  Future<void> mount(WidgetTester tester, PlaceRule rule) => tester.pumpWidget(
    MaterialApp(
      theme: OvoloTheme.light,
      home: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: PlaceRuleCard(rule: rule),
        ),
      ),
    ),
  );

  List<String> visibleTexts(WidgetTester tester) => [
    for (final text in tester.widgetList<Text>(
      find.descendant(of: card, matching: find.byType(Text)),
    ))
      text.data!,
  ];

  /// Expects every text to be laid out completely and inside the card.
  void expectNothingClipped(WidgetTester tester) {
    expect(tester.takeException(), isNull);
    final bounds = tester.getRect(card);
    final texts = find.descendant(of: card, matching: find.byType(RichText));
    for (final element in texts.evaluate()) {
      final paragraph = element.renderObject! as RenderParagraph;
      if (paragraph.text.toPlainText().runes.any((rune) => rune > 0xE000)) {
        continue; // The icon glyph has a fixed size.
      }
      final rect = paragraph.localToGlobal(Offset.zero) & paragraph.size;
      expect(paragraph.didExceedMaxLines, isFalse);
      expect(rect.left, greaterThanOrEqualTo(bounds.left));
      expect(rect.right, lessThanOrEqualTo(bounds.right));
      expect(rect.bottom, lessThanOrEqualTo(bounds.bottom));
    }
  }

  testWidgets('displays the rule in reading order', (tester) async {
    await mount(tester, makeRule());

    expect(visibleTexts(tester), [
      'Στέκι Δοκιμής',
      'Καφές',
      'Ακτίνα: 100 μέτρα',
      'Ενεργή',
    ]);
    expect(tester.takeException(), isNull);
  });

  for (final category in ExpenseCategoryCatalog.all) {
    testWidgets('displays a Greek label for ${category.id}', (tester) async {
      await mount(tester, makeRule(categoryId: category.id));

      final label = visibleTexts(tester)[1];
      expect(label, matches(RegExp(r'^[Α-Ωα-ωΆ-ώ -]+$')));
      expect(label, isNot(noAssociation));
      expect(find.textContaining(category.id), findsNothing);
    });
  }

  testWidgets('distinguishes no association from uncategorized', (
    tester,
  ) async {
    await mount(tester, makeRule(categoryId: null));
    expect(find.text(noAssociation), findsOneWidget);
    expect(find.text('Χωρίς κατηγορία'), findsNothing);

    await mount(tester, makeRule(categoryId: 'uncategorized'));
    expect(find.text('Χωρίς κατηγορία'), findsOneWidget);
    expect(find.text(noAssociation), findsNothing);
  });

  for (final (radius, expected) in [
    (100.0, '100 μέτρα'),
    (1.0, '1 μέτρο'),
    (1500.0, '1500 μέτρα'),
    (75.5, '75,5 μέτρα'),
    (100.05, '100,05 μέτρα'),
    (33.333333, '33,333333 μέτρα'),
  ]) {
    testWidgets('displays a radius of $radius exactly', (tester) async {
      await mount(tester, makeRule(radius: radius));

      expect(find.text('Ακτίνα: $expected'), findsOneWidget);
    });
  }

  for (final (isEnabled, status, other) in [
    (true, 'Ενεργή', 'Ανενεργή'),
    (false, 'Ανενεργή', 'Ενεργή'),
  ]) {
    testWidgets('announces the $status status as part of one item', (
      tester,
    ) async {
      await mount(tester, makeRule(isEnabled: isEnabled));

      expect(find.text(status), findsOneWidget);
      expect(find.text(other), findsNothing);
      // Exact match: the icon adds nothing and no text is repeated.
      expect(
        tester.getSemantics(find.text(status)),
        isSemantics(
          label: 'Στέκι Δοκιμής\nΚαφές\nΑκτίνα: 100 μέτρα\n$status',
          hasTapAction: false,
          isButton: false,
        ),
      );
    });

    testWidgets('keeps the $status card readable by contrast', (tester) async {
      await mount(tester, makeRule(isEnabled: isEnabled));

      await expectLater(tester, meetsGuideline(textContrastGuideline));
    });
  }

  testWidgets('wraps a long label at a narrow width', (tester) async {
    await tester.binding.setSurfaceSize(const Size(280, 600));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await mount(tester, makeRule());
    final singleLine = tester.getSize(find.text('Στέκι Δοκιμής')).height;

    await mount(tester, makeRule(label: longLabel, isEnabled: false));

    expect(
      tester.getSize(find.text(longLabel)).height,
      greaterThan(singleLine),
    );
    expectNothingClipped(tester);
  });

  for (final scale in [2.0, 3.0]) {
    testWidgets('grows with text scaled to $scale', (tester) async {
      await tester.binding.setSurfaceSize(const Size(320, 800));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final rule = makeRule(
        label: longLabel,
        categoryId: null,
        radius: 75.5,
        isEnabled: false,
      );
      await mount(tester, rule);
      final normalHeight = tester.getSize(card).height;

      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await mount(tester, rule);

      expect(tester.getSize(card).height, greaterThan(normalHeight));
      expectNothingClipped(tester);
    });
  }

  testWidgets('displays new values when the rule changes', (tester) async {
    await mount(tester, makeRule());
    await mount(
      tester,
      makeRule(
        label: 'Αγορά Δοκιμής',
        categoryId: 'supermarket',
        radius: 60.5,
        isEnabled: false,
      ),
    );

    expect(visibleTexts(tester), [
      'Αγορά Δοκιμής',
      'Σούπερ-Μάρκετ',
      'Ακτίνα: 60,5 μέτρα',
      'Ανενεργή',
    ]);
  });

  testWidgets('does not expose coordinates or the ID', (tester) async {
    await mount(tester, makeRule());

    final content = [
      ...visibleTexts(tester),
      tester.getSemantics(find.text('Στέκι Δοκιμής')).label,
    ].join(' ');
    for (final hidden in ['12.3', '12,3', '45.6', '45,6', 'internal-id']) {
      expect(content, isNot(contains(hidden)));
    }
  });

  testWidgets('uses the Ovolo card surface', (tester) async {
    await mount(tester, makeRule());

    final container = tester.widget<Container>(
      find.descendant(of: card, matching: find.byType(Container)).first,
    );
    final decoration = container.decoration! as BoxDecoration;
    expect(decoration.color, OvoloColors.surface);
    expect(decoration.border, Border.all(color: OvoloColors.border));
    expect(decoration.borderRadius, BorderRadius.circular(16));
  });
}
