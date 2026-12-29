import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ovolo/core/theme/ovolo_theme.dart';
import 'package:ovolo/features/voice_entry/widgets/voice_transcript.dart';

void main() {
  const heading = 'Αναγνωρισμένο κείμενο';
  const placeholder = 'Δεν έχει αναγνωριστεί κείμενο ακόμη.';

  Future<void> mount(
    WidgetTester tester,
    String transcript, {
    double width = 320,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: OvoloTheme.light,
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: width,
              child: VoiceTranscript(transcript: transcript),
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('renders the heading and supplied text with one label each', (
    tester,
  ) async {
    const transcript = 'Καφές\nκαι νερό';
    await mount(tester, transcript);
    expect(find.text(heading), findsOneWidget);
    expect(find.text(transcript), findsOneWidget);
    expect(find.bySemanticsLabel(heading), findsOneWidget);
    expect(
      tester.getSemantics(find.bySemanticsLabel(heading)),
      isSemantics(label: heading, isHeader: true),
    );
    expect(find.bySemanticsLabel(transcript), findsOneWidget);
  });

  for (final (description, input) in [
    ('empty', ''),
    ('whitespace-only', ' \t\n '),
  ]) {
    testWidgets('shows the accessible placeholder for $description input', (
      tester,
    ) async {
      await mount(tester, input);
      expect(find.text(placeholder), findsOneWidget);
      expect(find.bySemanticsLabel(placeholder), findsOneWidget);
    });
  }

  testWidgets('updates when the parent supplies a new transcript', (
    tester,
  ) async {
    await mount(tester, '');
    await mount(tester, 'Καφές');
    expect(find.text(placeholder), findsNothing);
    expect(find.text('Καφές'), findsOneWidget);
    await mount(tester, 'Καφές και νερό');
    expect(find.text('Καφές'), findsNothing);
    expect(find.text('Καφές και νερό'), findsOneWidget);
  });

  testWidgets('wraps long text and grows vertically in a narrow layout', (
    tester,
  ) async {
    const width = 180.0;
    const short = 'Καφές';
    final long = List.filled(6, 'Καφές και νερό').join(' ');
    final container = find.descendant(
      of: find.byType(VoiceTranscript),
      matching: find.byType(Container),
    );
    await mount(tester, short, width: width);
    final shortHeight = tester.getSize(container).height;
    final lineHeight = tester.getSize(find.text(short)).height;
    await mount(tester, long, width: width);
    final bounds = tester.getRect(container);
    final textBounds = tester.getRect(find.text(long));
    expect(bounds.width, width);
    expect(bounds.height, greaterThan(shortHeight));
    expect(textBounds.height, greaterThan(lineHeight));
    expect(bounds.contains(textBounds.topLeft), isTrue);
    expect(bounds.contains(textBounds.bottomRight), isTrue);
    expect(tester.takeException(), isNull);
  });
}
