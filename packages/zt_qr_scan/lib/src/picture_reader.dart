import 'package:flutter/foundation.dart';
import 'package:image/image.dart' as img;
import 'package:zxing2/qrcode.dart';

/// The text of the QR code in a picture (a screenshot of a setup page, a
/// photo of a screen or a ticket), or null when none is found. Decoded on
/// the phone, away from the screen's thread. The app picks the picture
/// itself (file_picker or image_picker), so this asks for no permission.
Future<String?> ztReadQrFromPicture(Uint8List bytes) =>
    compute(ztReadQrFromPictureNow, bytes);

/// [ztReadQrFromPicture] on the calling thread.
String? ztReadQrFromPictureNow(Uint8List bytes) {
  final decoded = _decode(bytes);
  if (decoded == null) return null;
  // Big photos are slow and no easier to read; shrink them first, then try
  // smaller still, which helps with blurry ones.
  for (final side in const [1200, 800, 500]) {
    var image = decoded;
    if (image.width > side || image.height > side) {
      image = image.width >= image.height
          ? img.copyResize(image, width: side)
          : img.copyResize(image, height: side);
    }
    final pixels = image
        .convert(numChannels: 4)
        .getBytes(order: img.ChannelOrder.abgr)
        .buffer
        .asInt32List();
    final source = RGBLuminanceSource(image.width, image.height, pixels);
    for (final binarizer in [
      HybridBinarizer(source),
      GlobalHistogramBinarizer(source),
    ]) {
      try {
        return QRCodeReader().decode(BinaryBitmap(binarizer)).text;
      } on Object {
        // Try the next way.
      }
    }
    if (decoded.width <= side && decoded.height <= side) break;
  }
  return null;
}

img.Image? _decode(Uint8List bytes) {
  try {
    return img.decodeImage(bytes);
  } on Object {
    // Not a picture this reader knows.
    return null;
  }
}
