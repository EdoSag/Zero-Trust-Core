import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../account/local_vault.dart';
import '../config/zt_app_config.dart';
import '../vault/vault_controller.dart';
import 'device_id.dart';
import 'item_sync_engine.dart';
import 'legacy_importer.dart';
import 'zt_collection.dart';
import 'local_item_store.dart';
import 'supabase_sync_backend.dart';
import 'sync_backend.dart';
import 'sync_scheduler.dart';
import 'zt_local_store.dart';

/// Thrown by the sync providers while the vault is locked.
class VaultIsLocked implements Exception {
  const VaultIsLocked();
  @override
  String toString() => 'VaultIsLocked';
}

/// The unlocked app key, or null while locked. Changes only on unlock and
/// lock, so providers built on it aren't rebuilt by other vault changes.
final _appKeyProvider = Provider<Uint8List?>((ref) => ref.watch(
    vaultControllerProvider
        .select((s) => s is VaultUnlocked ? s.appKey : null)));

final ztDeviceIdStoreProvider =
    Provider<DeviceIdStore>((ref) => SecureDeviceIdStore());

/// This install's stable device id.
final ztDeviceIdProvider = FutureProvider<String>(
    (ref) => loadOrCreateDeviceId(ref.watch(ztDeviceIdStoreProvider)));

final ztSyncBackendProvider =
    Provider<SyncBackend>((ref) => SupabaseSyncBackend());

/// [SyncBackend] for data that stays on this device: every call that would
/// reach a server throws [LocalOnlyVault], so nothing can leave by mistake
/// and a sync can never treat "the server has nothing" as "everything was
/// deleted". Saved items simply stay marked as not uploaded; they are
/// uploaded if the user later moves them into an account.
class LocalOnlySyncBackend implements SyncBackend {
  const LocalOnlySyncBackend();

  @override
  Future<List<RemoteItem>> pull(String app, {DateTime? since}) =>
      throw const LocalOnlyVault();

  @override
  Future<List<RemoteItem>> fetch(String app, Set<String> itemIds) =>
      throw const LocalOnlyVault();

  @override
  Future<Set<String>> pushAll(String app, List<RemoteItem> items) =>
      throw const LocalOnlyVault();

  @override
  Future<void> Function() subscribe(
          String app, void Function(RemoteItem) onChange) =>
      () async {};
}

/// The unlocked vault's local store (the signed-in account's, or the one
/// kept on this device only), open while the vault is unlocked and closed
/// when it locks. A [ZtLocalStore] unless an app overrides it.
///
/// An account's file its key can't open (damaged) is set aside as
/// `.unreadable-<time>` and a fresh store syncs everything down again. A
/// local vault's file has no server copy to come back from, so it is left
/// where it is and the error is reported instead.
final ztLocalStoreProvider = FutureProvider<LocalItemStore>((ref) async {
  final unlocked = ref.watch(_appKeyProvider);
  if (unlocked == null) throw const VaultIsLocked();
  // Copy before any await: locking zeroes the vault's buffer, and a store
  // opened with a zeroed key would look unreadable and be moved aside.
  final appKey = Uint8List.fromList(unlocked);
  var disposed = false;
  ref.onDispose(() {
    disposed = true;
    appKey.fillRange(0, appKey.length, 0);
  });
  final appId = ref.watch(ztAppConfigProvider.select((c) => c.dataAppId));
  final userId = ref.watch(ztVaultOwnerProvider);
  if (userId == null) throw StateError('Not signed in');
  final path = await ZtLocalStore.pathFor(appId: appId, userId: userId);
  if (disposed) throw const VaultIsLocked();
  ZtLocalStore store;
  try {
    store = await ZtLocalStore.open(appKey: appKey, path: path);
  } on LocalStoreUnreadable {
    if (disposed) throw const VaultIsLocked();
    if (userId == ztLocalOwnerId) rethrow;
    await ZtLocalStore.moveAside(path);
    store = await ZtLocalStore.open(appKey: appKey, path: path);
  }
  if (disposed) {
    await store.close();
    throw const VaultIsLocked();
  }
  ref.onDispose(store.close);
  return store;
});

/// The sync engine for the unlocked vault, closed when it locks.
final ztSyncEngineProvider = FutureProvider<ItemSyncEngine>((ref) async {
  final unlocked = ref.watch(_appKeyProvider);
  if (unlocked == null) throw const VaultIsLocked();
  final appKey = Uint8List.fromList(unlocked); // see ztLocalStoreProvider
  var disposed = false;
  ref.onDispose(() {
    disposed = true;
    appKey.fillRange(0, appKey.length, 0);
  });
  final appId = ref.watch(ztAppConfigProvider.select((c) => c.dataAppId));
  // Data kept on this device only never gets a backend that could reach a
  // server, whatever [ztSyncBackendProvider] is overridden with.
  final backend = ref.watch(ztLocalVaultOpenProvider)
      ? const LocalOnlySyncBackend()
      : ref.watch(ztSyncBackendProvider);
  final local = ref.watch(ztLocalVaultOpenProvider);
  final store = await ref.watch(ztLocalStoreProvider.future);
  String deviceId;
  if (local) {
    // A device with no key store (some Linux desktops) has nowhere to keep
    // an install id. Data kept on this device only never reaches a server,
    // where the id matters, so a fixed one does. Read directly: a failing
    // provider would be retried for a long while first.
    try {
      deviceId = await loadOrCreateDeviceId(ref.watch(ztDeviceIdStoreProvider));
    } on Object {
      deviceId = ztLocalOwnerId;
    }
  } else {
    deviceId = await ref.watch(ztDeviceIdProvider.future);
  }
  if (disposed) throw const VaultIsLocked();
  final engine = await ItemSyncEngine.fromVault(
    appId: appId,
    appKey: appKey,
    deviceId: deviceId,
    store: store,
    backend: backend,
  );
  if (disposed) {
    await engine.close();
    throw const VaultIsLocked();
  }
  ref.onDispose(engine.close);
  return engine;
});

