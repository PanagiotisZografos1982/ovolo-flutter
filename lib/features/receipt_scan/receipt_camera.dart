import 'package:camera/camera.dart';
import 'package:material_ui/material_ui.dart';

/// The camera as the scan screen sees it, so the screen can be tested without
/// one. Methods fail only with [ReceiptCameraException].
abstract interface class ReceiptCamera {
  /// Completes without an open camera if [stop] is called in the meantime.
  Future<void> start();

  /// Fills its space with the live picture, or stays empty when not started.
  /// Call it again after [start] and [stop].
  Widget buildPreview();

  /// Returns the path of the photo file.
  Future<String> takePhoto();

  /// Never fails and can be called at any time. [start] works again after it.
  Future<void> stop();
}

enum ReceiptCameraFailure { permissionDenied, unavailable, failed }

/// Carries only the reason, never paths or package messages.
final class ReceiptCameraException implements Exception {
  const ReceiptCameraException(this.reason);

  final ReceiptCameraFailure reason;

  @override
  String toString() => 'ReceiptCameraException: ${reason.name}';
}

typedef CreateCameraController = CameraController Function(
  CameraDescription description,
  ResolutionPreset resolutionPreset, {
  bool enableAudio,
  ImageFormatGroup? imageFormatGroup,
});

/// Uses the device camera, preferably the back one.
final class DeviceReceiptCamera implements ReceiptCamera {
  DeviceReceiptCamera({
    this._findCameras = availableCameras,
    this._createController = CameraController.new,
  });

  // The first comes from Android, the other two only from iOS.
  static const _deniedCodes = {
    'CameraAccessDenied',
    'CameraAccessDeniedWithoutPrompt',
    'CameraAccessRestricted',
  };

  final Future<List<CameraDescription>> Function() _findCameras;
  final CreateCameraController _createController;

  CameraController? _controller;
  int _stopCount = 0;

  // Opening and closing run one at a time, because on Android closing one
  // camera closes every open one.
  Future<void> _lastOperation = Future.value();

  Future<void> _enqueue(Future<void> Function() operation) {
    final result = _lastOperation.then((_) => operation());
    _lastOperation = result.then((_) {}, onError: (_) {});
    return result;
  }

  @override
  Future<void> start() {
    final stopCount = _stopCount;
    return _enqueue(() => _open(stopCount));
  }

  Future<void> _open(int stopCount) async {
    if (_controller != null || stopCount != _stopCount) return;

    CameraController? controller;
    try {
      final cameras = await _findCameras();
      if (stopCount != _stopCount) return;
      if (cameras.isEmpty) {
        throw const ReceiptCameraException(ReceiptCameraFailure.unavailable);
      }
      controller = _createController(
        cameras.firstWhere(
          (camera) => camera.lensDirection == CameraLensDirection.back,
          orElse: () => cameras.first,
        ),
        ResolutionPreset.veryHigh,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.jpeg,
      );
      await controller.initialize();
      await _turnFlashOff(controller);
    } catch (error) {
      await _close(controller);
      throw _withoutDetails(error);
    }

    if (stopCount == _stopCount) {
      _controller = controller;
    } else {
      await _close(controller);
    }
  }

  Future<void> _turnFlashOff(CameraController controller) async {
    try {
      await controller.setFlashMode(FlashMode.off);
    } catch (_) {
      // Some devices have no flash to turn off.
    }
  }

  @override
  Widget buildPreview() {
    final controller = _controller;
    if (controller == null) return const SizedBox.expand();
    return SizedBox.expand(
      child: FittedBox(
        fit: BoxFit.cover,
        clipBehavior: Clip.hardEdge,
        // Only the width is fixed: CameraPreview picks the height from the
        // camera's proportions, also when the device turns.
        child: SizedBox(
          width: controller.value.previewSize!.shortestSide,
          child: CameraPreview(controller),
        ),
      ),
    );
  }

  @override
  Future<String> takePhoto() async {
    try {
      final controller = _controller;
      if (controller != null) return (await controller.takePicture()).path;
    } catch (error) {
      throw _withoutDetails(error);
    }
    throw const ReceiptCameraException(ReceiptCameraFailure.failed);
  }

  @override
  Future<void> stop() {
    _stopCount++;
    final controller = _controller;
    _controller = null;
    return _enqueue(() => _close(controller));
  }

  Future<void> _close(CameraController? controller) async {
    try {
      await controller?.dispose();
    } catch (_) {
      // Nothing more can be done, and the caller is already leaving.
    }
  }

  /// The original error may contain private data, so it is dropped.
  static ReceiptCameraException _withoutDetails(Object error) =>
      switch (error) {
        ReceiptCameraException() => error,
        CameraException(:final code) when _deniedCodes.contains(code) =>
          const ReceiptCameraException(ReceiptCameraFailure.permissionDenied),
        _ => const ReceiptCameraException(ReceiptCameraFailure.failed),
      };
}
