import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:zero_trust_core/zero_trust_core.dart';

import 'support/fake_backend.dart';
import 'support/fake_handoff.dart';

/// Counts auto-lock activity instead of acting on it.
class _CountingVault extends VaultController {
  static int touches = 0;

  @override
  void touch() => touches++;
}

/// An app's own strings, standing in for an app's generated delegate.
class _AppStrings {
  const _AppStrings(this.greeting);

  final String greeting;
}

class _AppStringsDelegate extends LocalizationsDelegate<_AppStrings> {
  const _AppStringsDelegate();

  @override
  bool isSupported(Locale locale) => true;

  @override
  Future<_AppStrings> load(Locale locale) async =>
      _AppStrings(locale.languageCode == 'he' ? 'שלום' : 'Hello');

  @override
  bool shouldReload(_AppStringsDelegate old) => false;
}

void main() {
  late InMemoryPreferencesStore prefs;

  setUp(() {
    prefs = InMemoryPreferencesStore();
    _CountingVault.touches = 0;
    ZtLanguageController.resetPreload();
  });

  List<Override> overrides() => [
        accountServiceProvider
            .overrideWithValue(AccountService(FakeBackend(), params: fast)),
        ztPreferencesStoreProvider.overrideWithValue(prefs),
        ztAppConfigProvider.overrideWithValue(
          const ZtAppConfig(appId: 'notes', displayName: 'Zero-Trust Notes'),
        ),
        ztSignInHandoffProvider.overrideWithValue(
          ZtSignInHandoff(FakePhone().install(ZtSuite.notes.androidPackage)),
        ),
        vaultControllerProvider.overrideWith(_CountingVault.new),
      ];

  Widget greeting() => Builder(
        builder: (context) => Text(
          Localizations.of<_AppStrings>(context, _AppStrings)!.greeting,
        ),
      );

  testWidgets('gives the app its title, strings and the suite accent',
      (tester) async {
    await tester.pumpWidget(ProviderScope(
      overrides: overrides(),
      child: ZtAppFrame(
        title: 'ZT Files',
        localizationsDelegates: const [_AppStringsDelegate()],
        home: Scaffold(body: greeting()),
      ),
    ));
    await tester.pumpAndSettle();

    final app = tester.widget<MaterialApp>(find.byType(MaterialApp));
    expect(app.title, 'ZT Files');
    expect(app.supportedLocales, ZtLanguages.supported);
    // The app's strings first, then the suite's.
    expect(app.localizationsDelegates!.first, isA<_AppStringsDelegate>());
    expect(app.localizationsDelegates, containsAll(ZtLanguages.delegates));
    expect(app.theme!.colorScheme.secondary,
        ColorScheme.fromSeed(seedColor: ZtSuite.notes.accent).primary);
    expect(find.text('Hello'), findsOneWidget);
    expect(find.byType(ZtSignInHandoffScope), findsOneWidget);
  });

  testWidgets('opens in the language picked in Settings', (tester) async {
    await prefs.write('language', 'he');
    await ZtLanguageController.preload(prefs);
    await tester.pumpWidget(ProviderScope(
      overrides: overrides(),
      child: ZtAppFrame(
        title: 'ZT Files',
        localizationsDelegates: const [_AppStringsDelegate()],
        home: Scaffold(body: greeting()),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.text('שלום'), findsOneWidget);
    expect(ZtL10n.current.localeName, 'he');
  });

  testWidgets('any touch counts for auto-lock, on any route', (tester) async {
    final navigator = GlobalKey<NavigatorState>();
    await tester.pumpWidget(ProviderScope(
      overrides: overrides(),
      child: ZtAppFrame(
        title: 'ZT Files',
        navigatorKey: navigator,
        home: const Scaffold(body: SizedBox.expand()),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(100, 100));
    expect(_CountingVault.touches, 1);

    navigator.currentState!.push(MaterialPageRoute<void>(
        builder: (_) => const Scaffold(body: Text('Second'))));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Second'));
    expect(_CountingVault.touches, 2);
  });

  testWidgets('an app with no account leaves the hand-off and auto-lock out',
      (tester) async {
    await tester.pumpWidget(ProviderScope(
      overrides: overrides(),
      child: const ZtAppFrame(
        title: 'ZT Weather',
        signInHandoff: false,
        autoLock: false,
        home: Scaffold(body: SizedBox.expand()),
      ),
    ));
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(100, 100));
    expect(_CountingVault.touches, 0);
    expect(find.byType(ZtSignInHandoffScope), findsNothing);
  });

  testWidgets("wraps every route in the app's builder, inside auto-lock",
      (tester) async {
    await tester.pumpWidget(ProviderScope(
      overrides: overrides(),
      child: ZtAppFrame(
        title: 'ZT Notes',
        builder: (context, child) =>
            KeyedSubtree(key: const ValueKey('app-builder'), child: child!),
        home: const Scaffold(body: SizedBox.expand()),
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('app-builder')), findsOneWidget);
    expect(
      find.ancestor(
        of: find.byKey(const ValueKey('app-builder')),
        matching: find.byWidgetPredicate(
            (w) => w is Listener && w.behavior == HitTestBehavior.translucent),
      ),
      findsOneWidget,
    );
    await tester.tapAt(const Offset(100, 100));
    expect(_CountingVault.touches, 1);
  });
}
