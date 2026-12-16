import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zero_trust_core/zero_trust_core.dart';

import 'support/fake_backend.dart';
import 'support/settings_nav.dart';
import 'support/fake_sync_backend.dart';

const email = 'edo@example.com';
const password = 'correct horse battery';

void main() {
  WidgetController.hitTestWarningShouldBeFatal = true;
  late FakeBackend backend;
  late AccountService account;
  late InMemoryPreferencesStore prefs;
  late InMemoryLocalVaultKeyStore keys;
  late InMemoryLocalVaultKeyStore keyFile;
  late InMemoryLocalDeviceAuth deviceAuth;
  late Map<String, InMemoryItemStore> stores;
  late FakeSyncBackend server;
  late bool erased;

  setUp(() {
    backend = FakeBackend();
    account = AccountService(backend, params: fast, legacyParams: fast);
    prefs = InMemoryPreferencesStore();
    keys = InMemoryLocalVaultKeyStore();
    keyFile = InMemoryLocalVaultKeyStore();
    deviceAuth = InMemoryLocalDeviceAuth(available: false);
    stores = {};
    server = FakeSyncBackend()..serverNow = () => DateTime.now().toUtc();
    erased = false;
  });

  /// A fresh launch of the app on the same device: new widgets and
  /// providers, the same key store, preferences and stores.
  Widget app({
    bool allowLocal = true,
    Widget? home,
    Future<void> Function(UnlockResult)? beforeOpen,
    ZtBackupFiles? backupFiles,
    WidgetBuilder? signedOutHome,
    VoidCallback? onClose,
    bool popOnLock = true,
  }) =>
      ProviderScope(
        key: UniqueKey(),
        overrides: [
          accountServiceProvider.overrideWithValue(account),
          ztPreferencesStoreProvider.overrideWithValue(prefs),
          ztAppConfigProvider.overrideWithValue(
            const ZtAppConfig(appId: 'notes', displayName: 'Zero-Trust Notes'),
          ),
          ztLocalVaultProvider.overrideWithValue(LocalVault(
              keyStore: keys,
              fallback: keyFile,
              deviceAuth: deviceAuth,
              params: fast)),
          ztSyncBackendProvider.overrideWithValue(server),
          ztDeviceIdStoreProvider.overrideWithValue(InMemoryDeviceIdStore()),
          ztBackupFilesProvider.overrideWithValue(backupFiles),
          ztAttachmentCacheProvider
              .overrideWith((ref) async => InMemoryAttachmentCache()),
          ztLocalStoreProvider.overrideWith((ref) async {
            final owner = ref.watch(ztVaultOwnerProvider);
            if (owner == null) throw const VaultIsLocked();
            return stores.putIfAbsent(owner, InMemoryItemStore.new);
          }),
          ztLocalMoveSourceProvider
              .overrideWithValue((Uint8List dek) async => LocalMoveSource(
                    store: stores.putIfAbsent(
                        ztLocalOwnerId, InMemoryItemStore.new),
                    files: null,
                    close: () async {},
                    erase: () async {
                      stores.remove(ztLocalOwnerId);
                      erased = true;
                    },
                  )),
        ],
        child: MaterialApp(
          theme: ZtTheme.light(),
          home: ZtAccountGate(
            allowLocal: allowLocal,
            beforeOpen: beforeOpen,
            passwordResetRedirectTo: 'app://reset',
            signedOutHome: signedOutHome,
            onClose: onClose,
            popOnLock: popOnLock,
            home: (_) => home ?? const Scaffold(body: Text('HOME')),
          ),
        ),
      );

  /// The crypto runs on real timers; let it finish, then rebuild.
  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }
    await tester.pumpAndSettle();
  }

  VaultState vaultOf(WidgetTester tester) =>
      ProviderScope.containerOf(tester.element(find.byType(ZtAccountGate)))
          .read(vaultControllerProvider);

  testWidgets('first launch leads with "Use without an account" and opens',
      (tester) async {
    await tester.pumpWidget(app());
    await settle(tester);

    expect(find.widgetWithText(FilledButton, 'Use without an account'),
        findsOneWidget);
    expect(find.text('Email'), findsNothing,
        reason: 'the account form is one tap away');
    expect(find.widgetWithText(OutlinedButton, 'Sign in or create an account'),
        findsOneWidget);

    await tester
        .tap(find.widgetWithText(FilledButton, 'Use without an account'));
    await settle(tester);

    expect(find.text('HOME'), findsOneWidget);
    expect((vaultOf(tester) as VaultUnlocked).local, isTrue);
    expect(keys.value, isNotNull);
    expect(backend.signIns, 0);
    expect(backend.passwordsSeenByServer, isEmpty);

    // Next launch: no screen lock and no passcode, so it opens by itself.
    await tester.pumpWidget(app());
    await settle(tester);
    expect(find.text('HOME'), findsOneWidget);
    expect((vaultOf(tester) as VaultUnlocked).local, isTrue);
  });

  testWidgets('with a screen lock the device is asked before the data opens',
      (tester) async {
    deviceAuth
      ..available = true
      ..passes = false;
    await tester.runAsync(() => LocalVault(keyStore: keys, params: fast)
        .create()
        .then((r) => r.dek.fillRange(0, 32, 0)));

    await tester.pumpWidget(app());
    await settle(tester);
    expect(deviceAuth.prompts, 1);
    expect(find.text('HOME'), findsNothing);
    expect(find.text('Zero-Trust Notes is locked'), findsOneWidget);
    expect(vaultOf(tester), isA<VaultLocked>());

    deviceAuth.passes = true;
    await tester.tap(find.widgetWithText(FilledButton, 'Unlock'));
    await settle(tester);
    expect(find.text('HOME'), findsOneWidget);
  });

  testWidgets('an app passcode is asked on every unlock', (tester) async {
    await tester.runAsync(() => LocalVault(keyStore: keys, params: fast)
        .create(passcode: '2468')
        .then((r) => r.dek.fillRange(0, 32, 0)));

    await tester.pumpWidget(app());
    await settle(tester);
    expect(find.text('HOME'), findsNothing);

    await tester.enterText(find.widgetWithText(TextField, 'Passcode'), '1111');
    await tester.tap(find.widgetWithText(FilledButton, 'Unlock'));
    await settle(tester);
    expect(find.text('Wrong passcode.'), findsOneWidget);
    expect(find.text('HOME'), findsNothing);

    await tester.enterText(find.widgetWithText(TextField, 'Passcode'), '2468');
    await tester.tap(find.widgetWithText(FilledButton, 'Unlock'));
    await settle(tester);
    expect(find.text('HOME'), findsOneWidget);
  });

  testWidgets('a device with no key store asks for a passcode first',
      (tester) async {
    keys.available = false;
    await tester.pumpWidget(app());
    await settle(tester);
    await tester
        .tap(find.widgetWithText(FilledButton, 'Use without an account'));
    await settle(tester);

    expect(find.text('Choose a passcode'), findsOneWidget);
    expect(find.text('HOME'), findsNothing);
    await tester.enterText(
        find.widgetWithText(TextFormField, 'New passcode'), '2468');
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Confirm passcode'), '2468');
    await tester.tap(find.widgetWithText(FilledButton, 'Set a passcode'));
    await settle(tester);

    expect(find.text('HOME'), findsOneWidget);
    expect(keyFile.value, isNotNull);
    expect(keyFile.value, isNot(contains('"dek"')));
  });

  testWidgets('a device that had an account leads with sign-in',
      (tester) async {
    prefs.values['had_account'] = 'true';
    await tester.pumpWidget(app());
    await settle(tester);

    expect(find.widgetWithText(FilledButton, 'Sign in'), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, 'Use without an account'),
        findsOneWidget);
  });

  testWidgets('an account-only app never offers it', (tester) async {
    await tester.pumpWidget(app(allowLocal: false));
    await settle(tester);

    expect(find.text('Use without an account'), findsNothing);
    expect(find.widgetWithText(FilledButton, 'Sign in'), findsOneWidget);
  });

  group('an app that works signed out', () {
    Widget signedOut(BuildContext context) => Scaffold(
          body: Consumer(
            builder: (context, ref, _) => TextButton(
              onPressed: () => ref.read(ztWantsSignInProvider.notifier).ask(),
              child: const Text('SIGNED-OUT HOME'),
            ),
          ),
        );

    testWidgets('opens signed out, and signs in on request', (tester) async {
      await tester.runAsync(() async {
        final r = await account.signUp(email: email, password: password);
        r.dek.fillRange(0, r.dek.length, 0);
        await account.signOut();
      });
      await tester.pumpWidget(app(allowLocal: false, signedOutHome: signedOut));
      await settle(tester);
      expect(find.text('SIGNED-OUT HOME'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Sign in'), findsNothing);

      await tester.tap(find.text('SIGNED-OUT HOME'));
      await settle(tester);
      expect(find.widgetWithText(FilledButton, 'Sign in'), findsOneWidget);

      // The close button goes back to the app.
      await tester.tap(find.byTooltip('Close'));
      await settle(tester);
      expect(find.text('SIGNED-OUT HOME'), findsOneWidget);

      await tester.tap(find.text('SIGNED-OUT HOME'));
      await settle(tester);
      await tester.enterText(find.widgetWithText(TextField, 'Email'), email);
      await tester.enterText(
          find.widgetWithText(TextField, 'Password'), password);
      await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
      await settle(tester);
      expect(find.text('HOME'), findsOneWidget);
    });

    testWidgets("the sign-in can't be closed while the account answers",
        (tester) async {
      final slow = _SlowSignIn();
      account = AccountService(slow, params: fast, legacyParams: fast);
      await tester.runAsync(() async {
        final r = await account.signUp(email: email, password: password);
        r.dek.fillRange(0, r.dek.length, 0);
        await account.signOut();
      });
      slow.hold = true;
      await tester.pumpWidget(app(allowLocal: false, signedOutHome: signedOut));
      await settle(tester);
      await tester.tap(find.text('SIGNED-OUT HOME'));
      await settle(tester);
      IconButton close() => tester
          .widget<IconButton>(find.widgetWithIcon(IconButton, Icons.close));
      expect(close().onPressed, isNotNull);

      await tester.enterText(find.widgetWithText(TextField, 'Email'), email);
      await tester.enterText(
          find.widgetWithText(TextField, 'Password'), password);
      await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
      // The button's spinner keeps turning, so fixed steps, no settling.
      for (var i = 0; i < 20 && !slow.waiting; i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump();
      }
      expect(slow.waiting, isTrue);
      expect(close().onPressed, isNull);

      slow.answer.complete();
      await settle(tester);
      expect(find.text('HOME'), findsOneWidget);
    });

    testWidgets('signed in and locked still asks to unlock', (tester) async {
      await tester.runAsync(() async {
        final r = await account.signUp(email: email, password: password);
        r.dek.fillRange(0, r.dek.length, 0);
      });
      await tester.pumpWidget(app(allowLocal: false, signedOutHome: signedOut));
      await settle(tester);
      expect(find.text('Zero-Trust Notes is locked'), findsOneWidget);
      expect(find.byTooltip('Close'), findsNothing);
    });
  });

  group('an account on its own page', () {
    testWidgets('the sign-in and unlock screens can be closed', (tester) async {
      var closed = 0;
      await tester.pumpWidget(app(allowLocal: false, onClose: () => closed++));
      await settle(tester);
      expect(find.widgetWithText(FilledButton, 'Sign in'), findsOneWidget);
      await tester.tap(find.byTooltip('Close'));
      expect(closed, 1);

      await tester.runAsync(() async {
        final r = await account.signUp(email: email, password: password);
        r.dek.fillRange(0, r.dek.length, 0);
      });
      await tester.pumpWidget(app(allowLocal: false, onClose: () => closed++));
      await settle(tester);
      expect(find.text('Zero-Trust Notes is locked'), findsOneWidget);
      await tester.tap(find.byTooltip('Close'));
      expect(closed, 2);
    });

    testWidgets('a lock leaves the pages above the gate to the app',
        (tester) async {
      await tester.pumpWidget(app(popOnLock: false));
      await settle(tester);
      await tester
          .tap(find.widgetWithText(FilledButton, 'Use without an account'));
      await settle(tester);
      expect(find.text('HOME'), findsOneWidget);

      Navigator.of(tester.element(find.text('HOME'))).push(
          MaterialPageRoute<void>(
              builder: (_) => const Scaffold(body: Text('EDITOR'))));
      await settle(tester);
      ProviderScope.containerOf(tester.element(find.text('EDITOR')))
          .read(vaultControllerProvider.notifier)
          .lock();
      await settle(tester);
      expect(find.text('EDITOR'), findsOneWidget);
    });
  });

  testWidgets('beforeOpen sees the key, and which kind it is, before the app',
      (tester) async {
    final seen = <bool>[];
    await tester.pumpWidget(app(beforeOpen: (result) async {
      expect(result.dek.any((b) => b != 0), isTrue);
      seen.add(result.local);
    }));
    await settle(tester);
    await tester
        .tap(find.widgetWithText(FilledButton, 'Use without an account'));
    await settle(tester);

    expect(seen, [true]);
    expect(find.text('HOME'), findsOneWidget);
  });

  testWidgets('account users are routed as before', (tester) async {
    await tester.runAsync(() async {
      final r = await account.signUp(email: email, password: password);
      r.dek.fillRange(0, r.dek.length, 0);
    });
    await tester.pumpWidget(app());
    await settle(tester);

    // Signed in, cold start: unlock with the password.
    expect(find.text('Zero-Trust Notes is locked'), findsOneWidget);
    expect(find.text(email), findsOneWidget);
    await tester.enterText(
        find.widgetWithText(TextField, 'Password'), password);
    await tester.tap(find.widgetWithText(FilledButton, 'Unlock'));
    await settle(tester);

    expect(find.text('HOME'), findsOneWidget);
    expect((vaultOf(tester) as VaultUnlocked).local, isFalse);
    expect(prefs.values['had_account'], 'true');
    expect(keys.value, isNull, reason: 'no local vault was made');
  });

  testWidgets('signing in later moves the data on the device into the account',
      (tester) async {
    await tester.runAsync(() async {
      final r = await account.signUp(email: email, password: password);
      r.dek.fillRange(0, r.dek.length, 0);
      await account.signOut();
      final local = await LocalVault(keyStore: keys, params: fast).create();
      local.dek.fillRange(0, 32, 0);
    });
    stores[ztLocalOwnerId] = InMemoryItemStore()
      ..put(LocalItem(
          itemId: 'a',
          updatedAt: DateTime.utc(2026, 11, 1),
          json: const {'title': 'Written offline'},
          dirty: true));

    await tester.pumpWidget(app());
    await settle(tester);
    expect(find.text('HOME'), findsOneWidget);

    // Settings, "Sign in to back up and sync".
    ProviderScope.containerOf(tester.element(find.byType(ZtAccountGate)))
        .read(ztWantsSignInProvider.notifier)
        .ask();
    await settle(tester);
    expect(find.text('Keep using without an account'), findsOneWidget);

    await tester.enterText(find.widgetWithText(TextFormField, 'Email'), email);
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Password'), password);
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await settle(tester);

    expect(find.text('Move your data into your account?'), findsOneWidget);
    expect(erased, isFalse);
    await tester.tap(find.widgetWithText(FilledButton, 'Move it now'));
    await settle(tester);

    expect(find.text('1 item moved into your account.'), findsOneWidget);
    expect((await stores[backend.currentUserId]!.get('a'))!.json,
        {'title': 'Written offline'});
    expect(erased, isTrue);
    expect(keys.value, isNull, reason: 'the local key is gone last');

    await tester.tap(find.widgetWithText(FilledButton, 'Continue'));
    await settle(tester);
    expect(find.text('HOME'), findsOneWidget);
    expect((vaultOf(tester) as VaultUnlocked).local, isFalse);
  });

  testWidgets('"Not now" keeps the data on the device untouched',
      (tester) async {
    await tester.runAsync(() async {
      final r = await account.signUp(email: email, password: password);
      r.dek.fillRange(0, r.dek.length, 0);
      final local = await LocalVault(keyStore: keys, params: fast).create();
      local.dek.fillRange(0, 32, 0);
    });
    stores[ztLocalOwnerId] = InMemoryItemStore();

    await tester.pumpWidget(app());
    await settle(tester);
    await tester.enterText(
        find.widgetWithText(TextField, 'Password'), password);
    await tester.tap(find.widgetWithText(FilledButton, 'Unlock'));
    await settle(tester);

    expect(find.text('Move your data into your account?'), findsOneWidget);
    await tester.tap(find.text('Not now'));
    await settle(tester);

    expect(find.text('HOME'), findsOneWidget);
    expect(erased, isFalse);
    expect(keys.value, isNotNull);
    expect(stores.containsKey(ztLocalOwnerId), isTrue);
  });

  testWidgets(
      'settings without an account: local rows only, passcode can be set',
      (tester) async {
    tester.view.physicalSize = const Size(600, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(app(home: ZtSettingsPage(onSignedOut: () {})));
    await settle(tester);
    await tester
        .tap(find.widgetWithText(FilledButton, 'Use without an account'));
    await settle(tester);

    // The card on top says where the data is, and opens the way to an
    // account; none of the account's own rows are there.
    expect(find.text('On this device only'), findsOneWidget);
    await openSettingsGroup(tester, 'On this device only');
    expect(find.text('Sign in to back up and sync'), findsOneWidget);
    for (final accountOnly in [
      'Sign out',
      'Change password',
      'Delete account',
    ]) {
      expect(find.text(accountOnly), findsNothing, reason: accountOnly);
    }
    await closeSettingsGroup(tester);

    await openSettingsGroup(tester, securityGroup);
    expect(find.text('No screen lock'), findsOneWidget);
    expect(find.text('New recovery key'), findsNothing);

    await tester.tap(find.text('App passcode'));
    await settle(tester);
    await tester.enterText(
        find.widgetWithText(TextFormField, 'New passcode'), '2468');
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Confirm passcode'), '2468');
    await tester.tap(find.widgetWithText(FilledButton, 'Set a passcode'));
    await settle(tester);

    expect(find.text('On. Asked every time the app unlocks.'), findsOneWidget);
    expect(find.text('No screen lock'), findsNothing);
    expect(keys.value, isNot(contains('"dek"')));
  });

  group('signing out', () {
    Future<void> signedInSettings(WidgetTester tester,
        {bool allowLocal = true}) async {
      tester.view.physicalSize = const Size(1200, 4000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.runAsync(() async {
        final r = await account.signUp(email: email, password: password);
        r.dek.fillRange(0, r.dek.length, 0);
      });
      stores[backend.currentUserId!] = InMemoryItemStore()
        ..put(LocalItem(
            itemId: 'a',
            updatedAt: DateTime.utc(2026, 11, 1),
            json: const {'title': 'In the account'}));
      await tester.pumpWidget(app(
          allowLocal: allowLocal, home: ZtSettingsPage(onSignedOut: () {})));
      await settle(tester);
      await tester.enterText(
          find.widgetWithText(TextField, 'Password'), password);
      await tester.tap(find.widgetWithText(FilledButton, 'Unlock'));
      await settle(tester);
    }

    testWidgets('"Keep a copy and sign out" leaves the data usable offline',
        (tester) async {
      await signedInSettings(tester);
      final userId = backend.currentUserId!;
      await tester.tap(find.text('Sign out'));
      await settle(tester);
      expect(find.text('Keep a copy on this device?'), findsOneWidget);

      await tester
          .tap(find.widgetWithText(FilledButton, 'Keep a copy and sign out'));
      await settle(tester);

      expect(backend.currentUserId, isNull);
      expect((await stores[ztLocalOwnerId]!.get('a'))!.json,
          {'title': 'In the account'});
      expect(stores[userId], isNotNull, reason: 'the account copy stays');
      expect(keys.value, isNotNull);

      // Next launch: no account, and the app opens on the copy.
      const guard = MethodChannel('bz.zerotrust.core/screen_guard');
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(
          guard, (call) async => {'on': true, 'default': true});
      addTearDown(() => messenger.setMockMethodCallHandler(guard, null));
      await tester.pumpWidget(app(home: ZtSettingsPage(onSignedOut: () {})));
      await settle(tester);
      // On this wide window: the card, and the Account page beside it.
      expect(find.text('On this device only'), findsNWidgets(2));
      expect((vaultOf(tester) as VaultUnlocked).local, isTrue);
      // Screenshot protection can be changed without an account too.
      await tester.tap(find.text(securityGroup));
      await settle(tester);
      expect(find.text('Allow screenshots'), findsOneWidget);
    });

    testWidgets('"Sign out" alone keeps nothing on the device', (tester) async {
      await signedInSettings(tester);
      await tester.tap(find.text('Sign out'));
      await settle(tester);
      await tester.tap(find.widgetWithText(TextButton, 'Sign out'));
      await settle(tester);

      expect(backend.currentUserId, isNull);
      expect(keys.value, isNull);
      expect(stores.containsKey(ztLocalOwnerId), isFalse);
    });

    testWidgets('an account-only app signs out without asking', (tester) async {
      await signedInSettings(tester, allowLocal: false);
      await tester.tap(find.text('Sign out'));
      await settle(tester);

      expect(find.text('Keep a copy on this device?'), findsNothing);
      expect(backend.currentUserId, isNull);
    });
  });

  testWidgets('data kept without an account backs up to a file and restores',
      (tester) async {
    tester.view.physicalSize = const Size(1200, 4000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Uint8List? saved;
    final files = ZtBackupFiles(
        save: (name, bytes) async {
          saved = bytes;
          return true;
        },
        pick: () async => saved);
    Future<void> waitFor(bool Function() done) async {
      for (var i = 0; i < 600 && !done(); i++) {
        await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 50)));
        await tester.pump();
      }
      await tester.pumpAndSettle();
    }

    await tester.pumpWidget(
        app(backupFiles: files, home: ZtSettingsPage(onSignedOut: () {})));
    await settle(tester);
    await tester
        .tap(find.widgetWithText(FilledButton, 'Use without an account'));
    await settle(tester);
    final store = stores.putIfAbsent(ztLocalOwnerId, InMemoryItemStore.new);
    await store.put(LocalItem(
        itemId: 'a',
        updatedAt: DateTime.utc(2026, 11, 1),
        json: const {'title': 'Only here'}));

    await openSettingsGroup(tester, backupGroup);
    await tester.tap(find.text('Back up this app'));
    await settle(tester);
    expect(find.textContaining('account password'), findsNothing);
    await tester.enterText(
        find.byKey(const Key('zt-backup-password')), 'long backup password');
    await tester.enterText(find.byKey(const Key('zt-backup-password-repeat')),
        'long backup password');
    await tester.tap(find.widgetWithText(FilledButton, 'Back up'));
    await waitFor(() => saved != null);
    expect(find.textContaining('Backup saved: 1 item'), findsOneWidget);
    expect(find.textContaining('Last backup: '), findsOneWidget);

    // The item is lost; the file brings it back.
    stores[ztLocalOwnerId] = InMemoryItemStore();
    final container =
        ProviderScope.containerOf(tester.element(find.byType(ZtAccountGate)));
    container.invalidate(ztLocalStoreProvider);
    await settle(tester);

    await tester.tap(find.text('Restore from a backup'));
    await settle(tester);
    await tester.enterText(find.byKey(const Key('zt-open-backup-password')),
        'long backup password');
    await tester.tap(find.widgetWithText(FilledButton, 'Open'));
    await waitFor(() => find.text('Restore').evaluate().isNotEmpty);
    await tester.tap(find.widgetWithText(FilledButton, 'Restore'));
    await waitFor(
        () => find.textContaining('Restored 1 item').evaluate().isNotEmpty);

    expect(
        (await stores[ztLocalOwnerId]!.get('a'))!.json, {'title': 'Only here'});
    await settle(tester);
  });
}

/// Signs in only once the test answers, so it can look at the screen while
/// the account is still working.
class _SlowSignIn extends FakeBackend {
  bool hold = false;
  bool waiting = false;
  final answer = Completer<void>();

  @override
  Future<void> signIn(String email, String authPassword) async {
    if (hold) {
      waiting = true;
      await answer.future;
    }
    return super.signIn(email, authPassword);
  }
}
