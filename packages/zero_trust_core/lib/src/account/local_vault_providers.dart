import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zt_crypto/zt_crypto.dart';

import '../attachments/attachment_cache.dart';
import '../attachments/attachment_providers.dart';
import '../attachments/zt_attachments.dart';
import '../config/zt_app_config.dart';
import '../config/zt_preferences.dart';
import '../core_providers.dart';
import '../sync/local_item_store.dart';
import '../sync/sync_providers.dart';
import '../sync/zt_local_store.dart';
import '../vault/vault_controller.dart';
import 'account_lifecycle.dart';
import 'account_service.dart';
import 'local_data_mover.dart';
import 'local_vault.dart';
import 'zt_email_links.dart';

/// Sign-ins, sign-outs and opened "reset password" links.
final ztSessionEventsProvider = StreamProvider<AccountSessionEvent>(
    (ref) => ref.watch(accountServiceProvider).sessionEvents);

/// The signed-in account's id, or null; follows sign-in and sign-out. A
/// session only proves identity to the server; it never unlocks the vault.
final ztSignedInUserIdProvider = Provider<String?>((ref) {
  ref.watch(ztSessionEventsProvider);
  return ref.watch(accountServiceProvider).currentUserId;
});

/// True from the moment a "reset password" email link is opened until
/// `ZtResetPasswordScreen` finishes ([PasswordRecovery.done]).
///
/// Also true when [ZtEmailLinks] accepted a reset link before this was first
/// read: a link that starts the app can finish signing in before any screen
/// listens to the session events.
class PasswordRecovery extends Notifier<bool> {
  @override
  bool build() {
    ref.listen(ztSessionEventsProvider, (_, next) {
      if (next.value == AccountSessionEvent.passwordRecovery) state = true;
    });
    return ZtEmailLinks.recoveryPending;
  }

  void done() {
    ZtEmailLinks.clearRecovery();
    state = false;
  }
}

final ztPasswordRecoveryProvider =
    NotifierProvider<PasswordRecovery, bool>(PasswordRecovery.new);

/// Whether this app has data kept on this device only (a [LocalVault]).
/// Never on the web, where there is no safe place for its key.
final ztLocalVaultExistsProvider = FutureProvider<bool>((ref) async {
  if (kIsWeb) return false;
  try {
    return await ref.watch(ztLocalVaultProvider).exists();
  } on Object {
    return false;
  }
});

/// Set while someone who uses the app without an account asked to sign in
/// (Settings, "Sign in to back up and sync"): `ZtAccountGate` shows the
/// sign-in screen instead of unlocking the data on this device.
class WantsSignIn extends Notifier<bool> {
  @override
  bool build() => false;

  /// Locks the data on this device and shows sign-in.
  void ask() {
    state = true;
    ref.read(vaultControllerProvider.notifier).lock();
  }

  void done() => state = false;
}

final ztWantsSignInProvider =
    NotifierProvider<WantsSignIn, bool>(WantsSignIn.new);

/// The preference holding when data kept on this device only was last backed
/// up to a file (ISO time; empty for none).
const ztLastLocalBackupPref = 'local_backup_at';

/// Whether an account was ever unlocked in this install. Decides which
/// choice the first screen leads with.
class HadAccount {
  HadAccount(this._prefs);

  final PreferencesStore _prefs;
  static const _key = 'had_account';

  Future<bool> read() async {
    try {
      return await _prefs.read(_key) == 'true';
    } on Object {
      return false;
    }
  }

  Future<void> mark() async {
    try {
      await _prefs.write(_key, 'true');
    } on Object {
      // Only changes which button comes first.
    }
  }
}

final ztHadAccountProvider = Provider<HadAccount>(
    (ref) => HadAccount(ref.watch(ztPreferencesStoreProvider)));

/// App hooks for moving data kept on this device into an account. Apps
/// that need one (see [ZtLocalMove]) override this.
final ztLocalMoveProvider = Provider<ZtLocalMove>((ref) => const ZtLocalMove());

