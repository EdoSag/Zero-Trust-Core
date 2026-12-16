import 'dart:async';

import 'package:fake_async/fake_async.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show AuthException;
import 'package:zero_trust_core/zero_trust_core.dart';

import 'support/fake_backend.dart';
import 'support/settings_nav.dart';

const email = 'edo@example.com';
const strong = 'ocean-maple-rocket-violin';

/// Says every password is breached, and counts calls.
class AlwaysBreached implements BreachedPasswordChecker {
  int calls = 0;
  @override
  Future<int> timesSeen(String password) async {
    calls++;
    return 42;
  }
}

/// Holds the check open until [release], to edit the form meanwhile.
class SlowCheck implements BreachedPasswordChecker {
  final gate = Completer<void>();
  final checked = <String>[];
  @override
  Future<int> timesSeen(String password) async {
    checked.add(password);
    await gate.future;
    return 0;
  }
}

void main() {
  WidgetController.hitTestWarningShouldBeFatal = true;
  late FakeBackend backend;
  late AccountService account;
  late InMemoryPreferencesStore prefs;
  late BreachedPasswordChecker breaches;

  setUp(() {
    backend = FakeBackend();
    account = AccountService(backend, params: fast, legacyParams: fast);
    prefs = InMemoryPreferencesStore();
    breaches = const NoBreachCheck();
  });

  Widget app(Widget home) => ProviderScope(
        overrides: [
          accountServiceProvider.overrideWithValue(account),
          ztPreferencesStoreProvider.overrideWithValue(prefs),
          ztBreachedPasswordCheckerProvider.overrideWith((_) => breaches),
          ztAppConfigProvider.overrideWithValue(
            const ZtAppConfig(appId: 'tasks', displayName: 'Zero-Trust Tasks'),
          ),
        ],
        child: MaterialApp(theme: ZtTheme.light(), home: home),
      );

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }
    await tester.pumpAndSettle();
  }

  Future<void> fillSignUp(WidgetTester tester, String password) async {
    await tester.tap(find.text('Create a Zero-Trust account'));
    await tester.pump();
    await tester.enterText(find.widgetWithText(TextFormField, 'Email'), email);
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Password'), password);
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Confirm password'), password);
    await tester.pump();
  }

  testWidgets('sign-up shows strength and refuses a weak password',
      (tester) async {
    await tester.pumpWidget(app(ZtSignInScreen(onUnlocked: (_) {})));
    await fillSignUp(tester, 'Summer2024!!');
    expect(find.textContaining('Weak'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Create account'));
    await tester.pump();
    expect(find.textContaining('Too easy to guess'), findsOneWidget);
    expect(backend.profiles, isEmpty);

    await tester.enterText(
        find.widgetWithText(TextFormField, 'Password'), strong);
    await tester.pump();
    expect(find.textContaining('Strong'), findsOneWidget);
  });

  testWidgets('sign-up refuses a breached password before reaching the server',
      (tester) async {
    final checker = AlwaysBreached();
    breaches = checker;
    UnlockResult? result;
    await tester.pumpWidget(app(ZtSignInScreen(onUnlocked: (r) => result = r)));
    await fillSignUp(tester, strong);
    await tester.tap(find.widgetWithText(FilledButton, 'Create account'));
    await settle(tester);
    expect(checker.calls, 1);
    expect(find.textContaining('appeared in data breaches'), findsOneWidget);
    expect(result, isNull);
    expect(backend.profiles, isEmpty);
  });

  testWidgets('sign-up uses the password that was checked, not a later edit',
      (tester) async {
    final slow = SlowCheck();
    breaches = slow;
    await tester.pumpWidget(app(ZtSignInScreen(onUnlocked: (_) {})));
    await fillSignUp(tester, strong);
    await tester.tap(find.widgetWithText(FilledButton, 'Create account'));
    await tester.pump();
    await tester.enterText(find.widgetWithText(TextFormField, 'Password'), 'x');
    slow.gate.complete();
    await settle(tester);
    expect(slow.checked, [strong]);
    await tester.runAsync(() async {
      await account.signOut();
      await account.signIn(email: email, password: strong);
    });
  });

  testWidgets(
      'upgraded pre-core accounts sign in with old, weak or breached '
      'passwords and keep their data key', (tester) async {
    // A Tasks/Fitness/Contacts account from before the core, upgraded at its
    // first core sign-in: data key = PBKDF2(password, old salt).
    const old = 'summer2024';
    final checker = AlwaysBreached();
    breaches = checker;
    final todaysKey = await tester
        .runAsync(() => backend.seedUpgradedLegacyAccount(email, old));

    UnlockResult? result;
    await tester.pumpWidget(app(ZtSignInScreen(onUnlocked: (r) => result = r)));
    await tester.enterText(find.widgetWithText(TextFormField, 'Email'), email);
    await tester.enterText(find.widgetWithText(TextFormField, 'Password'), old);
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await settle(tester);

    expect(result, isNotNull);
    expect(result!.legacyDek, isTrue);
    expect(result!.dek, todaysKey, reason: 'old data stays readable');
    expect(checker.calls, 0, reason: 'signing in is never checked');
  });

  testWidgets('settings: data protection screen, other apps, wallpaper colours',
      (tester) async {
    await account.signUp(email: email, password: strong);
    final opened = <Uri>[];
    await tester.pumpWidget(app(ZtSettingsPage(
      onSignedOut: () {},
      onOpenUrl: opened.add,
    )));
    await tester.pumpAndSettle();

    await openSettingsGroup(tester, securityGroup);
    await tester.scrollUntilVisible(
        find.text('How your data is protected'), 100);
    await tester.tap(find.text('How your data is protected'));
    await tester.pumpAndSettle();
    expect(find.text('Encrypted on your phone'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await closeSettingsGroup(tester);

    // A tall, narrow screen, so the whole list is laid out at once.
    tester.view.physicalSize = const Size(600, 12000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpAndSettle();
    // The other apps have a page of their own, off the settings home.
    expect(find.text('Zero-Trust Contacts'), findsNothing);
    await openSettingsGroup(tester, otherAppsGroup);
    expect(
        find.widgetWithText(AppBar, 'Other Zero-Trust apps'), findsOneWidget);
    expect(find.text('Zero-Trust Tasks'), findsNothing,
        reason: 'the current app is not listed');
    for (final name in [
      'Notes',
      'Fitness',
      'Contacts',
      'Calendar',
      'Browser',
      'Phone',
      'Time',
      'Quests',
      'Camera',
      'Gallery',
      'Home',
      'Clock',
      'Family',
      'Meds',
      'Keyboard',
    ]) {
      expect(find.text('Zero-Trust $name'), findsOneWidget);
    }
    // Not out yet.
    expect(find.text('Zero-Trust Authenticator'), findsNothing);
    expect(find.text('Zero-Trust Mail'), findsNothing);
    expect(find.text('Zero-Trust Wallet'), findsNothing);
    // No app is on Google Play yet: the website's install page.
    await tester.tap(find.text('Zero-Trust Contacts'));
    expect(opened.single.toString(), 'https://zerotrust.bz/install/#contacts');

    // Every app on its own line, in the suite's order, each with its
    // tagline under it.
    Rect? previous;
    for (final app in ZtSuite.apps) {
      if (app.appId == 'tasks' || !app.available) continue;
      final title = find.text(app.fullName);
      final rect = tester.getRect(title.last);
      if (previous != null) {
        expect(rect.top, greaterThan(previous.bottom), reason: app.name);
        expect(rect.left, previous.left, reason: app.name);
      }
      // ZT Doctor has no account, so its line is the tagline alone.
      final line = app.hasAccount
          ? find.textContaining(' · same account')
          : find.text(app.tagline);
      final tagline = tester.getRect(find.descendant(
          of: find.ancestor(of: title.last, matching: find.byType(ListTile)),
          matching: line));
      expect(tagline.top, greaterThanOrEqualTo(rect.bottom - 0.01),
          reason: app.name);
      expect(tagline.left, rect.left, reason: app.name);
      previous = rect;
    }
    expect(find.text('Alarms, timer, stopwatch and world clock · same account'),
        findsOneWidget);
    expect(find.text('Medications, doses and reminders · same account'),
        findsOneWidget);
    await tester.tap(find.text('Zero-Trust Clock'));
    expect(opened.last.toString(), 'https://zerotrust.bz/install/#clock');

    // No wallpaper palette in tests (as on iOS): the switch is hidden.
    await closeSettingsGroup(tester);
    await openSettingsGroup(tester, appearanceGroup);
    expect(find.text('Theme'), findsOneWidget);
    expect(find.text('Use wallpaper colours'), findsNothing);
  });

  testWidgets('settings: screenshots are blocked until the person allows them',
      (tester) async {
    const channel = MethodChannel('bz.zerotrust.core/screen_guard');
    final messenger = tester.binding.defaultBinaryMessenger;
    var allowed = false;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'setAllowScreenshots') {
        allowed = (call.arguments as Map)['allow'] as bool;
      }
      return {'on': !allowed, 'default': true};
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    await account.signUp(email: email, password: strong);
    await tester.pumpWidget(app(ZtSettingsPage(onSignedOut: () {})));
    await tester.pumpAndSettle();
    await openSettingsGroup(tester, securityGroup);
    await tester.scrollUntilVisible(find.text('Allow screenshots'), 100);
    final tile = find.widgetWithText(SwitchListTile, 'Allow screenshots');
    expect(tester.widget<SwitchListTile>(tile).value, isFalse);
    expect(find.textContaining('hidden from screenshots'), findsOneWidget);

    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(allowed, isTrue);
    expect(tester.widget<SwitchListTile>(tile).value, isTrue);
    expect(find.textContaining('can show this app'), findsOneWidget);

    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(allowed, isFalse);
    expect(find.textContaining('hidden from screenshots'), findsOneWidget);
  });

  testWidgets('settings: the screenshot switch is there without an account',
      (tester) async {
    const channel = MethodChannel('bz.zerotrust.core/screen_guard');
    final messenger = tester.binding.defaultBinaryMessenger;
    var allowed = false;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'setAllowScreenshots') {
        allowed = (call.arguments as Map)['allow'] as bool;
      }
      return {'on': !allowed, 'default': true};
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));

    await tester.pumpWidget(
        app(ZtSettingsPage(onSignedOut: () {}, accountOptional: true)));
    await tester.pumpAndSettle();
    await openSettingsGroup(tester, securityGroup);
    await tester.scrollUntilVisible(find.text('Allow screenshots'), 100);
    final tile = find.widgetWithText(SwitchListTile, 'Allow screenshots');
    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(allowed, isTrue);
  });

  testWidgets('settings: the screenshot switch is hidden without the guard',
      (tester) async {
    await account.signUp(email: email, password: strong);
    await tester.pumpWidget(app(ZtSettingsPage(onSignedOut: () {})));
    await tester.pumpAndSettle();
    await openSettingsGroup(tester, securityGroup);
    expect(find.text('Lock now'), findsOneWidget);
    expect(find.text('Allow screenshots'), findsNothing);
  });

  testWidgets('settings: change password checks strength and breaches',
      (tester) async {
    await account.signUp(email: email, password: strong);
    final checker = AlwaysBreached();
    breaches = checker;
    await tester.pumpWidget(app(ZtSettingsPage(onSignedOut: () {})));
    await tester.pumpAndSettle();
    await openSettingsGroup(tester, accountCard);
    await tester.tap(find.text('Change password'));
    await tester.pumpAndSettle();
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Current password'), strong);
    await tester.enterText(
        find.widgetWithText(TextFormField, 'New password'), 'password1234');
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Confirm new password'),
        'password1234');
    await tester.tap(find.widgetWithText(FilledButton, 'Change'));
    await tester.pump();
    expect(find.textContaining('Too easy to guess'), findsOneWidget);
    expect(checker.calls, 0);

    const next = 'violin-rocket-maple-ocean';
    await tester.enterText(
        find.widgetWithText(TextFormField, 'New password'), next);
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Confirm new password'), next);
    await tester.tap(find.widgetWithText(FilledButton, 'Change'));
    await settle(tester);
    expect(find.textContaining('appeared in data breaches'), findsOneWidget);
    expect(checker.calls, 1);
  });

  testWidgets('theme choice is remembered across launches', (tester) async {
    late WidgetRef ref;
    await tester.pumpWidget(app(Consumer(builder: (_, r, __) {
      ref = r;
      return const SizedBox();
    })));
    await ref.read(themeModeProvider.notifier).set(ThemeMode.dark);
    await ref.read(ztDynamicColorProvider.notifier).set(true);
    expect(prefs.values['theme_mode'], 'dark');

    // A new launch reads it back.
    await tester.pumpWidget(const SizedBox());
    await tester.pumpWidget(app(Consumer(builder: (_, r, __) {
      ref = r;
      r.watch(themeModeProvider);
      r.watch(ztDynamicColorProvider);
      return const SizedBox();
    })));
    await tester.pump();
    expect(ref.read(themeModeProvider), ThemeMode.dark);
    expect(ref.read(ztDynamicColorProvider), isTrue);
  });

  testWidgets('ZtThemeBuilder gives the app its suite accent', (tester) async {
    ThemeData? light;
    await tester.pumpWidget(ProviderScope(
      overrides: [
        ztPreferencesStoreProvider.overrideWithValue(prefs),
        ztAppConfigProvider.overrideWithValue(const ZtAppConfig(
            appId: 'fitness', displayName: 'Zero-Trust Fitness')),
      ],
      child: ZtThemeBuilder(builder: (_, theme, dark, mode) {
        light = theme;
        return MaterialApp(
            theme: theme,
            darkTheme: dark,
            themeMode: mode,
            home: const SizedBox());
      }),
    ));
    expect(light!.colorScheme.primary,
        ColorScheme.fromSeed(seedColor: ZtTheme.brandSeed).primary);
    expect(light!.colorScheme.secondary,
        ColorScheme.fromSeed(seedColor: ZtSuite.fitness.accent).primary);
  });

  group('error messages', () {
    test('sync and storage errors say what to do', () {
      expect(ztErrorMessage(const ItemFromNewerVersion('a', 3)),
          contains('Update the app'));
      expect(ztErrorMessage(const AttachmentTooLarge(30000000, 20000000)),
          contains('20 MB'));
      expect(ztErrorMessage(const AttachmentCorrupt('x')),
          contains('wasn\'t opened'));
      expect(ztErrorMessage(Exception('SocketException: Failed host lookup')),
          contains('offline'));
      expect(ztErrorMessage(const VaultIsLocked()), 'Unlock the app first.');
    });

    test('a failed email send is told apart from a server outage', () {
      for (final message in [
        'Error sending confirmation email',
        'Error sending recovery email',
        'Error sending email change email',
      ]) {
        expect(
            ztErrorMessage(AuthException(message,
                statusCode: '500', code: 'unexpected_failure')),
            contains("couldn't send the email"),
            reason: message);
      }
      // Other 5xx answers are still an outage; a rate limit still says wait.
      expect(
          ztErrorMessage(const AuthException('Database error saving new user',
              statusCode: '500', code: 'unexpected_failure')),
          contains("isn't responding"));
      expect(
          ztErrorMessage(const AuthException('email rate limit exceeded',
              statusCode: '429', code: 'over_email_send_rate_limit')),
          contains('Too many attempts'));
    });
  });

  group('whileShowingSystemUi', () {
    final binding = TestWidgetsFlutterBinding.ensureInitialized();
    void away() {
      binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    }

    void back() {
      binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    }

    ProviderContainer container() => ProviderContainer(overrides: [
          ztAppConfigProvider.overrideWithValue(const ZtAppConfig(
              appId: 'contacts',
              displayName: 'Zero-Trust Contacts',
              autoLockAfter: Duration.zero)),
          ztPreferencesStoreProvider
              .overrideWithValue(InMemoryPreferencesStore()),
        ]);

    test('"Immediately" does not lock while a picker is open', () {
      fakeAsync((async) {
        binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        final c = container();
        final vault = c.read(vaultControllerProvider.notifier);
        vault.unlock(Uint8List(32));
        async.flushMicrotasks();

        var picked = false;
        vault.whileShowingSystemUi(() async {
          away(); // the system picker covers the app
          await Future<void>.delayed(const Duration(minutes: 2));
          back();
          picked = true;
        });
        async.elapse(const Duration(minutes: 3));
        expect(picked, isTrue);
        expect(c.read(vaultControllerProvider), isA<VaultUnlocked>());

        // Afterwards the usual rule applies again.
        away();
        expect(c.read(vaultControllerProvider), isA<VaultLocked>());
        c.dispose();
      });
    });

    test('a picker left open past the grace period still locks', () {
      fakeAsync((async) {
        binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
        final c = container();
        final vault = c.read(vaultControllerProvider.notifier);
        vault.unlock(Uint8List(32));
        async.flushMicrotasks();
        vault.whileShowingSystemUi(() async {
          away();
          await Future<void>.delayed(const Duration(minutes: 16));
        });
        async.elapse(const Duration(minutes: 16));
        back();
        expect(c.read(vaultControllerProvider), isA<VaultLocked>());
        c.dispose();
      });
    });
  });
}
