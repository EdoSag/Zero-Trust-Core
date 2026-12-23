import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:zero_trust_core/zero_trust_core.dart';
import 'package:zt_sharing_ui/zt_sharing_ui.dart';

// The core package's own test fakes.
import '../../zero_trust_core/test/support/fake_backend.dart';
import '../../zero_trust_core/test/support/fake_sync_backend.dart';

const alice = '00000000-0000-4000-8000-00000000000a';
const bob = '00000000-0000-4000-8000-00000000000b';

final now = DateTime.utc(2026, 1, 10, 12);

LocalItem item(String id, Map<String, Object?>? json, {bool deleted = false}) =>
    LocalItem(itemId: id, updatedAt: now, json: json, deleted: deleted);

Uint8List _dek(int seed) =>
    Uint8List.fromList(List<int>.generate(32, (i) => (seed * 7 + i) & 0xff));

class _Account extends AccountService {
  _Account(this.id) : super(FakeBackend());
  final String id;
  @override
  String? get currentUserId => id;
}

/// One phone's family circles, as every app sees them (S-10). Kept outside
/// the provider container, so they outlive a lock and an unlock.
class _Circles {
  _Circles(this.server, this.userId, this.seed);
  final InMemorySpaceServer server;
  final String userId;
  final int seed;
  final Map<String, InMemoryItemStore> stores = {};
  final _private = InMemorySpacePrivateStore();
  late final SharedSpaces spaces;

  Future<_Circles> start() async {
    spaces = SharedSpaces(
      app: ZtFamilySpace.app,
      myUserId: userId,
      identity: await ZtIdentity.fromDek(_dek(seed)),
      backend: server.backendFor(userId),
      privateStore: _private,
      openStore: (id) async => stores.putIfAbsent(id, InMemoryItemStore.new),
      deleteStore: (id) async => stores.remove(id),
      deviceId: 'phone-$userId',
      policy: ZtFamilySpace.policy,
    );
    return this;
  }
}

/// Alice's circle "Cohens" with Bob in it.
Future<(_Circles, _Circles, String)> _family() async {
  final server = InMemorySpaceServer();
  final a = await _Circles(server, alice, 1).start();
  final b = await _Circles(server, bob, 2).start();
  final circle = await a.spaces.create(myName: 'Alice');
  await circle
      .save(ztFamilyCircleItemId, {'kind': 'family.circle', 'name': 'Cohens'});
  await a.spaces.sync(circle);
  final link = await a.spaces.invite(circle.id);
  await b.spaces.answer(SpaceInviteLink.parse('$link'), myName: 'Bob');
  await a.spaces.confirm((await a.spaces.pendingJoins(circle.id)).single);
  return (a, b, circle.id);
}

/// A phone running a Tasks-like app over [circles], locked until [_unlock].
ProviderContainer _phone(_Circles circles) {
  final c = ProviderContainer(overrides: [
    ztAppConfigProvider.overrideWithValue(
        const ZtAppConfig(appId: 'tasks', displayName: 'Zero-Trust Tasks')),
    accountServiceProvider.overrideWithValue(_Account(circles.userId)),
    ztSyncBackendProvider.overrideWithValue(
        FakeSyncBackend()..serverNow = () => DateTime.now().toUtc()),
    ztDeviceIdStoreProvider.overrideWithValue(InMemoryDeviceIdStore()),
    ztLocalStoreProvider.overrideWith((ref) async {
      final appKey = ref.watch(vaultControllerProvider
          .select((v) => v is VaultUnlocked ? v.appKey : null));
      if (appKey == null) throw const VaultIsLocked();
      final store = await ZtLocalStore.open(appKey: appKey);
      ref.onDispose(store.close);
      return store;
    }),
    // The circles, open only while unlocked (as the core's own provider).
    ztFamilySharedSpacesProvider.overrideWith((ref) async {
      if (ref.watch(vaultControllerProvider) is! VaultUnlocked) {
        throw const VaultIsLocked();
      }
      return circles.spaces;
    }),
  ]);
  addTearDown(c.dispose);
  c.listen(ztSyncControllerProvider, (_, __) {});
  c.listen(ztFamilySpacesProvider, (_, __) {});
  return c;
}

