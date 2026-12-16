import 'dart:async';

import 'package:app_links/app_links.dart';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Handles one link that opened the app. Returns true when it was this
/// handler's link (an invite, a code), so no other handler sees it.
typedef ZtLinkHandler = FutureOr<bool> Function(Uri link);

/// Where links that open the app come from. Android's App Links by default;
/// tests pass their own.
abstract interface class ZtLinkSource {
  /// The link that started the app, if one did.
  Future<String?> initialLink();

  /// Links that reach the app while it runs.
  Stream<String> get links;
}

class _AppLinksSource implements ZtLinkSource {
  final _appLinks = AppLinks();

  @override
  Future<String?> initialLink() => _appLinks.getInitialLinkString();

  // Strings, not Uris: a malformed link must not end the stream.
  @override
  Stream<String> get links => _appLinks.stringLinkStream;
}

/// The links in account emails, for every Zero-Trust app: where they lead,
/// and the listener that turns a password-reset link into the recovery
/// sign-in. One copy here instead of one per app.
///
/// Both addresses must be allowed in Supabase (Authentication > URL
/// Configuration > Redirect URLs: https://zerotrust.bz/auth/**), or Supabase
/// sends people to the Site URL.
///
/// ```dart
/// await Supabase.initialize(...);
/// unawaited(ZtEmailLinks.listen());
/// ...
/// ZtAccountGate(
///   emailRedirectTo: ZtEmailLinks.confirmed,
///   passwordResetRedirectTo: ZtEmailLinks.passwordResetFor('notes'),
///   ...
/// )
/// ```
abstract final class ZtEmailLinks {
  /// Where the password-reset email of [appId] links:
  /// `https://zerotrust.bz/auth/<appId>/#token_hash=…&type=recovery` (see
  /// the reset-password email template). Android opens it in the app (App
  /// Links: the intent filter in the app's AndroidManifest.xml and the
  /// website's /.well-known/assetlinks.json), whatever the default browser
  /// is, and [listen] turns it into the recovery sign-in, after which
  /// `ZtAccountGate` shows the reset-password screen. Where the app can't
  /// open it, the address is a website page explaining what to do. On the
  /// web there is no app, so the Site URL is used (null).
  static String? passwordResetFor(String appId) =>
      kIsWeb ? null : 'https://zerotrust.bz/auth/$appId/';

  /// The confirm-email link lands on a website page that says the address is
  /// confirmed and to sign in in the app.
  static const confirmed = 'https://zerotrust.bz/auth/confirmed/';

  static StreamSubscription<String>? _links;
  static final _used = <String>{};
  static List<ZtLinkHandler> _handlers = const [];
  static Future<void> Function(String tokenHash) _verify = _verifyWithSupabase;

  static bool _recoveryPending = false;

  /// True from the moment a reset link signed in for recovery until the new
  /// password is set ([clearRecovery]). Kept here as well as in the session
  /// events, because a link that starts the app can finish signing in
  /// before any screen listens. `ztPasswordRecoveryProvider` reads it.
  static bool get recoveryPending => _recoveryPending;

  /// Called when the reset-password screen is done.
  static void clearRecovery() => _recoveryPending = false;

  /// Starts handling links. Call once, after `Supabase.initialize`; later
  /// calls do nothing. Does nothing on the web.
  ///
  /// [handlers] get every link that is not a password-reset link, in
  /// order, until one returns true: an app's invite or `otpauth` links.
  /// (Reset links that carry `?code=` instead, from Supabase's default
  /// email template, are handled by supabase_flutter itself.)
  ///
  /// [source], [verifyRecovery] and [onWeb] are for tests.
  static Future<void> listen({
    List<ZtLinkHandler> handlers = const [],
    ZtLinkSource? source,
    Future<void> Function(String tokenHash)? verifyRecovery,
    bool onWeb = kIsWeb,
  }) async {
    if (onWeb || _links != null) return;
    _handlers = List.unmodifiable(handlers);
    if (verifyRecovery != null) _verify = verifyRecovery;
    final links = source ?? _AppLinksSource();
    _links = links.links.listen(handle, onError: (_) {});
    try {
      final initial = await links.initialLink();
      if (initial != null) await handle(initial);
    } on Object catch (e) {
      debugPrint('Initial link unavailable: $e');
    }
  }

  /// The one-time code of a password-reset link, or null for any other
  /// link. Only https links to zerotrust.bz/auth/ count. The code is after
  /// the # so it never reaches a web server.
  static String? recoveryTokenOf(Uri uri) {
    if (uri.scheme != 'https' ||
        uri.host != 'zerotrust.bz' ||
        !uri.path.startsWith('/auth/')) {
      return null;
    }
    final Map<String, String> params;
    try {
      params = Uri.splitQueryString(uri.fragment);
    } on Object {
      return null;
    }
    final tokenHash = params['token_hash'];
    if (tokenHash == null || tokenHash.isEmpty) return null;
    return params['type'] == 'recovery' ? tokenHash : null;
  }

  /// Handles one link, as if it had opened the app.
  @visibleForTesting
  static Future<void> handle(String link) async {
    final uri = Uri.tryParse(link);
    if (uri == null) return;
    final tokenHash = recoveryTokenOf(uri);
    if (tokenHash == null) {
      for (final handler in _handlers) {
        try {
          if (await handler(uri)) return;
        } on Object catch (e) {
          debugPrint('Link handler failed: $e');
        }
      }
      return;
    }
    // The same link can arrive twice (initial link and stream); it works once.
    if (!_used.add(tokenHash)) return;
    try {
      // Signs in for recovery and raises the passwordRecovery session event.
      await _verify(tokenHash);
      _recoveryPending = true;
    } on Object catch (e) {
      // Expired or already used: the sign-in screen stays, and Forgot
      // password sends a new link. Without a connection the link is still
      // good, so opening it again must try again.
      _used.remove(tokenHash);
      debugPrint('Password-reset link not accepted: $e');
    }
  }

  static Future<void> _verifyWithSupabase(String tokenHash) async {
    await Supabase.instance.client.auth.verifyOTP(
      type: OtpType.recovery,
      tokenHash: tokenHash,
    );
  }

  /// Forgets everything, for tests.
  @visibleForTesting
  static Future<void> debugReset() async {
    await _links?.cancel();
    _links = null;
    _used.clear();
    _handlers = const [];
    _verify = _verifyWithSupabase;
    _recoveryPending = false;
  }
}
