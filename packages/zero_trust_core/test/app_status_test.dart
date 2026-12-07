import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zero_trust_core/zero_trust_core.dart';

class _FakeChannel extends ZtAppStatusChannel {
  final published = <ZtAppStatus>[];

  @override
  Future<void> publish(ZtAppStatus status) async => published.add(status);
}

const _notes = ZtAppConfig(appId: 'notes', displayName: 'Zero-Trust Notes');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('the status an app tells', () {
    test('goes there and back as text', () {
      final status = ZtAppStatus(
        autoLock: const Duration(minutes: 5),
        biometric: true,
        version: '1.2.0',
        publishedAt: DateTime.utc(2026, 12, 7, 9),
      );
      final back = ZtAppStatus.fromValues(
          {...status.toValues(), 'screenshots_allowed': 'false'});
      expect(back.autoLock, const Duration(minutes: 5));
      expect(back.biometric, isTrue);
      expect(back.stayUnlocked, isFalse);
      expect(back.screenshotsAllowed, isFalse);
      expect(back.version, '1.2.0');
      expect(back.publishedAt, DateTime.utc(2026, 12, 7, 9));
      expect(back.published, isTrue);
    });

    test('"never" and broken values are not guessed', () {
      final never = ZtAppStatus.fromValues(const {
        'auto_lock': 'never',
        'stay_unlocked': 'true',
        'biometric': 'yes',
        'published_at': 'soon',
      });
      expect(never.autoLock, isNull);
      expect(never.stayUnlocked, isTrue);
      expect(never.biometric, isFalse);
      expect(never.screenshotsAllowed, isNull);
      expect(never.published, isFalse);
    });

    test('every answer from Android is read safely', () {
      final ok = ZtAppStatusChannel.answerFrom({
        'state': 'ok',
        'values': {'auto_lock': '0', 'hook': '1', 'bad': 3, 4: 'x'},
      });
      expect(ok.state, ZtAppStatusState.ok);
      expect(ok.status!.autoLock, Duration.zero);
      expect(ZtAppStatusChannel.answerFrom({'state': 'missing'}).state,
          ZtAppStatusState.missing);
      expect(ZtAppStatusChannel.answerFrom({'state': 'no_hook'}).state,
          ZtAppStatusState.noHook);
      expect(ZtAppStatusChannel.answerFrom({'state': 'other_signer'}).state,
          ZtAppStatusState.otherSigner);
      expect(
          ZtAppStatusChannel.answerFrom(null).state, ZtAppStatusState.noAnswer);
      expect(ZtAppStatusChannel.answerFrom({'state': 'what'}).state,
          ZtAppStatusState.noAnswer);
    });
  });

  test('an app names itself on sign-ins by its launcher name', () {
    expect(ztSignInName(_notes, '1.2.0', platform: TargetPlatform.android),
        'ZT Notes/1.2.0 (android)');
    expect(
        ztSignInName(
            const ZtAppConfig(appId: 'x', displayName: 'Sentinel'), null,
            platform: TargetPlatform.windows),
        'Sentinel/0 (windows)');
  });

  test('the vault tells its status when it unlocks, locks and on a new choice',
      () async {
    final channel = _FakeChannel();
    final c = ProviderContainer(overrides: [
      ztAppConfigProvider.overrideWithValue(_notes),
      ztPreferencesStoreProvider.overrideWithValue(InMemoryPreferencesStore()),
      ztAppStatusChannelProvider.overrideWithValue(channel),
    ]);
    addTearDown(c.dispose);
    final vault = c.read(vaultControllerProvider.notifier);

    await vault.unlock(Uint8List(32), local: true);
    await pumpEventQueue();
    expect(channel.published, hasLength(1));
    expect(channel.published.single.local, isTrue);
    expect(channel.published.single.published, isTrue);

    await c.read(ztAutoLockProvider.notifier).set(null);
    await pumpEventQueue();
    expect(channel.published.last.autoLock, isNull);

    vault.lock();
    await pumpEventQueue();
    expect(channel.published, hasLength(3));
    // Locked, the app is still one without an account.
    expect(channel.published.last.local, isTrue);
  });

  test('nothing is told before the vault has opened in this run', () async {
    final channel = _FakeChannel();
    final c = ProviderContainer(overrides: [
      ztAppConfigProvider.overrideWithValue(_notes),
      ztPreferencesStoreProvider.overrideWithValue(InMemoryPreferencesStore()),
      ztAppStatusChannelProvider.overrideWithValue(channel),
    ]);
    addTearDown(c.dispose);
    c.read(vaultControllerProvider.notifier);

    await c.read(ztAutoLockProvider.notifier).set(null);
    await pumpEventQueue();
    expect(channel.published, isEmpty);
  });
}
