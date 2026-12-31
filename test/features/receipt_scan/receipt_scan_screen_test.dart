import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ovolo/core/theme/ovolo_theme.dart';
import 'package:ovolo/features/receipt_scan/receipt_camera.dart';
import 'package:ovolo/features/receipt_scan/receipt_photo.dart';
import 'package:ovolo/features/receipt_scan/receipt_scan_screen.dart';
import 'package:ovolo/features/receipt_scan/receipt_text_recognizer.dart';
import 'package:ovolo/features/receipt_scan/widgets/shutter_button.dart';
import 'package:path/path.dart';

const _previewKey = Key('preview');

/// Behaves like the real one: a stop cancels a start that is still running.
class _FakeCamera implements ReceiptCamera {
  _FakeCamera(this.photo);

  final File photo;
  int starts = 0;
  int stops = 0;
  int photos = 0;
  bool open = false;
  ReceiptCameraFailure? startFailure;
  bool photoFails = false;

  // When set, the call waits until the test completes them.
  Completer<void>? startGate;
  Completer<void>? photoGate;

  @override
  Future<void> start() async {
    starts++;
    final stopsBefore = stops;
    await startGate?.future;
    final failure = startFailure;
    if (failure != null) throw ReceiptCameraException(failure);
    if (stops == stopsBefore) open = true;
  }

  @override
  Widget buildPreview() =>
      open ? const SizedBox.expand(key: _previewKey) : const SizedBox.expand();

  @override
  Future<String> takePhoto() async {
    photos++;
    await photoGate?.future;
    if (photoFails) {
      throw const ReceiptCameraException(ReceiptCameraFailure.failed);
    }
    photo.writeAsStringSync('photo');
    return photo.path;
  }

  @override
  Future<void> stop() async {
    stops++;
    open = false;
  }
}

class _FakeRecognizer implements ReceiptTextRecognizer {
  final paths = <String>[];
  String text = 'ΣΥΝΟΛΟ 5,70';
  ReceiptRecognitionFailure? failure;
  Completer<void>? gate;

  @override
  Future<String> recognize(String imagePath) async {
    paths.add(imagePath);
    await gate?.future;
    final failure = this.failure;
    if (failure != null) throw ReceiptRecognitionException(failure);
    return text;
  }
}

