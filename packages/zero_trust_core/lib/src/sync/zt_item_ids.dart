import 'dart:convert';
import 'dart:typed_data';

import 'package:cryptography/dart.dart';
import 'package:cryptography/cryptography.dart';
import 'package:zt_crypto/zt_crypto.dart';

/// Item ids that are the same on every device for the same name, without
/// showing the name to the server.
///
/// Some items are one per name: a day's totals (`day:2026-11-09`), a call in
/// the history (number, time, type). Their id has to come from the name, so
/// two devices don't make two items. A plain hash of the name would let the
/// server test guesses (every phone number, every day), so the id is an
/// HMAC-SHA256 of the name under a key only the account has, cut to 16 bytes
/// and written as 32 lowercase hex characters. This is ZT Fitness's scheme.
///
/// ```dart
/// final idKey = await ZtItemIds.deriveKey(appKey, 'zt/phone/item-id/v1');
/// final id = await ZtItemIds.keyed(idKey, 'call:+15551234567:1734300000:in');
/// ```
abstract final class ZtItemIds {
  /// The id key for [appKey], separate from it: HKDF with [info], which
  /// names the app and a version (`zt/fitness/item-id/v1`). Changing [info]
  /// changes every id, so an app picks it once.
  static Future<Uint8List> deriveKey(List<int> appKey, String info) =>
      Kdf.hkdf(appKey, info);

  /// The id for [name] under [idKey].
  static Future<String> keyed(List<int> idKey, String name) async {
    final mac = await const DartHmac(DartSha256())
        .calculateMac(utf8.encode(name), secretKey: SecretKeyData(idKey));
    return [
      for (final b in mac.bytes.take(16)) b.toRadixString(16).padLeft(2, '0'),
    ].join();
  }
}
