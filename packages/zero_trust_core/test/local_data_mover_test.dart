import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:zero_trust_core/zero_trust_core.dart';

import 'support/fake_sync_backend.dart';

void main() {
  late InMemoryItemStore local;
  late InMemoryItemStore accountStore;
  late FakeSyncBackend server;
  late ItemSyncEngine engine;

  setUp(() async {
    local = InMemoryItemStore();
    accountStore = InMemoryItemStore();
    server = FakeSyncBackend()..serverNow = () => DateTime.now().toUtc();
    engine = await ItemSyncEngine.fromVault(
      appId: 'notes',
      appKey: Uint8List.fromList(List.filled(32, 7)),
      deviceId: 'device-a',
      store: accountStore,
      backend: server,
    );
  });

  tearDown(() => engine.close());

  Future<void> onDevice(String id, Map<String, Object?> json,
          {bool deleted = false}) =>
      local.put(LocalItem(
          itemId: id,
          updatedAt: DateTime.utc(2026, 11, 1),
          json: deleted ? null : json,
          deleted: deleted,
          dirty: true));

  test('items move into the account store and are uploaded by sync', () async {
    await onDevice('a', {'title': 'One'});
    await onDevice('b', {'title': 'Two'});
    await onDevice('gone', {}, deleted: true);

    final progress = <(int, int)>[];
    final moved = await LocalDataMover(from: local, into: engine)
        .move(onProgress: (done, total) => progress.add((done, total)));

    expect(moved, 2);
    expect(progress.last, (2, 2));
    expect((await accountStore.get('a'))!.json, {'title': 'One'});
    expect((await accountStore.get('a'))!.updatedAt, DateTime.utc(2026, 11, 1),
        reason: 'keeps its edit time, so a newer edit elsewhere wins');
    expect(await accountStore.get('gone'), isNull);
    expect(server.rows, isEmpty);
    await engine.sync();
    expect(server.rows.keys, containsAll(['notes/a', 'notes/b']));
    // Nothing is removed from the device by the mover itself.
    expect(await local.all(), hasLength(3));
  });

  test('running again after an interruption moves nothing twice', () async {
    await onDevice('a', {
      'title': 'One',
      'tags': ['x', 'y']
    });
    await onDevice('b', {'title': 'Two'});
    // The first run got as far as "a".
    await engine.save('a', {
      'tags': ['x', 'y'],
      'title': 'One'
    });

    final moved = await LocalDataMover(from: local, into: engine).move();
    expect(moved, 1);
    expect((await accountStore.get('b'))!.json, {'title': 'Two'});
  });

  test('on a clash the account wins, unless the app merges', () async {
    await onDevice('a', {'title': 'On device'});
    await engine.save('a', {'title': 'In account'});

    expect(await LocalDataMover(from: local, into: engine).move(), 0);
    expect((await accountStore.get('a'))!.json, {'title': 'In account'});

    final moved = await LocalDataMover(
      from: local,
      into: engine,
      hooks: ZtLocalMove(
          merge: (device, account) =>
              {'title': '${account['title']} + ${device['title']}'}),
    ).move();
    expect(moved, 1);
    expect((await accountStore.get('a'))!.json,
        {'title': 'In account + On device'});
  });

  test('an id deleted in the account takes the device copy', () async {
    await onDevice('a', {'title': 'Kept on device'});
    await engine.save('a', {'title': 'Old'});
    await engine.delete('a');

    expect(await LocalDataMover(from: local, into: engine).move(), 1);
    final item = (await accountStore.get('a'))!;
    expect(item.deleted, isFalse);
    expect(item.json, {'title': 'Kept on device'});
  });

  test('remapId gives items their account ids', () async {
    await onDevice('local-1', {'title': 'One'});
    final moved = await LocalDataMover(
      from: local,
      into: engine,
      hooks: ZtLocalMove(remapId: (id, json) async => 'account-$id'),
    ).move();
    expect(moved, 1);
    expect(await accountStore.get('local-1'), isNull);
    expect((await accountStore.get('account-local-1'))!.json, {'title': 'One'});
  });

  test('attachment files move with their items and wait for upload', () async {
    final localFiles = InMemoryAttachmentCache();
    final localAttachments = ZtAttachments(
        appId: 'notes',
        userId: ztLocalOwnerId,
        backend: const LocalOnlyAttachmentBackend(),
        cache: localFiles);
    final photo = Uint8List.fromList(List.generate(500, (i) => i % 251));
    final ref = await localAttachments.put(photo, name: 'photo.jpg');
    await localAttachments.flush().catchError((Object _) {});
    expect(await localFiles.pendingUploads(), {ref.id},
        reason: 'never uploaded while on this device only');
    await onDevice('a', {
      'title': 'With photo',
      'files': [ref.toJson()],
    });

    final cloud = InMemoryAttachmentBackend();
    final accountFiles = InMemoryAttachmentCache();
    final accountAttachments = ZtAttachments(
        appId: 'notes', userId: 'user-1', backend: cloud, cache: accountFiles);

    await LocalDataMover(
            from: local,
            into: engine,
            fromFiles: localFiles,
            intoFiles: accountAttachments)
        .move();
    await accountAttachments.flush();

    final moved = (await accountStore.get('a'))!.json!;
    final movedRef = ZtAttachmentRef.fromJson(
        ((moved['files']! as List).single as Map).cast<String, Object?>());
    expect(await accountAttachments.read(movedRef), photo);
    expect(await accountAttachments.pendingUploadCount(), 0);
    expect(await cloud.download(accountAttachments.pathOf(ref.id)),
        accountFiles.files[ref.id]);
  });

  group('keeping a copy on the device', () {
    test('account items are copied with their edit times, deletes are not',
        () async {
      await engine.save('a', {'title': 'One'}, at: DateTime.utc(2026, 11, 1));
      await engine.save('b', {'title': 'Two'});
      await engine.save('gone', {'title': 'Deleted'});
      await engine.delete('gone');

      final copied =
          await LocalDataMover.toDevice(from: accountStore, into: local).move();

      expect(copied, 2);
      expect((await local.get('a'))!.json, {'title': 'One'});
      expect((await local.get('a'))!.updatedAt, DateTime.utc(2026, 11, 1));
      expect(await local.get('gone'), isNull);
      expect((await accountStore.all()).length, 3,
          reason: 'the account keeps everything');
    });

    test('files come along, fetched from the server when not on the device',
        () async {
      final cloud = InMemoryAttachmentBackend();
      final uploader = ZtAttachments(
          appId: 'notes',
          userId: 'user-1',
          backend: cloud,
          cache: InMemoryAttachmentCache());
      final photo = Uint8List.fromList(List.generate(300, (i) => i % 200));
      final ref = await uploader.put(photo);
      await uploader.flush();
      await engine.save('a', {
        'files': [ref.toJson()],
      });

      // This device never opened the photo.
      final accountFiles = ZtAttachments(
          appId: 'notes',
          userId: 'user-1',
          backend: cloud,
          cache: InMemoryAttachmentCache());
      final deviceCache = InMemoryAttachmentCache();
      final deviceFiles = ZtAttachments(
          appId: 'notes',
          userId: ztLocalOwnerId,
          backend: const LocalOnlyAttachmentBackend(),
          cache: deviceCache);

      await LocalDataMover.toDevice(
              from: accountStore,
              into: local,
              readFile: accountFiles.readSealed,
              intoFiles: deviceFiles)
          .move();

      expect(await deviceFiles.read(ref), photo);
    });

    test('a file that cannot be fetched stops the copy', () async {
      final ref = await ZtAttachments(
              appId: 'notes',
              userId: 'user-1',
              backend: InMemoryAttachmentBackend(),
              cache: InMemoryAttachmentCache())
          .put(Uint8List.fromList([1, 2, 3]));
      await engine.save('a', {
        'files': [ref.toJson()],
      });
      final offline = ZtAttachments(
          appId: 'notes',
          userId: 'user-1',
          backend: InMemoryAttachmentBackend(),
          cache: InMemoryAttachmentCache());

      await expectLater(
          LocalDataMover.toDevice(
                  from: accountStore,
                  into: local,
                  readFile: offline.readSealed,
                  intoFiles: ZtAttachments(
                      appId: 'notes',
                      userId: ztLocalOwnerId,
                      backend: const LocalOnlyAttachmentBackend(),
                      cache: InMemoryAttachmentCache()))
              .move(),
          throwsA(isA<AttachmentNotFound>()));
      expect(await local.get('a'), isNull,
          reason: 'the item is not copied without its file');
    });
  });

  test('adopting a file again still uploads it', () async {
    const id = '0123456789abcdef0123456789abcdef';
    final cache = InMemoryAttachmentCache();
    final cloud = InMemoryAttachmentBackend();
    final files = ZtAttachments(
        appId: 'notes', userId: 'user-1', backend: cloud, cache: cache);
    final sealed = Uint8List.fromList([1, 2, 3]);
    // A move cut short after the file was written, before it was queued.
    await cache.write(id, sealed);
    expect(await cache.pendingUploads(), isEmpty);

    await files.adoptSealed(id, sealed);
    await files.flush();

    expect(await cloud.download(files.pathOf(id)), sealed);
  });
}
