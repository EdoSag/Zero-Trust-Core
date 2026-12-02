import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';
import 'package:zt_crypto/zt_crypto.dart';

import '../platform/zt_platform.dart';
import 'account_service.dart';

/// The owner id of data kept on this device only, where an account's data
/// uses the account's user id (a UUID, so the two can't clash): the store
/// is `zt_<appId>_local.db` and attachments live in
/// `zt_attachments_<appId>_local`.
const ztLocalOwnerId = 'local';

/// The passcode is wrong.
class WrongPasscode implements Exception {
  const WrongPasscode();
  @override
  String toString() => 'WrongPasscode';
}

/// The key of this device's data can't be read: the phone's key store was
/// reset (or an app update lost it) and no passcode protects a copy. The
/// data on this device can no longer be opened; a backup file can be
/// restored into a new vault.
class LocalVaultKeyLost implements Exception {
  const LocalVaultKeyLost();
  @override
  String toString() => 'LocalVaultKeyLost';
}

/// This device has no key store to keep the key in (a Linux desktop with
/// no keyring), so the data needs a passcode: call
/// `LocalVault.create(passcode: ...)`.
class LocalVaultNeedsPasscode implements Exception {
  const LocalVaultNeedsPasscode();
  @override
  String toString() => 'LocalVaultNeedsPasscode';
}

/// Something tried to reach the server for data that is kept on this
/// device only. Sync and uploads throw this instead of sending anything.
class LocalOnlyVault implements Exception {
  const LocalOnlyVault();
  @override
  String toString() => 'LocalOnlyVault';
}

/// Where the key of this device's data is kept. One entry per app: every
/// app has its own key store namespace and its own files anyway.
///
/// The entry is JSON, so its format can change later:
/// `{"v":1,"dek":"<base64>"}`, or with a passcode
/// `{"v":1,"sealed":"<base64>","salt":"<base64>","kdf":{...}}`.
abstract interface class LocalVaultKeyStore {
  /// Whether secrets can be kept here at all. False on a Linux desktop
  /// with no keyring, where only a passcode-sealed entry in a file works.
  Future<bool> isAvailable();

  Future<String?> read();
  Future<void> write(String value);
  Future<void> delete();
}

class InMemoryLocalVaultKeyStore implements LocalVaultKeyStore {
  InMemoryLocalVaultKeyStore({this.available = true});

  /// Simulates a device with (true) or without (false) a key store.
  bool available;
  String? value;

  @override
  Future<bool> isAvailable() async => available;

  @override
  Future<String?> read() async {
    if (!available) throw PlatformException(code: 'no_key_store');
    return value;
  }

  @override
  Future<void> write(String value) async {
    if (!available) throw PlatformException(code: 'no_key_store');
    this.value = value;
  }

  @override
  Future<void> delete() async => value = null;
}

/// [LocalVaultKeyStore] in the Android Keystore, the iOS Keychain
/// (`unlocked_this_device`: readable only while the phone is unlocked, and
/// never copied to backups or another device) and, on Linux, the Secret
/// Service through libsecret (inside a Flatpak: the Secret portal).
class SecureLocalVaultKeyStore implements LocalVaultKeyStore {
  const SecureLocalVaultKeyStore();

  static const FlutterSecureStorage _secure = FlutterSecureStorage(
    aOptions: AndroidOptions(storageNamespace: 'zt_local'),
    iOptions:
        IOSOptions(accessibility: KeychainAccessibility.unlocked_this_device),
  );

  static const entry = 'zt_local_dek_v1';
  static const _probe = 'zt_local_probe';

  @override
  Future<bool> isAvailable() async {
    if (kIsWeb) return false;
    try {
      // A keyring that is missing only fails when it is used.
      await _secure.write(key: _probe, value: '1');
      return await _secure.read(key: _probe) == '1';
    } on Object {
      return false;
    }
  }

