import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qr_code_scanner_plus/qr_code_scanner_plus.dart' show QRView;
import 'package:zt_qr_scan/zt_qr_scan.dart';

import 'support.dart';

/// A stand-in for an app's own reader: takes `zt:<id>` and returns the id.
String? readInvite(ZtScannedCode code) =>
    code.text.startsWith('zt:') ? code.text.substring(3) : null;

void main() {
  const en = ZtQrScanStrings.en;

  testWidgets('pops with what accept made of the code', (tester) async {
    final camera = FakeCamera();
    final result = await openPage(
      tester,
      ZtQrScanPage<String>(accept: readInvite, scanView: camera.build),
    );
    expect(find.text(en.scanQr), findsOneWidget);
    expect(find.text(en.hint), findsOneWidget);

    camera.ready();
    camera.read('zt:abc');
    await tester.pumpAndSettle();

    expect(find.byType(ZtQrScanPage<String>), findsNothing);
    expect(result.value, 'abc');
    expect(result.pops, 1);
    expect(camera.pauses, 1);
  });

  testWidgets('a wrong code keeps scanning and says so', (tester) async {
    final camera = FakeCamera();
    final result = await openPage(
      tester,
      ZtQrScanPage<String>(accept: readInvite, scanView: camera.build),
    );
    camera.ready();
    camera.read('https://example.com/menu');
    await tester.pump();

    expect(find.byType(ZtQrScanPage<String>), findsOneWidget);
    expect(find.text(en.wrongCode), findsOneWidget);
    expect(find.text(en.hint), findsNothing);
    expect(result.pops, 0);
    expect(camera.pauses, 0);

    // The same wrong code, frame after frame, changes nothing more.
    camera.read('https://example.com/menu');
    await tester.pump();
    expect(find.text(en.wrongCode), findsOneWidget);

    camera.read('zt:right');
    await tester.pumpAndSettle();
    expect(result.value, 'right');
    expect(result.pops, 1);
  });

  testWidgets('a FormatException from accept is a wrong code too', (
    tester,
  ) async {
    final camera = FakeCamera();
    final result = await openPage(
      tester,
      ZtQrScanPage<Uri>(
        accept: (code) {
          final uri = Uri.parse(code.text);
          if (uri.scheme != 'zt') throw const FormatException('not ours');
          return uri;
        },
        wrongCode: 'Not an invite',
        scanView: camera.build,
      ),
    );
    camera.read('mailto:someone');
    await tester.pump();
    expect(find.text('Not an invite'), findsOneWidget);
    expect(result.pops, 0);

    camera.read('zt://join/1');
    await tester.pumpAndSettle();
    expect(result.value, Uri.parse('zt://join/1'));
  });

  testWidgets('the page takes one code, however fast they come', (
    tester,
  ) async {
    final camera = FakeCamera();
    final result = await openPage(
      tester,
      ZtQrScanPage<String>(accept: readInvite, scanView: camera.build),
    );
    camera.ready();
    camera.read('zt:first');
    camera.read('zt:second');
    camera.read('zt:third');
    await tester.pumpAndSettle();

    expect(result.value, 'first');
    expect(result.pops, 1);
    expect(camera.pauses, 1);
    // Still on the home screen: nothing else was popped.
    expect(find.text('open'), findsOneWidget);
  });

  testWidgets('a code that comes while going back pops nothing more', (
    tester,
  ) async {
    final camera = FakeCamera();
    final result = await openPage(
      tester,
      ZtQrScanPage<String>(accept: readInvite, scanView: camera.build),
    );
    camera.ready();
    Navigator.of(tester.element(find.byType(ZtQrScanPage<String>))).pop();
    await tester.pump();
    // The page is still on screen, sliding away.
    expect(find.byType(ZtQrScanPage<String>), findsOneWidget);
    camera.read('zt:late');
    await tester.pumpAndSettle();

    expect(result.pops, 1);
    expect(result.value, isNull);
    expect(camera.pauses, 0);
    expect(find.text('open'), findsOneWidget);
  });

  testWidgets('empty codes and other kinds of code are skipped', (
    tester,
  ) async {
    final camera = FakeCamera();
    final seen = <ZtScannedCode>[];
    await openPage(
      tester,
      ZtQrScanPage<String>(
        accept: (code) {
          seen.add(code);
          return null;
        },
        scanView: camera.build,
      ),
    );
    camera.read('');
    camera.read('5901234123457', BarcodeFormat.ean13);
    await tester.pump();

    expect(seen, isEmpty);
    expect(find.text(en.hint), findsOneWidget);
    expect(camera.request!.formats, ZtQrScanPage.qrOnly);
  });

  testWidgets('any format: barcodes come with their kind', (tester) async {
    final camera = FakeCamera();
    final result = await openPage(
      tester,
      ZtQrScanPage<ZtScannedCode>(
        accept: (code) => code,
        formats: ZtQrScanPage.anyFormat,
        wide: true,
        scanView: camera.build,
      ),
    );
    expect(find.text(en.scanCode), findsOneWidget);
    expect(find.text(en.hintAnyCode), findsOneWidget);
    expect(camera.request!.formats, isEmpty);
    expect(camera.request!.wide, isTrue);

    camera.read('5901234123457', BarcodeFormat.ean13);
    await tester.pumpAndSettle();
    final code = result.value! as ZtScannedCode;
    expect(code.text, '5901234123457');
    expect(code.format, BarcodeFormat.ean13);
  });

  testWidgets('anyText takes every code as it is', (tester) async {
    final camera = FakeCamera();
    final result = await openPage(
      tester,
      ZtQrScanPage<String>(
        accept: ZtQrScanPage.anyText,
        title: 'Scan the pairing code',
        hint: 'Point at the code on the computer',
        scanView: camera.build,
      ),
    );
    expect(find.text('Scan the pairing code'), findsOneWidget);
    expect(find.text('Point at the code on the computer'), findsOneWidget);

    camera.read('anything at all');
    await tester.pumpAndSettle();
    expect(result.value, 'anything at all');
  });

  testWidgets('a refused camera says so, and Try again asks again', (
    tester,
  ) async {
    final camera = FakeCamera();
    final seen = <String>[];
    await openPage(
      tester,
      ZtQrScanPage<String>(
        accept: (code) {
          seen.add(code.text);
          return null;
        },
        scanView: camera.build,
      ),
    );
    camera.permission(true);
    await tester.pump();
    expect(find.byKey(const Key('fake-camera')), findsOneWidget);
    expect(find.byKey(const Key('zt-qr-scan-refused')), findsNothing);

    final firstView = camera.request!.viewKey;
    camera.permission(false);
    await tester.pump();
    expect(find.byKey(const Key('zt-qr-scan-refused')), findsOneWidget);
    expect(find.text(en.cameraRefused), findsOneWidget);
    // The camera view is gone, and so is the hint under it.
    expect(find.byKey(const Key('fake-camera')), findsNothing);
    expect(find.byKey(const Key('zt-qr-scan-hint')), findsNothing);

    // A code the old view sends late is not read.
    camera.read('zt:late');
    await tester.pump();
    expect(seen, isEmpty);

    await tester.tap(find.byKey(const Key('zt-qr-scan-try-again')));
    await tester.pump();
    expect(find.byKey(const Key('fake-camera')), findsOneWidget);
    expect(camera.request!.viewKey, isNot(same(firstView)));
    expect(camera.viewKeys, hasLength(2));
    camera.permission(true);
    await tester.pump();
    expect(find.byKey(const Key('zt-qr-scan-refused')), findsNothing);
  });

  testWidgets('the app can word the refused camera itself', (tester) async {
    final camera = FakeCamera();
    await openPage(
      tester,
      ZtQrScanPage<String>(
        accept: readInvite,
        cameraRefused: 'Without the camera, paste the code instead.',
        scanView: camera.build,
      ),
    );
    camera.permission(false);
    await tester.pump();
    expect(
      find.text('Without the camera, paste the code instead.'),
      findsOneWidget,
    );
  });

  testWidgets('the light button shows when asked for and there is one', (
    tester,
  ) async {
    final camera = FakeCamera(light: true);
    await openPage(
      tester,
      ZtQrScanPage<String>(
        accept: readInvite,
        light: true,
        scanView: camera.build,
      ),
    );
    final light = find.byKey(const Key('zt-qr-scan-light'));
    expect(light, findsNothing);
    camera.ready();
    await tester.pumpAndSettle();
    expect(light, findsOneWidget);
    expect(find.byTooltip(en.lightOn), findsOneWidget);

    await tester.tap(light);
    await tester.pumpAndSettle();
    expect(camera.toggles, 1);
    expect(find.byTooltip(en.lightOff), findsOneWidget);
  });

  testWidgets('no light button unless the app asks for one', (tester) async {
    final camera = FakeCamera(light: true);
    await openPage(
      tester,
      ZtQrScanPage<String>(accept: readInvite, scanView: camera.build),
    );
    camera.ready();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('zt-qr-scan-light')), findsNothing);
  });

  testWidgets('no light button when the camera has no light', (tester) async {
    final camera = FakeCamera();
    await openPage(
      tester,
      ZtQrScanPage<String>(
        accept: readInvite,
        light: true,
        scanView: camera.build,
      ),
    );
    camera.ready();
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('zt-qr-scan-light')), findsNothing);
  });

  testWidgets('on a phone the real camera view is used', (tester) async {
    expect(ZtQrScanPage.isSupported, isTrue);
    await openPage(tester, const ZtQrScanPage<String>(accept: readInvite));
    expect(find.byType(QRView), findsOneWidget);
    expect(find.text(en.hint), findsOneWidget);
  });

  testWidgets('with no camera scanner the page says so', (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    try {
      expect(ZtQrScanPage.isSupported, isFalse);
      final result = ScanResult();
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                result.value = await ZtQrScanPage.open<String>(
                  context,
                  accept: readInvite,
                );
                result.pops++;
              },
              child: const Text('open'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('zt-qr-scan-no-camera')), findsOneWidget);
      expect(find.text(en.noCamera), findsOneWidget);
      expect(find.byType(QRView), findsNothing);

      await tester.tap(find.byType(BackButton));
      await tester.pumpAndSettle();
      expect(result.pops, 1);
      expect(result.value, isNull);
    } finally {
      debugDefaultTargetPlatformOverride = null;
    }
  });

  testWidgets('Hebrew comes from the app\'s locale', (tester) async {
    final camera = FakeCamera();
    await openPage(
      tester,
      ZtQrScanPage<String>(accept: readInvite, scanView: camera.build),
      locale: const Locale('he'),
      delegates: GlobalMaterialLocalizations.delegates,
    );
    const he = ZtQrScanStrings.he;
    expect(find.text(he.scanQr), findsOneWidget);
    expect(find.text(he.hint), findsOneWidget);
    camera.read('not ours');
    await tester.pump();
    expect(find.text(he.wrongCode), findsOneWidget);
  });

  test('strings follow the locale', () {
    expect(
        ZtQrScanStrings.forLocale(const Locale('he')).scanQr, 'סריקת קוד QR');
    expect(ZtQrScanStrings.forLocale(const Locale('iw')), ZtQrScanStrings.he);
    expect(
        ZtQrScanStrings.forLocale(const Locale('en')).scanQr, 'Scan QR code');
    expect(ZtQrScanStrings.forLocale(null), ZtQrScanStrings.en);
  });
}
