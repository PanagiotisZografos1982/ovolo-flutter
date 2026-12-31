import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/ovolo_colors.dart';
import '../../core/theme/ovolo_typography.dart';
import '../../core/widgets/ovolo_button.dart';
import 'receipt_camera.dart';
import 'receipt_photo.dart';
import 'receipt_text_recognizer.dart';
import 'widgets/scan_viewfinder.dart';
import 'widgets/shutter_button.dart';

/// Screen 03, where the user photographs a receipt.
///
/// Only hands over the text it read. It stores nothing and keeps no photo.
class ReceiptScanScreen extends StatefulWidget {
  const ReceiptScanScreen({
    super.key,
    required this.camera,
    required this.recognizer,
    required this.onRecognized,
    required this.onManual,
    this.preparePhoto = prepareReceiptPhoto,
  });

  final ReceiptCamera camera;
  final ReceiptTextRecognizer recognizer;

  /// Called at most once. The shutter stays closed after it, so the caller has
  /// to close or replace this screen.
  final ValueChanged<String> onRecognized;

  final VoidCallback onManual;

  /// Tests replace it, because real image work needs a real engine.
  final Future<String> Function(String photoPath) preparePhoto;

  @override
  State<ReceiptScanScreen> createState() => _ReceiptScanScreenState();
}

class _ReceiptScanScreenState extends State<ReceiptScanScreen> {
  static const _readingFailed =
      'Δεν μπορέσαμε να διαβάσουμε τη φωτογραφία. Δοκιμάστε ξανά.';
  static final _letterOrDigit = RegExp(r'[\p{L}\p{N}]', unicode: true);

  late final AppLifecycleListener _lifecycle;

  bool _starting = false;
  bool _cameraReady = false;
  bool _capturing = false;

  /// From the shutter press until a failure. Stays true after a success.
  bool _working = false;
  bool _inBackground = false;
  String? _failure;