/// A local vault's data, opened to be moved into an account.
class LocalMoveSource {
  const LocalMoveSource({
    required this.store,
    required this.files,
    required this.close,
    required this.erase,
  });

  final LocalItemStore store;
  final AttachmentCache? files;
  final Future<void> Function() close;

  /// Deletes the (closed) store and its attachment files.
  final Future<void> Function() erase;
}

/// Opens the local vault's store with its key ([dek] is not kept). Tests
/// override it.
final ztLocalMoveSourceProvider =
    Provider<Future<LocalMoveSource> Function(Uint8List dek)>((ref) {
  final appId = ref.watch(ztAppConfigProvider.select((c) => c.dataAppId));
  return (dek) async {
    final appKey = await KeyHierarchy.appKey(dek, appId);
    try {
      final path =
          await ZtLocalStore.pathFor(appId: appId, userId: ztLocalOwnerId);
      final store = await ZtLocalStore.open(appKey: appKey, path: path);
      return LocalMoveSource(
        store: store,
        files: await FileAttachmentCache.forAccount(
            appId: appId, userId: ztLocalOwnerId),
        close: store.close,
        erase: () async {
          await ZtLocalStore.deleteFiles(path);
          await FileAttachmentCache.deleteFor(
              appId: appId, userId: ztLocalOwnerId);
        },
      );
    } finally {
      appKey.fillRange(0, appKey.length, 0);
    }
  };
});

/// Whether this app offers "Use without an account". Set by
/// `ZtAccountGate` from its `allowLocal`; shared screens read it to decide
/// whether to offer what only makes sense then (keeping a copy on the
/// device at sign-out).
class LocalModeOffered extends Notifier<bool> {
  @override
  bool build() => false;

  void set(bool offered) => state = offered;
}

final ztLocalModeOfferedProvider =
    NotifierProvider<LocalModeOffered, bool>(LocalModeOffered.new);

/// Copies the open account's data in this app onto the device, into a new
/// local vault, so the app can go on being used after signing out. The
/// account keeps everything; the copy is not synced.
///
/// Needs the account's vault open and no local vault on the device yet
/// ([StateError] otherwise). If anything can't be copied (an attachment
/// that is only on the server while offline, say) the new local vault is
/// removed again and the error is rethrown: there is never half a copy.
/// Items in spaces shared with other people are not copied; they belong to
/// the space.
///
/// Returns how many items were copied. Signing out is the caller's job.
Future<int> ztKeepCopyOnDevice(
  WidgetRef ref, {
  String? passcode,
  void Function(int done, int total)? onProgress,
}) async {
  if (ref.read(ztLocalVaultOpenProvider) ||
      ref.read(vaultControllerProvider) is! VaultUnlocked) {
    throw const VaultIsLocked();
  }
  final account = await ref.read(ztLocalStoreProvider.future);
  final accountFiles = await _attachmentsOrNull(ref);
  final vault = ref.read(ztLocalVaultProvider);
  final key = await ztCreateLocalVault(ref, passcode: passcode);
  LocalMoveSource? device;
  try {
    try {
      device = await ref.read(ztLocalMoveSourceProvider)(key.dek);
    } finally {
      key.dek.fillRange(0, key.dek.length, 0);
    }
    final deviceCache = device.files;
    final copied = await LocalDataMover.toDevice(
      from: account,
      into: device.store,
      readFile: accountFiles?.readSealed,
      intoFiles: deviceCache == null || accountFiles == null
          ? null
          : ZtAttachments(
              appId: ref.read(ztAppConfigProvider).dataAppId,
              userId: ztLocalOwnerId,
              backend: const LocalOnlyAttachmentBackend(),
              cache: deviceCache),
    ).move(onProgress: onProgress);
    await device.close();
    return copied;
  } on Object {
    // Nothing half-made is left behind: store first, then the key.
    try {
      await device?.close();
    } on Object {
      // Already closed.
    }
    try {
      await device?.erase();
    } on Object {
      // Unreadable without the key anyway.
    }
    await vault.destroy();
    ref.invalidate(ztLocalVaultExistsProvider);
    rethrow;
  }
}

