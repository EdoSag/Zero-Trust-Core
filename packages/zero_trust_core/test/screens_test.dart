import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show AuthException;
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

  Widget app(Widget home) => ProviderScope(
        overrides: [
          accountServiceProvider.overrideWithValue(account),
          ztPreferencesStoreProvider.overrideWithValue(prefs),
          ztAppConfigProvider.overrideWithValue(
            const ZtAppConfig(appId: 'notes', displayName: 'Zero-Trust Notes'),
          ),
        ],
        child: MaterialApp(theme: ZtTheme.light(), home: home),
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

  testWidgets(
      'create account returns a recovery key; the server never sees the password',
      (tester) async {
    UnlockResult? result;
    await tester.pumpWidget(app(ZtSignInScreen(onUnlocked: (r) => result = r)));

    await tester.tap(find.text('Create a Zero-Trust account'));
    await tester.pump();
    await tester.enterText(find.widgetWithText(TextFormField, 'Email'), email);
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Password'), password);
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Confirm password'), password);
    await tester.tap(find.widgetWithText(FilledButton, 'Create account'));
    await settle(tester);

    expect(result, isNotNull);
    expect(result!.newRecoveryKey, isNotNull);
    expect(backend.passwordsSeenByServer, isNot(contains(password)));
  });

  testWidgets('email confirmation: link sent, resend, then sign in',
      (tester) async {
    backend.requireConfirmation = true;
    UnlockResult? result;
    await tester.pumpWidget(app(ZtSignInScreen(onUnlocked: (r) => result = r)));

    await tester.tap(find.text('Create a Zero-Trust account'));
    await tester.pump();
    await tester.enterText(find.widgetWithText(TextFormField, 'Email'), email);
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Password'), password);
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Confirm password'), password);
    await tester.tap(find.widgetWithText(FilledButton, 'Create account'));
    await settle(tester);
    expect(result, isNull);
    expect(find.textContaining('We sent a confirmation link to $email'),
        findsOneWidget);
    // Back on sign-in, with the email and password still filled in.
    expect(find.widgetWithText(FilledButton, 'Sign in'), findsOneWidget);

    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await settle(tester);
    expect(find.textContaining('Confirm your email first'), findsOneWidget);
    await tester.tap(find.text('Resend confirmation email'));
    await settle(tester);
    expect(backend.confirmationsResent, [email]);

    backend.confirm(email);
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await settle(tester);
    expect(result!.newRecoveryKey, isNotNull);
  });

  testWidgets(
      'sign-up says the email could not be sent, not that the server is down',
      (tester) async {
    backend.requireConfirmation = true;
    // What Supabase Auth answers when its mail provider rejects the send.
    backend.failNextSignUp = const AuthException(
        'Error sending confirmation email',
        statusCode: '500',
        code: 'unexpected_failure');
    UnlockResult? result;
    await tester.pumpWidget(app(ZtSignInScreen(onUnlocked: (r) => result = r)));

    await tester.tap(find.text('Create a Zero-Trust account'));
    await tester.pump();
    await tester.enterText(find.widgetWithText(TextFormField, 'Email'), email);
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Password'), password);
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Confirm password'), password);
    await tester.tap(find.widgetWithText(FilledButton, 'Create account'));
    await settle(tester);

    expect(result, isNull);
    expect(find.textContaining("We couldn't send the email"), findsOneWidget);
    expect(find.textContaining("isn't responding"), findsNothing);
    // Still on the create form, shown under the fields and above the
    // button, so trying again is one tap.
    final message = tester.getRect(find.textContaining("couldn't send"));
    final button =
        tester.getRect(find.widgetWithText(FilledButton, 'Create account'));
    final confirm =
        tester.getRect(find.widgetWithText(TextFormField, 'Confirm password'));
    expect(message.top, greaterThanOrEqualTo(confirm.bottom));
    expect(message.bottom, lessThanOrEqualTo(button.top));
    expect(find.text('Resend confirmation email'), findsNothing);

    // The mail provider is fixed: the same tap now works.
    await tester.tap(find.widgetWithText(FilledButton, 'Create account'));
    await settle(tester);
    expect(find.textContaining('We sent a confirmation link to $email'),
        findsOneWidget);
  });

  testWidgets(
      'settings without an account: only rows that need none, and a way in',
      (tester) async {
    var signIns = 0;
    await tester.pumpWidget(app(ZtSettingsPage(
      onSignedOut: () {},
      accountOptional: true,
      onSignIn: () => signIns++,
      appSection: const [ListTile(title: Text('App row'))],
    )));
    await tester.pumpAndSettle();

    // No account to open, and nothing to lock.
    expect(find.text('Not signed in'), findsNothing);
    expect(find.text(accountCard), findsNothing);
    await openSettingsGroup(tester, securityGroup);
    for (final gone in ['Auto-lock', 'Lock now', 'New recovery key']) {
      expect(find.text(gone), findsNothing, reason: gone);
    }
    await closeSettingsGroup(tester);

    // The sign-in card on top, then the app's own rows, then the shared
    // groups.
    final signIn = find.text('Sign in or create an account');
    expect(signIn, findsOneWidget);
    expect(find.text('Back up and sync with your Zero-Trust account'),
        findsOneWidget);
    expect(tester.getTopLeft(signIn).dy,
        lessThan(tester.getTopLeft(find.text('App row')).dy));
    expect(tester.getTopLeft(find.text('App row')).dy,
        lessThan(tester.getTopLeft(find.text(appearanceGroup)).dy));
    await tester.tap(signIn);
    expect(signIns, 1);
  });

  testWidgets(
      'settings without an account: no Account section without onSignIn',
      (tester) async {
    await tester.pumpWidget(
        app(ZtSettingsPage(onSignedOut: () {}, accountOptional: true)));
    await tester.pumpAndSettle();
    expect(find.text(accountCard), findsNothing);
    expect(find.text('Sign in or create an account'), findsNothing);
    // Appearance stays.
    await openSettingsGroup(tester, appearanceGroup);
    expect(find.text('Language'), findsOneWidget);
  });

  testWidgets('settings with accountOptional: a signed-in account sees it all',
      (tester) async {
    await account.signUp(email: email, password: password);
    await tester.pumpWidget(app(ZtSettingsPage(
        onSignedOut: () {}, accountOptional: true, onSignIn: () {})));
    await tester.pumpAndSettle();
    expect(find.text(email), findsOneWidget);
    expect(find.text('Sign in or create an account'), findsNothing);
    await openSettingsGroup(tester, accountCard);
    expect(find.text('Change password'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Delete account'), 400);
    expect(find.text('Delete account'), findsOneWidget);
  });

  testWidgets('settings: auto-lock picker saves the choice', (tester) async {
    await account.signUp(email: email, password: password);
    await tester.pumpWidget(app(ZtSettingsPage(onSignedOut: () {})));
    await tester.pumpAndSettle();
    await openSettingsGroup(tester, securityGroup);
    await tester.tap(find.text('Auto-lock'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Immediately'));
    await tester.pumpAndSettle();
    expect(prefs.values['auto_lock'], '0');
    expect(find.text('Immediately when you leave the app'), findsOneWidget);
  });

  testWidgets('sign-in validates input and explains wrong credentials',
      (tester) async {
    await account.signUp(email: email, password: password);
    await account.signOut();
    UnlockResult? result;
    await tester.pumpWidget(app(ZtSignInScreen(onUnlocked: (r) => result = r)));

    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await tester.pump();
    expect(find.text('Enter a valid email address.'), findsOneWidget);
    expect(find.text('Enter your password.'), findsOneWidget);

    await tester.enterText(find.widgetWithText(TextFormField, 'Email'), email);
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Password'), 'wrong password!!');
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await settle(tester);
    expect(find.text('That email and password don\'t match.'), findsOneWidget);
    expect(result, isNull);

    await tester.enterText(
        find.widgetWithText(TextFormField, 'Password'), password);
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await settle(tester);
    expect(result, isNotNull);
    expect(result!.newRecoveryKey, isNull);
  });

  testWidgets('pre-core accounts with short passwords can still sign in',
      (tester) async {
    await tester.pumpWidget(app(ZtSignInScreen(onUnlocked: (_) {})));
    await tester.enterText(find.widgetWithText(TextFormField, 'Email'), email);
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Password'), 'short');
    await tester.tap(find.widgetWithText(FilledButton, 'Sign in'));
    await settle(tester);
    expect(find.text('Use at least 12 characters.'), findsNothing);
    // It reached the server, which rejected the unknown account.
    expect(find.text('That email and password don\'t match.'), findsOneWidget);

    await tester.tap(find.text('Create a Zero-Trust account'));
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Create account'));
    await tester.pump();
    expect(find.text('Use at least 12 characters.'), findsOneWidget);
  });

  testWidgets('recovery key screen blocks Continue until the user confirms',
      (tester) async {
    var done = false;
    await tester.pumpWidget(app(ZtRecoveryKeyScreen(
      recoveryKey: RecoveryKey.generate(),
      onDone: () => done = true,
    )));
    await settle(tester);

    final key =
        tester.widget<SelectableText>(find.byKey(const Key('zt-recovery-key')));
    expect(key.data, startsWith('ZT-'));

    await tester.tap(find.widgetWithText(FilledButton, 'Continue'));
    expect(done, isFalse);
    await tester.tap(find.text('I saved my recovery key somewhere safe'));
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Continue'));
    expect(done, isTrue);
  });

  testWidgets('unlock screen accepts the password and rejects a wrong one',
      (tester) async {
    await account.signUp(email: email, password: password);
    UnlockResult? result;
    await tester.pumpWidget(
        app(ZtUnlockScreen(email: email, onUnlocked: (r) => result = r)));
    expect(find.text('Zero-Trust Notes is locked'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'not my password');
    await tester.tap(find.widgetWithText(FilledButton, 'Unlock'));
    await settle(tester);
    expect(result, isNull);
    expect(find.textContaining('can\'t unlock'), findsOneWidget);

    await tester.enterText(find.byType(TextField), password);
    await tester.tap(find.widgetWithText(FilledButton, 'Unlock'));
    await settle(tester);
    expect(result, isNotNull);
  });

  testWidgets('unlock screen prompts for biometrics when they are on',
      (tester) async {
    final bio = InMemoryBiometricKeyStore();
    account = AccountService(backend, params: fast, biometrics: bio);
    final created = await account.signUp(email: email, password: password);
    await account.enableBiometrics(password);

    UnlockResult? result;
    await tester.pumpWidget(
        app(ZtUnlockScreen(email: email, onUnlocked: (r) => result = r)));
    await settle(tester);
    expect(result?.dek, created.dek);

    // Cancelled prompt: stays on the screen with the button to retry.
    result = null;
    bio.approve = false;
    await tester.pumpWidget(app(ZtUnlockScreen(
        key: const ValueKey(2), email: email, onUnlocked: (r) => result = r)));
    await settle(tester);
    expect(result, isNull);
    bio.approve = true;
    await tester.tap(find.text('Unlock with biometrics'));
    await settle(tester);
    expect(result?.dek, created.dek);
  });

  testWidgets('unlock screen explains a dropped biometric key', (tester) async {
    final bio = InMemoryBiometricKeyStore();
    account = AccountService(backend, params: fast, biometrics: bio);
    await account.signUp(email: email, password: password);
    await account.enableBiometrics(password);
    bio.invalidate(email);

    await tester
        .pumpWidget(app(ZtUnlockScreen(email: email, onUnlocked: (_) {})));
    await settle(tester);
    expect(find.textContaining('fingerprints or face changed'), findsOneWidget);
    expect(find.text('Unlock with biometrics'), findsNothing);
  });

  testWidgets('settings: biometric switch needs the password', (tester) async {
    final bio = InMemoryBiometricKeyStore();
    account = AccountService(backend, params: fast, biometrics: bio);
    await account.signUp(email: email, password: password);
    await tester.pumpWidget(app(ZtSettingsPage(onSignedOut: () {})));
    await settle(tester);
    await openSettingsGroup(tester, securityGroup);

    final tile = find.widgetWithText(SwitchListTile, 'Unlock with biometrics');
    await tester.scrollUntilVisible(tile, 100);
    await tester.tap(tile);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), password);
    await tester.tap(find.widgetWithText(FilledButton, 'Turn on'));
    await settle(tester);
    expect(await bio.isEnabled(email), isTrue);
    expect(tester.widget<SwitchListTile>(tile).value, isTrue);

    await tester.tap(tile);
    await settle(tester);
    expect(await bio.isEnabled(email), isFalse);
  });

  testWidgets('settings: no biometric switch without hardware', (tester) async {
    account = AccountService(backend,
        params: fast, biometrics: InMemoryBiometricKeyStore(available: false));
    await account.signUp(email: email, password: password);
    await tester.pumpWidget(app(ZtSettingsPage(onSignedOut: () {})));
    await settle(tester);
    await openSettingsGroup(tester, securityGroup);
    expect(find.text('Unlock with biometrics'), findsNothing);
  });

  testWidgets('forgot password sends the reset email', (tester) async {
    await tester.pumpWidget(app(const ZtForgotPasswordScreen()));
    await tester.enterText(find.byType(TextFormField), ' $email ');
    await tester
        .tap(find.widgetWithText(FilledButton, 'Email me a reset link'));
    await settle(tester);
    expect(backend.resetEmailsSent, [email]);
    expect(find.textContaining('Check $email'), findsOneWidget);
  });

  testWidgets('reset with the recovery key sets a new password',
      (tester) async {
    final created = await account.signUp(email: email, password: password);
    final recoveryText = await created.newRecoveryKey!.format();
    UnlockResult? result;
    await tester
        .pumpWidget(app(ZtResetPasswordScreen(onUnlocked: (r) => result = r)));

    await tester.enterText(
        find.widgetWithText(TextFormField, 'Recovery key'), recoveryText);
    await tester.enterText(find.widgetWithText(TextFormField, 'New password'),
        'a brand new password');
    await tester.enterText(
        find.widgetWithText(TextFormField, 'Confirm new password'),
        'a brand new password');
    await tester.tap(find.widgetWithText(FilledButton, 'Reset password'));
    await settle(tester);

    expect(result!.dek, created.dek);
    await tester.runAsync(() async {
      await account.signOut();
      await account.signIn(email: email, password: 'a brand new password');
    });
  });

  testWidgets('settings: theme switch, and delete needs the password',
      (tester) async {
    await account.signUp(email: email, password: password);
    var signedOut = 0;
    late WidgetRef ref;
    await tester.pumpWidget(app(Consumer(builder: (context, r, _) {
      ref = r;
      return ZtSettingsPage(
        onSignedOut: () => signedOut++,
        appSection: const [ListTile(title: Text('Default note color'))],
      );
    })));

    await tester.pumpAndSettle();

    // The home, top to bottom: search, the account, the app's own rows,
    // then the shared groups in their fixed order. No "Danger zone".
    final order = [
      'Search settings',
      email,
      'Default note color',
      securityGroup,
      appearanceGroup,
      aboutGroup,
    ];
    for (final (i, text) in order.indexed) {
      expect(find.text(text), findsOneWidget, reason: text);
      if (i > 0) {
        expect(tester.getTopLeft(find.text(text)).dy,
            greaterThan(tester.getTopLeft(find.text(order[i - 1])).dy),
            reason: text);
      }
    }
    expect(find.text('Danger zone'), findsNothing);
    expect(find.text('Delete account'), findsNothing);

    // Theme is one row with a picker, and the home shows the choice.
    await openSettingsGroup(tester, appearanceGroup);
    expect(find.text('System default'), findsOneWidget);
    await tester.tap(find.text('Theme'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dark'));
    await tester.pumpAndSettle();
    expect(ref.read(themeModeProvider), ThemeMode.dark);
    expect(find.text('Dark'), findsOneWidget);
    await closeSettingsGroup(tester);
    expect(find.text('English · Dark'), findsOneWidget);

    // Delete account is the last row of the Account page. With the wrong
    // password it does nothing.
    await openSettingsGroup(tester, accountCard);
    await tester.scrollUntilVisible(find.text('Delete account'), 100);
    await tester.ensureVisible(find.text('Delete account'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete account'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'not my password');
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await settle(tester);
    expect(backend.profiles, contains(email));
    expect(signedOut, 0);

    await tester.tap(find.text('Delete account'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), password);
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await settle(tester);
    expect(backend.profiles, isNot(contains(email)));
    expect(signedOut, 1);
  });

  testWidgets('settings: an app group opens its page and follows the state',
      (tester) async {
    await account.signUp(email: email, password: password);
    var wifiOnly = false;
    await tester.pumpWidget(app(StatefulBuilder(
      builder: (context, setState) => ZtSettingsPage(
        onSignedOut: () {},
        groups: [
          ZtSettingsGroup(
            id: 'downloads',
            icon: Icons.download_outlined,
            title: 'Downloads',
            summary: wifiOnly ? 'Wi-Fi only' : 'Any network',
            rows: [
              const ZtSettingsRow.header('Network'),
              ZtSettingsRow(
                title: 'Download on Wi-Fi only',
                keywords: const ['mobile', 'data'],
                child: SwitchListTile(
                  title: const Text('Download on Wi-Fi only'),
                  value: wifiOnly,
                  onChanged: (v) => setState(() => wifiOnly = v),
                ),
              ),
            ],
          ),
          const ZtSettingsGroup(
            id: 'small',
            icon: Icons.tune,
            title: 'General',
            inline: true,
            rows: [
              ZtSettingsRow(
                title: 'Open links here',
                child: ListTile(title: Text('Open links here')),
              ),
            ],
          ),
        ],
      ),
    )));
    await tester.pumpAndSettle();

    // Under the account and above the shared groups; an inline group's
    // rows sit on the home itself.
    expect(tester.getTopLeft(find.text('Downloads')).dy,
        greaterThan(tester.getTopLeft(find.text(email)).dy));
    expect(tester.getTopLeft(find.text('Downloads')).dy,
        lessThan(tester.getTopLeft(find.text(securityGroup)).dy));
    expect(find.text('Open links here'), findsOneWidget);
    expect(find.text('Any network'), findsOneWidget);
    expect(find.text('Download on Wi-Fi only'), findsNothing);

    await openSettingsGroup(tester, 'Downloads');
    expect(find.text('Network'), findsOneWidget);
    expect(tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
        isFalse);
    // The switch on the open page follows the app's state.
    await tester.tap(find.text('Download on Wi-Fi only'));
    await tester.pumpAndSettle();
    expect(tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value,
        isTrue);
    await closeSettingsGroup(tester);
    expect(find.text('Wi-Fi only'), findsOneWidget);
    expect(find.text('Download on Wi-Fi only'), findsNothing);
  });

  testWidgets('settings: search lists only what this device can show',
      (tester) async {
    // No fingerprint reader, no wallpaper colours: neither row is on a
    // page, so neither is a search result.
    account = AccountService(backend,
        params: fast, biometrics: InMemoryBiometricKeyStore(available: false));
    await account.signUp(email: email, password: password);
    await tester.pumpWidget(app(ZtSettingsPage(onSignedOut: () {})));
    await settle(tester);
    await tester.tap(find.text('Search settings'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'fingerprint');
    await tester.pumpAndSettle();
    expect(find.text('Unlock with biometrics'), findsNothing);
    await tester.enterText(find.byType(TextField), 'wallpaper');
    await tester.pumpAndSettle();
    expect(find.text('Use wallpaper colours'), findsNothing);
    expect(find.text('No setting matches. Try another word.'), findsOneWidget);
    // Still there: the theme, by the same search words.
    await tester.enterText(find.byType(TextField), 'dark');
    await tester.pumpAndSettle();
    expect(find.text('Theme'), findsOneWidget);
  });

  testWidgets('settings: search lists the fingerprint row where there is one',
      (tester) async {
    account = AccountService(backend,
        params: fast, biometrics: InMemoryBiometricKeyStore());
    await account.signUp(email: email, password: password);
    await tester.pumpWidget(app(ZtSettingsPage(onSignedOut: () {})));
    await settle(tester);
    await tester.tap(find.text('Search settings'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'fingerprint');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Unlock with biometrics'));
    await settle(tester);
    expect(find.widgetWithText(AppBar, securityGroup), findsOneWidget);
    expect(find.widgetWithText(SwitchListTile, 'Unlock with biometrics'),
        findsOneWidget);
  });

  testWidgets('settings: a result on the home itself is scrolled into view',
      (tester) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 420);
    addTearDown(tester.view.reset);
    await account.signUp(email: email, password: password);
    await tester.pumpWidget(app(ZtSettingsPage(
      onSignedOut: () {},
      groups: [
        ZtSettingsGroup(
          id: 'small',
          icon: Icons.tune,
          title: 'General',
          inline: true,
          rows: [
            // Far below the screen, past what a lazy list would build.
            for (final name in [
              for (var i = 1; i <= 14; i++) 'Row $i',
              'Last row'
            ])
              ZtSettingsRow(
                title: name,
                child: ListTile(title: Text(name), subtitle: const Text('-')),
              ),
          ],
        ),
      ],
    )));
    await tester.pumpAndSettle();
    // Below the bottom edge of this small screen.
    expect(find.text('Last row').hitTestable(), findsNothing);
    expect(tester.getTopLeft(find.text('Last row')).dy, greaterThan(1000));

    await tester.tap(find.text('Search settings'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'last');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Last row'));
    await tester.pumpAndSettle();

    // Back on the settings home, with the row inside the screen.
    expect(find.widgetWithText(AppBar, 'Settings'), findsOneWidget);
    final row = tester.getRect(find.widgetWithText(ListTile, 'Last row'));
    expect(row.top, greaterThanOrEqualTo(56));
    expect(row.bottom, lessThanOrEqualTo(420));
    expect(row.left, 0);
    expect(row.right, 320);
  });

  testWidgets('settings: search finds shared and app rows and opens them',
      (tester) async {
    await account.signUp(email: email, password: password);
    var elsewhere = 0;
    await tester.pumpWidget(app(ZtSettingsPage(
      onSignedOut: () {},
      groups: [
        ZtSettingsGroup(
          id: 'downloads',
          icon: Icons.download_outlined,
          title: 'Downloads',
          rows: [
            const ZtSettingsRow(
              title: 'Ask before downloading',
              child: ListTile(title: Text('Ask before downloading')),
            ),
            const ZtSettingsRow(
              title: 'Download on Wi-Fi only',
              keywords: ['mobile', 'data'],
              child: ListTile(title: Text('Download on Wi-Fi only')),
            ),
            ZtSettingsRow.elsewhere(
              title: 'Downloaded files',
              keywords: const ['list'],
              onOpen: () => elsewhere++,
            ),
          ],
        ),
      ],
    )));
    await tester.pumpAndSettle();

    // Something kept in the app's own menu: on no page, found by search,
    // and the result goes there.
    await openSettingsGroup(tester, 'Downloads');
    expect(find.text('Ask before downloading'), findsOneWidget);
    expect(find.text('Downloaded files'), findsNothing);
    await closeSettingsGroup(tester);
    // Opening Downloads scrolled the home down; back up to the search box.
    await tester.scrollUntilVisible(find.text('Search settings'), -200,
        scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Search settings'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'downloaded');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Downloaded files'));
    await tester.pumpAndSettle();
    expect(elsewhere, 1);
    expect(find.widgetWithText(AppBar, 'Settings'), findsOneWidget);

    await tester.tap(find.text('Search settings'));
    await tester.pumpAndSettle();
    // Nothing listed before a word is typed.
    expect(find.byType(ListTile), findsNothing);

    // By a search word that is not in the name.
    await tester.enterText(find.byType(TextField), 'pin');
    await tester.pumpAndSettle();
    expect(find.text('Auto-lock'), findsOneWidget);
    expect(find.text(securityGroup), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'zzzz');
    await tester.pumpAndSettle();
    expect(find.text('No setting matches. Try another word.'), findsOneWidget);

    // An app's row, by a search word; the result names its group.
    await tester.enterText(find.byType(TextField), 'Mobile DATA');
    await tester.pumpAndSettle();
    expect(find.text('Download on Wi-Fi only'), findsOneWidget);
    expect(find.text('Ask before downloading'), findsNothing);
    await tester.tap(find.text('Download on Wi-Fi only'));
    await tester.pumpAndSettle();

    // The group's page is open with the row on it.
    expect(find.byType(TextField), findsNothing);
    expect(find.widgetWithText(AppBar, 'Downloads'), findsOneWidget);
    expect(find.text('Download on Wi-Fi only'), findsOneWidget);
    expect(find.text('Ask before downloading'), findsOneWidget);

    // Back goes to the settings home.
    await closeSettingsGroup(tester);
    expect(find.widgetWithText(AppBar, 'Settings'), findsOneWidget);
    expect(find.text('Search settings'), findsOneWidget);
  });

  test('settings search: every word must match, names first', () {
    const groups = [
      ZtSettingsGroup(
        id: 'a',
        icon: Icons.tune,
        title: 'Pages',
        rows: [
          ZtSettingsRow.header('Dark things'),
          ZtSettingsRow(
              title: 'Text size', keywords: ['dark'], child: SizedBox.shrink()),
          ZtSettingsRow(title: 'Dark pages', child: SizedBox.shrink()),
          ZtSettingsRow.plain(Text('Dark note')),
        ],
      ),
    ];
    List<String> find(String q) => [
          for (final (g, i) in ztSearchSettings(groups, q)) g.rows[i].title!,
        ];
    expect(find('dark'), ['Dark pages', 'Text size']);
    expect(find('dark size'), ['Text size']);
    expect(find('pages'), ['Dark pages', 'Text size'],
        reason: "the group's name counts");
    expect(find('dark zebra'), isEmpty);
    expect(find('  '), isEmpty);
  });

  test('ZtSettingsRow.tile reads the search words from the tile', () {
    final row = ZtSettingsRow.tile(
      SwitchListTile(
        title: const Text('Block trackers'),
        subtitle: const Text('Stops known trackers'),
        value: true,
        onChanged: (_) {},
      ),
      keywords: const ['ads'],
    );
    expect(row.title, 'Block trackers');
    expect(row.subtitle, 'Stops known trackers');
    expect(row.keywords, ['ads']);
    expect(row.searchable, isTrue);
    expect(
        ZtSettingsRow.tile(const ListTile(title: Text('Text size'))).subtitle,
        isNull);
    expect(() => ZtSettingsRow.tile(const Text('not a tile')),
        throwsArgumentError);
    expect(() => ZtSettingsRow.tile(const ListTile(title: Icon(Icons.abc))),
        throwsArgumentError);
  });
}
