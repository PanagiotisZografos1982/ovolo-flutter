import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:ovolo/features/receipt_scan/receipt_photo.dart';
import 'package:path/path.dart' as p;

const _red = Color(0xFFFF0000);
const _green = Color(0xFF00FF00);
const _blue = Color(0xFF0000FF);
const _white = Color(0xFFFFFFFF);

/// Synthetic 32x24 JPEG with EXIF orientation 6. Upright it is 24x32, with
/// the top half red and the bottom half blue.
const _rotatedJpeg =
    '/9j/4AAQSkZJRgABAQAAAQABAAD/4QAiRXhpZgAATU0AKgAAAAgAAQESAAMAAAABAAYAAAAAAA'
    'D/2wBDAA0JCgsKCA0LCgsODg0PEyAVExISEyccHhcgLikxMC4pLSwzOko+MzZGNywtQFdBRkxO'
    'UlNSMj5aYVpQYEpRUk//2wBDAQ4ODhMREyYVFSZPNS01T09PT09PT09PT09PT09PT09PT09PT0'
    '9PT09PT09PT09PT09PT09PT09PT09PT09PT0//wAARCAAYACADAREAAhEBAxEB/8QAFgABAQEA'
    'AAAAAAAAAAAAAAAAAAUG/8QAFBABAAAAAAAAAAAAAAAAAAAAAP/EABYBAQEBAAAAAAAAAAAAAA'
    'AAAAAHBf/EABQRAQAAAAAAAAAAAAAAAAAAAAD/2gAMAwEAAhEDEQA/AM+xlJAQliSoBdR1VQEJ'
    'YkqAXUdVUBCWJKgH/9k=';

/// Stands in for a disk that fills up while the PNG is written.
class _FullDiskFile extends Fake implements File {
  _FullDiskFile(this._real);

  final File _real;

  @override
  Future<File> writeAsBytes(
    List<int> bytes, {
    FileMode mode = FileMode.write,
    bool flush = false,
  }) async {
    await _real.writeAsBytes(bytes.sublist(0, bytes.length ~/ 2));
    throw FileSystemException('disk full', _real.path);
  }