Future<void> _unlock(ProviderContainer c, int seed) async {
  await c
      .read(vaultControllerProvider.notifier)
      .unlock(Uint8List.fromList(List.filled(32, seed)));
  for (var i = 0; i < 400; i++) {
    final s = c.read(ztFamilySpacesProvider);
    if (s.ready && !s.loading && s.entries.every((e) => e.space != null)) {
      return;
    }
    await Future<void>.delayed(const Duration(milliseconds: 5));
  }
  fail('circles never opened: ${c.read(ztFamilySpacesProvider).entries}');
}

/// Bob's groceries list, under his user id (as ZT Tasks writes it).
Map<String, Map<String, Object?>> _groceries(ZtFamilyCircle circle,
    {String title = 'Milk'}) {
  final user = circle.myUserId;
  final list = ZtFamilySpace.itemId('tasks', 'list', '$user/groceries');
  return {
    list: ZtFamilySummary(title: 'Groceries', kind: 'tasks.list')
        .addTo({'kind': 'tasks.list', 'name': 'Groceries'}),
    ZtFamilySpace.itemId('tasks', 'item', '$user/milk'):
        ZtFamilySummary(title: title, kind: 'tasks.item', list: list)
            .addTo({'kind': 'tasks.item', 'title': title}),
  };
}

