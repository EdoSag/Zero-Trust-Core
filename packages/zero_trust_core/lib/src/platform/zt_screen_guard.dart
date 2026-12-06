import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Screenshot protection (security audit 2026-12, M4).
///
/// On Android the core keeps the app's screen out of screenshots, screen
/// recordings, casts and the recent-apps preview while the guard is on. It
/// is applied natively when the app starts, so an app needs no code for it.
/// An app that wants it on before the person has chosen says so in its
/// manifest, inside `<application>`:
///
/// ```xml
/// <meta-data android:name="bz.zerotrust.core.SCREEN_GUARD"
///            android:value="true" />
/// ```
///
/// The person can always allow screenshots: `ZtSettingsPage` shows
/// "Allow screenshots" under Security. The choice is kept per app, on the
/// device.
class ZtScreenGuard {
  const ZtScreenGuard._();

  static const _channel = MethodChannel('bz.zerotrust.core/screen_guard');

  static bool get _supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Whether the screen is guarded now, or null where there is no such
  /// guard (everything but Android).
  static Future<bool?> isOn() async {
    if (!_supported) return null;
    try {
      final state = await _channel.invokeMapMethod<String, Object?>('state');
      final on = state?['on'];
      return on is bool ? on : null;
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  /// Allows screenshots ([allow] true) or guards the screen again. Takes
  /// effect at once and is remembered.
  static Future<void> allowScreenshots(bool allow) async {
    if (!_supported) return;
    await _channel.invokeMethod<void>('setAllowScreenshots', {'allow': allow});
  }
}