  @override
  Future<FileSystemEntity> delete({bool recursive = false}) => _real.delete();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory directory;
  late String sourcePath;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('ovolo_photo_test');
    sourcePath = p.join(directory.path, 'receipt.jpg');
  });
  tearDown(() async {
    // Windows can keep a just-written file locked for a moment.
    for (var retries = 0; ; retries++) {
      try {
        directory.deleteSync(recursive: true);
        return;
      } on FileSystemException {
        if (retries == 20) rethrow;
        await Future<void>.delayed(const Duration(milliseconds: 50));
      }
    }
  });

  /// Saves a photo filled with [background] and the given coloured areas.
  Future<void> savePhoto(
    int width,
    int height, {
    Color background = _white,
    Map<Rect, Color> areas = const {},
  }) async {
    final recorder = PictureRecorder();
    final canvas = Canvas(recorder)..drawColor(background, BlendMode.src);
    for (final MapEntry(key: area, value: color) in areas.entries) {
      canvas.drawRect(area, Paint()..color = color);
    }
    final picture = recorder.endRecording();
    final image = await picture.toImage(width, height);
    final png = await image.toByteData(format: ImageByteFormat.png);
    File(sourcePath).writeAsBytesSync(png!.buffer.asUint8List());
    image.dispose();
    picture.dispose();
  }

  Future<({int width, int height, ByteData pixels})> open(String path) async {
    final codec = await instantiateImageCodec(File(path).readAsBytesSync());
    final image = (await codec.getNextFrame()).image;
    final result = (
      width: image.width,
      height: image.height,
      pixels: (await image.toByteData())!,
    );
    image.dispose();
    codec.dispose();
    return result;
  }

  void expectPixel(
    ({int width, int height, ByteData pixels}) image,
    int x,
    int y,
    Color color,
  ) {
    final rgba = image.pixels.getUint32((y * image.width + x) * 4);
    final expected = color.toARGB32();
    for (final (name, actualShift, expectedShift) in [
      ('red', 24, 16),
      ('green', 16, 8),
      ('blue', 8, 0),
    ]) {
      expect(
        (rgba >> actualShift) & 0xFF,
        closeTo((expected >> expectedShift) & 0xFF, 8),
        reason: '$name at $x,$y',
      );
    }
  }

  Matcher failsWith(ReceiptPhotoFailure reason) => throwsA(
    isA<ReceiptPhotoException>().having(
      (error) => error.reason,
      'reason',
      reason,
    ),
  );

  List<String> savedFiles() =>
      directory.listSync().map((file) => p.basename(file.path)).toList();

  test('cuts the sides of a landscape photo', () async {
    // The middle 30 of 80 columns stay, edged with green and blue.
    await savePhoto(
      80,
      40,
      background: _red,
      areas: {
        const Rect.fromLTWH(25, 0, 30, 40): _white,
        const Rect.fromLTWH(25, 0, 1, 40): _green,
        const Rect.fromLTWH(54, 0, 1, 40): _blue,
      },
    );

    final prepared = await open(await prepareReceiptPhoto(sourcePath));

    expect((prepared.width, prepared.height), (30, 40));
    expectPixel(prepared, 0, 20, _green);
    expectPixel(prepared, 1, 20, _white);
    expectPixel(prepared, 28, 20, _white);
    expectPixel(prepared, 29, 20, _blue);
  });

  test('cuts the top and bottom of a tall photo', () async {
    // The middle 40 of 80 rows stay, edged with green and blue.
    await savePhoto(
      30,
      80,
      background: _red,
      areas: {
        const Rect.fromLTWH(0, 20, 30, 40): _white,
        const Rect.fromLTWH(0, 20, 30, 1): _green,
        const Rect.fromLTWH(0, 59, 30, 1): _blue,
      },
    );

    final prepared = await open(await prepareReceiptPhoto(sourcePath));

    expect((prepared.width, prepared.height), (30, 40));
    expectPixel(prepared, 15, 0, _green);
    expectPixel(prepared, 15, 1, _white);
    expectPixel(prepared, 15, 38, _white);
    expectPixel(prepared, 15, 39, _blue);
  });

  test('keeps a small 3:4 photo whole, without enlarging it', () async {
    await savePhoto(
      30,
      40,
      areas: {
        const Rect.fromLTWH(0, 0, 1, 1): _green,
        const Rect.fromLTWH(29, 39, 1, 1): _blue,
      },
    );

    final prepared = await open(await prepareReceiptPhoto(sourcePath));

    expect((prepared.width, prepared.height), (30, 40));
    expectPixel(prepared, 0, 0, _green);
    expectPixel(prepared, 29, 39, _blue);
  });

  test('shrinks the cropped photo to the longest allowed side', () async {
    await savePhoto(
      600,
      400,
      background: _red,
      areas: {
        const Rect.fromLTWH(150, 0, 300, 200): _green,
        const Rect.fromLTWH(150, 200, 300, 200): _blue,
      },
    );

    final prepared = await open(
      await prepareReceiptPhoto(sourcePath, maxSide: 100),
    );

    expect((prepared.width, prepared.height), (75, 100));
    expectPixel(prepared, 37, 10, _green);
    expectPixel(prepared, 37, 90, _blue);
  });

  test('limits the longest side to 2000 by default', () async {
    await savePhoto(1800, 2400);

    final prepared = await open(await prepareReceiptPhoto(sourcePath));

    expect((prepared.width, prepared.height), (1500, 2000));
  });

  test('turns a photo with EXIF rotation upright', () async {
    File(sourcePath).writeAsBytesSync(base64Decode(_rotatedJpeg));

    final prepared = await open(await prepareReceiptPhoto(sourcePath));

    expect((prepared.width, prepared.height), (24, 32));
    for (final x in [2, 21]) {
      expectPixel(prepared, x, 2, _red);
      expectPixel(prepared, x, 29, _blue);
    }
  });

  test('writes a PNG in the same folder and keeps the original', () async {
    await savePhoto(80, 40);
    final original = File(sourcePath).readAsBytesSync();

    final preparedPath = await prepareReceiptPhoto(sourcePath);

    expect(preparedPath, isNot(sourcePath));
    expect(p.dirname(preparedPath), directory.path);
    expect(File(preparedPath).readAsBytesSync().take(4), [
      0x89, 0x50, 0x4E, 0x47, // PNG signature.
    ]);
    expect(File(sourcePath).readAsBytesSync(), original);
  });

  test('rejects a file that is not an image and writes nothing', () async {
    File(sourcePath).writeAsStringSync('not an image');

    await expectLater(
      prepareReceiptPhoto(sourcePath),
      failsWith(ReceiptPhotoFailure.notAnImage),
    );
    expect(savedFiles(), ['receipt.jpg']);
  });

  test('rejects a missing file', () async {
    await expectLater(
      prepareReceiptPhoto(sourcePath),
      failsWith(ReceiptPhotoFailure.missing),
    );
    expect(savedFiles(), isEmpty);
  });

  test('removes the half-written PNG when writing fails', () async {
    await savePhoto(30, 40);

    await IOOverrides.runZoned(
      () => expectLater(
        prepareReceiptPhoto(sourcePath),
        failsWith(ReceiptPhotoFailure.failed),
      ),
      createFile: (path) {
        final file = Zone.root.run(() => File(path));
        return path == sourcePath ? file : _FullDiskFile(file);
      },
    );
    expect(savedFiles(), ['receipt.jpg']);
  });

  test('the error text does not reveal the path', () {
    expect(
      const ReceiptPhotoException(ReceiptPhotoFailure.missing).toString(),
      'ReceiptPhotoException: missing',
    );
  });
}
