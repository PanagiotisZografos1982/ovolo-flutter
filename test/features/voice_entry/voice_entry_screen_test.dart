import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ovolo/core/theme/ovolo_theme.dart';
import 'package:ovolo/core/widgets/ovolo_button.dart';
import 'package:ovolo/features/voice_entry/voice_entry_screen.dart';
import 'package:ovolo/features/voice_entry/widgets/voice_microphone_button.dart';
import 'package:ovolo/features/voice_entry/widgets/voice_transcript.dart';

void main() {
  final microphone = find.byType(VoiceMicrophoneButton);
  final edit = find.widgetWithText(OvoloButton, 'Επεξεργασία');
  final confirm = find.widgetWithText(OvoloButton, 'Επιβεβαίωση');

  Future<void> mount(
    WidgetTester tester, {
    bool listening = false,
    String transcript = 'Καφές',
    VoidCallback? onMicrophone,
    VoidCallback? onEdit,
    VoidCallback? onConfirm,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: OvoloTheme.light,
        home: VoiceEntryScreen(
          isListening: listening,
          transcript: transcript,
          onMicrophonePressed: onMicrophone,
          onEditPressed: onEdit,
          onConfirmPressed: onConfirm,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('composes the screen and follows parent updates', (tester) async {
    await mount(tester, listening: true, transcript: 'Κα');
    expect(find.widgetWithText(AppBar, 'Φωνητική καταχώρηση'), findsOneWidget);
    expect(find.widgetWithText(VoiceTranscript, 'Κα'), findsOneWidget);
    expect(find.text('Ακρόαση σε εξέλιξη…'), findsOneWidget);
    expect(
      find.descendant(of: microphone, matching: find.byIcon(Icons.stop)),
      findsOneWidget,
    );
    await mount(tester);
    expect(find.text('Σε αναμονή'), findsOneWidget);
    expect(find.text('Ακρόαση σε εξέλιξη…'), findsNothing);
    expect(find.byIcon(Icons.mic), findsOneWidget);
    expect(find.widgetWithText(VoiceTranscript, 'Καφές'), findsOneWidget);
    expect(tester.widget<OvoloButton>(edit).type, OvoloButtonType.secondary);
    expect(tester.widget<OvoloButton>(confirm).type, OvoloButtonType.primary);
  });

  for (final (description, listening, transcript) in [
    ('empty', false, ''),
    ('whitespace', false, ' \t\n'),
    ('listening', true, 'Καφές'),
  ]) {
    testWidgets('$description disables transcript actions only', (
      tester,
    ) async {
      final calls = <String>[];
      await mount(
        tester,
        listening: listening,
        transcript: transcript,
        onEdit: () => calls.add('edit'),
        onConfirm: () => calls.add('confirm'),
        onMicrophone: () => calls.add('microphone'),
      );
      for (final action in [edit, confirm]) {
        expect(
          tester.getSemantics(action),
          isSemantics(isEnabled: false, hasTapAction: false),
        );
        await tester.tap(action);
      }
      await tester.tap(microphone);
      expect(calls, ['microphone']);
    });
  }

  testWidgets('respects independently nullable callbacks', (tester) async {
    final calls = <String>[];
    await mount(tester, onEdit: () => calls.add('edit'));
    expect(
      tester.getSemantics(microphone),
      isSemantics(isEnabled: false, hasTapAction: false),
    );
    expect(
      tester.getSemantics(confirm),
      isSemantics(isEnabled: false, hasTapAction: false),
    );
    await tester.tap(edit);
    await mount(tester, onConfirm: () => calls.add('confirm'));
    expect(
      tester.getSemantics(edit),
      isSemantics(isEnabled: false, hasTapAction: false),
    );
    await tester.tap(confirm);
    expect(calls, ['edit', 'confirm']);
  });

  testWidgets(
    'long transcript wraps and actions remain reachable on a small screen',
    (tester) async {
      await tester.binding.setSurfaceSize(const Size(280, 400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final transcript = List.filled(30, 'Καφές και νερό').join(' ');
      final calls = <String>[];
      await mount(
        tester,
        transcript: transcript,
        onEdit: () => calls.add('edit'),
        onConfirm: () => calls.add('confirm'),
      );
      expect(tester.getSize(find.text(transcript)).height, greaterThan(400));
      expect(confirm.hitTestable(), findsNothing);
      for (final action in [edit, confirm]) {
        await tester.ensureVisible(action);
        expect(action.hitTestable(), findsOneWidget);
        expect(tester.getSize(action).width, 280 - 32);
        await tester.tap(action);
      }
      expect(calls, ['edit', 'confirm']);
      expect(tester.takeException(), isNull);
    },
  );
}