void main() {
  const readingMessage = 'Διαβάζουμε την απόδειξη…';
  const readingFailed =
      'Δεν μπορέσαμε να διαβάσουμε τη φωτογραφία. Δοκιμάστε ξανά.';
  const tooSlow = 'Η ανάγνωση αργεί πολύ. Περιμένετε λίγο και δοκιμάστε ξανά.';
  const noText =
      'Δεν βρέθηκε κείμενο. Φωτογραφίστε την απόδειξη ίσια και με καλό φως.';
  const cameraMessages = {
    ReceiptCameraFailure.permissionDenied:
        'Δεν έχουμε άδεια για την κάμερα. '
        'Επιτρέψτε την από τις ρυθμίσεις του κινητού.',
    ReceiptCameraFailure.unavailable: 'Δεν βρέθηκε κάμερα σε αυτή τη συσκευή.',
    ReceiptCameraFailure.failed: 'Η κάμερα δεν άνοιξε. Δοκιμάστε ξανά.',
  };

  final screen = find.byType(ReceiptScanScreen);
  final shutter = find.byType(ShutterButton);
  final retry = find.text('Δοκιμή ξανά');
  final manual = find.text('Χειροκίνητη καταχώρηση');

  late Directory folder;
  late File photo;
  late File prepared;
  late _FakeCamera camera;
  late _FakeRecognizer recognizer;
  late List<String> recognized;
  late int manualCalls;
  late int prepareCalls;
  late bool prepareFails;
  Completer<void>? prepareGate;

  setUp(() {
    folder = Directory.systemTemp.createTempSync('ovolo_scan_test');
    photo = File(join(folder.path, 'photo.jpg'));
    prepared = File(join(folder.path, 'prepared.png'));
    camera = _FakeCamera(photo);
    recognizer = _FakeRecognizer();
    recognized = [];
    manualCalls = 0;
    prepareCalls = 0;
    prepareFails = false;
    prepareGate = null;
  });

  tearDown(() => folder.deleteSync(recursive: true));

  Future<String> preparePhoto(String path) async {
    prepareCalls++;
    expect(path, photo.path);
    await prepareGate?.future;
    if (prepareFails) {
      throw const ReceiptPhotoException(ReceiptPhotoFailure.notAnImage);
    }
    prepared.writeAsStringSync('png');
    return prepared.path;
  }

  void expectNoFiles() => expect(folder.listSync(), isEmpty);

  /// Opens the screen on top of a home page, as the app will.
  Future<void> open(WidgetTester tester, {double textScale = 1}) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: OvoloTheme.light,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(textScaler: TextScaler.linear(textScale)),
          child: child!,
        ),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => Navigator.push<void>(
                context,
                MaterialPageRoute(
                  builder: (_) => ReceiptScanScreen(
                    camera: camera,
                    recognizer: recognizer,
                    onRecognized: recognized.add,
                    onManual: () => manualCalls++,
                    preparePhoto: preparePhoto,
                  ),
                ),
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  Future<void> shoot(WidgetTester tester) async {
    await tester.tap(shutter);
    await tester.pumpAndSettle();
  }

  Future<void> goBack(WidgetTester tester) async {
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();
    expect(screen, findsNothing);
  }

  bool shutterEnabled(WidgetTester tester) =>
      tester.widget<ShutterButton>(shutter).onPressed != null;

  void hideApp(WidgetTester tester) {
    for (final state in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
  }

  void showApp(WidgetTester tester) {
    for (final state in [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(state);
    }
  }

  void expectFailure(WidgetTester tester, String message) {
    expect(find.text(message), findsOneWidget);
    expect(
      tester.getSemantics(find.text(message)),
      isSemantics(isLiveRegion: true),
    );
    expect(retry, findsOneWidget);
    expect(manual, findsOneWidget);
    expect(recognized, isEmpty);
    expect(camera.open, isFalse);
    expectNoFiles();
  }

  testWidgets('opens the shutter only when the camera is ready', (
    tester,
  ) async {
    camera.startGate = Completer();
    await open(tester);

    expect(find.text('Σάρωση απόδειξης'), findsOneWidget);
    expect(shutterEnabled(tester), isFalse);
    expect(find.byKey(_previewKey), findsNothing);

    camera.startGate!.complete();
    await tester.pumpAndSettle();

    expect(shutterEnabled(tester), isTrue);
    expect(find.byKey(_previewKey), findsOneWidget);
    expect(camera.starts, 1);
  });

  testWidgets('hands over the text of the prepared photo once', (tester) async {
    recognizer.gate = Completer();
    await open(tester);
    await shoot(tester);

    expect(shutterEnabled(tester), isFalse);
    expect(
      tester.getSemantics(find.text(readingMessage)),
      isSemantics(isLiveRegion: true),
    );
    expect(find.byKey(_previewKey), findsNothing);
    expect(camera.open, isFalse);
    expect(recognized, isEmpty);

    recognizer.gate!.complete();
    await tester.pumpAndSettle();

    expect(recognized, ['ΣΥΝΟΛΟ 5,70']);
    expect(recognizer.paths, [prepared.path]);
    expect(shutterEnabled(tester), isFalse);
    expectNoFiles();
  });

  testWidgets('a double tap takes one photo', (tester) async {
    await open(tester);

    // No pump in between, so the shutter is still open for the second tap.
    await tester.tap(shutter);
    await tester.tap(shutter);
    await tester.pumpAndSettle();

    expect(camera.photos, 1);
    expect(recognized, hasLength(1));
  });

  for (final MapEntry(key: reason, value: message) in cameraMessages.entries) {
    testWidgets('explains a camera failure and can retry (${reason.name})', (
      tester,
    ) async {
      camera.startFailure = reason;
      await open(tester);
      expectFailure(tester, message);

      camera.startFailure = null;
      await tester.tap(retry);
      await tester.pumpAndSettle();
      expect(find.text(message), findsNothing);
      expect(find.byKey(_previewKey), findsOneWidget);

      await shoot(tester);
      expect(recognized, hasLength(1));
    });
  }

  testWidgets('explains a failed photo and can retry', (tester) async {
    camera.photoFails = true;
    await open(tester);
    await shoot(tester);
    expectFailure(tester, readingFailed);
    expect(prepareCalls, 0);

    camera.photoFails = false;
    await tester.tap(retry);
    await tester.pumpAndSettle();
    await shoot(tester);
    expect(recognized, hasLength(1));
    expectNoFiles();
  });

  testWidgets('never reads a photo that could not be prepared', (tester) async {
    prepareFails = true;
    await open(tester);
    await shoot(tester);

    expectFailure(tester, readingFailed);
    expect(recognizer.paths, isEmpty);
  });

  for (final (reason, message) in [
    (ReceiptRecognitionFailure.failed, readingFailed),
    (ReceiptRecognitionFailure.timeout, tooSlow),
    (ReceiptRecognitionFailure.busy, tooSlow),
  ]) {
    testWidgets('explains a reading failure and can retry (${reason.name})', (
      tester,
    ) async {
      recognizer.failure = reason;
      await open(tester);
      await shoot(tester);
      expectFailure(tester, message);

      recognizer.failure = null;
      await tester.tap(retry);
      await tester.pumpAndSettle();
      await shoot(tester);
      expect(recognized, hasLength(1));
      expectNoFiles();
    });
  }

  for (final text in ['', ' \n\t', '--- .,* €']) {
    testWidgets('does not hand over text without letters or digits ("$text")', (
      tester,
    ) async {
      recognizer.text = text;
      await open(tester);
      await shoot(tester);
      expectFailure(tester, noText);
    });
  }

  for (final text in ['ώ', '7']) {
    testWidgets('one letter or digit is text ("$text")', (tester) async {
      recognizer.text = text;
      await open(tester);
      await shoot(tester);
      expect(recognized, [text]);
    });
  }

  testWidgets('survives a file that cannot be deleted', (tester) async {
    // A folder in the PNG's place makes the deletion fail.
    recognizer.gate = Completer();
    recognizer.failure = ReceiptRecognitionFailure.timeout;
    await open(tester);
    await shoot(tester);
    prepared.deleteSync();
    Directory(prepared.path).createSync();
    recognizer.gate!.complete();
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text(tooSlow), findsOneWidget);
    expect(photo.existsSync(), isFalse);
  });

  testWidgets('manual entry is offered after a failure', (tester) async {
    camera.startFailure = ReceiptCameraFailure.unavailable;
    await open(tester);
    await tester.tap(manual);
    await tester.pumpAndSettle();
    expect(manualCalls, 1);
    expect(recognized, isEmpty);
  });

  testWidgets('back stops the camera, also while it is opening', (
    tester,
  ) async {
    camera.startGate = Completer();
    await open(tester);
    await goBack(tester);
    camera.startGate!.complete();
    await tester.pumpAndSettle();

    expect(camera.stops, 1);
    expect(camera.open, isFalse);
    expect(tester.takeException(), isNull);
  });

  testWidgets('back while capturing waits for the photo and deletes it', (
    tester,
  ) async {
    camera.photoGate = Completer();
    await open(tester);
    await shoot(tester);
    await goBack(tester);
    // Closing the camera now could lose the path of the photo.
    expect(camera.stops, 0);

    camera.photoGate!.complete();
    await tester.pumpAndSettle();

    expect(camera.photos, 1);
    expect(camera.open, isFalse);
    expect(prepareCalls, 0);
    expect(recognizer.paths, isEmpty);
    expect(recognized, isEmpty);
    expectNoFiles();
    expect(tester.takeException(), isNull);
  });

  testWidgets('back while preparing deletes both files and does not read', (
    tester,
  ) async {
    prepareGate = Completer();
    await open(tester);
    await shoot(tester);
    await goBack(tester);
    expect(photo.existsSync(), isTrue);

    prepareGate!.complete();
    await tester.pumpAndSettle();

    expect(prepareCalls, 1);
    expect(recognizer.paths, isEmpty);
    expect(recognized, isEmpty);
    expectNoFiles();
    expect(tester.takeException(), isNull);
  });

  testWidgets('back while reading ignores the text and deletes both files', (
    tester,
  ) async {
    recognizer.gate = Completer();
    await open(tester);
    await shoot(tester);
    await goBack(tester);

    recognizer.gate!.complete();
    await tester.pumpAndSettle();

    expect(recognizer.paths, hasLength(1));
    expect(recognized, isEmpty);
    expectNoFiles();
    expect(tester.takeException(), isNull);
  });

  testWidgets('stops in the background and starts again on return', (
    tester,
  ) async {
    await open(tester);
    hideApp(tester);
    expect(camera.open, isFalse);
    expect(camera.stops, 1);

    showApp(tester);
    await tester.pumpAndSettle();
    expect(camera.starts, 2);
    expect(find.byKey(_previewKey), findsOneWidget);

    await shoot(tester);
    expect(recognized, hasLength(1));
  });

  testWidgets('a reading finishes in the background without a new start', (
    tester,
  ) async {
    recognizer.gate = Completer();
    await open(tester);
    await shoot(tester);
    hideApp(tester);
    showApp(tester);
    await tester.pumpAndSettle();
    expect(camera.starts, 1);

    recognizer.gate!.complete();
    await tester.pumpAndSettle();
    expect(recognized, hasLength(1));
  });

  testWidgets('hiding the app while capturing does not cut the photo off', (
    tester,
  ) async {
    camera.photoGate = Completer();
    await open(tester);
    await shoot(tester);
    hideApp(tester);
    expect(camera.stops, 0);

    camera.photoGate!.complete();
    showApp(tester);
    await tester.pumpAndSettle();
    expect(camera.stops, 1);
    expect(camera.starts, 1);
    expect(recognized, hasLength(1));
  });

  testWidgets('the permission dialog does not start the camera twice', (
    tester,
  ) async {
    camera.startGate = Completer();
    await open(tester);
    hideApp(tester);
    showApp(tester);
    await tester.pumpAndSettle();
    expect(camera.starts, 1);
    expect(camera.stops, 0);

    camera.startGate!.complete();
    await tester.pumpAndSettle();
    expect(camera.starts, 1);
    expect(find.byKey(_previewKey), findsOneWidget);
  });

  // Android may deliver the answer before or after the app is back.
  for (final answerFirst in [true, false]) {
    testWidgets('a denied permission is not requested again '
        '(answer first: $answerFirst)', (tester) async {
      camera.startGate = Completer();
      camera.startFailure = ReceiptCameraFailure.permissionDenied;
      await open(tester);
      hideApp(tester);
      if (answerFirst) {
        camera.startGate!.complete();
        await tester.idle();
        showApp(tester);
      } else {
        showApp(tester);
        camera.startGate!.complete();
      }
      await tester.pumpAndSettle();
      expectFailure(
        tester,
        cameraMessages[ReceiptCameraFailure.permissionDenied]!,
      );

      hideApp(tester);
      showApp(tester);
      await tester.pumpAndSettle();
      expect(camera.starts, 1);
    });
  }

  testWidgets('a camera that opens in the background is closed until return', (
    tester,
  ) async {
    camera.startGate = Completer();
    await open(tester);
    hideApp(tester);
    camera.startGate!.complete();
    await tester.idle();
    expect(camera.open, isFalse);
    expect(camera.stops, 1);

    showApp(tester);
    await tester.pumpAndSettle();
    expect(camera.starts, 2);
    expect(find.byKey(_previewKey), findsOneWidget);
  });

  testWidgets('stays upright while open and frees the rotation after', (
    tester,
  ) async {
    final orientations = <Object?>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'SystemChrome.setPreferredOrientations') {
        orientations.add(call.arguments);
      }
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );

    await open(tester);
    expect(orientations, [
      ['DeviceOrientation.portraitUp'],
    ]);

    await goBack(tester);
    expect(orientations, hasLength(2));
    expect(
      orientations.last,
      unorderedEquals(DeviceOrientation.values.map((value) => '$value')),
    );
  });

  testWidgets('fits 320x568 with large text in every state', (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 568);
    addTearDown(tester.view.reset);
    recognizer.gate = Completer();
    recognizer.text = '';

    await open(tester, textScale: 2);
    expect(tester.takeException(), isNull);
    expect(tester.getSize(find.byKey(_previewKey)).height, greaterThan(100));

    await shoot(tester);
    expect(find.text(readingMessage), findsOneWidget);
    expect(tester.takeException(), isNull);

    recognizer.gate!.complete();
    await tester.pumpAndSettle();
    expect(find.text(noText), findsOneWidget);
    await tester.ensureVisible(manual);
    await tester.pumpAndSettle();
    await tester.tap(manual);
    expect(manualCalls, 1);
    expect(tester.takeException(), isNull);
  });
}
