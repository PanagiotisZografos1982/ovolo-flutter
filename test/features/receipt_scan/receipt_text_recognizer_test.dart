import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ovolo/features/receipt_scan/receipt_text_recognizer.dart';
import 'package:path/path.dart' as p;

void main() {
  late Directory directory;
  late String imagePath;
  late File model;

  setUp(() {
    directory = Directory.systemTemp.createTempSync('ovolo_receipt_test');
    imagePath = p.join(directory.path, 'receipt.jpg');
    File(imagePath).writeAsBytesSync([0]);
    model = File(p.join(directory.path, 'ell.traineddata'));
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

  TesseractReceiptRecognizer recognizerWith({
    required ExtractText extractText,
    Duration timeout = const Duration(seconds: 30),
  }) => TesseractReceiptRecognizer(
    extractText: extractText,
    tessdataPath: () async => directory.path,
    timeout: timeout,
  );

  Matcher failsWith(ReceiptRecognitionFailure reason) => throwsA(
    isA<ReceiptRecognitionException>().having(
      (error) => error.reason,
      'reason',
      reason,
    ),
  );

  Future<String> succeed(
    String imagePath, {
    String? language,
    Map<dynamic, dynamic>? args,
  }) async => 'ΣΥΝΟΛΟ   5,70';

  test('asks for Greek in one block and returns the text unchanged', () async {
    final calls = <(String, String?, Map<dynamic, dynamic>?)>[];
    final recognizer = recognizerWith(
      extractText: (path, {language, args}) async {
        calls.add((path, language, args));
        return ' ΣΥΝΟΛΟ   5,70\n';
      },
    );

    expect(await recognizer.recognize(imagePath), ' ΣΥΝΟΛΟ   5,70\n');
    final (path, language, args) = calls.single;
    expect(path, imagePath);
    expect(language, 'ell');
    expect(args, {'psm': '6', 'preserve_interword_spaces': '1'});
  });

  for (final (name, error) in [
    ('an exception', const FormatException('ΣΥΝΟΛΟ 5,70')),
    ('an error', StateError('ΣΥΝΟΛΟ 5,70')),
    ('its own timeout', TimeoutException('ΣΥΝΟΛΟ 5,70')),
  ]) {
    test('turns $name from the package into failed without its text', () async {
      final recognizer = recognizerWith(
        extractText: (_, {language, args}) => throw error,
      );

      await expectLater(
        recognizer.recognize(imagePath),
        throwsA(
          isA<ReceiptRecognitionException>()
              .having(
                (e) => e.reason,
                'reason',
                ReceiptRecognitionFailure.failed,
              )
              .having(
                (e) => e.toString(),
                'text',
                'ReceiptRecognitionException: failed',
              ),
        ),
      );
      // A failed call does not block the next one.
      await recognizerWith(extractText: succeed).recognize(imagePath);
    });
  }

  test('a missing image fails without calling the package', () async {
    var calls = 0;
    final recognizer = recognizerWith(
      extractText: (_, {language, args}) async {
        calls++;
        return '';
      },
    );

    await expectLater(
      recognizer.recognize(p.join(directory.path, 'missing.jpg')),
      failsWith(.failed),
    );
    expect(calls, 0);

    await recognizer.recognize(imagePath);
    expect(calls, 1);
  });

  void writeModel(int bytes) =>
      (model.openSync(mode: FileMode.write)..truncateSync(bytes)).closeSync();

  for (final (name, bytes, kept) in [
    ('deletes a half-copied model', 1000, false),
    ('keeps a complete model', TesseractReceiptRecognizer.modelBytes, true),
    ('accepts a model that is not copied yet', null, false),
  ]) {
    test('$name before calling the package', () async {
      if (bytes != null) writeModel(bytes);
      final existedAtCall = <bool>[];
      final recognizer = recognizerWith(
        extractText: (_, {language, args}) async {
          existedAtCall.add(model.existsSync());
          return 'ΣΥΝΟΛΟ';
        },
      );

      expect(await recognizer.recognize(imagePath), 'ΣΥΝΟΛΟ');
      expect(existedAtCall, [kept]);
      if (kept) expect(model.lengthSync(), bytes);
    });
  }

  test('a failed model check fails without calling the package', () async {
    var calls = 0;
    final recognizer = TesseractReceiptRecognizer(
      extractText: (_, {language, args}) async {
        calls++;
        return '';
      },
      tessdataPath: () async => throw const FileSystemException('private'),
    );

    await expectLater(recognizer.recognize(imagePath), failsWith(.failed));
    expect(calls, 0);
  });

  test('the bundled model has the expected size', () {
    expect(
      File('assets/tessdata/ell.traineddata').lengthSync(),
      TesseractReceiptRecognizer.modelBytes,
    );
  });

  test('a second call at the same time is busy', () async {
    final gate = Completer<String>();
    var calls = 0;
    final recognizer = recognizerWith(
      extractText: (_, {language, args}) {
        calls++;
        return gate.future;
      },
    );

    final first = recognizer.recognize(imagePath);
    await expectLater(recognizer.recognize(imagePath), failsWith(.busy));
    gate.complete('ΣΥΝΟΛΟ');
    expect(await first, 'ΣΥΝΟΛΟ');
    expect(calls, 1);
  });

  for (final lateError in [false, true]) {
    test('stays busy after a timeout until the old call '
        '${lateError ? 'fails' : 'succeeds'}', () async {
      final gate = Completer<String>();
      final slow = recognizerWith(
        extractText: (_, {language, args}) => gate.future,
        timeout: const Duration(milliseconds: 50),
      );
      // Another instance uses the same native engine.
      final other = recognizerWith(extractText: succeed);

      await expectLater(slow.recognize(imagePath), failsWith(.timeout));
      await expectLater(slow.recognize(imagePath), failsWith(.busy));
      await expectLater(other.recognize(imagePath), failsWith(.busy));

      if (lateError) {
        gate.completeError(StateError('late'));
      } else {
        gate.complete('late');
      }
      await pumpEventQueue();
      expect(await other.recognize(imagePath), 'ΣΥΝΟΛΟ   5,70');
    });
  }
}
