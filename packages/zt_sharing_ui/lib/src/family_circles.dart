import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:zero_trust_core/zero_trust_core.dart';

// The ZT Family circles (S-10) as any app reads and writes them: one list
// of the open circles, and one publisher for the app's items in them.
//
// Two things every app needs and that, before this, only ZT Calendar and
// ZT Authenticator did:
// - Lock: while the vault is locked the circles are empty, without
//   opening (or keeping open) the family spaces, and the publisher writes
//   nothing; a run that is going when the vault locks stops before its
//   next write.
// - Refresh: [ztFamilyRevisionProvider] goes up after every write made
//   here, so the circles are read again at once, offline too. Saving to a
//   circle doesn't change `ztFamilySpacesProvider`'s state, so without it
//   a screen kept showing what was there before until the next sync.
// The publisher also runs one publication at a time: one asked for while
// another runs waits, and only the newest waiting one runs, so two runs
// never compare against the same old copy and write it twice.

/// ZT Family's own item that names the circle.
const ztFamilyCircleItemId = 'family.circle';

/// The circle's name in [items] ('' until ZT Family's item has synced).
/// Only ZT Family's item counts, by its admin-only kind.
String ztFamilyCircleName(Iterable<LocalItem> items) {
  for (final item in items) {
    final json = item.json;
    if (item.deleted || json == null) continue;
    if (item.itemId == ztFamilyCircleItemId &&
        json['kind'] == ztFamilyCircleItemId) {
      return (json['name'] as String? ?? '').trim();
    }
  }
  return '';
}

/// One family circle this phone has open.
@immutable
class ZtFamilyCircle {
  const ZtFamilyCircle({
    required this.spaceId,
    this.name = '',
    this.isAdmin = false,
    this.myUserId = '',
    this.memberNames = const {},
    this.items = const [],
  });

  final String spaceId;

  /// The circle's name as ZT Family keeps it ('' until it has synced).
  final String name;

  /// Whether this account is one of the circle's owners.
  final bool isAdmin;

  /// This account's user id in the circle ('' when unknown).
  final String myUserId;

  /// Everyone in the circle by user id, this account included.
  final Map<String, String> memberNames;

  /// The circle's items that aren't deleted: every app's and ZT Family's.
  final List<LocalItem> items;

  /// [app]'s items in the circle.
  Iterable<LocalItem> itemsOf(String app) =>
      items.where((i) => ZtFamilySpace.belongsTo(i.itemId, app));

  /// Reads one open circle from its store.
  static Future<ZtFamilyCircle> read(SharedSpace space) async {
    final items = [
      for (final i in await space.store.all())
        if (!i.deleted) i,
    ];
    return ZtFamilyCircle(
      spaceId: space.id,
      name: ztFamilyCircleName(items),
      isAdmin: space.isAdmin,
      myUserId: space.codec.myUserId,
      memberNames: {for (final m in space.members) m.userId: m.name},
      items: items,
    );
  }
}

/// Goes up after every local write to a family circle, so the circles are
/// read again at once, even offline.
final ztFamilyRevisionProvider =
    NotifierProvider<ZtFamilyRevision, int>(ZtFamilyRevision.new);

class ZtFamilyRevision extends Notifier<int> {
  @override
  int build() => 0;
  void bump() => state++;
}

/// What [ztFamilyCirclesProvider] holds while there is nothing to read
/// yet (locked, or the circles not listed yet): empty, but no answer, so
/// [ztFamilyLoadingProvider] can tell it from a circle list that is empty.
final List<ZtFamilyCircle> _notRead = List.unmodifiable(const <Never>[]);