  @override
  Future<String?> read() => _secure.read(key: entry);

  @override
  Future<void> write(String value) => _secure.write(key: entry, value: value);

  @override
  Future<void> delete() => _secure.delete(key: entry);
}

/// The passcode-sealed entry in a file next to the data
/// (`zt_<appId>_local.key`), for a device with no key store. Only ever
/// holds a sealed key, never a bare one.
class FileLocalVaultKeyStore implements LocalVaultKeyStore {
  const FileLocalVaultKeyStore(this.appId);

  final String appId;

  String get _name => 'zt_${appId}_local.key';

  @override
  Future<bool> isAvailable() async => !kIsWeb;

  @override
  Future<String?> read() => ztReadTextFile(_name);

  @override
  Future<void> write(String value) => ztWriteTextFile(_name, value);

  @override
  Future<void> delete() => ztDeleteTextFile(_name);
}

/// Asks the person holding the device to prove it is theirs with the
/// device's own lock: its PIN, pattern, password, fingerprint or face.
abstract interface class LocalDeviceAuth {
  /// The device has a screen lock this app can ask for. False on a phone
  /// with no screen lock, and on desktop, where the session's own lock (or
  /// a passcode) protects the data instead.
  Future<bool> isAvailable();

  /// True when the person passed. False when they cancelled or failed.
  Future<bool> authenticate(String reason);
}

class InMemoryLocalDeviceAuth implements LocalDeviceAuth {
  InMemoryLocalDeviceAuth({this.available = true, this.passes = true});

  bool available;
  bool passes;
  int prompts = 0;

  @override
  Future<bool> isAvailable() async => available;

  @override
  Future<bool> authenticate(String reason) async {
    prompts++;
    return passes;
  }
}

/// [LocalDeviceAuth] through the phone's own prompt (Android, iOS).
class PlatformLocalDeviceAuth implements LocalDeviceAuth {
  PlatformLocalDeviceAuth({LocalAuthentication? localAuth})
      : _localAuth = localAuth ?? LocalAuthentication();

  final LocalAuthentication _localAuth;

  static bool get _supported =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  @override
  Future<bool> isAvailable() async {
    if (!_supported) return false;
    try {
      // True when the phone has a screen lock or enrolled biometrics.
      return await _localAuth.isDeviceSupported();
    } on Object {
      return false;
    }
  }

  @override
  Future<bool> authenticate(String reason) async {
    try {
      return await _localAuth.authenticate(
        localizedReason: reason,
        persistAcrossBackgrounding: true,
      );
    } on Object {
      return false;
    }
  }
}

/// How the data on this device is locked.
enum LocalVaultLock {
  /// A passcode the user chose for this app. Asked on every unlock.
  passcode,

  /// The device's own screen lock (PIN, pattern, fingerprint, face).
  device,

  /// Nothing to ask: a phone with no screen lock, or a desktop whose
  /// keyring is opened by the session's sign-in. The data is still
  /// encrypted and its key still sits in the key store.
  none,
}

/// An app's data kept on this device only, with no account: a random data
/// key (DEK) made on the device and kept in its key store, never sent
/// anywhere. From that key on everything is the same as for an account:
/// `VaultController.unlock(dek, local: true)` derives the per-app key and
/// the encrypted store is the same format.
///
/// The key store holds the key; the device's screen lock (or an optional
/// passcode) decides who may use it. There is no server copy, so a wiped
/// key store with no passcode loses the data ([LocalVaultKeyLost]): apps
/// point local users at backup files.
class LocalVault {
  LocalVault({
    required LocalVaultKeyStore keyStore,
    LocalVaultKeyStore? fallback,
    LocalDeviceAuth? deviceAuth,
    this.params = KdfParams.current,
  })  : _keys = keyStore,
        _fallback = fallback,
        _deviceAuth = deviceAuth;

  final LocalVaultKeyStore _keys;

