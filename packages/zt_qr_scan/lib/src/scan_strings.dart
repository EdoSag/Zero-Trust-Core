import 'package:flutter/widgets.dart';

/// The scan page's text in English and Hebrew (the suite's languages),
/// picked from the app's current locale. An app passes its own wording for
/// the title, the hint and the wrong-code message when it has better words.
class ZtQrScanStrings {
  const ZtQrScanStrings._(this._he);

  static const en = ZtQrScanStrings._(false);
  static const he = ZtQrScanStrings._(true);

  final bool _he;

  static ZtQrScanStrings forLocale(Locale? locale) =>
      switch (locale?.languageCode) { 'he' || 'iw' => he, _ => en };

  static ZtQrScanStrings of(BuildContext context) =>
      forLocale(Localizations.maybeLocaleOf(context));

  String get scanQr => _he ? 'סריקת קוד QR' : 'Scan QR code';
  String get scanCode => _he ? 'סריקת קוד' : 'Scan a code';
  String get hint => _he
      ? 'מכוונים את המצלמה אל קוד ה-QR. הוא נקרא רק בטלפון הזה.'
      : 'Point the camera at the QR code. It is read on this phone only.';
  String get hintAnyCode => _he
      ? 'מכוונים את המצלמה אל הברקוד או קוד ה-QR. הוא נקרא רק בטלפון הזה.'
      : 'Point the camera at the barcode or QR code. It is read on this '
          'phone only.';
  String get wrongCode => _he
      ? 'הקוד הזה לא מתאים כאן. מכוונים אל הקוד הנכון.'
      : "That code isn't one this app can use. Point at the right one.";
  String get cameraRefused => _he
      ? 'אין הרשאה למצלמה. אפשר לאשר אותה בהגדרות הטלפון כדי לסרוק.'
      : "The camera isn't allowed. Allow it in the phone's settings to scan.";
  String get tryAgain => _he ? 'לנסות שוב' : 'Try again';
  String get noCamera => _he
      ? 'אי אפשר לסרוק עם המצלמה במכשיר הזה.'
      : "This device can't scan with the camera.";
  String get lightOn => _he ? 'הדלקת הפנס' : 'Turn on the light';
  String get lightOff => _he ? 'כיבוי הפנס' : 'Turn off the light';
}
