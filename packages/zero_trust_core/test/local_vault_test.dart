import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:zero_trust_core/zero_trust_core.dart';

import 'support/fake_backend.dart';

void main() {
  late InMemoryLocalVaultKeyStore keys;
  late InMemoryLocalVaultKeyStore file;
  late InMemoryLocalDeviceAuth auth;

  LocalVault vault() => LocalVault(
      keyStore: keys, fallback: file, deviceAuth: auth, params: fast);

  setUp(() {
    keys = InMemoryLocalVaultKeyStore();
    file = InMemoryLocalVaultKeyStore();
    auth = InMemoryLocalDeviceAuth(available: false);
  });

  test('create keeps a random key in the key store; unlock returns it',
      () async {
    expect(await vault().exists(), isFalse);
    final created = await vault().create();
    final dek = Uint8List.fromList(created.dek);
    expect(created.local, isTrue);
    expect(dek, hasLength(32));
    expect(await vault().exists(), isTrue);

    // A new object, as after an app restart.
    final opened = await vault().unlock();
    expect(opened!.dek, dek);
    expect(opened.local, isTrue);
    expect(file.value, isNull, reason: 'no bare key outside the key store');

    final other =
        await LocalVault(keyStore: InMemoryLocalVaultKeyStore(), params: fast)
            .create();
    expect(other.dek, isNot(dek), reason: 'each vault has its own key');
  });

  test('an existing key is never replaced', () async {
    await vault().create();
    final before = keys.value;
    await expectLater(vault().create(), throwsStateError);
    expect(keys.value, before);
  });

  test('no key store: a passcode is required, and seals the key in the file',
      () async {
    keys.available = false;
    await expectLater(
        vault().create(), throwsA(isA<LocalVaultNeedsPasscode>()));
    expect(file.value, isNull);

    final created = await vault().create(passcode: 'tea-1234');
    final dek = Uint8List.fromList(created.dek);
    final stored = (jsonDecode(file.value!) as Map).cast<String, Object?>();
    expect(stored.containsKey('dek'), isFalse,
        reason: 'the bare key is never written to a file');
    expect(file.value, isNot(contains(base64.encode(dek))));
    expect(await vault().lock(), LocalVaultLock.passcode);

    await expectLater(
        vault().unlock(passcode: 'wrong'), throwsA(isA<WrongPasscode>()));
    await expectLater(vault().unlock(), throwsA(isA<WrongPasscode>()));
    expect((await vault().unlock(passcode: 'tea-1234'))!.dek, dek);

    // With no key store there is nowhere to keep a bare key.
    await expectLater(vault().setPasscode(dek, null),
        throwsA(isA<LocalVaultNeedsPasscode>()));
    expect((await vault().unlock(passcode: 'tea-1234'))!.dek, dek);
  });

  test('passcode can be set, changed and removed; the key stays the same',
      () async {
    final dek = Uint8List.fromList((await vault().create()).dek);
    expect(await vault().lock(), LocalVaultLock.none);

    await vault().setPasscode(dek, '1234');
    expect(keys.value, isNot(contains('"dek"')));
    expect(await vault().lock(), LocalVaultLock.passcode);
    expect((await vault().unlock(passcode: '1234'))!.dek, dek);

    await vault().setPasscode(dek, '98765');
    await expectLater(
        vault().unlock(passcode: '1234'), throwsA(isA<WrongPasscode>()));
    expect((await vault().unlock(passcode: '98765'))!.dek, dek);

    await vault().setPasscode(dek, null);
    expect((await vault().unlock())!.dek, dek);

    await expectLater(vault().setPasscode(dek, '12'), throwsArgumentError);
    expect((await vault().unlock())!.dek, dek, reason: 'nothing changed');
  });

  test('a passcode set while the key store was away is not undone by it',
      () async {
    final dek = Uint8List.fromList((await vault().create()).dek);
    // The key store drops out (a keyring that isn't running); the new
    // passcode can only go to the file, and the old bare key can't be
    // removed.
    final oldEntry = keys.value;
    keys.available = false;
    await vault().setPasscode(dek, 'tea-1234');
    keys.available = true;
    keys.value = oldEntry; // a real key store that is away deletes nothing

    expect(await vault().lock(), LocalVaultLock.passcode);
    await expectLater(vault().unlock(), throwsA(isA<WrongPasscode>()));
    expect((await vault().unlock(passcode: 'tea-1234'))!.dek, dek);

    // The next change lands in the key store and wins from there.
    await vault().setPasscode(dek, 'new-5678');
    await expectLater(
        vault().unlock(passcode: 'tea-1234'), throwsA(isA<WrongPasscode>()));
    expect((await vault().unlock(passcode: 'new-5678'))!.dek, dek);
  });

  test('with a screen lock the device asks; cancelling opens nothing',
      () async {
    final dek = Uint8List.fromList((await vault().create()).dek);
    auth.available = true;
    expect(await vault().lock(), LocalVaultLock.device);

    auth.passes = false;
    expect(await vault().unlock(reason: 'Unlock'), isNull);
    auth.passes = true;
    expect((await vault().unlock(reason: 'Unlock'))!.dek, dek);
    expect(auth.prompts, 2);

    // A passcode replaces the device prompt.
    await vault().setPasscode(dek, '1234');
    expect((await vault().unlock(passcode: '1234'))!.dek, dek);
    expect(auth.prompts, 2);
  });

  test('destroy forgets the key; a lost key is reported, not replaced',
      () async {
    await vault().create();
    await vault().destroy();
    expect(await vault().exists(), isFalse);
    await expectLater(vault().unlock(), throwsA(isA<LocalVaultKeyLost>()));
  });
}
