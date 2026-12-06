import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zero_trust_core/zero_trust_core.dart';

import 'support/fake_backend.dart';
import 'support/fake_sync_backend.dart';

/// A server that must never be reached.
class _NoServer implements SyncBackend {
  int calls = 0;

  @override
  Future<List<RemoteItem>> pull(String app, {DateTime? since}) async {
    calls++;
    return const [];
  }

  @override
  Future<List<RemoteItem>> fetch(String app, Set<String> itemIds) async {
    calls++;
    return const [];
  }

  @override
  Future<Set<String>> pushAll(String app, List<RemoteItem> items) async {
    calls++;
    return const {};
  }

  @override
  Future<void> Function() subscribe(
      String app, void Function(RemoteItem) onChange) {
    calls++;
    return () async {};
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late FakeBackend backend;
  late AccountService account;
  late Map<String, InMemoryItemStore> stores;

  ProviderContainer container(SyncBackend server) {
    final c = ProviderContainer(overrides: [
      ztAppConfigProvider.overrideWithValue(
          const ZtAppConfig(appId: 'notes', displayName: 'Zero-Trust Notes')),
      accountServiceProvider.overrideWithValue(account),
      ztPreferencesStoreProvider.overrideWithValue(InMemoryPreferencesStore()),
      ztSyncBackendProvider.overrideWithValue(server),
      ztDeviceIdStoreProvider.overrideWithValue(InMemoryDeviceIdStore()),
      // One store per owner, as the files on a device are.
      ztLocalStoreProvider.overrideWith((ref) async {
        final owner = ref.watch(ztVaultOwnerProvider);
        if (owner == null) throw const VaultIsLocked();
        return stores.putIfAbsent(owner, InMemoryItemStore.new);
      }),
    ]);
    addTearDown(c.dispose);
    c.listen(ztSyncControllerProvider, (_, __) {});
    return c;
  }

  setUp(() {
    backend = FakeBackend();
    account = AccountService(backend, params: fast, legacyParams: fast);
    stores = {};
  });

  test('a local vault saves on the device and never reaches a server',
      () async {
    final server = _NoServer();
    final c = container(server);
    final vault = c.read(vaultControllerProvider.notifier);
    await vault.open(
        UnlockResult(dek: Uint8List.fromList(List.filled(32, 3)), local: true));

    final state = c.read(vaultControllerProvider) as VaultUnlocked;
    expect(state.local, isTrue);
    expect(state.identity, isNull, reason: 'no sharing identity');
    expect(state.suiteKey, isNull);
    expect(c.read(ztVaultOwnerProvider), ztLocalOwnerId);
    expect(c.read(ztLocalVaultOpenProvider), isTrue);

    final engine = await c.read(ztSyncEngineProvider.future);
    expect(engine.backend, isA<LocalOnlySyncBackend>());
    final sync = c.read(ztSyncControllerProvider.notifier);
    await sync.save('a', {'title': 'Kept here'});
    await sync.syncNow();
    await Future<void>.delayed(const Duration(milliseconds: 50));

    expect(
        (await stores[ztLocalOwnerId]!.get('a'))!.json, {'title': 'Kept here'});
    final status = c.read(ztSyncControllerProvider);
    expect(status.error, isNull);
    expect(status.isSyncing, isFalse);
    await expectLater(engine.sync(), throwsA(isA<LocalOnlyVault>()));
    expect(server.calls, 0);

    // Shared spaces need an account.
    expect(() => c.read(ztSpaceStoreOpenerProvider), throwsA(anything));
  });

  test('an account vault still syncs as before, in its own store', () async {
    final server = FakeSyncBackend()..serverNow = () => DateTime.now().toUtc();
    final c = container(server);
    final signedUp = await account.signUp(
        email: 'edo@example.com', password: 'correct horse battery');
    await c.read(vaultControllerProvider.notifier).open(signedUp);

    expect(c.read(ztLocalVaultOpenProvider), isFalse);
    expect(c.read(ztVaultOwnerProvider), backend.currentUserId);
    final engine = await c.read(ztSyncEngineProvider.future);
    await engine.save('a', {'title': 'Synced'});
    await engine.sync();
    expect(server.rows.keys, contains('notes/a'));
    expect(stores.keys, [backend.currentUserId]);
  });
}
