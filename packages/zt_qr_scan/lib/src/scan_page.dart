import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:qr_code_scanner_plus/qr_code_scanner_plus.dart'
    show BarcodeFormat;

import 'scan_strings.dart';
import 'scan_view.dart';

/// Reads a scanned code into what the app wants, or null (or a
/// [FormatException]) when the code is not one it can use: the page then
/// keeps scanning and says so.
typedef ZtScanAccept<T> = T? Function(ZtScannedCode code);

/// The camera, until it reads a code [accept] takes; the page then pops
/// with what [accept] returned. Another code keeps the camera going, with a
/// message in place of the hint. Nothing the camera sees leaves the phone.
///
/// When the camera is refused the page says so, with a button that asks
/// again; on a device with no camera scanner (desktop, web) it says that
/// instead of failing.
class ZtQrScanPage<T> extends StatefulWidget {
  const ZtQrScanPage({
    super.key,
    required this.accept,
    this.title,
    this.hint,
    this.wrongCode,
    this.cameraRefused,
    this.formats = qrOnly,
    this.wide = false,
    this.light = false,
    this.scanView,
  });

  /// Only QR codes: what every invite and pairing code is.
  static const qrOnly = <BarcodeFormat>[BarcodeFormat.qrcode];

  /// Every kind the scanner reads (barcodes too), as ZT Wallet scans cards.
  static const anyFormat = <BarcodeFormat>[];

  /// Takes any code, as its text.
  static String? anyText(ZtScannedCode code) => code.text;

  /// Whether this device can scan with the camera (Android and iOS).
  static bool get isSupported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  /// Opens the page and returns what [accept] made of the code, or null
  /// when the person went back.
  static Future<T?> open<T>(
    BuildContext context, {
    required ZtScanAccept<T> accept,
    String? title,
    String? hint,
    String? wrongCode,
    String? cameraRefused,
    List<BarcodeFormat> formats = qrOnly,
    bool wide = false,
    bool light = false,
  }) =>
      Navigator.of(context).push<T>(
        MaterialPageRoute<T>(
          builder: (_) => ZtQrScanPage<T>(
            accept: accept,
            title: title,
            hint: hint,
            wrongCode: wrongCode,
            cameraRefused: cameraRefused,
            formats: formats,
            wide: wide,
            light: light,
          ),
        ),
      );

  /// Reads a code; see [ZtScanAccept].
  final ZtScanAccept<T> accept;

  /// The page's title; "Scan QR code" (or "Scan a code" for any format)
  /// when not given.
  final String? title;

  /// The line under the camera.
  final String? hint;

  /// Shown in place of [hint] after a code [accept] refused.
  final String? wrongCode;

  /// Shown when the camera is refused.
  final String? cameraRefused;

  /// The kinds of code read; [anyFormat] for all of them.
  final List<BarcodeFormat> formats;

  /// A wide scan window for long barcodes.
  final bool wide;

  /// A button for the camera's light, when it has one.
  final bool light;

  /// The camera view; [ztCameraScanView] when not given. For tests.
  final ZtScanViewBuilder? scanView;

  @override
  State<ZtQrScanPage<T>> createState() => _ZtQrScanPageState<T>();
}

class _ZtQrScanPageState<T> extends State<ZtQrScanPage<T>> {
  var _viewKey = GlobalKey(debugLabel: 'zt-qr-scan');
  ZtScanCamera? _camera;
  bool _done = false;
  bool _refused = false;
  bool _wrong = false;
  bool _hasLight = false;
  bool _lightOn = false;
  ModalRoute<Object?>? _route;

  bool get _anyFormat => widget.formats.isEmpty;

  void _ready(ZtScanCamera camera) {
    _camera = camera;
    if (!widget.light) return;
    camera.hasLight().then((has) {
      if (mounted && identical(_camera, camera) && has != _hasLight) {
        setState(() => _hasLight = has);
      }
    }, onError: (Object _) {});
  }

  void _permission(bool allowed) {
    final refused = !allowed;
    if (!mounted || _done || refused == _refused) return;
    setState(() => _refused = refused);
  }

  void _code(ZtScannedCode code) {
    if (_done || !mounted || _refused || code.text.isEmpty) return;
    // Gone back, or another page on top: a code now must not pop anything.
    if (_route?.isCurrent == false) return;
    if (!_anyFormat && !widget.formats.contains(code.format)) return;
    T? value;
    try {
      value = widget.accept(code);
    } on FormatException {
      value = null;
    }
    if (value == null) {
      if (!_wrong) setState(() => _wrong = true);
      return;
    }
    _done = true;
    _camera?.pause().ignore();
    Navigator.of(context).pop<T>(value);
  }

  void _tryAgain() => setState(() {
        _refused = false;
        _camera = null;
        _hasLight = false;
        _lightOn = false;
        _viewKey = GlobalKey(debugLabel: 'zt-qr-scan');
      });

  Future<void> _toggleLight() async {
    final camera = _camera;
    if (camera == null) return;
    try {
      await camera.toggleLight();
    } on Object {
      return;
    }
    if (mounted && identical(_camera, camera)) {
      setState(() => _lightOn = !_lightOn);
    }
  }

  Widget _message(String text, {Widget? action}) => Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.no_photography_outlined, size: 48),
              const SizedBox(height: 16),
              Text(text, textAlign: TextAlign.center),
              if (action != null) ...[const SizedBox(height: 16), action],
            ],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    _route = ModalRoute.of(context);
    final s = ZtQrScanStrings.of(context);
    final theme = Theme.of(context);
    final view =
        widget.scanView ?? (ZtQrScanPage.isSupported ? ztCameraScanView : null);
    final Widget body;
    if (view == null) {
      body = KeyedSubtree(
        key: const Key('zt-qr-scan-no-camera'),
        child: _message(s.noCamera),
      );
    } else if (_refused) {
      body = KeyedSubtree(
        key: const Key('zt-qr-scan-refused'),
        child: _message(
          widget.cameraRefused ?? s.cameraRefused,
          action: OutlinedButton(
            key: const Key('zt-qr-scan-try-again'),
            onPressed: _tryAgain,
            child: Text(s.tryAgain),
          ),
        ),
      );
    } else {
      body = view(
        context,
        ZtScanViewRequest(
          viewKey: _viewKey,
          formats: widget.formats,
          wide: widget.wide,
          onReady: _ready,
          onCode: _code,
          onPermission: _permission,
        ),
      );
    }
    final scanning = view != null && !_refused;
    final hint = _wrong
        ? widget.wrongCode ?? s.wrongCode
        : widget.hint ?? (_anyFormat ? s.hintAnyCode : s.hint);
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.title ?? (_anyFormat ? s.scanCode : s.scanQr)),
        actions: [
          if (scanning && widget.light && _hasLight)
            IconButton(
              key: const Key('zt-qr-scan-light'),
              tooltip: _lightOn ? s.lightOff : s.lightOn,
              icon: Icon(_lightOn ? Icons.flash_off : Icons.flash_on),
              onPressed: _toggleLight,
            ),
        ],
      ),
      body: Column(
        children: [
          Expanded(child: body),
          if (scanning)
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Semantics(
                  liveRegion: true,
                  child: Text(
                    hint,
                    key: const Key('zt-qr-scan-hint'),
                    textAlign: TextAlign.center,
                    style: _wrong
                        ? TextStyle(color: theme.colorScheme.error)
                        : null,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
