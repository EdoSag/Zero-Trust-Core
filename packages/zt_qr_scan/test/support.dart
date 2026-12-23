import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zt_qr_scan/zt_qr_scan.dart';

/// A camera view with no camera: the test reads codes and answers the
/// permission question itself.
class FakeCamera implements ZtScanCamera {
  FakeCamera({this.light = false});

  final bool light;
  ZtScanViewRequest? request;
  final viewKeys = <GlobalKey>{};
  int pauses = 0;
  int toggles = 0;

  Widget build(BuildContext context, ZtScanViewRequest r) {
    request = r;
    viewKeys.add(r.viewKey);
    return const ColoredBox(key: Key('fake-camera'), color: Colors.black);
  }

  void ready() => request!.onReady(this);

  void read(String text, [BarcodeFormat format = BarcodeFormat.qrcode]) =>
      request!.onCode(ZtScannedCode(text, format: format));

  void permission(bool allowed) => request!.onPermission(allowed);

  @override
  Future<void> pause() async {
    pauses++;
  }

  @override
  Future<bool> hasLight() async => light;

  @override
  Future<void> toggleLight() async {
    toggles++;
  }
}

/// What the page popped with.
class ScanResult {
  Object? value;
  int pops = 0;
}

/// Opens [page] from a home screen and returns where its result lands.
Future<ScanResult> openPage(
  WidgetTester tester,
  Widget page, {
  Locale? locale,
  Iterable<LocalizationsDelegate<dynamic>>? delegates,
}) async {
  final result = ScanResult();
  await tester.pumpWidget(
    MaterialApp(
      locale: locale,
      supportedLocales: const [Locale('en'), Locale('he')],
      localizationsDelegates: delegates,
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              onPressed: () async {
                result.value = await Navigator.of(context).push<Object?>(
                  MaterialPageRoute<Object?>(builder: (_) => page),
                );
                result.pops++;
              },
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return result;
}
