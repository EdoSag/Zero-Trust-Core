import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zero_trust_core/zero_trust_core.dart';
import 'package:zt_suite_items/zt_suite_items.dart';

/// In-memory `vault_items`, stamped with a server receive time.
class _Rows implements SyncBackend {
  final Map<String, RemoteItem> rows = {};
  final List<void Function(RemoteItem)> listeners = [];
  int pulls = 0;
  int fetches = 0;
  int _tick = 0;

  @override
  Future<List<RemoteItem>> pull(String app, {DateTime? since}) async {
    pulls++;
    return [
      for (final e in rows.entries)
        if (e.key.startsWith('$app/') &&
            (since == null || e.value.syncedAt!.isAfter(since)))
          e.value,
    ]..sort((a, b) => a.syncedAt!.compareTo(b.syncedAt!));
  }

  @override
  Future<List<RemoteItem>> fetch(String app, Set<String> itemIds) async {
    fetches++;
    return [
      for (final id in itemIds)
        if (rows['$app/$id'] case final row?) row,
    ];
  }

  @override
  Future<Set<String>> pushAll(String app, List<RemoteItem> items) async {
    for (final i in items) {
      final stored = RemoteItem(
        itemId: i.itemId,
        updatedAt: i.updatedAt,
        deviceId: i.deviceId,
        dataBlob: i.dataBlob,
        signature: i.signature,
        deleted: i.deleted,
        syncedAt: DateTime.now().toUtc().add(Duration(microseconds: ++_tick)),
      );
      rows['$app/${i.itemId}'] = stored;
      for (final l in List.of(listeners)) {
        l(stored);
      }
    }
    return {for (final i in items) i.itemId};
  }

