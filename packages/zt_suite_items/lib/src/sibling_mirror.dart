import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zero_trust_core/zero_trust_core.dart';

import 'read_only_sync_backend.dart';

/// An app's own encrypted copy of a sibling app's items, opened with that
/// app's key and kept up to date from the account. It is a separate file
/// from the sibling's own, named `<reader>_<appId>` (ZT Phone's copy of ZT
/// Contacts is `phone_contacts`); deleting it loses nothing.
///
/// Unless [open] is told the reader may write, the engine runs on a
/// [ReadOnlySyncBackend], so nothing the reader does reaches the account.
class ZtSiblingMirror {
  ZtSiblingMirror({
    required this.appId,
    required this.store,
    required this.engine,
  });

  /// The sibling app: its key label and `vault_items.app` value.
  final String appId;
  final ZtLocalStore store;
  final ItemSyncEngine engine;

  AppLifecycleListener? _lifecycle;
  final _refreshed = StreamController<void>.broadcast();
  bool _closed = false;

  /// How the last [refresh] went: null before the first one finishes, then
  /// true (everything pulled) or false (offline or failed). A screen that
  /// plans from the list (ZT Calendar's planner) waits for it, so it never
  /// works from a list that is still arriving.
  bool? lastRefreshOk;

  /// The file name for a copy of [appId]'s items kept by [reader], such as
  /// `phone_contacts`. Apps that already keep a copy use this name, so the
  /// copy on the phone carries over.
  static String nameFor({required String reader, required String appId}) =>
      '${reader}_$appId';

  /// Opens the copy at [path] with the sibling's [appKey] (copied; the
  /// caller keeps and zeroes its own). A file this key can't read (a
  /// different account, or damaged) is moved aside and a fresh copy pulled.
  ///
  /// [writable] lets the engine upload: only for an app that writes the
  /// sibling's items itself (ZT Calendar creating a note).
  static Future<ZtSiblingMirror> open({
    required String appId,
    required Uint8List appKey,
    required String path,
    required String deviceId,
    required SyncBackend backend,
    String reader = 'This app',
    bool writable = false,
  }) async {
    // One copy, taken before the first await, serves the store and the
    // engine, so a caller zeroing its key mid-open can't split them.
    final key = Uint8List.fromList(appKey);
    try {
      ZtLocalStore store;
      try {
        store = await ZtLocalStore.open(appKey: key, path: path);
      } on LocalStoreUnreadable {
        await ZtLocalStore.moveAside(path);
        store = await ZtLocalStore.open(appKey: key, path: path);
      }
      try {
        final engine = await ItemSyncEngine.fromVault(
          appId: appId,
          appKey: key,
          deviceId: deviceId,
          store: store,
          backend:
              writable ? backend : ReadOnlySyncBackend(backend, reader: reader),
        );
        return ZtSiblingMirror(appId: appId, store: store, engine: engine);
      } on Object {
        await store.close();
        rethrow;
      }
    } finally {
      key.fillRange(0, key.length, 0);
    }
  }

  /// Pulls now, then follows live changes. With [refreshOnResume], it also
  /// pulls whenever the app comes back to the foreground.
  void start({bool refreshOnResume = true}) {
    refresh().ignore();
    engine.startLive();
    if (refreshOnResume) {
      _lifecycle = AppLifecycleListener(onResume: () => refresh().ignore());
    }
  }

  /// Pulls the account's latest. Offline, what's already on this device
  /// still shows; [lastRefreshOk] says which. A pull that had to skip rows
  /// it couldn't verify or open counts as not ok, since the list is short.
  Future<void> refresh() async {
    try {
      final result = await engine.sync();
      lastRefreshOk = result.rejected.isEmpty;
    } on Object {
      lastRefreshOk = false;
    }
    if (!_refreshed.isClosed) _refreshed.add(null);
  }

  /// The sibling's live (not deleted) items.
  Future<List<LocalItem>> read() => store.liveItems();

  /// The live items now, and again after every change or refresh.
  ///
  /// It listens before the first read, so a change while a list is read or
  /// waits for a paused listener shows in the next one. Reads run one at a
  /// time, so lists arrive in order.
  Stream<List<LocalItem>> watch() {
    late final StreamController<List<LocalItem>> out;
    StreamSubscription<Object?>? changes;
    StreamSubscription<Object?>? refreshes;
    var reading = Future<void>.value();
    void emit() {
      reading = reading.then((_) async {
        try {
          final items = await read();
          if (!out.isClosed) out.add(items);
        } on Object catch (e, s) {
          if (!out.isClosed) out.addError(e, s);
        }
      });
    }

    out = StreamController<List<LocalItem>>(
      onListen: () {
        changes = store.changes.listen((_) => emit());
        refreshes = _refreshed.stream.listen((_) => emit());
        emit();
      },
      onCancel: () async {
        await changes?.cancel();
        await refreshes?.cancel();
      },
    );
    return out.stream;
  }

  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    _lifecycle?.dispose();
    await _refreshed.close();
    await engine.close();
    await store.close();
  }
}

/// The body of a provider that keeps a [ZtSiblingMirror] for the signed-in
/// account: it opens the copy with [key], starts it, and closes it (and
/// zeroes its own copy of the key) when the provider is disposed, which a
/// key cleared on lock causes.
///
/// ```dart
/// final contactsMirrorProvider = FutureProvider<ZtSiblingMirror>((ref) =>
///     openSiblingMirror(ref,
///         reader: 'phone',
///         appId: 'contacts',
///         key: ref.watch(contactsKeyProvider)['contacts']));
/// ```
///
/// Throws [VaultIsLocked] when [key] is null or the vault locked while it
/// opened, and a [StateError] when no one is signed in. [name] overrides the
/// file name ([ZtSiblingMirror.nameFor] of [reader] and [appId]); [reader]
/// is the reading app's id, as in its own file names.
Future<ZtSiblingMirror> openSiblingMirror(
  Ref ref, {
  required String reader,
  required String appId,
  required Uint8List? key,
  String? name,
  bool writable = false,
  bool refreshOnResume = true,
}) async {
  if (key == null) throw const VaultIsLocked();
  final copy = Uint8List.fromList(key);
  var disposed = false;
  ref.onDispose(() {
    disposed = true;
    copy.fillRange(0, copy.length, 0);
  });
  final userId = ref.watch(accountServiceProvider).currentUserId;
  if (userId == null) throw StateError('Not signed in');
  final path = await ZtLocalStore.pathFor(
    appId: name ?? ZtSiblingMirror.nameFor(reader: reader, appId: appId),
    userId: userId,
  );
  final deviceId = await ref.watch(ztDeviceIdProvider.future);
  final backend = ref.watch(ztSyncBackendProvider);
  if (disposed) throw const VaultIsLocked();
  final mirror = await ZtSiblingMirror.open(
    appId: appId,
    appKey: copy,
    path: path,
    deviceId: deviceId,
    backend: backend,
    reader: reader,
    writable: writable,
  );
  if (disposed) {
    await mirror.close();
    throw const VaultIsLocked();
  }
  ref.onDispose(mirror.close);
  mirror.start(refreshOnResume: refreshOnResume);
  return mirror;
}
