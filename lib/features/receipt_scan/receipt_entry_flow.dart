import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/models/expense.dart';
import '../expense_entry/expense_saver.dart';
import '../expense_entry/manual_entry_screen.dart';
import 'receipt_camera.dart';
import 'receipt_confirmation_screen.dart';
import 'receipt_photo.dart';
import 'receipt_scan_screen.dart';
import 'receipt_text_recognizer.dart';

/// Leads the user from a receipt photo to a stored expense.
///
/// Keep one instance while the app runs, because it remembers the last camera.
/// Creating it does not touch the camera.
final class ReceiptEntryFlow {
  ReceiptEntryFlow({
    this._createCamera = DeviceReceiptCamera.new,
    this._recognizer = const TesseractReceiptRecognizer(),
    this._preparePhoto = prepareReceiptPhoto,
  });

  final ReceiptCamera Function() _createCamera;
  final ReceiptTextRecognizer _recognizer;
  final Future<String> Function(String photoPath) _preparePhoto;

  _ScanCamera? _lastCamera;
  bool _open = false;

  /// Returns whether an expense was stored. Does nothing until an
  /// earlier page has fully closed.
  Future<bool> open(
    BuildContext context, {
    required ExpenseSaver saver,
    required Future<List<Expense>> Function() loadExpenses,
  }) async {
    if (_open) return false;
    _open = true;
    final route = MaterialPageRoute<bool>(
      builder: (_) => _ReceiptEntryPage(
        flow: this,
        saver: saver,
        loadExpenses: loadExpenses,
      ),
    );
    // Later than the result, after the closing animation: only then the old scan
    // screen unlocks the rotation, which must not undo the lock of a new one.
    unawaited(route.completed.whenComplete(() => _open = false));
    return await Navigator.of(context).push(route) ?? false;
  }

  ReceiptCamera _nextCamera() =>
      _lastCamera = _ScanCamera(_createCamera(), _lastCamera);
}

/// Shows one step at a time in a single route, so back always leaves the flow
/// and a finished scan screen is gone. The steps pop with true after saving.
class _ReceiptEntryPage extends StatefulWidget {
  const _ReceiptEntryPage({
    required this.flow,
    required this.saver,
    required this.loadExpenses,
  });

  final ReceiptEntryFlow flow;
  final ExpenseSaver saver;
  final Future<List<Expense>> Function() loadExpenses;

  @override
  State<_ReceiptEntryPage> createState() => _ReceiptEntryPageState();
}

class _ReceiptEntryPageState extends State<_ReceiptEntryPage> {
  late ReceiptCamera _camera = widget.flow._nextCamera();
  String? _recognizedText;
  bool _manual = false;

  void _retake() => setState(() {
    _camera = widget.flow._nextCamera();
    _recognizedText = null;
  });

  @override
  Widget build(BuildContext context) {
    if (_manual) return ManualEntryScreen(saver: widget.saver);

    final recognizedText = _recognizedText;
    if (recognizedText != null) {
      return ReceiptConfirmationScreen(
        recognizedText: recognizedText,
        saver: widget.saver,
        loadExpenses: widget.loadExpenses,
        onRetake: _retake,
      );
    }

    return ReceiptScanScreen(
      camera: _camera,
      recognizer: widget.flow._recognizer,
      preparePhoto: widget.flow._preparePhoto,
      onRecognized: (text) => setState(() => _recognizedText = text),
      onManual: () => setState(() => _manual = true),
    );
  }
}

/// Opens only after the camera of the previous scan has closed, because on
/// Android closing one camera closes every open one.
final class _ScanCamera implements ReceiptCamera {
  _ScanCamera(this._camera, this._previous);

  final ReceiptCamera _camera;
  _ScanCamera? _previous;
  Future<String>? _photo;
  int _stopCount = 0;

  @override
  Future<void> start() async {
    final stopCount = _stopCount;
    await _closePrevious();
    if (stopCount == _stopCount) await _camera.start();
  }

  Future<void> _closePrevious() async {
    await _previous?._close();
    _previous = null;
  }

  Future<void> _close() async {
    // The previous one may still be closing if this one never opened.
    await _closePrevious();
    try {
      // Its screen needs the path of a running photo to delete the file.
      await _photo;
    } catch (_) {
      // Already reported to the screen that asked for the photo.
    }
    await _camera.stop();
  }

  @override
  Widget buildPreview() => _camera.buildPreview();

  @override
  Future<String> takePhoto() => _photo = _camera.takePhoto();

  @override
  Future<void> stop() {
    _stopCount++;
    return _camera.stop();
  }
}
