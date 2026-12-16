import 'package:zero_trust_core/zero_trust_core.dart';

/// Lets a sync engine pull another app's items but never upload them, so an
/// app that only reads a sibling (ZT Phone reading ZT Contacts) can't change
/// it, even by mistake.
///
/// Pulls, fetches and live changes go to [inner] unchanged. An upload with
/// items throws a [StateError] naming [reader]; an empty one does nothing.
class ReadOnlySyncBackend implements SyncBackend {
  const ReadOnlySyncBackend(this.inner, {this.reader = 'This app'});

  final SyncBackend inner;

  /// The reading app's name for the error, such as "Phone".
  final String reader;

  @override
  Future<List<RemoteItem>> pull(String app, {DateTime? since}) =>
      inner.pull(app, since: since);

  @override
  Future<List<RemoteItem>> fetch(String app, Set<String> itemIds) =>
      inner.fetch(app, itemIds);

  @override
  Future<Set<String>> pushAll(String app, List<RemoteItem> items) async {
    if (items.isNotEmpty) throw StateError('$reader never writes $app items');
    return <String>{};
  }

  @override
  Future<void> Function() subscribe(
    String app,
    void Function(RemoteItem) onChange,
  ) =>
      inner.subscribe(app, onChange);
}
