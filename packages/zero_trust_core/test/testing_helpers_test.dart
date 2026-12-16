import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zero_trust_core/testing.dart';
import 'package:zero_trust_core/zero_trust_core.dart';

final _titles = ZtCollection<String>(
  kind: 'title',
  fromJson: (id, json, _) => json['t'] as String,
  toJson: (t) => {'t': t},
  idOf: (t) => t,
);

void main() {
  group('ZtItemIds', () {
    test('is HMAC-SHA256 cut to 16 bytes, in hex (RFC 4231, case 2)', () async {
      final id = await ZtItemIds.keyed(
          'Jefe'.codeUnits, 'what do ya want for nothing?');
      expect(id, '5bdcc146bf60754e6a042426089575c7');
    });

    test('the same name gives the same id; the key and its label matter',
        () async {
      final appKey = List.generate(32, (i) => i);
      final a = await ZtItemIds.deriveKey(appKey, 'zt/test/item-id/v1');
      final b = await ZtItemIds.deriveKey(appKey, 'zt/test/item-id/v2');
      expect(a, isNot(appKey));
      expect(await ZtItemIds.keyed(a, 'day:2026-11-09'),
          await ZtItemIds.keyed(a, 'day:2026-11-09'));
      expect(await ZtItemIds.keyed(a, 'day:2026-11-09'),
          isNot(await ZtItemIds.keyed(b, 'day:2026-11-09')));
      expect(await ZtItemIds.keyed(a, 'day:2026-11-09'),
          isNot(await ZtItemIds.keyed(a, 'day:2026-11-10')));
      expect(await ZtItemIds.keyed(a, 'x'), hasLength(32));
    });
  });

  group('watching a collection', () {
    test('watchAny follows a store that reports changes', () async {
      final store = await ZtLocalStore.open(
          appKey: Uint8List.fromList(List.generate(32, (i) => i)));
      addTearDown(store.close);
      final seen = <List<String>>[];
      final sub = _titles.watchAny(store).listen(seen.add);
      addTearDown(sub.cancel);
      await pumpEventQueue();
      await store.put(LocalItem(
          itemId: 'a',
          updatedAt: DateTime.utc(2026),
          json: _titles.encode('a')));
      await pumpEventQueue();
      expect(seen.first, isEmpty);
      expect(seen.last, ['a']);
    });

    test('watchAny reads once from a store that doesn\'t', () async {
      final store = InMemoryItemStore();
      await store.put(LocalItem(
          itemId: 'a',
          updatedAt: DateTime.utc(2026),
          json: _titles.encode('a')));
      expect(await _titles.watchAny(store).toList(), [
        ['a'],
      ]);
    });

    test('ztWatchCollection reads the vault\'s store', () async {
      final store = InMemoryItemStore();
      await store.put(LocalItem(
          itemId: 'b',
          updatedAt: DateTime.utc(2026),
          json: _titles.encode('b')));
      final provider = StreamProvider<List<String>>(
          (ref) => ztWatchCollection(ref, _titles));
      final c = ProviderContainer(overrides: [
        ztLocalStoreProvider.overrideWith((ref) async => store),
      ]);
      addTearDown(c.dispose);
      c.listen(provider, (_, __) {});
      expect(await c.read(provider.future), ['b']);
    });
  });

  group('dialogs', () {
    Future<BuildContext> pumpHost(WidgetTester tester) async {
      late BuildContext context;
      await tester.pumpWidget(MaterialApp(
        localizationsDelegates: const [
          ZtL10n.delegate,
          DefaultMaterialLocalizations.delegate,
          DefaultWidgetsLocalizations.delegate,
        ],
        home: Scaffold(body: Builder(builder: (c) {
          context = c;
          return const SizedBox();
        })),
      ));
      // The core's strings load asynchronously; the page builds after.
      await tester.pumpAndSettle();
      return context;
    }

    testWidgets('ztConfirm is true only for the action', (tester) async {
      final context = await pumpHost(tester);
      var answer = ztConfirm(context,
          title: 'Delete list?', body: 'It goes for good.', action: 'Delete');
      await tester.pumpAndSettle();
      expect(find.text('Delete list?'), findsOneWidget);
      await tester.tap(find.text('Delete'));
      await tester.pumpAndSettle();
      expect(await answer, isTrue);

      answer = ztConfirm(context,
          title: 'Delete list?', body: 'It goes for good.', action: 'Delete');
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(await answer, isFalse);
    });

    testWidgets('ztShowSnack replaces the snack bar showing', (tester) async {
      final context = await pumpHost(tester);
      ztShowSnack(context, 'Saved');
      await tester.pump();
      ztShowSnack(context, 'Deleted');
      await tester.pumpAndSettle();
      expect(find.text('Deleted'), findsOneWidget);
      expect(find.text('Saved'), findsNothing);
    });
  });

  group('testing library', () {
    test('the account fake with events reports sign-in and sign-out', () async {
      final changes = <String?>[];
      final backend = FakeAccountBackendWithEvents(onUserChanged: changes.add);
      addTearDown(backend.close);
      final events = <AccountSessionEvent>[];
      final sub = backend.sessionEvents.listen(events.add);
      addTearDown(sub.cancel);

      await backend.signUp('ada@example.com', 'secret');
      await backend.signOut();
      await backend.signIn('ada@example.com', 'secret');
      await pumpEventQueue();

      expect(changes, ['ada@example.com', null, 'ada@example.com']);
      expect(events, [
        AccountSessionEvent.signedIn,
        AccountSessionEvent.signedOut,
        AccountSessionEvent.signedIn,
      ]);
      expect(AccountService(backend, params: fastKdf).sessionEvents, isNotNull);
    });

    test('the sync fake keeps what an engine writes today', () async {
      final backend = FakeSyncBackend();
      final appKey = List<int>.generate(32, (i) => i);
      final store = InMemoryItemStore();
      final engine = await ItemSyncEngine.fromVault(
        appId: 'notes',
        appKey: Uint8List.fromList(appKey),
        deviceId: 'phone',
        store: store,
        backend: backend,
      );
      addTearDown(engine.close);
      await engine.save('a', {'title': 'Hi'});
      await engine.sync();
      expect(backend.rows.keys, ['notes/a']);
    });
  });
}
