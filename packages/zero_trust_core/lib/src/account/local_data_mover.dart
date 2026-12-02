import 'dart:async';
import 'dart:convert';

import '../attachments/attachment_cache.dart';
import '../attachments/zt_attachments.dart';
import '../export/zt_data_export.dart';
import '../sync/item_sync_engine.dart';
import '../sync/local_item_store.dart';

/// What an app can adjust when data kept on this device only moves into an
/// account. Most apps need neither hook.
class ZtLocalMove {
  const ZtLocalMove({this.remapId, this.merge});

  /// The id an item gets in the account. For apps whose item ids depend on
  /// the vault's key (ZT Fitness derives them from it), so the same thing
  /// lands on the same id as on the account's other devices. Defaults to
  /// keeping the id.
  final FutureOr<String> Function(String itemId, Map<String, Object?> json)?
      remapId;

  /// Both sides have a different item under one id: what to keep. Null (the
  /// default) keeps the account's and drops the device's.
  final Map<String, Object?>? Function(
      Map<String, Object?> onDevice, Map<String, Object?> inAccount)? merge;
}

/// Copies the items (and their attachment files) of a local vault's store
/// into the signed-in account's store, where the usual sync uploads them.
///
/// Nothing is removed from [from]: the caller deletes the local vault only
/// after this returns. It can be run again after an interruption: what
/// already arrived is skipped.
class LocalDataMover {
  const LocalDataMover({
    required this.from,
    required this.into,
    this.fromFiles,
    this.intoFiles,
    this.hooks = const ZtLocalMove(),
  });

  final LocalItemStore from;
  final ItemSyncEngine into;
  final AttachmentCache? fromFiles;
  final ZtAttachments? intoFiles;
  final ZtLocalMove hooks;

  /// Returns how many items were added to (or merged into) the account.
  Future<int> move({void Function(int done, int total)? onProgress}) async {
    final items = [
      for (final item in await from.all())
        if (!item.deleted && item.json != null) item,
    ];
    var moved = 0;
    for (var i = 0; i < items.length; i++) {
      final item = items[i];
      final json = item.json!;
      // Files first: an item must never arrive pointing at a file that
      // didn't.
      await _moveFiles(json);
      final id = await (hooks.remapId?.call(item.itemId, json) ?? item.itemId);
      final existing = await into.store.get(id);
      final theirs =
          existing == null || existing.deleted ? null : existing.json;
      if (theirs == null) {
        // The original edit time, so a newer edit made on another device
        // still wins.
        await into.save(id, json, at: existing == null ? item.updatedAt : null);
        moved++;
      } else if (!_same(json, theirs)) {
        final merged = hooks.merge?.call(json, theirs);
        if (merged != null && !_same(merged, theirs)) {
          await into.save(id, merged);
          moved++;
        }
      }
      onProgress?.call(i + 1, items.length);
    }
    return moved;
  }

  Future<void> _moveFiles(Map<String, Object?> json) async {
    final source = fromFiles;
    final target = intoFiles;
    if (source == null || target == null) return;
    final refs = <String, ZtAttachmentRef>{};
    ZtDataExporter.findAttachmentRefs(json, refs);
    for (final id in refs.keys) {
      final sealed = await source.read(id);
      if (sealed != null) await target.adoptSealed(id, sealed);
    }
  }

  static bool _same(Map<String, Object?> a, Map<String, Object?> b) =>
      jsonEncode(_sorted(a)) == jsonEncode(_sorted(b));

  static Object? _sorted(Object? v) => switch (v) {
        Map() => {
            for (final k in v.keys.map((k) => '$k').toList()..sort())
              k: _sorted(v[k]),
          },
        List() => [for (final e in v) _sorted(e)],
        _ => v,
      };
}
