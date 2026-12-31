import 'dart:async';
import 'dart:io';

import 'package:flutter_tesseract_ocr/flutter_tesseract_ocr.dart';
import 'package:path/path.dart';

/// Reads the text of a receipt photo on the device.
abstract interface class ReceiptTextRecognizer {
  /// Fails only with [ReceiptRecognitionException].
  Future<String> recognize(String imagePath);
}

enum ReceiptRecognitionFailure { timeout, busy, failed }

/// Carries only the reason, never receipt text, paths or package messages.
final class ReceiptRecognitionException implements Exception {
  const ReceiptRecognitionException(this.reason);

  final ReceiptRecognitionFailure reason;

  @override
  String toString() => 'ReceiptRecognitionException: ${reason.name}';
}

typedef ExtractText = Future<String> Function(
  String imagePath, {
  String? language,
  Map<dynamic, dynamic>? args,
});

/// Reads Greek receipts with the bundled Tesseract model.
final class TesseractReceiptRecognizer implements ReceiptTextRecognizer {
  const TesseractReceiptRecognizer({
    this._extractText = FlutterTesseractOcr.extractText,
    this._tessdataPath = FlutterTesseractOcr.getTessdataPath,
    this._timeout = const Duration(seconds: 30),
  });

  /// Size of the bundled assets/tessdata/ell.traineddata.
  static const modelBytes = 8945021;

  final ExtractText _extractText;
  final Future<String> Function() _tessdataPath;
  final Duration _timeout;

  // Static because every instance shares the same native engine, which cannot
  // be cancelled and does not survive two calls at once.
  static bool _running = false;

  /// After a timeout, calls fail as busy until the old one really ends.
  @override
  Future<String> recognize(String imagePath) async {
    if (_running) {
      throw const ReceiptRecognitionException(ReceiptRecognitionFailure.busy);
    }
    _running = true;
    final reading = _read(imagePath).whenComplete(() => _running = false);
    return reading.timeout(
      _timeout,
      onTimeout: () => throw const ReceiptRecognitionException(
        ReceiptRecognitionFailure.timeout,
      ),
    );
  }

  Future<String> _read(String imagePath) async {
    try {
      if (await File(imagePath).exists()) {
        await _deleteIncompleteModel();
        return await _extractText(
          imagePath,
          language: 'ell',
          // One uniform block: automatic layout splits amounts from their words.
          args: const {'psm': '6', 'preserve_interword_spaces': '1'},
        );
      }
    } catch (_) {
      // The original error may contain private data, so it is dropped.
    }
    throw const ReceiptRecognitionException(ReceiptRecognitionFailure.failed);
  }

  /// The package never replaces a half-copied model, and reading with one
  /// crashes the app. Once deleted, the package copies it again.
  Future<void> _deleteIncompleteModel() async {
    final model = File(join(await _tessdataPath(), 'ell.traineddata'));
    if (await model.exists() && await model.length() != modelBytes) {
      await model.delete();
    }
  }
}
