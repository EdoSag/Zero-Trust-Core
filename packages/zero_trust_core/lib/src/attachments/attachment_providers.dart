import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../config/zt_app_config.dart';
import '../account/local_vault.dart';
import '../sync/sync_providers.dart';
import '../vault/vault_controller.dart';
import 'attachment_backend.dart';
import 'attachment_cache.dart';
import 'database_attachment_cache.dart';
import 'zt_attachments.dart';

final ztAttachmentBackendProvider =
    Provider<AttachmentBackend>((ref) => SupabaseAttachmentBackend());

/// [AttachmentBackend] for data that stays on this device (a local vault):
/// nothing is uploaded or downloaded. Files stay in the device's cache,
/// marked as waiting, and are uploaded if the user later moves the data
/// into an account.
class LocalOnlyAttachmentBackend implements AttachmentBackend {
  const LocalOnlyAttachmentBackend();

  @override
  Future<void> upload(String path, Uint8List bytes) =>
      throw const LocalOnlyVault();

  @override
  Future<Uint8List> download(String path) => throw AttachmentNotFound(path);

  /// Nothing was ever uploaded, so there is nothing to remove.
  @override
  Future<void> remove(List<String> paths) async {}
}

/// Changes on every unlock and lock: each unlock holds a new key buffer, so
/// even a lock and unlock with nothing in between counts as a change. The
/// account service doesn't notify when the signed-in user changes, but
/// switching accounts always locks and unlocks again, so per-account
/// providers watch this and read the user id afresh.
final _unlockedProvider = Provider<Object?>((ref) => ref.watch(
    vaultControllerProvider
        .select((s) => s is VaultUnlocked ? s.appKey : null)));

/// Where the signed-in account's encrypted attachment files are kept on
/// this device, while the vault is unlocked. Tests override it with
/// [InMemoryAttachmentCache].
final ztAttachmentCacheProvider = FutureProvider<AttachmentCache>((ref) async {
  if (ref.watch(_unlockedProvider) == null) throw const VaultIsLocked();
  final appId = ref.watch(ztAppConfigProvider.select((c) => c.dataAppId));
  final userId = ref.watch(ztVaultOwnerProvider);
  if (userId == null) throw StateError('Not signed in');
  // The web has no folders: the sealed files and the waiting uploads and
  // deletes go into a database in the browser's IndexedDB instead.
  if (kIsWeb) {
    final cache =
        await DatabaseAttachmentCache.forAccount(appId: appId, userId: userId);
    ref.onDispose(cache.close);
    return cache;
  }
  return FileAttachmentCache.forAccount(appId: appId, userId: userId);
});

/// Encrypted attachments for the signed-in account (see [ZtAttachments]),
/// while the vault is unlocked; rebuilt for whoever unlocks next. Waiting
/// uploads and deletes are retried after every successful sync.
final ztAttachmentsProvider = FutureProvider<ZtAttachments>((ref) async {
  if (ref.watch(_unlockedProvider) == null) throw const VaultIsLocked();
  final appId = ref.watch(ztAppConfigProvider.select((c) => c.dataAppId));
  final userId = ref.watch(ztVaultOwnerProvider);
  if (userId == null) throw StateError('Not signed in');
  final attachments = ZtAttachments(
    appId: appId,
    userId: userId,
    backend: userId == ztLocalOwnerId
        ? const LocalOnlyAttachmentBackend()
        : ref.watch(ztAttachmentBackendProvider),
    cache: await ref.watch(ztAttachmentCacheProvider.future),
  );
  ref.listen(ztSyncControllerProvider.select((s) => s.lastSyncedAt),
      (previous, next) {
    if (next != null && next != previous) {
      attachments.flush().catchError((Object _) {});
    }
  });
  return attachments;
});