/// The account's family circles this phone can open. Empty while locked
/// (without opening the family spaces), in a vault kept on this device
/// only, or with no circle (or no ZT Family) on the account.
final ztFamilyCirclesProvider =
    FutureProvider<List<ZtFamilyCircle>>((ref) async {
  ref.watch(ztFamilyRevisionProvider);
  // Locked: nothing to open, and no family spaces to start watching.
  if (ref.watch(vaultControllerProvider) is! VaultUnlocked) return _notRead;
  final circles = ref.watch(ztFamilySpacesProvider);
  if (circles.loading || !circles.ready) return _notRead;
  return [
    for (final e in circles.entries)
      if (e.space case final space?) await ZtFamilyCircle.read(space),
  ];
});

/// Whether the circles are still being opened or read: until they are,
/// nobody can tell what the family shares (ZT Authenticator waits for it
/// before it hands a code to the keyboard). Reading them again after a
/// write or a sync isn't loading (the last list stands), but reading them
/// after there was nothing to read (just unlocked) is: that empty list was
/// no answer.
final ztFamilyLoadingProvider = Provider<bool>((ref) {
  if (ref.watch(vaultControllerProvider) is! VaultUnlocked) return false;
  final (loading, ready, failed) = ref.watch(ztFamilySpacesProvider
      .select((s) => (s.loading, s.ready, s.error != null)));
  if (loading) return true;
  // Not open yet and no error: still opening (a vault kept on this device
  // only has no circles to wait for).
  if (!ready && !failed && !ref.watch(ztLocalVaultOpenProvider)) return true;
  final circles = ref.watch(ztFamilyCirclesProvider);
  if (!circles.hasValue && !circles.hasError) return true;
  return circles.isLoading && identical(circles.value, _notRead);
});

/// What to save and delete in one circle.
typedef ZtFamilyChanges = ({
  Map<String, Map<String, Object?>> save,
  Set<String> delete,
});

/// Whether [itemId] (`<app>/<kind>/<user>/<id>`) was written by [user]:
/// apps whose item ids carry the writer (ZT Tasks, ZT Wallet) remove only
/// their own.
bool ztFamilyWrittenBy(String itemId, String user) {
  if (user.isEmpty) return false;
  final parts = itemId.split('/');
  return parts.length >= 4 && parts[2] == user && parts[3].isNotEmpty;
}

/// What to save and delete in one circle: [want] (by item id, all of them
/// [app]'s) compared with what the circle holds ([existing]). Only what
/// differs is saved. [app]'s items that aren't wanted any more go when
/// [mayDelete] says they are this phone's to remove; everyone else's, other
/// apps' and ZT Family's own items stay. Pure.
ZtFamilyChanges ztFamilyDiff({
  required Iterable<LocalItem> existing,
  required Map<String, Map<String, Object?>> want,
  required String app,
  required bool Function(LocalItem item) mayDelete,
}) {
  for (final id in want.keys) {
    if (!ZtFamilySpace.belongsTo(id, app)) {
      throw ArgumentError.value(id, 'want', 'is not an item of $app');
    }
  }
  final have = <String, LocalItem>{
    for (final i in existing)
      if (!i.deleted && ZtFamilySpace.belongsTo(i.itemId, app)) i.itemId: i,
  };
  return (
    save: {
      for (final e in want.entries)
        if (jsonEncode(have[e.key]?.json) != jsonEncode(e.value))
          e.key: e.value,
    },
    delete: {
      for (final i in have.values)
        if (!want.containsKey(i.itemId) && mayDelete(i)) i.itemId,
    },
  );
}

/// What one app keeps in every circle this phone is in.
@immutable
class ZtFamilyPublication {
  const ZtFamilyPublication({
    required this.app,
    required this.want,
    this.mayDelete,
  });

  /// The app's prefix in the circle (`tasks`, `meds`, `wallet`).
  final String app;

  /// What [circle] should hold of this phone's items, by item id.
  final Map<String, Map<String, Object?>> Function(ZtFamilyCircle circle) want;

  /// Whether one of [app]'s items in [circle] that isn't wanted any more
  /// is this phone's to remove. Default: it was written by this account
  /// ([ztFamilyWrittenBy]).
  final bool Function(LocalItem item, ZtFamilyCircle circle)? mayDelete;
}