Future<ZtAttachments?> _attachmentsOrNull(WidgetRef ref) async {
  try {
    return await ref.read(ztAttachmentsProvider.future);
  } on Object {
    // An app with no attachments set up has none to copy.
    return null;
  }
}

/// Starts using the app without an account: makes the key for the data on
/// this device and returns it, ready for `VaultController.open`.
///
/// Throws [LocalVaultNeedsPasscode] when the device has no key store and no
/// [passcode] was given.
Future<UnlockResult> ztCreateLocalVault(WidgetRef ref,
    {String? passcode}) async {
  final vault = ref.read(ztLocalVaultProvider);
  final appId = ref.read(ztAppConfigProvider).dataAppId;
  if (passcode == null && !await vault.keyStoreAvailable()) {
    throw const LocalVaultNeedsPasscode();
  }
  // Before anything is touched: an existing vault's data stays where its
  // key expects it.
  if (await vault.exists()) throw StateError('A local vault already exists');
  // A store left behind by a key that is gone can't be read by the new
  // key. It is set aside, not deleted.
  try {
    await ZtLocalStore.moveAside(
        await ZtLocalStore.pathFor(appId: appId, userId: ztLocalOwnerId));
  } on Object {
    // No folder to look in (tests): nothing is in the way either.
  }
  final result = await vault.create(passcode: passcode);
  try {
    // New data: no backup of it exists yet.
    await ref.read(ztPreferencesStoreProvider).write(ztLastLocalBackupPref, '');
  } on Object {
    // Only a line of text in settings.
  }
  ref.invalidate(ztLocalVaultExistsProvider);
  return result;
}

/// Moves the data kept on this device into the signed-in account, whose
/// vault must be open, then deletes the local vault: its store, its
/// attachment files and, last, its key. Takes ownership of [localKey].
///
/// Until the very end nothing is removed, so an interrupted move loses
/// nothing and can simply run again. Returns how many items moved.
Future<int> ztMoveLocalDataIntoAccount(
  WidgetRef ref,
  UnlockResult localKey, {
  void Function(int done, int total)? onProgress,
}) async {
  final LocalMoveSource source;
  try {
    if (ref.read(ztLocalVaultOpenProvider) ||
        ref.read(vaultControllerProvider) is! VaultUnlocked) {
      throw const VaultIsLocked();
    }
    source = await ref.read(ztLocalMoveSourceProvider)(localKey.dek);
  } finally {
    localKey.dek.fillRange(0, localKey.dek.length, 0);
  }
  final int moved;
  try {
    final engine = await ref.read(ztSyncEngineProvider.future);
    // What the account already has should be here before comparing. Off
    // line it isn't, and the usual sync settles any clash later.
    try {
      await engine.sync().timeout(const Duration(seconds: 20));
    } on Object {
      // Carry on with what is on this device.
    }
    // With files to move, failing to reach the account's file store stops
    // the move here: items must not arrive without their files.
    final files = source.files == null
        ? null
        : await ref.read(ztAttachmentsProvider.future);
    moved = await LocalDataMover(
      from: source.store,
      into: engine,
      fromFiles: source.files,
      intoFiles: files,
      hooks: ref.read(ztLocalMoveProvider),
    ).move(onProgress: onProgress);
  } finally {
    await source.close();
  }
  // Everything is in the account's store on this device. The store goes
  // before the key: a key with no store is an empty vault, a store with no
  // key would be data nobody can open.
  await source.erase();
  await ref.read(ztLocalVaultProvider).destroy();
  ref.invalidate(ztLocalVaultExistsProvider);
  unawaited(ref
      .read(ztSyncControllerProvider.notifier)
      .syncNow()
      .catchError((Object _) {}));
  return moved;
}
