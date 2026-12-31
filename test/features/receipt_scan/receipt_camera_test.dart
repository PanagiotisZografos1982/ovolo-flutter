import 'dart:async';

import 'package:camera/camera.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:ovolo/features/receipt_scan/receipt_camera.dart';

const _back = CameraDescription(
  name: 'back',
  lensDirection: CameraLensDirection.back,
  sensorOrientation: 90,
);
const _front = CameraDescription(
  name: 'front',
  lensDirection: CameraLensDirection.front,
  sensorOrientation: 270,
);
const _external = CameraDescription(
  name: 'external',
  lensDirection: CameraLensDirection.external,
  sensorOrientation: 0,
);

void main() {
  late List<_FakeController> controllers;
  late List<String> events;

  setUp(() {
    controllers = [];
    events = [];
  });

  DeviceReceiptCamera cameraWith({
    List<CameraDescription> cameras = const [_front, _back],
    Future<void> Function()? onInitialize,
    Future<void> Function()? onFlash,
    Future<XFile> Function()? onTakePicture,
    Future<void> Function()? onDispose,
  }) => DeviceReceiptCamera(
    findCameras: () async => cameras,
    createController:
        (description, preset, {enableAudio = true, imageFormatGroup}) {
          final controller = _FakeController(
            description,
            preset,
            enableAudio: enableAudio,
            imageFormatGroup: imageFormatGroup,
            events: events,
            onInitialize: onInitialize,
            onFlash: onFlash,
            onTakePicture: onTakePicture,
            onDispose: onDispose,
          );
          controllers.add(controller);
          return controller;
        },
  );

  Matcher failsWith(ReceiptCameraFailure reason) => throwsA(
    isA<ReceiptCameraException>()
        .having((error) => error.reason, 'reason', reason)
        .having(
          (error) => error.toString(),
          'text',
          'ReceiptCameraException: ${reason.name}',
        ),
  );

  test(
    'opens the back camera for JPEG photos without audio or flash',
    () async {
      await cameraWith().start();

      final controller = controllers.single;
      expect(controller.description, _back);
      expect(controller.resolutionPreset, ResolutionPreset.veryHigh);
      expect(controller.enableAudio, isFalse);
      expect(controller.imageFormatGroup, ImageFormatGroup.jpeg);
      expect(controller.value.flashMode, FlashMode.off);
      expect(events, ['initialize']);
    },
  );

  test('uses the first camera when there is no back one', () async {
    await cameraWith(cameras: [_external, _front]).start();

    expect(controllers.single.description, _external);
  });

  test('is unavailable without any camera', () async {
    await expectLater(
      cameraWith(cameras: []).start(),
      failsWith(ReceiptCameraFailure.unavailable),
    );
    expect(controllers, isEmpty);
  });

  test('fails when the cameras cannot be listed', () async {
    final camera = DeviceReceiptCamera(
      findCameras: () => throw StateError('private'),
    );

    await expectLater(camera.start(), failsWith(ReceiptCameraFailure.failed));
  });

  for (final (error, reason) in [
    for (final code in [
      'CameraAccessDenied',
      'CameraAccessDeniedWithoutPrompt',
      'CameraAccessRestricted',
    ])
      (CameraException(code, 'private'), ReceiptCameraFailure.permissionDenied),
    (
      CameraException('CameraPermissionsRequestOngoing', 'private'),
      ReceiptCameraFailure.failed,
    ),
    (StateError('private'), ReceiptCameraFailure.failed),
  ]) {
    final name = error is CameraException ? error.code : error.runtimeType;
    test('turns $name into ${reason.name} and closes the camera', () async {
      var broken = true;
      final camera = cameraWith(
        onInitialize: () async {
          if (broken) throw error;
        },
      );

      await expectLater(camera.start(), failsWith(reason));
      expect(events, ['initialize', 'dispose']);

      broken = false;
      await camera.start();
      expect(events, ['initialize', 'dispose', 'initialize']);
    });
  }

  test('continues when the flash cannot be turned off', () async {
    final camera = cameraWith(
      onFlash: () async => throw CameraException('setFlashModeFailed', null),
    );

    await camera.start();

    expect(await camera.takePhoto(), 'photo.jpg');
    expect(events, ['initialize']);
  });

  test('opens one camera when started twice', () async {
    final camera = cameraWith();

    await Future.wait([camera.start(), camera.start()]);

    expect(events, ['initialize']);
  });

  test('takes photos only while started', () async {
    final camera = cameraWith();

    await expectLater(
      camera.takePhoto(),
      failsWith(ReceiptCameraFailure.failed),
    );
    await camera.start();
    expect(await camera.takePhoto(), 'photo.jpg');
    await camera.stop();
    await expectLater(
      camera.takePhoto(),
      failsWith(ReceiptCameraFailure.failed),
    );
  });

  test('fails without details when the photo fails', () async {
    final camera = cameraWith(
      onTakePicture: () async => throw CameraException('IOError', 'private'),
    );
    await camera.start();

    await expectLater(
      camera.takePhoto(),
      failsWith(ReceiptCameraFailure.failed),
    );
  });

  test('stops before starting and twice after it', () async {
    final camera = cameraWith();

    await camera.stop();
    await camera.start();
    await Future.wait([camera.stop(), camera.stop()]);
    await camera.stop();

    expect(events, ['initialize', 'dispose']);
  });

  test('stops quietly when closing fails', () async {
    final camera = cameraWith(onDispose: () => throw StateError('private'));
    await camera.start();

    await camera.stop();
    await camera.start();

    expect(events, ['initialize', 'dispose', 'initialize']);
  });

  test('closes the camera when stopped while it opens', () async {
    final opening = Completer<void>();
    final camera = cameraWith(onInitialize: () => opening.future);

    final started = camera.start();
    await pumpEventQueue();
    expect(events, ['initialize']);
    final stopped = camera.stop();
    opening.complete();
    await Future.wait([started, stopped]);

    expect(events, ['initialize', 'dispose']);
    await expectLater(
      camera.takePhoto(),
      failsWith(ReceiptCameraFailure.failed),
    );
  });

  test('never opens the camera when stopped right after start', () async {
    final camera = cameraWith();

    await Future.wait([camera.start(), camera.stop()]);

    expect(events, isEmpty);
  });

  test('still reports a denial when stopped while asking', () async {
    // Android pauses the app behind the permission dialog.
    final asking = Completer<void>();
    final camera = cameraWith(onInitialize: () => asking.future);

    final started = expectLater(
      camera.start(),
      failsWith(ReceiptCameraFailure.permissionDenied),
    );
    await pumpEventQueue();
    final stopped = camera.stop();
    asking.completeError(CameraException('CameraAccessDenied', null));

    await Future.wait([started, stopped]);
    expect(events, ['initialize', 'dispose']);
  });

  test('starts again only after the old camera has closed', () async {
    final closing = Completer<void>();
    final camera = cameraWith(onDispose: () => closing.future);
    await camera.start();

    final stopped = camera.stop();
    final restarted = camera.start();
    await pumpEventQueue();
    expect(events, ['initialize', 'dispose']);

    closing.complete();
    await Future.wait([stopped, restarted]);
    expect(events, ['initialize', 'dispose', 'initialize']);
    expect(await camera.takePhoto(), 'photo.jpg');
  });

  testWidgets('covers a 3:4 frame from the centre without distortion', (
    tester,
  ) async {
    final camera = cameraWith();
    await camera.start();

    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: SizedBox(
            key: const Key('frame'),
            width: 300,
            height: 400,
            child: camera.buildPreview(),
          ),
        ),
      ),
    );

    final frame = tester.getRect(find.byKey(const Key('frame')));
    final picture = tester.getRect(find.byKey(_FakeController.previewKey));
    // The 1920x1080 camera picture is 9:16 when the device is upright.
    expect(picture.width, moreOrLessEquals(300));
    expect(picture.height, moreOrLessEquals(300 * 16 / 9));
    expect(picture.center.dx, moreOrLessEquals(frame.center.dx));
    expect(picture.center.dy, moreOrLessEquals(frame.center.dy));
  });

  testWidgets('shows an empty preview before start and after stop', (
    tester,
  ) async {
    final camera = cameraWith();

    await tester.pumpWidget(camera.buildPreview());
    expect(find.byType(CameraPreview), findsNothing);

    await camera.start();
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: camera.buildPreview(),
      ),
    );
    expect(find.byType(CameraPreview), findsOneWidget);

    await camera.stop();
    await tester.pumpWidget(camera.buildPreview());
    expect(find.byType(CameraPreview), findsNothing);
    expect(tester.takeException(), isNull);
  });
}

/// Replaces every call that would reach the camera platform.
class _FakeController extends CameraController {
  _FakeController(
    super.description,
    super.resolutionPreset, {
    super.enableAudio,
    super.imageFormatGroup,
    required this.events,
    this.onInitialize,
    this.onFlash,
    this.onTakePicture,
    this.onDispose,
  });

  static const previewKey = Key('camera picture');

  final List<String> events;
  final Future<void> Function()? onInitialize;
  final Future<void> Function()? onFlash;
  final Future<XFile> Function()? onTakePicture;
  final Future<void> Function()? onDispose;

  @override
  Future<void> initialize() async {
    events.add('initialize');
    await onInitialize?.call();
    value = value.copyWith(
      isInitialized: true,
      previewSize: const Size(1920, 1080),
    );
  }

  @override
  Future<void> setFlashMode(FlashMode mode) async {
    await onFlash?.call();
    value = value.copyWith(flashMode: mode);
  }

  @override
  Future<XFile> takePicture() async =>
      await onTakePicture?.call() ?? XFile('photo.jpg');

  @override
  Widget buildPreview() => const SizedBox.expand(key: previewKey);

  @override
  Future<void> dispose() async {
    events.add('dispose');
    await onDispose?.call();
    await super.dispose();
  }
}