  @override
  void initState() {
    super.initState();
    // A turned device could give a sideways photo.
    unawaited(
      SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]),
    );
    // Hidden and not inactive, because dialogs and the notification shade also
    // make the app inactive while it is still on screen.
    _lifecycle = AppLifecycleListener(onHide: _onHide, onResume: _onResume);
    unawaited(_startCamera());
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    // While capturing, _capture stops it, so the photo's path is not lost.
    if (!_capturing) unawaited(widget.camera.stop());
    unawaited(SystemChrome.setPreferredOrientations(DeviceOrientation.values));
    super.dispose();
  }

  void _onHide() {
    _inBackground = true;
    // A running start may be waiting for the permission dialog. It and a
    // running capture stop the camera themselves when they end.
    if (_cameraReady && !_capturing) _stopCamera();
  }

  void _onResume() {
    _inBackground = false;
    // After a failure only the user starts again. Otherwise a denied
    // permission would be requested again each time its dialog closes.
    if (_failure == null && !_working && !_cameraReady) {
      unawaited(_startCamera());
    }
  }

  Future<void> _startCamera() async {
    if (_starting) return;
    _starting = true;
    String? failure;
    try {
      await widget.camera.start();
    } catch (error) {
      failure = _cameraMessage(error);
    }
    _starting = false;
    if (!mounted) return;
    if (failure == null && _inBackground) {
      _stopCamera();
      return;
    }
    setState(() {
      _cameraReady = failure == null;
      _failure = failure;
    });
  }

  /// Rebuilds too, because the old preview must not outlive the camera.
  void _stopCamera() {
    unawaited(widget.camera.stop());
    if (mounted) setState(() => _cameraReady = false);
  }

  Future<String> _capture() async {
    _capturing = true;
    try {
      return await widget.camera.takePhoto();
    } finally {
      _capturing = false;
      // Not needed while reading, and a retry starts it again.
      _stopCamera();
    }
  }

  Future<void> _scan() async {
    // The shutter closes only after a rebuild, so a second tap can get here.
    if (!_cameraReady || _working) return;
    setState(() => _working = true);

    String? photoPath;
    String? preparedPath;
    var text = '';
    String? failure;
    try {
      photoPath = await _capture();
      if (!mounted) return;
      preparedPath = await widget.preparePhoto(photoPath);
      if (!mounted) return;
      // Only the prepared PNG: a broken image can crash the native reader.
      text = await widget.recognizer.recognize(preparedPath);
      if (!_letterOrDigit.hasMatch(text)) {
        failure =
            'Δεν βρέθηκε κείμενο. '
            'Φωτογραφίστε την απόδειξη ίσια και με καλό φως.';
      }
    } catch (error) {
      failure = _readingMessage(error);
    } finally {
      // Also reached when the user left in the middle.
      _delete(photoPath);
      _delete(preparedPath);
    }

    if (!mounted) return;
    if (failure == null) {
      widget.onRecognized(text);
    } else {
      setState(() {
        _working = false;
        _failure = failure;
      });
    }
  }

  /// Synchronous, so the photo is gone before anything else happens.
  void _delete(String? path) {
    if (path == null) return;
    try {
      File(path).deleteSync();
    } on FileSystemException {
      // After a timeout the PNG may still be in use.
    }
  }

  void _retry() {
    setState(() => _failure = null);
    unawaited(_startCamera());
  }

  static String _cameraMessage(Object error) => switch (error) {
    ReceiptCameraException(reason: ReceiptCameraFailure.permissionDenied) =>
      'Δεν έχουμε άδεια για την κάμερα. '
          'Επιτρέψτε την από τις ρυθμίσεις του κινητού.',
    ReceiptCameraException(reason: ReceiptCameraFailure.unavailable) =>
      'Δεν βρέθηκε κάμερα σε αυτή τη συσκευή.',
    _ => 'Η κάμερα δεν άνοιξε. Δοκιμάστε ξανά.',
  };

  static String _readingMessage(Object error) => switch (error) {
    ReceiptRecognitionException(
      reason: ReceiptRecognitionFailure.timeout ||
          ReceiptRecognitionFailure.busy,
    ) =>
      'Η ανάγνωση αργεί πολύ. Περιμένετε λίγο και δοκιμάστε ξανά.',
    _ => _readingFailed,
  };

  @override
  Widget build(BuildContext context) {
    final failure = _failure;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Σάρωση απόδειξης'),
        titleTextStyle: OvoloTypography.heading,
        toolbarHeight: 48,
        backgroundColor: OvoloColors.surface,
      ),
      body: SafeArea(
        child: failure == null ? _buildScanner() : _buildFailure(failure),
      ),
    );
  }

  Widget _buildScanner() {
    final preview = _cameraReady ? widget.camera.buildPreview() : null;
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        children: [
          Expanded(
            child: Center(
              child: Semantics(
                liveRegion: _working,
                child: _working
                    ? ScanViewfinder(
                        preview: preview,
                        hint: 'Διαβάζουμε την απόδειξη…',
                      )
                    : ScanViewfinder(preview: preview),
              ),
            ),
          ),
          const SizedBox(height: 24),
          ShutterButton(onPressed: _cameraReady && !_working ? _scan : null),
        ],
      ),
    );
  }

  Widget _buildFailure(String message) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            liveRegion: true,
            child: Text(
              message,
              style: OvoloTypography.body.copyWith(
                color: OvoloColors.dangerText,
              ),
            ),
          ),
          const SizedBox(height: 24),
          OvoloButton(
            label: 'Δοκιμή ξανά',
            type: OvoloButtonType.primary,
            onPressed: _retry,
          ),
          const SizedBox(height: 16),
          OvoloButton(
            label: 'Χειροκίνητη καταχώρηση',
            type: OvoloButtonType.secondary,
            onPressed: widget.onManual,
          ),
        ],
      ),
    );
  }
}
