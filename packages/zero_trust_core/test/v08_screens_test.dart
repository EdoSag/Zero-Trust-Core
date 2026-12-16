import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:zero_trust_core/zero_trust_core.dart';

import 'support/fake_backend.dart';
import 'support/settings_nav.dart';

const email = 'edo@example.com';
const password = 'correct horse battery';

void main() {
  WidgetController.hitTestWarningShouldBeFatal = true;
  late FakeBackend backend;
  late AccountService account;
  late InMemoryPreferencesStore prefs;

  setUp(() {
    backend = FakeBackend();
    account = AccountService(backend, params: fast, legacyParams: fast);
    prefs = InMemoryPreferencesStore();
  });

  Widget app(Widget home, {List<Override> extra = const []}) => ProviderScope(
        overrides: [
          ...extra,
          accountServiceProvider.overrideWithValue(account),
          ztPreferencesStoreProvider.overrideWithValue(prefs),
          ztAppConfigProvider.overrideWithValue(
            const ZtAppConfig(
                appId: 'fitness', displayName: 'Zero-Trust Fitness'),
          ),
        ],
        child: MaterialApp(theme: ZtTheme.light(), home: home),
      );

  /// [andSettle] false while a spinner keeps animating.
  Future<void> settle(WidgetTester tester, {bool andSettle = true}) async {
    for (var i = 0; i < 20; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }
    if (andSettle) await tester.pumpAndSettle();
  }

  group('onboarding (Z12)', () {
    testWidgets('three pages, then remembered', (tester) async {
      var done = 0;
      await tester.pumpWidget(app(ZtOnboardingScreen(onDone: () => done++)));
      await tester.pumpAndSettle();

      expect(find.text('Only you can read your data'), findsOneWidget);
      expect(find.bySemanticsLabel('Page 1 of 3'), findsOneWidget);
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
      expect(find.text('Keep your recovery key safe'), findsOneWidget);
      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
      expect(find.text('Unlock with a touch'), findsOneWidget);
      expect(find.text('Skip'), findsNothing);
      await tester.tap(find.text('Get started'));
      await settle(tester);

      expect(done, 1);
      expect(prefs.values['onboarding_seen'], 'true');
    });

    testWidgets('skip marks it seen', (tester) async {
      var done = false;
      await tester
          .pumpWidget(app(ZtOnboardingScreen(onDone: () => done = true)));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Skip'));
      await settle(tester);
      expect(done, isTrue);
      expect(prefs.values['onboarding_seen'], 'true');
    });

    test('seen provider loads the stored answer', () async {
      prefs.values['onboarding_seen'] = 'true';
      final container = ProviderContainer(overrides: [
        ztPreferencesStoreProvider.overrideWithValue(prefs),
      ]);
      addTearDown(container.dispose);
      expect(container.read(ztOnboardingSeenProvider), isNull);
      await Future<void>.delayed(Duration.zero);
      expect(container.read(ztOnboardingSeenProvider), isTrue);

      final fresh = ProviderContainer(overrides: [
        ztPreferencesStoreProvider
            .overrideWithValue(InMemoryPreferencesStore()),
      ]);
      addTearDown(fresh.dispose);
      fresh.read(ztOnboardingSeenProvider);
      await Future<void>.delayed(Duration.zero);
      expect(fresh.read(ztOnboardingSeenProvider), isFalse);
    });

    Future<void> signIn(WidgetTester tester, InMemoryBiometricKeyStore bio,
        {required bool turnOn}) async {
      account = AccountService(backend, params: fast, biometrics: bio);
      await account.signUp(email: email, password: password);
      UnlockResult? result;
      await tester.pumpWidget(app(ZtSignInScreen(
          offerBiometrics: true, onUnlocked: (r) => result = r)));
      await tester.enterText(
          find.widgetWithText(TextFormField, 'Email'), email);
      await tester.enterText(
          find.widgetWithText(TextFormField, 'Password'), password);
      await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
      // The sign-in button spins behind the dialog.
      await settle(tester, andSettle: false);

      expect(find.text('Unlock with biometrics?'), findsOneWidget);
      expect(result, isNull, reason: 'waits for the answer');
      await tester.tap(find.text(turnOn ? 'Turn on' : 'Not now'));
      await settle(tester);
      expect(result, isNotNull);
    }

    testWidgets('sign-in offers biometrics and turns them on', (tester) async {
      final bio = InMemoryBiometricKeyStore();
      await signIn(tester, bio, turnOn: true);
      expect(await bio.isEnabled(email), isTrue);
    });

    testWidgets('"Not now" leaves biometrics off', (tester) async {
      final bio = InMemoryBiometricKeyStore();
      await signIn(tester, bio, turnOn: false);
      expect(await bio.isEnabled(email), isFalse);
    });

    testWidgets('no offer without hardware', (tester) async {
      account = AccountService(backend,
          params: fast,
          biometrics: InMemoryBiometricKeyStore(available: false));
      await account.signUp(email: email, password: password);
      var unlocked = false;
      await tester.pumpWidget(app(ZtSignInScreen(
          offerBiometrics: true, onUnlocked: (_) => unlocked = true)));
      await tester.enterText(
          find.widgetWithText(TextFormField, 'Email'), email);
      await tester.enterText(
          find.widgetWithText(TextFormField, 'Password'), password);
      await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
      await settle(tester);
      expect(find.text('Unlock with biometrics?'), findsNothing);
      expect(unlocked, isTrue);
    });
  });

  group('settings links (Z5)', () {
    testWidgets('help, privacy, terms and licences', (tester) async {
      await account.signUp(email: email, password: password);
      final opened = <Uri>[];
      final support = Uri.parse('mailto:support@example.com');
      final privacy = Uri.parse('https://example.com/privacy');
      final terms = Uri.parse('https://example.com/terms');
      await tester.pumpWidget(app(ZtSettingsPage(
        onSignedOut: () {},
        version: '1.2.3',
        supportUrl: support,
        privacyPolicyUrl: privacy,
        termsUrl: terms,
        onOpenUrl: opened.add,
      )));
      await settle(tester);
      await openSettingsGroup(tester, aboutGroup);

      for (final label in [
        'Help and feedback',
        'Privacy policy',
        'Terms of use'
      ]) {
        await tester.scrollUntilVisible(find.text(label), 100);
        await tester.tap(find.text(label));
        await tester.pump();
      }
      expect(opened, [support, privacy, terms]);

      await tester.scrollUntilVisible(find.text('Open-source licences'), 100);
      await tester.tap(find.text('Open-source licences'));
      await tester.pumpAndSettle();
      expect(find.byType(LicensePage), findsOneWidget);
    });

    testWidgets('links default to zerotrust.bz', (tester) async {
      await account.signUp(email: email, password: password);
      final opened = <Uri>[];
      await tester.pumpWidget(app(ZtSettingsPage(
        onSignedOut: () {},
        onOpenUrl: opened.add,
      )));
      await settle(tester);
      await openSettingsGroup(tester, aboutGroup);

      for (final label in [
        'Help and feedback',
        'Privacy policy',
        'Terms of use'
      ]) {
        await tester.scrollUntilVisible(find.text(label), 100);
        await tester.tap(find.text(label));
        await tester.pump();
      }
      expect(opened.map((u) => u.toString()), [
        'https://zerotrust.bz/support/',
        'https://zerotrust.bz/privacy/',
        'https://zerotrust.bz/terms/',
      ]);
    });

    testWidgets('without onOpenUrl, links open outside the app',
        (tester) async {
      await account.signUp(email: email, password: password);
      final opened = <Uri>[];
      await tester.pumpWidget(app(
        ZtSettingsPage(onSignedOut: () {}),
        extra: [
          ztOpenExternalUrlProvider.overrideWithValue((url) async {
            opened.add(url);
            return true;
          }),
        ],
      ));
      await settle(tester);
      await openSettingsGroup(tester, aboutGroup);
      for (final label in ['Help and feedback', 'Terms of use']) {
        await tester.scrollUntilVisible(find.text(label), 100);
        await tester.tap(find.text(label));
        await tester.pump();
      }
      expect(opened.map((u) => u.toString()), [
        'https://zerotrust.bz/support/',
        'https://zerotrust.bz/terms/',
      ]);
      await tester.scrollUntilVisible(find.text('Open-source licences'), 100);
      expect(find.text('Open-source licences'), findsOneWidget);
    });
  });

  testWidgets('settings: export my data writes a ZIP (Z4)', (tester) async {
    await account.signUp(email: email, password: password);
    final store = InMemoryItemStore();
    await store.put(LocalItem(
        itemId: 'w1', updatedAt: DateTime.utc(2026), json: {'km': 5}));
    ZtExport? written;
    File? exported;
    await tester.pumpWidget(app(
      ZtSettingsPage(
        onSignedOut: () {},
        onDataExported: (file, export) async => exported = file,
      ),
      extra: [
        ztLocalStoreProvider.overrideWith((ref) async => store),
        ztAttachmentsProvider.overrideWith((ref) async => ZtAttachments(
            appId: 'fitness',
            userId: 'u1',
            backend: InMemoryAttachmentBackend(),
            cache: InMemoryAttachmentCache())),
        ztExportFileWriterProvider.overrideWithValue((export) async {
          written = export;
          return File('/tmp/${export.fileName}');
        }),
      ],
    ));
    await settle(tester);
    await openSettingsGroup(tester, backupGroup);
    await tester.scrollUntilVisible(find.text('Export my data'), 100);
    await tester.tap(find.text('Export my data'));
    await tester.pumpAndSettle();
    expect(find.textContaining('isn\'t encrypted'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilledButton, 'Export'));
    await tester.pumpAndSettle();
    // It asks for the password whatever the auto-lock setting is.
    expect(
        find.text('Enter your password to export your data.'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, password);
    await tester.tap(find.widgetWithText(FilledButton, 'Export'));
    for (var i = 0; i < 100 && exported == null; i++) {
      await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump();
    }
    await tester.pumpAndSettle();

    expect(exported, isNotNull);
    expect(exported!.path, endsWith('.zip'));
    expect(written!.itemCount, 1);
    expect(written!.zip.length, greaterThan(100));
  });
}
