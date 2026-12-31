import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'dart:ui';

enum ReceiptPhotoFailure { missing, notAnImage, failed }

/// Carries only the reason, never the photo, its path or system messages.
final class ReceiptPhotoException implements Exception {
  const ReceiptPhotoException(this.reason);

  final ReceiptPhotoFailure reason;

  @override
  String toString() => 'ReceiptPhotoException: ${reason.name}';
}

/// Writes an upright, centre-cropped PNG next to the photo, returns its path.
///
/// Tesseract ignores the EXIF rotation, so it is applied to the pixels here.
/// The default [aspectRatio] is the one the viewfinder shows. The original
/// stays in place. Fails only with [ReceiptPhotoException].
Future<String> prepareReceiptPhoto(
  String sourcePath, {
  double aspectRatio = 3 / 4,
  int maxSide = 2000,
}) async {
  assert(aspectRatio > 0 && maxSide > 0);
  final bytes = await _readPhoto(sourcePath);
  final photo = await _decodeUpright(bytes);
  final Uint8List png;
  try {
    png = await _cropToPng(photo, aspectRatio, maxSide);
  } catch (_) {
    throw const ReceiptPhotoException(ReceiptPhotoFailure.failed);
  } finally {
    photo.dispose();
  }
  // Added after the full name, so it can never be the original file.
  final preparedPath = '$sourcePath.prepared.png';
  await _writeWhole(File(preparedPath), png);
  return preparedPath;
}

Future<Uint8List> _readPhoto(String path) async {
  final file = File(path);
  try {
    if (await file.exists()) return await file.readAsBytes();
  } catch (_) {
    throw const ReceiptPhotoException(ReceiptPhotoFailure.failed);
  }
  throw const ReceiptPhotoException(ReceiptPhotoFailure.missing);
}

/// The engine applies the EXIF rotation while decoding.
Future<Image> _decodeUpright(Uint8List bytes) async {
  Codec? codec;
  try {
    codec = await instantiateImageCodec(bytes);
    return (await codec.getNextFrame()).image;
  } catch (_) {
    throw const ReceiptPhotoException(ReceiptPhotoFailure.notAnImage);
  } finally {
    codec?.dispose();
  }
}

Future<Uint8List> _cropToPng(
  Image photo,
  double aspectRatio,
  int maxSide,
) async {
  final cropWidth = min(
    photo.width,
    max(1, (photo.height * aspectRatio).round()),
  );
  final cropHeight = min(
    photo.height,
    max(1, (photo.width / aspectRatio).round()),
  );
  // Whole pixels, so text is not blurred when nothing is scaled.
  final crop = Rect.fromLTWH(
    ((photo.width - cropWidth) ~/ 2).toDouble(),
    ((photo.height - cropHeight) ~/ 2).toDouble(),
    cropWidth.toDouble(),
    cropHeight.toDouble(),
  );
  final scale = min(1.0, maxSide / max(cropWidth, cropHeight));
  final width = max(1, (cropWidth * scale).round());
  final height = max(1, (cropHeight * scale).round());

  final recorder = PictureRecorder();
  Canvas(recorder).drawImageRect(
    photo,
    crop,
    Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
    // Medium uses mipmaps, which keep thin letters when shrinking.
    Paint()..filterQuality = FilterQuality.medium,
  );
  final picture = recorder.endRecording();
  Image? prepared;
  try {
    prepared = await picture.toImage(width, height);
    final data = await prepared.toByteData(format: ImageByteFormat.png);
    return data!.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  } finally {
    prepared?.dispose();
    picture.dispose();
  }
}

/// Leaves no half-written PNG behind.
Future<void> _writeWhole(File file, Uint8List bytes) async {
  try {
    await file.writeAsBytes(bytes, flush: true);
  } catch (_) {
    try {
      await file.delete();
    } on FileSystemException {
      // Nothing was created.
    }
    throw const ReceiptPhotoException(ReceiptPhotoFailure.failed);
  }
}
