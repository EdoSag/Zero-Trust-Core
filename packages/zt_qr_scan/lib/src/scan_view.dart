import 'dart:async';

import 'package:flutter/material.dart';
import 'package:qr_code_scanner_plus/qr_code_scanner_plus.dart';

/// One code the camera read: its text and its kind (QR code, EAN-13, ...).
@immutable
class ZtScannedCode {
  const ZtScannedCode(this.text, {this.format = BarcodeFormat.qrcode});

  final String text;
  final BarcodeFormat format;

  @override
  String toString() => 'ZtScannedCode(${format.name}, $text)';
}

/// What the scan page asks of the camera once its view is up.
abstract interface class ZtScanCamera {
  /// Stops reading, after the page has its code.
  Future<void> pause();

  /// Whether this camera has a light.
  Future<bool> hasLight();

  /// Turns the light on or off.
  Future<void> toggleLight();
}

/// What the page gives the camera view it builds.
@immutable
class ZtScanViewRequest {
  const ZtScanViewRequest({
    required this.viewKey,
    required this.formats,
    required this.wide,
    required this.onReady,
    required this.onCode,
    required this.onPermission,
  });

  /// Stays the same while the page shows one view; a new key after "Try
  /// again" builds a new view, which asks for the camera again.
  final GlobalKey viewKey;

  /// The kinds of code to read; empty reads every kind.
  final List<BarcodeFormat> formats;

  /// A wide scan window (long barcodes) instead of a square one.
  final bool wide;

  /// Called once the camera is set up.
  final void Function(ZtScanCamera camera) onReady;

  /// Called for every code the camera reads, again and again while the
  /// code stays in view.
  final void Function(ZtScannedCode code) onCode;

  /// Called when the camera permission is known: false when refused.
  final void Function(bool allowed) onPermission;
}

/// Builds the live camera view for the scan page. [ztCameraScanView] is the
/// real one; tests pass their own, so no camera is needed.
typedef ZtScanViewBuilder = Widget Function(
  BuildContext context,
  ZtScanViewRequest request,
);

/// The phone's camera through qr_code_scanner_plus (ZXing on Android, no
/// Google services). Nothing it sees leaves the phone.
Widget ztCameraScanView(BuildContext context, ZtScanViewRequest request) =>
    _CameraView(key: request.viewKey, request: request);

class _CameraView extends StatefulWidget {
  const _CameraView({required GlobalKey super.key, required this.request});

  final ZtScanViewRequest request;

  @override
  State<_CameraView> createState() => _CameraViewState();
}

class _CameraViewState extends State<_CameraView> {
  final _qrKey = GlobalKey(debugLabel: 'zt-qr');
  StreamSubscription<Barcode>? _codes;

  @override
  void dispose() {
    _codes?.cancel();
    super.dispose();
  }

  void _created(QRViewController controller) {
    _codes?.cancel();
    _codes = controller.scannedDataStream.listen((b) {
      final code = b.code;
      if (code == null || !mounted) return;
      widget.request.onCode(ZtScannedCode(code, format: b.format));
    });
    widget.request.onReady(_QrCamera(controller));
  }

  @override
  Widget build(BuildContext context) {
    final request = widget.request;
    final color = Theme.of(context).colorScheme.primary;
    final width = MediaQuery.sizeOf(context).width;
    final overlay = request.wide
        // Wide enough for a long barcode, tall enough for a QR code (ZT
        // Wallet's window).
        ? QrScannerOverlayShape(
            borderColor: color,
            borderRadius: 12,
            borderLength: 32,
            borderWidth: 8,
            cutOutWidth: width * 0.8,
            cutOutHeight: width * 0.55,
          )
        : QrScannerOverlayShape(
            borderColor: color,
            borderRadius: 12,
            borderLength: 32,
            borderWidth: 8,
            cutOutSize: 260,
          );
    return QRView(
      key: _qrKey,
      overlay: overlay,
      formatsAllowed: request.formats,
      onPermissionSet: (_, allowed) {
        if (mounted) request.onPermission(allowed);
      },
      onQRViewCreated: _created,
    );
  }
}

class _QrCamera implements ZtScanCamera {
  _QrCamera(this._controller);

  final QRViewController _controller;

  @override
  Future<void> pause() => _controller.pauseCamera();

  @override
  Future<bool> hasLight() async =>
      (await _controller.getSystemFeatures()).hasFlash;

  @override
  Future<void> toggleLight() => _controller.toggleFlash();
}