  /// Where a passcode-sealed entry goes when [_keys] isn't available.
  final LocalVaultKeyStore? _fallback;
  final LocalDeviceAuth? _deviceAuth;

  /// How a passcode is stretched: the same as account passwords.
  final KdfParams params;

  /// The same minimum as backup passwords would be too much for something
  /// typed on every open; the key store entry is not reachable by other
  /// apps, so the passcode guards against someone holding the unlocked
  /// device.
  static const minPasscodeLength = 4;

  static final List<int> _aad = utf8.encode('zt/local-dek/v1');
  static const _kekInfo = 'zt/local-kek/v1';

  /// The stored key entry. Normally only one place holds one. When both do
  /// (the key store was unreachable while the key was stored again, so the
  /// older entry couldn't be removed), the one written last is the vault's:
  /// an older entry must never bring back a passcode that was changed, or
  /// open a vault that has since been given one.
  Future<({LocalVaultKeyStore store, Map<String, Object?> entry})?>
      _entry() async {
    ({LocalVaultKeyStore store, Map<String, Object?> entry})? best;
    for (final store in [_keys, if (_fallback != null) _fallback]) {
      final String? raw;
      try {
        if (!await store.isAvailable()) continue;
        raw = await store.read();
      } on Object {
        continue;
      }
      if (raw == null) continue;
      try {
        final json = (jsonDecode(raw) as Map).cast<String, Object?>();
        if (json['v'] != 1) continue;
        // On a tie the file wins: it only gets an entry of its own when
        // the key store couldn't be seen, so couldn't be counted past.
        if (best == null || _writtenAt(json) >= _writtenAt(best.entry)) {
          best = (store: store, entry: json);
        }
      } on Object {
        continue;
      }
    }
    return best;
  }

  static int _writtenAt(Map<String, Object?> entry) =>
      entry['at'] is int ? entry['at']! as int : 0;

  /// A time for a new entry that is later than any entry already stored.
  Future<int> _nextWrittenAt() async {
    final now = DateTime.now().toUtc().millisecondsSinceEpoch;
    final found = await _entry();
    final last = found == null ? 0 : _writtenAt(found.entry);
    return now > last ? now : last + 1;
  }

  /// Whether this device holds a local vault's key (so there may be data
  /// on this device that belongs to no account).
  Future<bool> exists() async => await _entry() != null;

  /// Whether the key can be kept without a passcode. When false,
  /// [create] needs one.
  Future<bool> keyStoreAvailable() async {
    try {
      return await _keys.isAvailable();
    } on Object {
      return false;
    }
  }

  /// How [unlock] will ask.
  Future<LocalVaultLock> lock() async {
    final found = await _entry();
    if (found != null && found.entry['sealed'] != null) {
      return LocalVaultLock.passcode;
    }
    final auth = _deviceAuth;
    if (auth != null && await auth.isAvailable()) return LocalVaultLock.device;
    return LocalVaultLock.none;
  }

  /// Makes the vault's key and stores it, before any data is written, so a
  /// crash can never leave data behind with no key. Returns the key ready
  /// for `VaultController.unlock(dek, local: true)`.
  ///
  /// Throws [StateError] when a vault already exists (its key must not be
  /// replaced: the data under it would be lost) and
  /// [LocalVaultNeedsPasscode] when the device has no key store and no
  /// [passcode] was given.
  Future<UnlockResult> create({String? passcode}) async {
    if (await exists()) throw StateError('A local vault already exists');
    final dek = Kdf.randomBytes(32);
    try {
      await _store(dek, passcode);
    } on Object {
      dek.fillRange(0, dek.length, 0);
      rethrow;
    }
    return UnlockResult(dek: dek, local: true);
  }

