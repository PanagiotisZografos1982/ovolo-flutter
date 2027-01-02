import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ovolo/core/theme/ovolo_colors.dart';
import 'package:ovolo/core/theme/ovolo_theme.dart';
import 'package:ovolo/core/widgets/ovolo_button.dart';
import 'package:ovolo/features/voice_entry/voice_entry_screen.dart';
import 'package:ovolo/features/voice_entry/widgets/voice_microphone_button.dart';
import 'package:ovolo/features/voice_entry/widgets/voice_transcript.dart';

void main() {
  final microphone = find.byType(VoiceMicrophoneButton);
  final cancel = find.widgetWithText(OvoloButton, 'Ακύρωση');
  final edit = find.widgetWithText(OvoloButton, 'Επεξεργασία');
  final confirm = find.widgetWithText(OvoloButton, 'Επιβεβαίωση');

  Future<void> mount(
    WidgetTester tester, {
    bool listening = false,
    String transcript = 'Καφές',
    String? status,
    String? error,
    VoidCallback? onCancel,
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
          statusText: status,
          errorMessage: error,
          onCancelPressed: onCancel,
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

  testWidgets('only the status is a live region and an error replaces it', (
    tester,
  ) async {
    const status = 'Προετοιμασία μικροφώνου…';
    const error = 'Χρειάζεται άδεια μικροφώνου.';
    await mount(tester, status: status, error: '  ');
    expect(find.text('Σε αναμονή'), findsNothing);
    expect(find.bySemanticsLabel(status), findsOneWidget);
    expect(
      tester.getSemantics(find.text(status)),
      isSemantics(label: status, isLiveRegion: true),
    );
    expect(
      tester.widget<Text>(find.text(status)).style?.color,
      OvoloColors.textSecondary,
    );
    await mount(tester, status: status, transcript: 'Καφές και νερό');
    expect(
      tester.getSemantics(find.text(status)),
      isSemantics(label: status, isLiveRegion: true),
    );
    expect(
      tester.getSemantics(find.text('Καφές και νερό')),
      isSemantics(label: 'Καφές και νερό', isLiveRegion: false),
    );
    await mount(tester, status: status, error: error);
    expect(find.bySemanticsLabel(status), findsNothing);
    expect(find.bySemanticsLabel(error), findsOneWidget);
    expect(
      tester.getSemantics(find.text(error)),
      isSemantics(label: error, isLiveRegion: true),
    );
    expect(
      tester.widget<Text>(find.text(error)).style?.color,
      OvoloColors.dangerText,
    );
    await mount(tester, status: error, error: error);
    expect(find.bySemanticsLabel(error), findsOneWidget);
    expect(tester.getSemantics(find.text(error)), isSemantics(label: error));
  });

  testWidgets('cancellation is optional and independent of disabled actions', (
    tester,
  ) async {
    var taps = 0;
    await mount(tester, listening: true);
    expect(cancel, findsNothing);
    await mount(tester, status: 'Προετοιμασία…', onCancel: () => taps++);
    for (final action in [microphone, edit, confirm]) {
      expect(
        tester.getSemantics(action),
        isSemantics(isEnabled: false, hasTapAction: false),
      );
    }
    await tester.tap(cancel);
    expect(taps, 1);
    await mount(tester);
    expect(cancel, findsNothing);
  });

  testWidgets('long Greek error and cancel action scroll on a narrow screen', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(280, 400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    final error = List.filled(
      12,
      'Η αναγνώριση δεν ολοκληρώθηκε εγκαίρως.',
    ).join(' ');
    var taps = 0;
    await mount(tester, error: error, onCancel: () => taps++);
    expect(tester.getSize(find.text(error)).height, greaterThan(400));
    expect(cancel.hitTestable(), findsNothing);
    await tester.ensureVisible(find.text(error));
    expect(find.bySemanticsLabel(error), findsOneWidget);
    await tester.ensureVisible(cancel);
    expect(cancel.hitTestable(), findsOneWidget);
    await tester.tap(cancel);
    expect(taps, 1);
    await tester.ensureVisible(confirm);
    expect(confirm.hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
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
