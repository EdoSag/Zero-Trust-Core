import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show protected;

import '../../zero_trust_core.dart';

/// Fast key derivation for tests (the real one takes about a second).
const fastKdf = KdfParams(iterations: 1000);

/// In-memory stand-in for Supabase Auth + the `profiles` table. Records every
/// password the "server" ever receives, so tests can assert it never sees
/// the real one.
class FakeAccountBackend implements AccountBackend {
  final Map<String, String> authPasswords = {};
  final Map<String, ProfileRecord> profiles = {};
  final List<String> passwordsSeenByServer = [];
  String? _user;

  /// The signed-in account (its email), as the server's session holds it.
  /// Subclasses that sign in another way (a hand-off token) set it here.
  @protected
  set signedInAs(String? email) {
    _user = email;
    userChanged(email);
  }

  /// Called whenever the signed-in account changes, also to the same one
  /// (signing in again). [FakeAccountBackendWithEvents] reports it.
  @protected
  void userChanged(String? email) {}

  bool failNextPasswordUpdate = false;

  /// Fail the Nth next key write (0 = the very next one); -1 = never.
  int failWritesAfter = -1;

  @override
  String? get currentUserId => _user;
  @override
  String? get currentEmail => _user;

  /// Email confirmation on: sign-up leaves no session until [confirm].
  bool requireConfirmation = false;
  final Set<String> unconfirmed = {};
  final List<String> confirmationsResent = [];
  int otherDeviceSignOuts = 0;

  /// Successful sign-ins, including re-authentication.
  int signIns = 0;

  /// Sign-ins since the last [deleteAccount]-guarding check, like a fresh
  /// session the delete-account function requires.
  bool freshSession = false;

  void confirm(String email) => unconfirmed.remove(email);

  @override
  Future<void> signIn(String email, String authPassword) async {
    passwordsSeenByServer.add(authPassword);
    if (authPasswords[email] != authPassword) throw const InvalidCredentials();
    if (unconfirmed.contains(email)) throw const EmailNotConfirmed();
    signedInAs = email;
    signIns++;
    freshSession = true;
  }

  /// An account made by a pre-core app version, as its first core sign-in
  /// left it: the old PBKDF2 key is the data key (`legacy_dek`) and the
  /// auth password is the derived secret. [upgraded] false is an upgrade
  /// that switched the password but didn't record it. Returns the old key.
  Future<Uint8List> seedUpgradedLegacyAccount(
    String email,
    String password, {
    KdfParams params = fastKdf,
    bool upgraded = true,
    String Function(List<int>) encodeSalt = ZtBase64.encode,
  }) async {
    final legacySalt = Kdf.newSalt();
    final keys = await KeyHierarchy.migrateLegacyAccount(
      password: password,
      legacySalt: encodeSalt(legacySalt),
      salt: await Kdf.saltForEmail(email),
      legacyParams: params,
      params: params,
    );
    authPasswords[email] = keys.authSecret;
    profiles[email] = ProfileRecord(
      legacySalt: encodeSalt(legacySalt),
      authUpgraded: upgraded,
      keys: StoredKeys(
        kdfSalt: Uint8List.fromList(keys.stored.kdfSalt),
        kdfParams: keys.stored.kdfParams.toJson(),
        wrappedDek: keys.stored.wrappedDek,
        recoveryWrappedDek: keys.stored.recoveryWrappedDek,
        legacyDek: true,
      ),
    );
    return Uint8List.fromList(keys.dek);
  }

  /// Mirrors `zt_needs_legacy_sign_in`, retired (Z21): always false.
  int legacyLookups = 0;
  @override
  Future<bool> needsLegacySignIn(String email) async {
    legacyLookups++;
    return false;
  }

  @override
  Future<void> markAuthUpgraded() async {
    final p = profiles[_user!]!;
    profiles[_user!] = ProfileRecord(
        legacySalt: p.legacySalt, keys: p.keys, authUpgraded: true);
  }

  /// Simulates no network for profile reads.
  bool offline = false;

  /// Thrown by the next [signUp], which then creates nothing: what the
  /// server does when it can't send the confirmation email.
  Object? failNextSignUp;

  @override
  Future<bool> signUp(String email, String authPassword,
      {String? redirectTo}) async {
    passwordsSeenByServer.add(authPassword);
    final failure = failNextSignUp;
    if (failure != null) {
      failNextSignUp = null;
      throw failure;
    }
    authPasswords[email] = authPassword;
    if (requireConfirmation) {
      unconfirmed.add(email);
      return false;
    }
    signedInAs = email;
    return true;
  }

  @override
  Future<void> resendConfirmation(String email, {String? redirectTo}) async =>
      confirmationsResent.add(email);

  @override
  Future<void> signOutOtherDevices() async => otherDeviceSignOuts++;

  @override
  Future<void> updateAuthPassword(String authPassword) async {
    if (failNextPasswordUpdate) {
      failNextPasswordUpdate = false;
      throw Exception('network');
    }
    passwordsSeenByServer.add(authPassword);
    authPasswords[_user!] = authPassword;
  }

  @override
  Future<void> signOut() async => signedInAs = null;

  final List<String> resetEmailsSent = [];

  @override
  Future<void> sendPasswordReset(String email, {String? redirectTo}) async =>
      resetEmailsSent.add(email);

  @override
  Future<ProfileRecord?> fetchProfile() async {
    if (offline) throw Exception('offline');
    return profiles[_user];
  }

  @override
  Future<void> writeKeys(StoredKeys keys) async {
    if (failWritesAfter == 0) {
      failWritesAfter = -1;
      throw Exception('network');
    }
    if (failWritesAfter > 0) failWritesAfter--;
    if (offline) throw Exception('offline');
    profiles[_user!] = ProfileRecord(
      legacySalt: profiles[_user]?.legacySalt,
      keys: keys,
      authUpgraded: profiles[_user]?.authUpgraded ?? false,
    );
  }

  @override
  Future<void> deleteAccount() async {
    if (!freshSession) throw Exception('recent sign-in required');
    authPasswords.remove(_user);
    profiles.remove(_user);
    signedInAs = null;
  }
}

/// [FakeAccountBackend] that reports sign-ins and sign-outs through
/// [sessionEvents], the way Supabase's auth stream does, so
/// `ztPasswordRecoveryProvider` and the gate react as in the app.
/// [onUserChanged] is told each change too (an app's test can keep its own
/// session in step).
class FakeAccountBackendWithEvents extends FakeAccountBackend
    implements AccountSessionEvents {
  FakeAccountBackendWithEvents({this.onUserChanged});

  final void Function(String? email)? onUserChanged;
  final _events = StreamController<AccountSessionEvent>.broadcast();

  @override
  Stream<AccountSessionEvent> get sessionEvents => _events.stream;

  @override
  void userChanged(String? email) {
    onUserChanged?.call(email);
    _events.add(email == null
        ? AccountSessionEvent.signedOut
        : AccountSessionEvent.signedIn);
  }

  /// Closes [sessionEvents].
  Future<void> close() => _events.close();
}