  Future<void> _store(Uint8List dek, String? passcode) async {
    final keyStore = await keyStoreAvailable();
    final at = await _nextWrittenAt();
    if (passcode == null) {
      if (!keyStore) throw const LocalVaultNeedsPasscode();
      await _keys
          .write(jsonEncode({'v': 1, 'at': at, 'dek': ZtBase64.encode(dek)}));
      // A bare key is never left beside a sealed one.
      await _deleteQuietly(_fallback);
      return;
    }
    _checkPasscode(passcode);
    final salt = Kdf.newSalt();
    final kek = await _kek(passcode, salt, params);
    final String value;
    try {
      value = jsonEncode({
        'v': 1,
        'at': at,
        'sealed': ZtBase64.encode(await SealedBox.seal(dek, kek, aad: _aad)),
        'salt': ZtBase64.encode(salt),
        'kdf': params.toJson(),
      });
    } finally {
      kek.fillRange(0, kek.length, 0);
    }
    final target = keyStore ? _keys : _fallback;
    if (target == null) throw const LocalVaultNeedsPasscode();
    await target.write(value);
    // The other place's entry is now the older one: removed when it can
    // be, ignored by [_entry] when it can't.
    await _deleteQuietly(identical(target, _fallback) ? _keys : _fallback);
  }

  static Future<void> _deleteQuietly(LocalVaultKeyStore? store) async {
    try {
      await store?.delete();
    } on Object {
      // Nothing there.
    }
  }

  /// Opens the vault. With a passcode set, [passcode] is required
  /// ([WrongPasscode] when missing or wrong). Otherwise the device's own
  /// lock is asked for when it has one ([reason] is shown on that prompt);
  /// null means the person cancelled it.
  ///
  /// Throws [LocalVaultKeyLost] when there is no key to open.
  Future<UnlockResult?> unlock({String? passcode, String reason = ''}) async {
    final found = await _entry();
    if (found == null) throw const LocalVaultKeyLost();
    final entry = found.entry;
    final sealed = entry['sealed'] as String?;
    if (sealed != null) {
      if (passcode == null || passcode.isEmpty) throw const WrongPasscode();
      final kek = await _kek(
        passcode,
        ZtBase64.decode(entry['salt']! as String),
        KdfParams.fromJson((entry['kdf']! as Map).cast<String, Object?>()),
      );
      try {
        return UnlockResult(
            dek: await SealedBox.open(ZtBase64.decode(sealed), kek, aad: _aad),
            local: true);
      } on Object {
        throw const WrongPasscode();
      } finally {
        kek.fillRange(0, kek.length, 0);
      }
    }
    final auth = _deviceAuth;
    if (auth != null && await auth.isAvailable()) {
      if (!await auth.authenticate(reason)) return null;
    }
    return UnlockResult(
        dek: ZtBase64.decode(entry['dek']! as String), local: true);
  }

  /// Sets, changes or (with null) removes the passcode. [dek] is the open
  /// vault's key, from a fresh [unlock]; it is left as it is.
  ///
  /// Removing it needs a key store to keep the bare key in
  /// ([LocalVaultNeedsPasscode] otherwise).
  Future<void> setPasscode(Uint8List dek, String? passcode) =>
      _store(dek, passcode);

  /// Forgets the key. The data under it can't be opened again: delete the
  /// store and its attachments too. Only after the data moved into an
  /// account, or when the user chose to erase it.
  Future<void> destroy() async {
    await _deleteQuietly(_keys);
    await _deleteQuietly(_fallback);
  }

  static Future<Uint8List> _kek(
      String passcode, List<int> salt, KdfParams params) async {
    final master = await Kdf.deriveMasterKey(
        password: passcode, salt: salt, params: params);
    try {
      return await Kdf.hkdf(master, _kekInfo);
    } finally {
      master.fillRange(0, master.length, 0);
    }
  }

  static void _checkPasscode(String passcode) {
    if (passcode.length < minPasscodeLength) {
      throw ArgumentError(
          'Passcode must be at least $minPasscodeLength characters.');
    }
  }
}
