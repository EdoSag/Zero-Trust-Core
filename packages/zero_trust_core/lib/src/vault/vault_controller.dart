import 'dart:async';
import 'dart:typed_data';

import 'package:clock/clock.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zt_crypto/zt_crypto.dart';

import '../account/account_service.dart';
import '../account/local_vault.dart';
import '../config/zt_app_config.dart';
import '../config/zt_preferences.dart';
import '../core_providers.dart';
import '../platform/zt_app_status.dart';

sealed class VaultState {
  const VaultState();
}

/// The `vault_items` app id (and key label) of the account's suite notes,
/// which every app of the account can read (see [VaultUnlocked.suiteKey]).
const ztSuiteNotesApp = 'suite';

class VaultLocked extends VaultState {
  const VaultLocked();
}

class VaultUnlocked extends VaultState {
  const VaultUnlocked(
      {required this.appKey,
      this.legacyKey,
      this.identity,
      this.suiteKey,
      this.local = false});

  /// The data is kept on this device only, with no account (see
  /// `LocalVault`): the store is the local one, nothing syncs, and sharing
  /// and the suite notes are off.
  final bool local;

  /// This app's data key, HKDF'd from the DEK. Encrypt all new data with it.
  final Uint8List appKey;

  /// Only for accounts upgraded from a pre-core app version: the key their
  /// existing local and cloud data was encrypted with. Use it to read (and
  /// re-encrypt under [appKey]) data written before the upgrade.
  final Uint8List? legacyKey;

  /// The account's sharing identity (the same in every app and on every
  /// device), for shared spaces. Null only where a test builds the state
  /// by hand.
  final ZtIdentity? identity;

  /// The key of the account's suite notes (`vault_items` app `suite`):
  /// small notes every Zero-Trust app of the account reads, such as how to
  /// trust the family space (S-10). Null only where a test builds the state
  /// by hand.
  final Uint8List? suiteKey;
}

/// Holds the unlocked key in memory, zeroes it on lock, and auto-locks
/// after the delay the user picked ([ztAutoLockProvider], defaulting to
/// [ZtAppConfig.autoLockAfter]):
/// - after that long without interaction (apps call [touch] on input);
/// - when the app comes back after being in the background that long, or
///   as soon as it leaves the screen when the delay is zero.
///
/// With "Never, even after closing the app" ([ztStayUnlockedProvider]) each
/// unlock also keeps a copy of the key in the phone's key store, so the
/// unlock screen can open the vault without asking after a restart, and
/// [lock] removes that copy. Every other choice works exactly as above.
class VaultController extends Notifier<VaultState> {
  Timer? _timer;
  DateTime? _hiddenAt;
  int _systemUi = 0;

  /// Whether the vault last opened was a no-account one. Kept when the
  /// vault locks: the data and the mode stay, only the key is dropped.
  /// Null until this run has opened the vault once.
  bool? _localMode;

  /// See [_localMode]. Used for the status other ZT apps read.
  bool? get localMode => _localMode;

  /// The longest a [whileShowingSystemUi] action keeps the vault open while
  /// the app is in the background. Past this the usual auto-lock applies on
  /// return, so a file picker left open on a desk doesn't keep it unlocked.
  static const systemUiGrace = Duration(minutes: 15);

  @override
  VaultState build() {
    final lifecycle = AppLifecycleListener(onHide: _hidden, onShow: _shown);
    ref.onDispose(() {
      _timer?.cancel();
      lifecycle.dispose();
    });
    // A new choice in settings applies from now.
    ref.listen(ztAutoLockProvider, (_, __) {
      touch();
      _publish();
    });
    ref.listen(ztStayUnlockedProvider, (_, __) => _publish());
    // Names this app on the account's list of sign-ins (ZT Privacy).
    unawaited(ztNameSignIns(_config));
    return const VaultLocked();
  }

  ZtAppConfig get _config => ref.read(ztAppConfigProvider);

  /// Tells ZT Privacy how this app is protected now (Android only). Not
  /// before this run has opened the vault: until then the mode isn't
  /// known, and the status published last time still holds.
  void _publish() {
    if (_localMode == null) return;
    unawaited(ref.read(ztStatusPublisherProvider).publish());
  }

  Duration? get _autoLock => ref.read(ztAutoLockProvider);

  void _hidden() {
    _hiddenAt = clock.now();
    if (_autoLock == Duration.zero && _systemUi == 0) lock();
  }

  void _shown() {
    final hiddenAt = _hiddenAt;
    _hiddenAt = null;
    var after = _autoLock;
    if (state is! VaultUnlocked || hiddenAt == null || after == null) return;
    if (_systemUi > 0 && after < systemUiGrace) after = systemUiGrace;
    // Timers don't run while the OS suspends the app, so check the clock.
    if (clock.now().difference(hiddenAt) >= after) {
      lock();
    } else {
      touch();
    }
  }