/// Runs sync for the app while the vault is unlocked: on unlock, on resume,
/// after edits, on a timer, with backoff after failures, plus realtime
/// changes from other devices (see [SyncScheduler]). Its state is the
/// shared sync status.
///
/// Apps save through [save] and [delete], so edits are pushed without each
/// screen having to ask.
class SyncController extends Notifier<SyncStatus> {
  SyncScheduler? _scheduler;
  ItemSyncEngine? _engine;

  @override
  SyncStatus build() {
    final engineState = ref.watch(ztSyncEngineProvider);
    // Only a finished build counts: while the engine provider rebuilds
    // (after a lock, say) `.value` still holds the previous, closed engine.
    final engine = switch (engineState) {
      AsyncData(:final value) => value,
      _ => null,
    };
    _engine = engine;
    _scheduler = null;
    if (engine == null) {
      // Locked or still opening is idle; a store that failed to open is not.
      final error = engineState.error;
      return error == null || error is VaultIsLocked
          ? const SyncStatus()
          : SyncStatus(error: error);
    }

    // Kept on this device only: there is nothing to sync with. Saves and
    // deletes still go through the engine, into the local store.
    if (ref.watch(ztLocalVaultOpenProvider)) return const SyncStatus();

    final scheduler = SyncScheduler(
      sync: engine.sync,
      onStatus: (s) => state = s,
    );
    _scheduler = scheduler;
    engine.startLive(onApplied: scheduler.applyLive);
    final lifecycle = AppLifecycleListener(
      onResume: scheduler.resume,
      onPause: scheduler.pause,
    );
    ref.onDispose(() {
      lifecycle.dispose();
      scheduler.dispose();
    });
    // Not during build: the first status change would be a nested update.
    scheduleMicrotask(scheduler.start);
    return scheduler.status;
  }

  ItemSyncEngine get _requireEngine => _engine ?? (throw const VaultIsLocked());

  Future<void> save(String itemId, Map<String, Object?> json) async {
    await _requireEngine.save(itemId, json);
    _scheduler?.localChange();
  }

  Future<void> delete(String itemId) async {
    await _requireEngine.delete(itemId);
    _scheduler?.localChange();
  }

  Future<void> syncNow() => _scheduler?.syncNow() ?? Future.value();

  void clearConflicts() => _scheduler?.clearConflicts();

  /// Runs each of [importers] once on this device (see [LegacyImporter]),
  /// then drops the legacy key, so pass every legacy source the app has.
  /// The local store must be a [LegacyImportLedger], as [ZtLocalStore] is.
  /// On failure the key is kept and the next call retries.
  Future<List<LegacyImportResult>> importLegacy(
      List<LegacyImporter> importers) async {
    final engine = _requireEngine;
    if (engine.store case final LegacyImportLedger ledger) {
      return _importLegacy(engine, ledger, importers);
    }
    throw StateError('The local store does not record imports');
  }

  Future<List<LegacyImportResult>> _importLegacy(
    ItemSyncEngine engine,
    LegacyImportLedger ledger,
    List<LegacyImporter> importers,
  ) async {
    final vault = ref.read(vaultControllerProvider);
    if (vault is! VaultUnlocked) throw const VaultIsLocked();
    final results = [
      for (final importer in importers)
        await importer.run(
          engine: engine,
          ledger: ledger,
          legacyKey: vault.legacyKey,
        ),
    ];
    ref.read(vaultControllerProvider.notifier).forgetLegacyKey();
    if (results.any((r) => r.imported > 0)) _scheduler?.localChange();
    return results;
  }
}

final ztSyncControllerProvider =
    NotifierProvider<SyncController, SyncStatus>(SyncController.new);

/// [collection]'s live values in the unlocked vault's store, for a
/// `StreamProvider`, again after every change:
///
/// ```dart
/// final goalsProvider = StreamProvider<List<Goal>>(
///     (ref) => ztWatchCollection(ref, goalsCollection));
/// ```
///
/// On a store that doesn't report changes (a test's), one read.
Stream<List<T>> ztWatchCollection<T>(Ref ref, ZtCollection<T> collection) =>
    Stream.fromFuture(ref.watch(ztLocalStoreProvider.future))
        .asyncExpand(collection.watchAny);
