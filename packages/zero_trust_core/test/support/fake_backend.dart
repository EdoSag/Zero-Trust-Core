import 'package:zero_trust_core/testing.dart';
import 'package:zero_trust_core/zero_trust_core.dart';

// The account fake is public now (`package:zero_trust_core/testing.dart`);
// these names keep the core's own tests as they were.
const fast = fastKdf;
typedef FakeBackend = FakeAccountBackend;

/// [FakeBackend] with the server's 7-day deletion grace (Z22): deleting
/// only schedules it, and the account keeps working until then.
class GraceFakeBackend extends FakeBackend implements AccountLifecycleBackend {
  final Map<String, DateTime> scheduled = {};
  DateTime now = DateTime.utc(2026, 11, 22, 12);

  @override
  Future<DateTime> requestDeletion() async {
    if (!freshSession) throw Exception('recent sign-in required');
    final user = currentUserId!;
    final when = scheduled[user] ??= now.add(const Duration(days: 7));
    await signOut();
    return when;
  }

  @override
  Future<DateTime?> pendingDeletion() async {
    if (offline) throw Exception('offline');
    return scheduled[currentUserId];
  }

  @override
  Future<bool> keepAccount() async =>
      !purging.contains(currentUserId) &&
      scheduled.remove(currentUserId) != null;

  /// Accounts the hourly purge has claimed: too late to keep.
  final Set<String?> purging = {};

  // Email change (Z14). Users keep their first email as their id; the
  // sign-in address can differ after a change.
  final Map<String, String> emailOf = {};
  final Map<String, ({String email, String code})> pendingEmail = {};
  final List<String> codesSent = [];
  int emailCodeTries = 0;

  @override
  String? get currentEmail =>
      currentUserId == null ? null : emailOf[currentUserId] ?? currentUserId;

  String? _userFor(String email) {
    for (final e in emailOf.entries) {
      if (e.value == email) return e.key;
    }
    // An id whose address moved on no longer signs in.
    return emailOf.containsKey(email) ? null : email;
  }

  @override
  Future<void> signIn(String email, String authPassword) async {
    final user = _userFor(email);
    if (user == null) {
      passwordsSeenByServer.add(authPassword);
      throw const InvalidCredentials();
    }
    return super.signIn(user, authPassword);
  }

  @override
  Future<void> startEmailChange(String newEmail) async {
    if (!freshSession) throw Exception('recent sign-in required');
    if (_userFor(newEmail) != null &&
        authPasswords.containsKey(_userFor(newEmail))) {
      throw const EmailInUse();
    }
    final code = '${123456 + codesSent.length}';
    codesSent.add(code);
    pendingEmail[currentUserId!] = (email: newEmail, code: code);
  }

  @override
  Future<String> finishEmailChange(String code, String authSecret) async {
    final user = currentUserId!;
    final pending = pendingEmail[user];
    if (pending == null || emailCodeTries >= 5) {
      throw const EmailChangeExpired();
    }
    if (pending.code != code) {
      emailCodeTries++;
      throw const EmailChangeCodeWrong();
    }
    // One server step: the address and the sign-in secret together.
    emailOf[user] = pending.email;
    passwordsSeenByServer.add(authSecret);
    authPasswords[user] = authSecret;
    pendingEmail.remove(user);
    return pending.email;
  }
}

/// One "server" seen by several apps on the same phone, for "sign in once
/// per phone" (S-2): accounts and one-time sign-in tokens are shared, each
/// app has its own session.
class HandoffServer {
  final Map<String, String> authPasswords = {};
  final Map<String, ProfileRecord> profiles = {};

  /// Token -> user. A token works once.
  final Map<String, String> tokens = {};
  int tokensMade = 0;

  /// Makes the next [HandoffFakeBackend.handoffToken] fail like an
  /// undeployed function.
  bool functionMissing = false;
}

/// [FakeBackend] that can hand its session to another app (S-2), on a
/// [HandoffServer] shared with the other apps' backends.
class HandoffFakeBackend extends FakeBackend implements AccountHandoffBackend {
  HandoffFakeBackend(this.server);
  final HandoffServer server;

  @override
  Map<String, String> get authPasswords => server.authPasswords;
  @override
  Map<String, ProfileRecord> get profiles => server.profiles;

  @override
  Future<String> handoffToken() async {
    if (server.functionMissing) throw Exception('404 function not found');
    final user = currentUserId;
    if (user == null) throw Exception('401');
    final token = 'token-${server.tokensMade++}';
    server.tokens[token] = user;
    return token;
  }

  @override
  Future<void> signInWithHandoffToken(String tokenHash) async {
    final user = server.tokens.remove(tokenHash);
    if (user == null) throw Exception('token expired or used');
    signedInAs = user;
  }
}