  @override
  Future<void> Function() subscribe(
      String app, void Function(RemoteItem) onChange) {
    listeners.add(onChange);
    return () async => listeners.remove(onChange);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final dek = Uint8List.fromList(List.generate(32, (i) => i));

  group('ReadOnlySyncBackend', () {
    test('pulls, fetches and follows changes through the inner backend',
        () async {
      final rows = _Rows();
      final backend = ReadOnlySyncBackend(rows, reader: 'Phone');
      await backend.pull('contacts');
      await backend.fetch('contacts', {'a'});
      final cancel = backend.subscribe('contacts', (_) {});
      expect(rows.pulls, 1);
      expect(rows.fetches, 1);
      expect(rows.listeners, hasLength(1));
      await cancel();
      expect(rows.listeners, isEmpty);
    });

    test('never uploads, and names the reader when asked to', () async {
      final rows = _Rows();
      final backend = ReadOnlySyncBackend(rows, reader: 'Phone');
      expect(await backend.pushAll('contacts', const []), isEmpty);
      final item = RemoteItem(
          itemId: 'a', updatedAt: DateTime.utc(2026), deviceId: 'phone');
      await expectLater(
        backend.pushAll('contacts', [item]),
        throwsA(isA<StateError>().having(
            (e) => e.message, 'message', 'Phone never writes contacts items')),
      );
      expect(rows.rows, isEmpty);
    });
  });

  group('ZtSiblingKeys', () {
    late ProviderContainer c;
    final keysProvider =
        NotifierProvider<ZtSiblingKeys, Map<String, Uint8List>>(
            () => ZtSiblingKeys({'tasks', 'contacts'}));

    setUp(() {
      c = ProviderContainer(overrides: [
        ztAppConfigProvider.overrideWithValue(
            const ZtAppConfig(appId: 'phone', displayName: 'Zero-Trust Phone')),
        ztPreferencesStoreProvider
            .overrideWithValue(InMemoryPreferencesStore()),
      ]);
      c.listen(keysProvider, (_, __) {});
    });
    tearDown(() => c.dispose());

    test('derives each sibling key from the account key, leaving it as is',
        () async {
      final account = Uint8List.fromList(dek);
      await c.read(keysProvider.notifier).deriveFrom(account);
      final keys = c.read(keysProvider);
      expect(keys.keys, unorderedEquals(['tasks', 'contacts']));
      expect(keys['tasks'], await KeyHierarchy.appKey(dek, 'tasks'));
      expect(keys['contacts'], await KeyHierarchy.appKey(dek, 'contacts'));
      expect(account, dek);
    });

    test('locking the vault zeroes and drops the keys', () async {
      await c.read(keysProvider.notifier).deriveFrom(dek);
      final held = c.read(keysProvider)['tasks']!;
      await c
          .read(vaultControllerProvider.notifier)
          .unlock(Uint8List.fromList(dek));
      c.read(vaultControllerProvider.notifier).lock();
      expect(c.read(keysProvider), isEmpty);
      expect(held.every((b) => b == 0), isTrue);
    });

    test('a derive that finishes after a lock is dropped', () async {
      final notifier = c.read(keysProvider.notifier);
      final derive = notifier.deriveFrom(dek);
      notifier.clear();
      await derive;
      expect(c.read(keysProvider), isEmpty);
    });
  });

  group('ZtSiblingMirror', () {
    late Directory dir;
    late Uint8List contactsKey;
    late _Rows rows;
    late ItemSyncEngine owner;
    late ZtLocalStore ownerStore;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('zt_suite_items');
      contactsKey = await KeyHierarchy.appKey(dek, 'contacts');
      rows = _Rows();
      ownerStore = await ZtLocalStore.open(
          appKey: contactsKey, path: '${dir.path}/contacts.db');
      owner = await ItemSyncEngine.fromVault(
        appId: 'contacts',
        appKey: contactsKey,
        deviceId: 'contacts-app',
        store: ownerStore,
        backend: rows,
      );
    });
    tearDown(() async {
      await owner.close();
      await ownerStore.close();
      await dir.delete(recursive: true);
    });

    Future<ZtSiblingMirror> openMirror({String file = 'phone_contacts'}) =>
        ZtSiblingMirror.open(
          appId: 'contacts',
          appKey: contactsKey,
          path: '${dir.path}/$file.db',
          deviceId: 'phone-app',
          backend: rows,
          reader: 'Phone',
        );

    test('names the copy after the reader and the app', () {
      expect(ZtSiblingMirror.nameFor(reader: 'phone', appId: 'contacts'),
          'phone_contacts');
    });

    test('reads what the owning app wrote', () async {
      await owner.save('ada', {'name': 'Ada'});
      await owner.sync();

      final mirror = await openMirror();
      addTearDown(mirror.close);
      expect(mirror.lastRefreshOk, isNull);
      await mirror.refresh();
      expect(mirror.lastRefreshOk, isTrue);
      final items = await mirror.read();
      expect(items.single.itemId, 'ada');
      expect(items.single.json, {'name': 'Ada'});
    });

    test('nothing the reader saves reaches the account', () async {
      final mirror = await openMirror();
      addTearDown(mirror.close);
      await mirror.engine.save('eve', {'name': 'Eve'});
      await mirror.refresh();
      expect(mirror.lastRefreshOk, isFalse);
      expect(rows.rows, isEmpty);
    });

    test('a row it cannot open makes the refresh not ok', () async {
      await owner.save('ada', {'name': 'Ada'});
      await owner.sync();
      final good = rows.rows['contacts/ada']!;
      // Ada's sealed box and signature under another id: it fails the check.
      rows.rows['contacts/bad'] = RemoteItem(
        itemId: 'bad',
        updatedAt: good.updatedAt,
        deviceId: good.deviceId,
        dataBlob: good.dataBlob,
        signature: good.signature,
        syncedAt: good.syncedAt!.add(const Duration(microseconds: 1)),
      );

      final mirror = await openMirror();
      addTearDown(mirror.close);
      await mirror.refresh();
      expect(mirror.lastRefreshOk, isFalse);
      expect((await mirror.read()).map((i) => i.itemId), ['ada']);
    });

    test('a key zeroed by its owner mid-open still opens one copy', () async {
      await owner.save('ada', {'name': 'Ada'});
      await owner.sync();

      final key = Uint8List.fromList(contactsKey);
      final opening = ZtSiblingMirror.open(
        appId: 'contacts',
        appKey: key,
        path: '${dir.path}/phone_contacts.db',
        deviceId: 'phone-app',
        backend: rows,
        reader: 'Phone',
      );
      key.fillRange(0, key.length, 0);
      final mirror = await opening;
      addTearDown(mirror.close);
      await mirror.refresh();
      expect(mirror.lastRefreshOk, isTrue);
      expect((await mirror.read()).map((i) => i.itemId), ['ada']);
    });

    test('watch keeps a change made while its last list waits', () async {
      final mirror = await openMirror();
      addTearDown(mirror.close);
      final lists = StreamIterator(mirror.watch());
      addTearDown(lists.cancel);
      expect(await lists.moveNext(), isTrue);
      expect(lists.current, isEmpty);

      await mirror.store.put(LocalItem(
          itemId: 'ada', updatedAt: DateTime.utc(2026), json: {'name': 'Ada'}));
      expect(
          await lists.moveNext().timeout(const Duration(seconds: 5)), isTrue);
      expect(lists.current.map((i) => i.itemId), ['ada']);
    });

    test('watch shows each change after a refresh', () async {
      final mirror = await openMirror();
      addTearDown(mirror.close);
      final lists = StreamIterator(mirror.watch());
      addTearDown(lists.cancel);
      expect(await lists.moveNext(), isTrue);
      expect(lists.current, isEmpty);

      await owner.save('ada', {'name': 'Ada'});
      await owner.sync();
      await mirror.refresh();
      var ids = <String>[];
      while (!ids.contains('ada')) {
        expect(
            await lists.moveNext().timeout(const Duration(seconds: 5)), isTrue);
        ids = [for (final i in lists.current) i.itemId];
      }
      expect(ids, ['ada']);
    });

    test('a copy another key wrote is moved aside and pulled again', () async {
      final other = await KeyHierarchy.appKey(
          Uint8List.fromList(List.filled(32, 7)), 'contacts');
      final stale =
          await ZtLocalStore.open(appKey: other, path: '${dir.path}/x.db');
      await stale.put(LocalItem(
          itemId: 'old', updatedAt: DateTime.utc(2026), json: {'name': 'Old'}));
      await stale.close();

      await owner.save('ada', {'name': 'Ada'});
      await owner.sync();
      final mirror = await openMirror(file: 'x');
      addTearDown(mirror.close);
      await mirror.refresh();
      expect((await mirror.read()).map((i) => i.itemId), ['ada']);
    });

    test('closing twice is harmless', () async {
      final mirror = await openMirror();
      await mirror.close();
      await mirror.close();
    });
  });
}
