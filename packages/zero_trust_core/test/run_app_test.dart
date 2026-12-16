import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zero_trust_core/zero_trust_core.dart';

class _Links implements ZtLinkSource {
  _Links([this.initial]);

  final String? initial;
  final controller = StreamController<String>.broadcast();

  @override
  Future<String?> initialLink() async => initial;

  @override
  Stream<String> get links => controller.stream;
}

/// Shows what the app sees: its config, who is signed in, its language.
class _Probe extends ConsumerWidget {
  const _Probe();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final config = ref.watch(ztAppConfigProvider);
    final user = ref.watch(accountServiceProvider).currentUserId;
    final language = ref.watch(ztLanguageProvider);
    return Text(
      '${config.appId} ${user ?? 'nobody'} ${language?.languageCode}',
      textDirection: TextDirection.ltr,
    );
  }
}

const config = ZtAppConfig(appId: 'files', displayName: 'Zero-Trust Files');
const server = ZtServer(url: 'https://example.test', publishableKey: 'key');

void main() {
  late List<String> steps;
  late InMemoryPreferencesStore prefs;

  setUp(() async {
    steps = [];
    prefs = InMemoryPreferencesStore();
    ZtLanguageController.resetPreload();
    await ZtEmailLinks.debugReset();
  });

  tearDown(ZtEmailLinks.debugReset);

  test('runs each step in order, the language before the server', () async {
    final links = _Links();
    await ztStartApp(
      config: config,
      app: const _Probe(),
      languageStore: prefs,
      beforeStart: () async => steps.add('before'),
      server: () {
        steps.add('server settings');
        return server;
      },
      connect: (s) async => steps.add('connect ${s.url}'),
      linkSource: links,
      prepare: () {
        steps.add('prepare');
        return const [];
      },
    );
    expect(steps, [
      'before',
      'server settings',
      'connect https://example.test',
      'prepare',
    ]);
  });

  testWidgets('the app gets its config, overrides and first-frame language',
      (tester) async {
    await prefs.write('language', 'he');
    final root = await tester.runAsync(() => ztStartApp(
          config: config,
          app: const _Probe(),
          languageStore: prefs,
          server: () => server,
          connect: (_) async {},
          linkSource: _Links(),
          overrides: [
            ztPreferencesStoreProvider.overrideWithValue(prefs),
            accountServiceProvider.overrideWithValue(
              AccountService(const ZtNoAccountBackend()),
            ),
          ],
        ));
    await tester.pumpWidget(root!);
    expect(find.text('files nobody he'), findsOneWidget);
  });

  testWidgets('no server: no account, no connection, no link listener',
      (tester) async {
    var connected = false;
    final links = _Links('https://zerotrust.bz/join/abc');
    final seen = <Uri>[];
    final root = await tester.runAsync(() => ztStartApp(
          config: const ZtAppConfig(
              appId: 'weather', displayName: 'Zero-Trust Weather'),
          app: const _Probe(),
          languageStore: prefs,
          connect: (_) async => connected = true,
          linkSource: links,
          linkHandlers: [
            (uri) {
              seen.add(uri);
              return true;
            },
          ],
          overrides: [ztPreferencesStoreProvider.overrideWithValue(prefs)],
        ));
    await tester.pumpWidget(root!);
    expect(find.text('weather nobody en'), findsOneWidget);
    expect(connected, isFalse);
    expect(seen, isEmpty);
  });

  test('the link that opened the app reaches its handlers', () async {
    final seen = <Uri>[];
    await ztStartApp(
      config: config,
      app: const _Probe(),
      languageStore: prefs,
      server: () => server,
      connect: (_) async {},
      linkSource: _Links('https://zerotrust.bz/join/abc'),
      linkHandlers: [
        (uri) {
          seen.add(uri);
          return true;
        },
      ],
    );
    await pumpEventQueue();
    expect(seen, [Uri.parse('https://zerotrust.bz/join/abc')]);
  });

  test('a server that is needed and fails stops the start', () async {
    await expectLater(
      ztStartApp(
        config: config,
        app: const _Probe(),
        languageStore: prefs,
        server: () => server,
        connect: (_) async => throw StateError('offline'),
        linkSource: _Links(),
      ),
      throwsStateError,
    );
  });

  testWidgets('an app that works signed out starts without its server',
      (tester) async {
    final seen = <Uri>[];
    final root = await tester.runAsync(() async {
      final root = await ztStartApp(
        config: config,
        app: const _Probe(),
        languageStore: prefs,
        needsServer: false,
        server: () => ZtServer.fromEnv(const {}),
        connect: (_) async => fail('no settings, so no connection'),
        linkSource: _Links('https://zerotrust.bz/join/abc'),
        linkHandlers: [
          (uri) {
            seen.add(uri);
            return true;
          },
        ],
        overrides: [ztPreferencesStoreProvider.overrideWithValue(prefs)],
      );
      await pumpEventQueue();
      return root;
    });
    // The app reads the account (as the gate and settings do) and finds
    // nobody, rather than reaching for a server that never started.
    await tester.pumpWidget(root!);
    expect(find.text('files nobody en'), findsOneWidget);
    // Without the server, email links can't sign in: nobody listens.
    expect(seen, isEmpty);
  });

  test('fromEnv names the missing settings', () {
    expect(
      () => ZtServer.fromEnv(const {'SUPABASE_URL': 'https://x.test'}),
      throwsA(isA<StateError>()
          .having((e) => e.message, 'message', contains('SUPABASE_ANON_KEY'))),
    );
    final s = ZtServer.fromEnv(
      const {'SUPABASE_URL': 'https://x.test', 'SUPABASE_ANON_KEY': 'k'},
      headers: const {'User-Agent': 'ZT Privacy'},
    );
    expect(s.url, 'https://x.test');
    expect(s.publishableKey, 'k');
    expect(s.headers, {'User-Agent': 'ZT Privacy'});
  });

  test('the no-account backend has nobody signed in', () async {
    const backend = ZtNoAccountBackend();
    expect(backend.currentUserId, isNull);
    expect(backend.currentEmail, isNull);
    await backend.signOut();
  });
}
