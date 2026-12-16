/// Reading another Zero-Trust app's items from the same account: the other
/// app's key ([ZtSiblingKeys]), a read-only sync backend
/// ([ReadOnlySyncBackend]) and a live encrypted local copy
/// ([ZtSiblingMirror], [openSiblingMirror]).
library;

export 'src/read_only_sync_backend.dart';
export 'src/sibling_keys.dart';
export 'src/sibling_mirror.dart';