void main() {
  group('what goes to a circle', () {
    const me = 'user-a';

    // From ZT Tasks' and ZT Wallet's family tests.
    test(
        'only changes are written; my items that are no longer wanted go, '
        'other people\'s (even their "default" list), other apps\' and '
        'ZT Family\'s own stay', () {
      final want = {
        'tasks/list/$me/groceries': {'kind': 'tasks.list', 'name': 'G'},
        'tasks/item/$me/milk': {'kind': 'tasks.item', 'title': 'Milk'},
        'tasks/item/$me/eggs': {'kind': 'tasks.item', 'title': 'Eggs'},
      };
      final r = ztFamilyDiff(
        existing: [
          item('tasks/list/$me/groceries', want['tasks/list/$me/groceries']),
          item('tasks/item/$me/milk', {'kind': 'tasks.item', 'title': 'Old'}),
          // Moved out of the list, and a list I deleted.
          item('tasks/item/$me/soap', {'kind': 'tasks.item'}),
          item('tasks/list/$me/deleted', {'kind': 'tasks.list'}),
          // Already gone: nothing to delete.
          item('tasks/item/$me/tomb', null, deleted: true),
          // Someone else's default list and task.
          item('tasks/list/user-b/default', {'kind': 'tasks.list'}),
          item('tasks/item/user-b/mop', {'kind': 'tasks.item'}),
          item('wallet/item/$me/card', {'kind': 'wallet.item'}),
          item('meds/dose/x.1', {'kind': 'meds.dose'}),
          item('family.circle', {'kind': 'family.circle'}),
        ],
        want: want,
        app: 'tasks',
        mayDelete: (i) => ztFamilyWrittenBy(i.itemId, me),
      );
      expect(
          r.save.keys.toSet(), {'tasks/item/$me/milk', 'tasks/item/$me/eggs'});
      expect(r.delete, {'tasks/item/$me/soap', 'tasks/list/$me/deleted'});

      // Switched off: the list and all its tasks go.
      final off = ztFamilyDiff(
        existing: [for (final e in want.entries) item(e.key, e.value)],
        want: const {},
        app: 'tasks',
        mayDelete: (i) => ztFamilyWrittenBy(i.itemId, me),
      );
      expect(off.delete, want.keys.toSet());
      // Someone else with nothing shown removes nothing of mine.
      final theirs = ztFamilyDiff(
        existing: [for (final e in want.entries) item(e.key, e.value)],
        want: const {},
        app: 'tasks',
        mayDelete: (i) => ztFamilyWrittenBy(i.itemId, 'user-b'),
      );
      expect(theirs.delete, isEmpty);
    });

    test('an app can only want its own items', () {
      expect(
          () => ztFamilyDiff(
                existing: const [],
                want: {
                  'family.circle': {'kind': 'family.circle', 'name': 'x'},
                },
                app: 'tasks',
                mayDelete: (_) => true,
              ),
          throwsArgumentError);
      expect(
          () => ztFamilyDiff(
                existing: const [],
                want: {
                  'meds/dose/a.1': {'kind': 'meds.dose'},
                },
                app: 'tasks',
                mayDelete: (_) => true,
              ),
          throwsArgumentError);
    });

    // From ZT Meds' family test: ids carry the person, not the writer, so
    // Meds says what is its to remove (its people's doses, and anyone's
    // doses long past).
    test('an app\'s own rule for what it may remove', () {
      const mine = {'space-1'};
      String? personOf(String id) {
        if (!id.startsWith('meds/dose/')) return null;
        final rest = id.substring('meds/dose/'.length);
        final dot = rest.indexOf('.');
        return dot <= 0 ? null : rest.substring(0, dot);
      }

      bool stale(LocalItem i) {
        final at = ZtFamilySummary.of(i.json)?.at;
        return at != null && now.difference(at) > const Duration(hours: 48);
      }

      Map<String, Object?> dose(DateTime at) =>
          ZtFamilySummary(title: 'x', kind: 'meds.dose', at: at)
              .addTo({'kind': 'meds.dose'});
      final today = {
        'meds/dose/space-1.t1.2026-01-10.0800': dose(now),
      };
      final r = ztFamilyDiff(
        existing: [
          for (final e in today.entries) item(e.key, e.value),
          item('meds/dose/space-1.t1.2026-01-09.0800',
              dose(DateTime.utc(2026, 1, 9, 8))),
          item('meds/dose/other.t.2026-01-09.2000',
              dose(DateTime.utc(2026, 1, 9, 20))),
          item('meds/dose/gone.t.2026-01-07.0800',
              dose(DateTime.utc(2026, 1, 7, 8))),
        ],
        want: today,
        app: 'meds',
        mayDelete: (i) {
          final person = personOf(i.itemId);
          return person != null && (mine.contains(person) || stale(i));
        },
      );
      expect(r.save, isEmpty);
      expect(r.delete, {
        'meds/dose/space-1.t1.2026-01-09.0800',
        'meds/dose/gone.t.2026-01-07.0800',
      });
    });

    test('written by: the user right after the kind', () {
      expect(ztFamilyWrittenBy('tasks/list/u1/default', 'u1'), isTrue);
      expect(ztFamilyWrittenBy('wallet/item/u1/card', 'u1'), isTrue);
      expect(ztFamilyWrittenBy('tasks/list/u2/default', 'u1'), isFalse);
      expect(ztFamilyWrittenBy('tasks/list/u1', 'u1'), isFalse);
      expect(ztFamilyWrittenBy('tasks/list/u1/', 'u1'), isFalse);
      expect(ztFamilyWrittenBy('calendar/event/u1', 'u1'), isFalse);
      expect(ztFamilyWrittenBy('tasks/list//x', ''), isFalse);
    });

    test('the circle\'s name: only ZT Family\'s item, by its kind', () {
      expect(ztFamilyCircleName(const []), '');
      expect(
          ztFamilyCircleName([
            item(
                'family.circle', {'kind': 'family.circle', 'name': ' Cohens '}),
          ]),
          'Cohens');
      expect(
          ztFamilyCircleName([
            item('family.circle', {'kind': 'tasks.item', 'name': 'Hijack'}),
          ]),
          '');
      expect(
          ztFamilyCircleName([
            item('family.circle', null, deleted: true),
          ]),
          '');
    });
  });

  group('on a phone', () {
    // From ZT Tasks' family test: a member who isn't the circle's owner
    // writes, the owner reads it back.
    test(
        'a member publishes into the circle and it reads back on the '
        'owner\'s phone, with who is in it', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final (a, b, spaceId) = await _family();
      final bobs = _phone(b);
      await _unlock(bobs, 2);
      final circles = await bobs.read(ztFamilyCirclesProvider.future);
      expect(circles.single.spaceId, spaceId);
      expect(circles.single.isAdmin, isFalse);
      expect(circles.single.myUserId, bob);

      final wrote = await bobs
          .read(ztFamilyPublisherProvider)
          .publish(const ZtFamilyPublication(app: 'tasks', want: _groceries));
      expect(wrote, isTrue);
      await b.spaces.sync(await b.spaces.open(spaceId));

      final mine = await a.spaces.open(spaceId);
      await a.spaces.sync(mine);
      final seen = await ZtFamilyCircle.read(mine);
      expect(seen.name, 'Cohens');
      expect(seen.isAdmin, isTrue);
      expect(seen.memberNames, {alice: 'Alice', bob: 'Bob'});
      expect(seen.itemsOf('tasks').map((i) => i.itemId).toSet(), {
        'tasks/list/$bob/groceries',
        'tasks/item/$bob/milk',
      });
    });

    test(
        'refresh: what the publisher writes shows at once, offline too; '
        'nothing changed writes nothing', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final (_, b, spaceId) = await _family();
      final bobs = _phone(b);
      await _unlock(bobs, 2);
      final publisher = bobs.read(ztFamilyPublisherProvider);
      expect(
          (await bobs.read(ztFamilyCirclesProvider.future)).single.items,
          isNot(contains(predicate<LocalItem>(
              (i) => ZtFamilySpace.belongsTo(i.itemId, 'tasks')))));
      final before = bobs.read(ztFamilyRevisionProvider);

      // No sync in between: the circles provider reads the store again.
      await publisher
          .publish(const ZtFamilyPublication(app: 'tasks', want: _groceries));
      expect(bobs.read(ztFamilyRevisionProvider), before + 1);
      var circle = (await bobs.read(ztFamilyCirclesProvider.future)).single;
      expect(circle.itemsOf('tasks'), hasLength(2));

      // The same again: no write, no refresh.
      expect(
          await publisher.publish(
              const ZtFamilyPublication(app: 'tasks', want: _groceries)),
          isFalse);
      expect(bobs.read(ztFamilyRevisionProvider), before + 1);

      // One item saved by hand (ZT Calendar's events): shown at once too.
      await publisher.save(spaceId, 'calendar/event/e1',
          {'kind': 'calendar.event', 'title': 'Dentist'});
      circle = (await bobs.read(ztFamilyCirclesProvider.future)).single;
      expect(circle.itemsOf('calendar').single.json?['title'], 'Dentist');
      await publisher.delete(spaceId, 'calendar/event/e1');
      circle = (await bobs.read(ztFamilyCirclesProvider.future)).single;
      expect(circle.itemsOf('calendar'), isEmpty);

      // Switched off: Bob's items go, nobody else's.
      await bobs.read(ztFamilySpacesProvider.notifier).save(spaceId,
          'tasks/list/$alice/default', {'kind': 'tasks.list', 'name': 'A'});
      await publisher
          .publish(ZtFamilyPublication(app: 'tasks', want: (_) => const {}));
      circle = (await bobs.read(ztFamilyCirclesProvider.future)).single;
      expect(circle.itemsOf('tasks').map((i) => i.itemId),
          ['tasks/list/$alice/default']);
    });

    test(
        'lock: no circles while locked, nothing written, and they come '
        'back on unlock', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final (_, b, spaceId) = await _family();
      final bobs = _phone(b);
      await _unlock(bobs, 2);
      expect(await bobs.read(ztFamilyCirclesProvider.future), hasLength(1));
      final publisher = bobs.read(ztFamilyPublisherProvider);

      bobs.read(vaultControllerProvider.notifier).lock();
      expect(await bobs.read(ztFamilyCirclesProvider.future), isEmpty);
      expect(bobs.read(ztFamilyLoadingProvider), isFalse);
      expect(await publisher.read(), isEmpty);
      expect(
          await publisher.publish(
              const ZtFamilyPublication(app: 'tasks', want: _groceries)),
          isFalse);
      await expectLater(publisher.save(spaceId, 'tasks/list/$bob/x', {}),
          throwsA(isA<VaultIsLocked>()));
      await expectLater(publisher.delete(spaceId, 'tasks/list/$bob/x'),
          throwsA(isA<VaultIsLocked>()));
      final store = b.stores[spaceId]!;
      expect(
          (await store.all())
              .where((i) => ZtFamilySpace.belongsTo(i.itemId, 'tasks')),
          isEmpty);

      await _unlock(bobs, 2);
      final back = await bobs.read(ztFamilyCirclesProvider.future);
      expect(back.single.name, 'Cohens');
    });

    test(
        'a run that is going when the vault locks stops before its next '
        'write', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final (_, b, _) = await _family();
      final bobs = _phone(b);
      await _unlock(bobs, 2);
      final publisher = bobs.read(ztFamilyPublisherProvider);
      final wrote = await publisher.publish(ZtFamilyPublication(
        app: 'tasks',
        want: (circle) {
          // Locks while the run works out what to write.
          bobs.read(vaultControllerProvider.notifier).lock();
          return _groceries(circle);
        },
      ));
      expect(wrote, isFalse);
      expect(
          (await b.stores.values.single.all())
              .where((i) => ZtFamilySpace.belongsTo(i.itemId, 'tasks')),
          isEmpty);
    });

    test(
        'one run at a time: asked again while one runs, only the newest '
        'waiting one runs after it', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final (_, b, _) = await _family();
      final bobs = _phone(b);
      await _unlock(bobs, 2);
      final publisher = bobs.read(ztFamilyPublisherProvider);
      final calls = <String>[];
      ZtFamilyPublication named(String title,
              [void Function()? whileRunning]) =>
          ZtFamilyPublication(
            app: 'tasks',
            want: (circle) {
              calls.add(title);
              whileRunning?.call();
              return _groceries(circle, title: title);
            },
          );

      // Asked twice while the first one runs: the newest runs after it.
      late Future<bool> second, third;
      final first = publisher.publish(named('first', () {
        second = publisher.publish(named('second'));
        third = publisher.publish(named('third'));
      }));
      expect(await first, isTrue);
      expect(identical(first, second) && identical(second, third), isTrue);
      expect(calls, ['first', 'third']);
      var circle = (await bobs.read(ztFamilyCirclesProvider.future)).single;
      String milk() => circle
          .itemsOf('tasks')
          .firstWhere((i) => i.itemId == 'tasks/item/$bob/milk')
          .json?['title'] as String;
      expect(milk(), 'third');

      // Asked three times before it starts: only the newest runs.
      calls.clear();
      final runs = [
        publisher.publish(named('a')),
        publisher.publish(named('b')),
        publisher.publish(named('c')),
      ];
      await Future.wait(runs);
      expect(calls, ['c']);

      // Once done, the next one runs by itself.
      await publisher.publish(named('d'));
      expect(calls, ['c', 'd']);
      circle = (await bobs.read(ztFamilyCirclesProvider.future)).single;
      expect(milk(), 'd');
    });

    // From ZT Authenticator: the picker waits for the family before it
    // trusts its list.
    test('not loading while locked; done once the circles are read', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final (_, b, _) = await _family();
      final bobs = _phone(b);
      bobs.listen(ztFamilyLoadingProvider, (_, __) {});
      expect(bobs.read(ztFamilyLoadingProvider), isFalse, reason: 'locked');
      await bobs
          .read(vaultControllerProvider.notifier)
          .unlock(Uint8List.fromList(List.filled(32, 2)));
      bobs.listen(ztFamilyCirclesProvider, (_, __) {});
      for (var i = 0; i < 400; i++) {
        if (bobs.read(ztFamilyCirclesProvider).value?.length == 1) break;
        await Future<void>.delayed(const Duration(milliseconds: 5));
      }
      expect(bobs.read(ztFamilyCirclesProvider).value, hasLength(1));
      expect(bobs.read(ztFamilyLoadingProvider), isFalse);
    });
  });

  test(
      'just unlocked, the empty list from while locked is no answer: '
      'loading until the circles are read', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final (_, b, _) = await _family();
    final bobs = _phone(b);
    bobs.listen(ztFamilyLoadingProvider, (_, __) {});
    bobs.listen(ztFamilyCirclesProvider, (_, __) {});
    await _unlock(bobs, 2);
    for (var i = 0; i < 400 && bobs.read(ztFamilyLoadingProvider); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(bobs.read(ztFamilyCirclesProvider).value, hasLength(1));

    bobs.read(vaultControllerProvider.notifier).lock();
    expect(await bobs.read(ztFamilyCirclesProvider.future), isEmpty);
    await bobs
        .read(vaultControllerProvider.notifier)
        .unlock(Uint8List.fromList(List.filled(32, 2)));
    // Whenever it says it is done, the circle is there.
    for (var i = 0; i < 400; i++) {
      if (!bobs.read(ztFamilyLoadingProvider)) {
        expect(bobs.read(ztFamilyCirclesProvider).value, hasLength(1));
        break;
      }
      await Future<void>.delayed(const Duration(milliseconds: 2));
    }
    expect(bobs.read(ztFamilyLoadingProvider), isFalse);

    // A write reads them again without saying "loading": the list stands.
    final reads = <bool>[];
    bobs.listen(ztFamilyLoadingProvider, (_, now) => reads.add(now));
    await bobs
        .read(ztFamilyPublisherProvider)
        .publish(const ZtFamilyPublication(app: 'tasks', want: _groceries));
    await bobs.read(ztFamilyCirclesProvider.future);
    expect(reads, isNot(contains(true)));
  });
}
