# zt_qr_scan

The QR scan page the Zero-Trust apps share, on qr_code_scanner_plus 2.1
(ZXing on Android, no Google services). Eight apps carried their own copy:
Assist (pairing with ZT Assist Home), Authenticator (accounts), Calendar,
Fitness and Meds (invites), Contacts (contact cards), Messages (chat
invites and the safety code) and Wallet (card barcodes). A separate package,
so only apps that scan ask for the camera.

- **One page, any reader.** The app passes `accept`, which turns a scanned
  code into what it wants (an invite link, accounts, a vCard) or returns
  null, or throws a `FormatException`, for a code it can't use. The page
  pops with the first value `accept` returns, pauses the camera, and takes
  no second code. Another code keeps the camera going and puts a message in
  place of the hint, once, not on every frame (the way ZT Contacts did; the
  invite apps said nothing, Assist and Authenticator showed a snack bar
  every four seconds).
- **QR codes only, unless asked.** `formats` defaults to
  `ZtQrScanPage.qrOnly`, also checked in Dart, so a barcode on a box never
  reaches `accept`. ZT Wallet passes `ZtQrScanPage.anyFormat` and
  `wide: true` (its wide window) and gets each code's `BarcodeFormat`.
  Empty codes are skipped.
- **A refused camera** replaces the camera with a message (the app's own
  words through `cameraRefused`, or "The camera isn't allowed. Allow it in
  the phone's settings to scan.") and a Try again button that sets up the
  camera again, so it asks once more. Removing the camera view, as ZT
  Contacts did, also stops the scanner asking again each time the app comes
  back to the front.
- **No camera scanner** (desktop, web): the page says so instead of
  failing. `ZtQrScanPage.isSupported` tells an app whether to show its scan
  button at all.
- **The light**: `light: true` adds a button for the camera's light, shown
  only when the camera has one. Off by default; no app had it before.
- **A QR code in a picked picture**: `ztReadQrFromPicture(bytes)` reads it
  on the phone, away from the screen's thread (ZT Authenticator's and ZT
  Wallet's reader, the same code in both). The app picks the picture
  itself, so this asks for no permission.

Nothing the camera sees leaves the phone. The suite's "no screenshots"
setting (`ZtScreenGuard` in zero_trust_core) covers the page like every
other screen of the app.

## Use

```yaml
zt_qr_scan:
  git: { url: https://github.com/EdoSag/Zero-Trust-Core.git, path: packages/zt_qr_scan, ref: <sha> }
```

```dart
import 'package:zt_qr_scan/zt_qr_scan.dart';

// An invite link: the text comes back once it parses.
final link = await ZtQrScanPage.open<String>(
  context,
  accept: (code) {
    SpaceInviteLink.parse(code.text); // throws FormatException otherwise
    return code.text;
  },
  title: l.scanQr,
  wrongCode: l.inviteInvalid,
);

// Accounts, straight from the reader.
final accounts = await ZtQrScanPage.open<List<Account>>(
  context,
  accept: (code) => OtpAuth.parse(code.text),
  wrongCode: l.notAccountQr,
  cameraRefused: l.cameraRefused,
);

// Any barcode, with its kind.
final scanned = await ZtQrScanPage.open<ZtScannedCode>(
  context,
  accept: (code) => code,
  formats: ZtQrScanPage.anyFormat,
  wide: true,
);

// A picture the app picked.
final text = await ztReadQrFromPicture(bytes);
```

Text the app doesn't pass comes from `ZtQrScanStrings` (English and Hebrew,
by the app's locale).

## Moving an app

- `pubspec.yaml`: add `zt_qr_scan` at the same commit as `zero_trust_core`.
  Remove `qr_code_scanner_plus` unless the app still uses it elsewhere
  (`BarcodeFormat` comes from this package). Authenticator and Wallet can
  remove `zxing2`, and `image` when nothing else uses it.
- Android: the app keeps `<uses-permission
  android:name="android.permission.CAMERA"/>` and `<uses-feature
  android:name="android.hardware.camera" android:required="false"/>` in its
  own manifest, so it says itself what it asks for and phones without a
  camera can still install it, whatever the scanner's library merges in.
- iOS (where the app has an `ios/` folder): `NSCameraUsageDescription` in
  `ios/Runner/Info.plist`, or iOS stops the app when the camera opens.

## Tests

A test passes `scanView` with its own camera view (see `test/support.dart`),
then reads codes and answers the permission question itself, so no camera
is needed:

```dart
final camera = FakeCamera();
ZtQrScanPage<String>(accept: readInvite, scanView: camera.build);
camera.read('zt:abc');          // a code
camera.permission(false);       // the camera refused
```
