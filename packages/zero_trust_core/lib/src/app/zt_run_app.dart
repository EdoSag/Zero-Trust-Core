import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../account/account_backend.dart';
import '../account/account_service.dart';
import '../account/zt_email_links.dart';
import '../config/zt_app_config.dart';
import '../config/zt_language.dart';
import '../config/zt_preferences.dart';
import '../core_providers.dart';

/// The suite's account server an app connects to.
@immutable
class ZtServer {
  const ZtServer({
    required this.url,
    required this.publishableKey,
    this.headers,
  });

  /// From the app's `.env`: `SUPABASE_URL` and `SUPABASE_ANON_KEY`.
  ///
  /// ```dart
  /// server: () => ZtServer.fromEnv(dotenv.env),
  /// ```
  ///
  /// Throws a [StateError] naming the missing setting, so a build without
  /// its `.env` says what is wrong instead of failing later.
  factory ZtServer.fromEnv(
    Map<String, String> env, {
    Map<String, String>? headers,
  }) {
    final url = env['SUPABASE_URL'] ?? '';
    final key = env['SUPABASE_ANON_KEY'] ?? '';
    if (url.isEmpty || key.isEmpty) {
      throw StateError(
          'SUPABASE_URL and SUPABASE_ANON_KEY must be set in .env');
    }
    return ZtServer(url: url, publishableKey: key, headers: headers);
  }

  final String url;

  /// The project's public key (Supabase's "anon" or "publishable" key).
  final String publishableKey;

  /// Extra headers on every request, such as ZT Privacy's `User-Agent`.
  final Map<String, String>? headers;
}

/// The account backend of an app with no account: nobody is signed in and
/// signing out does nothing. The shared settings screen then shows only
/// what needs no account. Anything else is a mistake and throws.
///
/// [ztRunApp] puts it in place when the app passes no `server`.
class ZtNoAccountBackend implements AccountBackend {
  const ZtNoAccountBackend();

  @override
  String? get currentUserId => null;

  @override
  String? get currentEmail => null;

  @override
  Future<void> signOut() async {}

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw StateError('This app has no account');
}

/// Starts a Zero-Trust app the way every app in the suite starts:
///
/// 1. [beforeStart], for what must come first (load `.env`, open a
///    platform channel, move an old setting).
/// 2. The language picked in Settings, so the first frame is already in it.
/// 3. The account server, from [server]. Without one, the app has no
///    account ([ZtNoAccountBackend]).
/// 4. The links in account emails ([ZtEmailLinks]), with [linkHandlers] for
///    the app's own links. Before the first screen, so a link that opened
///    the app is not missed.
/// 5. [prepare], for set-up that needs the server or the language and may
///    give providers to override (stored preferences, a notification
///    service).
/// 6. `runApp` with [app] under a `ProviderScope` that carries [config],
///    [overrides] and what [prepare] returned.
///
/// ```dart
/// Future<void> main() => ztRunApp(
///       config: filesAppConfig,
///       beforeStart: () => dotenv.load(fileName: '.env'),
///       server: () => ZtServer.fromEnv(dotenv.env),
///       app: const ZeroTrustFilesApp(),
///     );
/// ```
///
/// When [needsServer] is false, an app that can't reach its settings or
/// the server still starts, signed out (ZT Clock and Gallery work without
/// an account). A failure anywhere else, or of the server when it is
/// needed, shows [onStartupError] when given and is thrown otherwise.
Future<void> ztRunApp({
  required ZtAppConfig config,
  required Widget app,
  ZtServer Function()? server,
  bool needsServer = true,
  List<Override> overrides = const [],
  Future<void> Function()? beforeStart,
  FutureOr<List<Override>> Function()? prepare,
  List<ZtLinkHandler> linkHandlers = const [],
  PreferencesStore? languageStore,
  Widget Function(Object error)? onStartupError,
}) async {
  WidgetsFlutterBinding.ensureInitialized();
  final Widget root;
  try {
    root = await ztStartApp(
      config: config,
      app: app,
      server: server,
      needsServer: needsServer,
      overrides: overrides,
      beforeStart: beforeStart,
      prepare: prepare,
      linkHandlers: linkHandlers,
      languageStore: languageStore,
    );
  } on Object catch (error) {
    if (onStartupError == null) rethrow;
    runApp(onStartupError(error));
    return;
  }
  runApp(root);
}

/// [ztRunApp] up to `runApp`: returns the root widget. For tests, which
/// also pass [connect] and [linkSource] in place of the real server and
/// the phone's links.
@visibleForTesting
Future<Widget> ztStartApp({
  required ZtAppConfig config,
  required Widget app,
  ZtServer Function()? server,
  bool needsServer = true,
  List<Override> overrides = const [],
  Future<void> Function()? beforeStart,
  FutureOr<List<Override>> Function()? prepare,
  List<ZtLinkHandler> linkHandlers = const [],
  PreferencesStore? languageStore,
  Future<void> Function(ZtServer server)? connect,
  ZtLinkSource? linkSource,
}) async {
  if (beforeStart != null) await beforeStart();
  await ZtLanguageController.preload(languageStore);
  var connected = false;
  if (server != null) {
    try {
      final settings = server();
      await (connect ?? _connectSupabase)(settings);
      connected = true;
    } on Object catch (e) {
      if (needsServer) rethrow;
      debugPrint('Starting without the account server: $e');
    }
  }
  if (connected) {
    unawaited(ZtEmailLinks.listen(handlers: linkHandlers, source: linkSource));
  }
  final prepared = prepare == null ? const <Override>[] : await prepare();
  return ProviderScope(
    overrides: [
      ztAppConfigProvider.overrideWithValue(config),
      // No server, or one this app can start without that didn't connect.
      if (!connected)
        accountServiceProvider.overrideWithValue(
          AccountService(const ZtNoAccountBackend()),
        ),
      ...overrides,
      ...prepared,
    ],
    child: app,
  );
}

Future<void> _connectSupabase(ZtServer server) => Supabase.initialize(
      url: server.url,
      publishableKey: server.publishableKey,
      headers: server.headers,
    );