  /// Takes ownership of [dek]: derives this app's key, then zeroes [dek].
  /// With [legacyDek] (from `UnlockResult.legacyDek`) a copy is kept as
  /// [VaultUnlocked.legacyKey] so pre-upgrade data stays readable.
  ///
  /// With [local] the key is a `LocalVault`'s (data kept on this device
  /// only, no account): the app key is derived the same way, but there is
  /// no sharing identity and no suite key, and nothing is remembered for
  /// "Never, even after closing the app" (the key already lives in the
  /// phone's key store).
  Future<void> unlock(Uint8List dek,
      {bool legacyDek = false, bool local = false}) async {
    final appKey = await KeyHierarchy.appKey(dek, _config.dataAppId);
    final identity = local ? null : await ZtIdentity.fromDek(dek);
    final suiteKey =
        local ? null : await KeyHierarchy.appKey(dek, ztSuiteNotesApp);
    final legacyKey = legacyDek && !local ? Uint8List.fromList(dek) : null;
    if (!local) {
      unawaited(_rememberIfStaying(Uint8List.fromList(dek), legacyDek));
    }
    dek.fillRange(0, dek.length, 0);
    _zero();
    _localMode = local;
    state = VaultUnlocked(
        appKey: appKey,
        legacyKey: legacyKey,
        identity: identity,
        suiteKey: suiteKey,
        local: local);
    touch();
    _publish();
  }

  /// [unlock] with what a sign-in, unlock or `LocalVault` call returned,
  /// whichever kind of vault it is.
  Future<void> open(UnlockResult result) =>
      unlock(result.dek, legacyDek: result.legacyDek, local: result.local);

  /// Zeroes and drops [VaultUnlocked.legacyKey] once the app no longer needs
  /// it (its legacy import finished), so it isn't kept in memory for the
  /// rest of the session.
  void forgetLegacyKey() {
    final s = state;
    if (s is! VaultUnlocked) return;
    final legacy = s.legacyKey;
    if (legacy == null) return;
    legacy.fillRange(0, legacy.length, 0);
    state = VaultUnlocked(
        appKey: s.appKey,
        identity: s.identity,
        suiteKey: s.suiteKey,
        local: s.local);
  }

  /// Runs [action], which shows system UI over the app (a file or photo
  /// picker, a permission prompt, the share sheet, the camera), without the
  /// vault locking because the app went to the background meanwhile. The
  /// idle timer is paused too. If the app stays in the background longer
  /// than [systemUiGrace], the vault still locks when it comes back.
  ///
  /// ```dart
  /// final file = await ref.read(vaultControllerProvider.notifier)
  ///     .whileShowingSystemUi(() => FilePicker.pickFiles());
  /// ```
  Future<R> whileShowingSystemUi<R>(Future<R> Function() action) async {
    _systemUi++;
    _timer?.cancel();
    try {
      return await action();
    } finally {
      _systemUi--;
      if (_systemUi == 0 && _hiddenAt == null) touch();
    }
  }

  /// Whether a [whileShowingSystemUi] action is running.
  bool get showingSystemUi => _systemUi > 0;

  void touch() {
    if (_systemUi > 0) return;
    _timer?.cancel();
    final after = _autoLock;
    if (state is VaultUnlocked && after != null && after > Duration.zero) {
      _timer = Timer(after, lock);
    }
  }

  /// Locks now. With "Never, even after closing the app" this also removes
  /// the kept key, so the next open asks again ("Lock now" means locked).
  void lock() {
    _timer?.cancel();
    final wasLocal = switch (state) {
      VaultUnlocked(:final local) => local,
      _ => false,
    };
    _zero();
    state = const VaultLocked();
    if (!wasLocal && ref.read(ztStayUnlockedProvider)) {
      unawaited(ref.read(accountServiceProvider).forgetSession());
    }
    _publish();
  }

  /// Takes ownership of [dek] and zeroes it.
  Future<void> _rememberIfStaying(Uint8List dek, bool legacyDek) async {
    try {
      if (await ref.read(ztStayUnlockedProvider.notifier).current() &&
          state is VaultUnlocked) {
        await ref
            .read(accountServiceProvider)
            .rememberSession(dek, legacyDek: legacyDek);
      }
    } on Object {
      // Not kept: the app asks to unlock next time, as with any other choice.
    } finally {
      dek.fillRange(0, dek.length, 0);
    }
  }

  void _zero() {
    final s = state;
    if (s is VaultUnlocked) {
      s.appKey.fillRange(0, s.appKey.length, 0);
      s.legacyKey?.fillRange(0, s.legacyKey!.length, 0);
      s.identity?.destroy();
      s.suiteKey?.fillRange(0, s.suiteKey!.length, 0);
    }
  }
}

final vaultControllerProvider =
    NotifierProvider<VaultController, VaultState>(VaultController.new);

/// Whose data the unlocked vault holds: [ztLocalOwnerId] for data kept on
/// this device only, otherwise the signed-in account's user id. Null while
/// locked, and when the vault is an account's but nobody is signed in.
///
/// Stores, attachments and exports are kept per owner, so read the owner
/// here instead of `accountServiceProvider.currentUserId`.
final ztVaultOwnerProvider = Provider<String?>((ref) {
  // The whole state, not a part of it: the account service doesn't notify
  // when the signed-in user changes, but switching always locks and
  // unlocks, which lands here.
  final vault = ref.watch(vaultControllerProvider);
  if (vault is! VaultUnlocked) return null;
  if (vault.local) return ztLocalOwnerId;
  return ref.watch(accountServiceProvider).currentUserId;
});

/// Whether the unlocked vault is kept on this device only (no account).
/// False while locked.
final ztLocalVaultOpenProvider = Provider<bool>((ref) => ref.watch(
    vaultControllerProvider.select((s) => s is VaultUnlocked && s.local)));
