import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ovolo/core/theme/ovolo_theme.dart';
import 'package:ovolo/core/widgets/ovolo_button.dart';
import 'package:ovolo/features/voice_entry/services/speech_recognition_service.dart';
import 'package:ovolo/features/voice_entry/services/voice_recorder.dart';
import 'package:ovolo/features/voice_entry/voice_entry_controller.dart';
import 'package:ovolo/features/voice_entry/voice_entry_page.dart';
import 'package:ovolo/features/voice_entry/voice_entry_result.dart';
import 'package:ovolo/features/voice_entry/voice_entry_screen.dart';
import 'package:ovolo/features/voice_entry/widgets/voice_microphone_button.dart';

import 'voice_fakes.dart';

void main() {
  late FakeRecorder mic;
  late FakeTranscriber asr;
  late VoiceEntryController controller;
  late GlobalKey<NavigatorState> navigator;
  late List<VoiceEntryResult> results;

  setUp(() {
    mic = FakeRecorder();
    asr = FakeTranscriber();
    navigator = GlobalKey();
    results = [];
  });

  /// Runs inside the test, so that its futures follow the test's clock.
  void createController() {
    controller = VoiceEntryController(
      service: SpeechRecognitionService(recorder: mic, transcriber: asr),
      now: () => DateTime(2027, 1, 20),
    );
    addTearDown(controller.dispose);
  }

  final microphone = find.byType(VoiceMicrophoneButton);
  final amount = find.byType(TextField);
  final confirm = find.widgetWithText(OvoloButton, 'Επιβεβαίωση');
  VoiceEntryScreen screen(WidgetTester tester) =>
      tester.widget<VoiceEntryScreen>(find.byType(VoiceEntryScreen));
  bool canConfirm(WidgetTester tester) =>
      tester.widget<OvoloButton>(confirm).onPressed != null;

  MaterialPageRoute<void> route({bool canPop = true}) => MaterialPageRoute(
    builder: (_) => PopScope(
      canPop: canPop,
      child: VoiceEntryPage(controller: controller, onConfirmed: results.add),
    ),
  );

  Future<void> open(WidgetTester tester, [Route<void>? page]) async {
    if (navigator.currentState == null) {
      createController();
      await tester.pumpWidget(
        MaterialApp(
          theme: OvoloTheme.light,
          navigatorKey: navigator,
          home: const Scaffold(body: Text('Αρχική')),
        ),
      );
    }
    unawaited(navigator.currentState!.push(page ?? route()));
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder target) async {
    await tester.ensureVisible(target);
    await tester.tap(target);
    await tester.pumpAndSettle();
  }

  Future<void> say(WidgetTester tester, String text) async {
    asr.text = text;
    await tap(tester, microphone);
    await tap(tester, microphone);
  }

  testWidgets('opening the page does not use the microphone', (tester) async {
    await open(tester);
    expect(mic.calls, isEmpty);
    expect(asr.calls, isEmpty);
    expect(find.text('Έλεγχος ποσού'), findsNothing);
    expect(canConfirm(tester), false);
  });

  testWidgets('shows recording, time and recognition', (tester) async {
    mic.permissionGate = Completer();
    asr.gate = Completer();
    await open(tester);
    await tap(tester, microphone);
    expect(find.text('Προετοιμασία μικροφώνου…'), findsOneWidget);
    expect(screen(tester).onMicrophonePressed, isNull);
    mic.permissionGate!.complete(MicrophonePermission.granted);
    await tester.pumpAndSettle();
    expect(find.text('Μιλήστε τώρα.'), findsOneWidget);
    expect(find.byIcon(Icons.stop), findsOneWidget);
    mic.controller.add(const RecorderProgress(Duration(seconds: 5)));
    await tester.pump();
    expect(find.text('0:05 / 0:30'), findsOneWidget);
    await tap(tester, microphone);
    expect(find.text('Αναγνώριση κειμένου…'), findsOneWidget);
    expect(find.text('0:05 / 0:30'), findsNothing);
    asr.gate!.complete();
    await tester.pumpAndSettle();
    expect(find.text(asr.text), findsOneWidget);
  });

  group('the amount', () {
    testWidgets('is offered but never filled in or confirmed by itself', (
      tester,
    ) async {
      await open(tester);
      await say(tester, 'Πλήρωσα 24 ευρώ και 15 λεπτά για γλάστρα');
      expect(tester.widget<TextField>(amount).controller!.text, isEmpty);
      expect(canConfirm(tester), false);
      await tap(tester, confirm);
      expect(results, isEmpty);
      await tap(tester, find.text('Χρήση 24,15 €'));
      expect(results, isEmpty);
      expect(canConfirm(tester), true);
      await tap(tester, confirm);
      expect(results.single.draft.amountCents, 2415);
    });

    testWidgets('can be corrected by the user', (tester) async {
      await open(tester);
      await say(tester, 'Πλήρωσα 24 ευρώ και 15 λεπτά');
      await tap(tester, find.text('Χρήση 24,15 €'));
      await tester.enterText(amount, '34,15');
      await tester.pumpAndSettle();
      await tap(tester, confirm);
      expect(results.single.draft.amountCents, 3415);
    });

    testWidgets('must be chosen when several were heard', (tester) async {
      await open(tester);
      await say(tester, 'Καφές 3 ευρώ και νερό 1 ευρώ');
      expect(find.textContaining('δεν είναι σαφές'), findsOneWidget);
      expect(find.text('Χρήση 3 €'), findsOneWidget);
      expect(find.text('Χρήση 1 €'), findsOneWidget);
      expect(canConfirm(tester), false);
    });

    testWidgets('must be typed when none was heard', (tester) async {
      await open(tester);
      await say(tester, 'Πήρα καφέ');
      expect(find.textContaining('Δεν βρέθηκε ποσό'), findsOneWidget);
      expect(find.textContaining('Χρήση'), findsNothing);
      for (final wrong in ['0', 'δέκα', '-5', '1,234']) {
        await tester.enterText(amount, wrong);
        await tester.pumpAndSettle();
        expect(canConfirm(tester), false, reason: wrong);
        expect(find.textContaining('έγκυρο ποσό'), findsOneWidget);
      }
      await tester.enterText(amount, '2.5');
      await tester.pumpAndSettle();
      await tap(tester, confirm);
      expect(results.single.draft.amountCents, 250);
    });

    testWidgets('needs a new confirmation after every new text', (
      tester,
    ) async {
      await open(tester);
      await say(tester, 'Πλήρωσα 5 ευρώ');
      await tap(tester, find.text('Χρήση 5 €'));
      await say(tester, 'Πλήρωσα 6 ευρώ');
      expect(canConfirm(tester), false);

      await tap(tester, find.text('Χρήση 6 €'));
      await tap(tester, find.text('Επεξεργασία'));
      await tester.enterText(find.byType(TextField).last, 'Πλήρωσα 7 ευρώ');
      await tap(tester, find.text('Αποθήκευση'));
      expect(find.text('Πλήρωσα 7 ευρώ'), findsOneWidget);
      expect(canConfirm(tester), false);

      await tap(tester, find.text('Χρήση 7 €'));
      await tap(tester, microphone);
      await tap(tester, find.text('Ακύρωση'));
      expect(find.text('Πλήρωσα 7 ευρώ'), findsOneWidget);
      expect(canConfirm(tester), false);
      expect(results, isEmpty);
    });

    testWidgets('cannot be confirmed by an old callback', (tester) async {
      await open(tester);
      await say(tester, 'Πλήρωσα 5 ευρώ');
      await tap(tester, find.text('Χρήση 5 €'));
      final old = screen(tester).onConfirmPressed!;
      await tap(tester, microphone);
      old();
      expect(results, isEmpty);
      await tap(tester, find.text('Ακύρωση'));
    });
  });

  testWidgets('cancelling the edit dialog changes nothing', (tester) async {
    await open(tester);
    await say(tester, 'Πλήρωσα 5 ευρώ');
    await tap(tester, find.text('Χρήση 5 €'));
    await tap(tester, find.text('Επεξεργασία'));
    await tester.enterText(find.byType(TextField).last, 'άλλο');
    await tap(tester, find.text('Ακύρωση'));
    expect(find.text('Πλήρωσα 5 ευρώ'), findsOneWidget);
    expect(canConfirm(tester), true);
  });

  testWidgets('a blocked permission leads to the settings', (tester) async {
    mic.permissions.add(MicrophonePermission.blocked);
    await open(tester);
    await tap(tester, microphone);
    await tap(tester, find.text('Ρυθμίσεις'));
    expect(mic.calls.last, 'settings');
    await say(tester, 'Πλήρωσα 5 ευρώ');
    expect(find.text('Ρυθμίσεις'), findsNothing);
  });

  group('leaving the page', () {
    for (final exit in ['AppBar', 'Android back', 'removeRoute']) {
      testWidgets('by $exit ends the recording and allows a new visit', (
        tester,
      ) async {
        final page = route();
        await open(tester, page);
        await tap(tester, microphone);
        mic.cancelGate = Completer();
        switch (exit) {
          case 'AppBar':
            await tester.tap(find.byType(BackButton));
          case 'Android back':
            await tester.binding.handlePopRoute();
          case 'removeRoute':
            navigator.currentState!.removeRoute(page);
        }
        await tester.pumpAndSettle();
        expect(find.text('Αρχική'), findsOneWidget);
        expect(mic.count('cancel'), 1);
        await open(tester);
        expect(screen(tester).onMicrophonePressed, isNull);
        mic.cancelGate!.complete();
        await tester.pumpAndSettle();
        expect(asr.calls.last, 'unload');
        await say(tester, 'Πλήρωσα 5 ευρώ');
        expect(find.text('Πλήρωσα 5 ευρώ'), findsOneWidget);
      });
    }

    testWidgets('forgets the text and frees the model', (tester) async {
      await open(tester);
      await say(tester, 'Πλήρωσα 5 ευρώ');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(asr.calls.last, 'unload');
      await open(tester);
      expect(find.text('Πλήρωσα 5 ευρώ'), findsNothing);
      expect(canConfirm(tester), false);
    });

    testWidgets('by an older visit does not end a newer one', (tester) async {
      final old = route();
      await open(tester, old);
      final oldMicrophone = screen(tester).onMicrophonePressed!;
      await open(tester);
      await tap(tester, microphone);
      navigator.currentState!.removeRoute(old);
      await tester.pumpAndSettle();
      oldMicrophone();
      expect(controller.state, VoiceEntryState.listening);
      expect(mic.calls, isNot(contains('cancel')));
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(mic.count('cancel'), 1);
    });
  });

  testWidgets('a rejected back or an overlay keeps the recording', (
    tester,
  ) async {
    await open(tester, route(canPop: false));
    await tap(tester, microphone);
    await tester.binding.handlePopRoute();
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pumpAndSettle();
    expect(controller.state, VoiceEntryState.listening);
  });

  testWidgets('hiding the app ends the recording', (tester) async {
    await open(tester);
    await tap(tester, microphone);
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
    await tester.pumpAndSettle();
    expect(find.textContaining('διακόπηκε'), findsOneWidget);
    expect(mic.calls.last, 'released');
    expect(asr.calls.last, 'unload');
  });

  testWidgets('is usable with large text on a narrow screen', (tester) async {
    await tester.binding.setSurfaceSize(const Size(280, 500));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await open(tester);
    await say(tester, 'Καφές 3 ευρώ και νερό 1 ευρώ');
    await tap(tester, find.text('Χρήση 3 €'));
    await tap(tester, confirm);
    expect(results.single.draft.amountCents, 300);
    expect(tester.takeException(), isNull);
    // The shared button has room for one line of 24 pixels. A label may only
    // exceed it by its empty line spacing.
    for (final label in ['Επεξεργασία', 'Χρήση 3 €', 'Επιβεβαίωση']) {
      final text = tester.element(find.text(label));
      expect(MediaQuery.textScalerOf(text).scale(24), lessThan(27));
    }
    final transcript = tester.element(find.text(asr.text));
    expect(MediaQuery.textScalerOf(transcript).scale(24), greaterThan(40));
  });

  testWidgets('meets the tap target and label guidelines', (tester) async {
    final semantics = tester.ensureSemantics();
    await open(tester);
    expect(find.bySemanticsLabel('Έναρξη ακρόασης'), findsOneWidget);
    await say(tester, 'Πλήρωσα 5 ευρώ');
    expect(
      tester.getSemantics(find.text('Έλεγχος ποσού')),
      isSemantics(isHeader: true),
    );
    await expectLater(tester, meetsGuideline(androidTapTargetGuideline));
    await expectLater(tester, meetsGuideline(labeledTapTargetGuideline));
    semantics.dispose();
  });
}
