import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:zero_trust_core/zero_trust_core.dart';

import 'support/fake_sync_backend.dart';

/// A backup file for data kept on this device only (no account).
void main() {
  const password = 'long backup password';
  const fast = KdfParams(algorithm: 'pbkdf2-sha256', iterations: 10);
  final at = DateTime.utc(2026, 10, 1); // before the fake server's clock

  late InMemoryItemStore store;
  late InMemoryAttachmentCache cache;
  late ZtAttachments files;

  ZtAttachments localFiles(AttachmentCache cache) => ZtAttachments(
      appId: 'notes',
      userId: ztLocalOwnerId,
      backend: const LocalOnlyAttachmentBackend(),
      cache: cache);

  setUp(() {
    store = InMemoryItemStore();
    cache = InMemoryAttachmentCache();
    files = localFiles(cache);
  });

  Future<Uint8List> backUp() async => (await ZtBackup.createLocal(
          app: 'notes',
          store: store,
          readFile: files.readSealed,
          password: password,
          params: fast))
      .bytes;

  test('items and files come back on a new device', () async {
    final photo = Uint8List.fromList(List.generate(500, (i) => i % 251));
    final ref = await files.put(photo);
    await store.put(LocalItem(itemId: 'a', updatedAt: at, json: {
      'title': 'One',
      'files': [ref.toJson()],
    }));
    await store.put(
        LocalItem(itemId: 'gone', updatedAt: at, json: null, deleted: true));

    final contents = await ZtBackup.open(await backUp(), password);
    expect(contents.itemCount, 1);
    expect(contents.missingFiles, 0);

    final newStore = InMemoryItemStore();
    final newFiles = localFiles(InMemoryAttachmentCache());
    final result = await ZtBackup.restoreLocal(
        contents: contents, app: 'notes', store: newStore, files: newFiles);

    expect(result.restored, 1);
    expect(result.files, 1);
    final item = (await newStore.get('a'))!;
    expect(item.json!['title'], 'One');
    expect(item.updatedAt, at);
    expect(await newFiles.read(ref), photo);
    expect(await newStore.get('gone'), isNull);
  });

  test('what changed on the device after the backup is kept', () async {
    await store.put(LocalItem(itemId: 'a', updatedAt: at, json: {'t': 'old'}));
    await store.put(LocalItem(itemId: 'b', updatedAt: at, json: {'t': 'b'}));
    final contents = await ZtBackup.open(await backUp(), password);

    final later = at.add(const Duration(days: 1));
    await store
        .put(LocalItem(itemId: 'a', updatedAt: later, json: {'t': 'new'}));
    await store.put(
        LocalItem(itemId: 'b', updatedAt: later, json: null, deleted: true));

    final result = await ZtBackup.restoreLocal(
        contents: contents, app: 'notes', store: store);

    expect(result.restored, 0);
    expect(result.skipped, 2);
    expect((await store.get('a'))!.json, {'t': 'new'});
    expect((await store.get('b'))!.deleted, isTrue);
  });

  test('the wrong password opens nothing', () async {
    await store.put(LocalItem(itemId: 'a', updatedAt: at, json: {'t': 'x'}));
    await expectLater(ZtBackup.open(await backUp(), 'another long password'),
        throwsA(isA<WrongBackupPassword>()));
  });

  test('a file that is not on the device is counted, not fatal', () async {
    final ref = await localFiles(InMemoryAttachmentCache())
        .put(Uint8List.fromList([1, 2, 3]));
    await store.put(LocalItem(itemId: 'a', updatedAt: at, json: {
      'files': [ref.toJson()],
    }));
    final contents = await ZtBackup.open(await backUp(), password);
    expect(contents.itemCount, 1);
    expect(contents.missingFiles, 1);
  });

  test('the file also restores into an account', () async {
    await store.put(LocalItem(itemId: 'a', updatedAt: at, json: {'t': 'x'}));
    final contents = await ZtBackup.open(await backUp(), password);
    final server = FakeSyncBackend();
    final dek = Uint8List.fromList(List.generate(32, (i) => i));

    final result = await ZtBackup.restore(
        contents: contents, dek: dek, backend: server, deviceId: 'dev');

    expect(result.restored, 1);
    expect((await server.fetch('notes', {'a'})).single.itemId, 'a');
  });

  test('another app\'s backup restores nothing here', () async {
    await store.put(LocalItem(itemId: 'a', updatedAt: at, json: {'t': 'x'}));
    final contents = await ZtBackup.open(await backUp(), password);
    final other = InMemoryItemStore();
    final result = await ZtBackup.restoreLocal(
        contents: contents, app: 'tasks', store: other);
    expect(result.restored, 0);
    expect(await other.all(), isEmpty);
  });
}
