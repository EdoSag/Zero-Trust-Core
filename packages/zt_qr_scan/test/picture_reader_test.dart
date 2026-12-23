import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:qr/qr.dart';
import 'package:zt_qr_scan/zt_qr_scan.dart';

/// [text] as a black-on-white QR code, [module] pixels a square, with the
/// usual four-square quiet zone.
img.Image drawQr(String text, {int module = 8}) {
  final qr = QrImage(
    QrCode.fromData(data: text, errorCorrectLevel: QrErrorCorrectLevel.M),
  );
  const quiet = 4;
  final side = (qr.moduleCount + quiet * 2) * module;
  final image = img.Image(width: side, height: side);
  for (var y = 0; y < side; y++) {
    for (var x = 0; x < side; x++) {
      final row = y ~/ module - quiet;
      final col = x ~/ module - quiet;
      final inside =
          row >= 0 && col >= 0 && row < qr.moduleCount && col < qr.moduleCount;
      final dark = inside && qr.isDark(row, col);
      final v = dark ? 0 : 255;
      image.setPixelRgb(x, y, v, v, v);
    }
  }
  return image;
}

void main() {
  const otpauth = 'otpauth://totp/Example:alice@example.com'
      '?secret=JBSWY3DPEHPK3PXP&issuer=Example';

  test('reads the QR code in a PNG', () {
    final png = img.encodePng(drawQr(otpauth));
    expect(ztReadQrFromPictureNow(png), otpauth);
  });

  test('reads it from a JPEG photo too', () {
    final jpg = img.encodeJpg(drawQr('zt:join/123'), quality: 85);
    expect(ztReadQrFromPictureNow(jpg), 'zt:join/123');
  });

  test('a big picture is shrunk first and still read', () {
    final big = drawQr('https://zerotrust.bz/join#abc', module: 48);
    expect(big.width, greaterThan(1200));
    expect(ztReadQrFromPictureNow(img.encodePng(big)),
        'https://zerotrust.bz/join#abc');
  });

  test('away from the screen\'s thread, the same answer', () async {
    final png = img.encodePng(drawQr(otpauth));
    expect(await ztReadQrFromPicture(png), otpauth);
  });

  test('no code in the picture: null', () {
    final blank = img.Image(width: 300, height: 200);
    for (var y = 0; y < 200; y++) {
      for (var x = 0; x < 300; x++) {
        blank.setPixelRgb(x, y, 255, 255, 255);
      }
    }
    expect(ztReadQrFromPictureNow(img.encodePng(blank)), isNull);
  });

  test('not a picture at all: null', () {
    expect(
      ztReadQrFromPictureNow(Uint8List.fromList('not a picture'.codeUnits)),
      isNull,
    );
    expect(ztReadQrFromPictureNow(Uint8List(0)), isNull);
  });
}