/// Writes an app's items into the family circles, with the lock and
/// refresh rules every app needs (see [ztFamilyCirclesProvider]).
final ztFamilyPublisherProvider =
    Provider<ZtFamilyPublisher>(ZtFamilyPublisher.new);

class ZtFamilyPublisher {
  ZtFamilyPublisher(this._ref);
  final Ref _ref;

  ZtFamilyPublication? _queued;
  Future<bool>? _draining;

  bool get _unlocked => _ref.read(vaultControllerProvider) is VaultUnlocked;
  SpacesController get _circles => _ref.read(ztFamilySpacesProvider.notifier);
  void _changed() => _ref.read(ztFamilyRevisionProvider.notifier).bump();

  /// Saves one item into the circle [spaceId] (ZT Calendar's events, ZT
  /// Authenticator's codes). Refused while locked.
  Future<void> save(
      String spaceId, String itemId, Map<String, Object?> json) async {
    if (!_unlocked) throw const VaultIsLocked();
    await _circles.save(spaceId, itemId, json);
    _changed();
  }

  /// Deletes one item from the circle [spaceId]. Refused while locked.
  Future<void> delete(String spaceId, String itemId) async {
    if (!_unlocked) throw const VaultIsLocked();
    await _circles.delete(spaceId, itemId);
    _changed();
  }

  /// The open circles as they are now (not the cached
  /// [ztFamilyCirclesProvider]). Empty while locked.
  Future<List<ZtFamilyCircle>> read() async {
    if (!_unlocked) return const [];
    return [
      for (final e in _ref.read(ztFamilySpacesProvider).entries)
        if (e.space case final space?) await ZtFamilyCircle.read(space),
    ];
  }

  /// Brings every open circle in step with [publication]: saves what
  /// changed and removes what is no longer wanted. True when it wrote
  /// anything. One run at a time: asked for while one runs, it runs after
  /// it, and only the newest of those waiting does (the returned future
  /// completes once it has). Nothing while locked or before the circles
  /// are listed; offline, the writes wait in the circle for the next sync.
  Future<bool> publish(ZtFamilyPublication publication) {
    _queued = publication;
    return _draining ??= _drain();
  }

  Future<bool> _drain() async {
    var changed = false;
    Object? error;
    StackTrace? stack;
    try {
      // Let a publish() call that starts the run return first.
      await Future<void>.value();
      for (var next = _queued; next != null; next = _queued) {
        _queued = null;
        try {
          changed = await _publishOnce(next) || changed;
          error = null;
        } on Object catch (e, s) {
          error = e;
          stack = s;
        }
      }
    } finally {
      _draining = null;
    }
    if (error != null) Error.throwWithStackTrace(error, stack!);
    return changed;
  }

  Future<bool> _publishOnce(ZtFamilyPublication p) async {
    if (!_unlocked) return false;
    final state = _ref.read(ztFamilySpacesProvider);
    if (!state.ready) return false;
    var changed = false;
    try {
      for (final entry in state.entries) {
        final space = entry.space;
        if (space == null) continue;
        if (!_unlocked) return changed;
        final circle = await ZtFamilyCircle.read(space);
        if (circle.myUserId.isEmpty) continue;
        final mayDelete = p.mayDelete;
        final changes = ztFamilyDiff(
          existing: circle.items,
          want: p.want(circle),
          app: p.app,
          mayDelete: mayDelete == null
              ? (i) => ztFamilyWrittenBy(i.itemId, circle.myUserId)
              : (i) => mayDelete(i, circle),
        );
        for (final e in changes.save.entries) {
          // Locked meanwhile: the circle's keys are gone; stop here.
          if (!_unlocked) return changed;
          await _circles.save(circle.spaceId, e.key, e.value);
          changed = true;
        }
        for (final id in changes.delete) {
          if (!_unlocked) return changed;
          await _circles.delete(circle.spaceId, id);
          changed = true;
        }
      }
      return changed;
    } finally {
      if (changed) _changed();
    }
  }
}
