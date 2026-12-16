import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zero_trust_core/zero_trust_core.dart';

void main() {
  // Each test sets what the next open does.
  late Future<String> Function() open;
  late int opens;

  setUp(() {
    opens = 0;
  });

  // No automatic retries: the tests count each open.
  final store = FutureProvider<String>(
    (ref) {
      opens++;
      return open();
    },
    retry: (_, __) => null,
  );

  /// The strings load before the first screen shows.
  Future<void> loaded(WidgetTester tester) async {
    for (var i = 0; i < 3; i++) {
      await tester.pump();
    }
  }

  Widget app({
    String Function(BuildContext, Object)? errorText,
    WidgetBuilder? loading,
    Locale locale = const Locale('en'),
  }) =>
      ProviderScope(
        child: MaterialApp(
          locale: locale,
          localizationsDelegates: const [
            ZtL10n.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: const [Locale('en'), Locale('he')],
          home: ZtOpeningHome(
            opening: store,
            errorText: errorText,
            loading: loading,
            home: (_) => Consumer(
              builder: (context, ref, _) =>
                  Text('HOME ${ref.watch(store).requireValue}'),
            ),
          ),
        ),
      );

  testWidgets('shows a spinner, then the app', (tester) async {
    final opened = Completer<String>();
    open = () => opened.future;
    await tester.pumpWidget(app());
    await loaded(tester);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    opened.complete('notes');
    await tester.pumpAndSettle();
    expect(find.text('HOME notes'), findsOneWidget);
  });

  testWidgets("shows the app's own loading screen", (tester) async {
    final opened = Completer<String>();
    open = () => opened.future;
    await tester.pumpWidget(app(loading: (_) => const Text('OPENING')));
    await loaded(tester);
    expect(find.text('OPENING'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    opened.complete('notes');
    await tester.pumpAndSettle();
    expect(find.text('HOME notes'), findsOneWidget);
  });

  testWidgets('a failure shows why, and Try again opens it again',
      (tester) async {
    open = () async => throw StateError('The disk is full');
    await tester.pumpWidget(app());
    await tester.pumpAndSettle();
    expect(find.text('The disk is full'), findsOneWidget);
    expect(opens, 1);

    open = () async => 'notes';
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(opens, 2);
    expect(find.text('HOME notes'), findsOneWidget);
  });

  testWidgets("uses the app's own words for a failure, in its language",
      (tester) async {
    open = () async => throw StateError('The disk is full');
    await tester.pumpWidget(app(
      locale: const Locale('he'),
      errorText: (_, error) => "Can't open Notes: ${ztErrorMessage(error)}",
    ));
    await tester.pumpAndSettle();
    expect(find.text("Can't open Notes: The disk is full"), findsOneWidget);
    expect(find.text('לנסות שוב'), findsOneWidget);
  });

  testWidgets('a vault that locked while opening is not a failure',
      (tester) async {
    open = () async => throw const VaultIsLocked();
    await tester.pumpWidget(app());
    // The spinner keeps turning, so no pumpAndSettle.
    await loaded(tester);
    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.byType(FilledButton), findsNothing);
  });
}
