import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';

import 'zt_database.dart';

/// Web only (see the web version); kept here so apps can set it on any
/// platform without a conditional import.
String ztSqliteWasmUrl = 'sqlite3mc.wasm';

/// Opens the SQLite file at [path], or an in-memory database when null.
/// Uses the SQLite3 Multiple Ciphers build the app selects in its
/// `pubspec.yaml`.
Future<ZtDatabaseHandle> ztOpenDatabase(String? path) async {
  final db = path == null ? sqlite3.openInMemory() : sqlite3.open(path);
  return ZtDatabaseHandle(db, () async => db.close(), supportsWal: true);
}

/// Where a store named [fileName] lives: the app's support folder.
Future<String> ztDatabasePath(String fileName) async {
  final dir = await getApplicationSupportDirectory();
  await dir.create(recursive: true);
  return '${dir.path}/$fileName';
}

const _suffixes = ['', '-wal', '-shm', '-journal'];

Future<void> ztDeleteDatabase(String path) async {
  for (final suffix in _suffixes) {
    final f = File('$path$suffix');
    if (await f.exists()) await f.delete();
  }
}

Future<void> ztMoveDatabaseAside(String path) async {
  final stamp = DateTime.now().toUtc().microsecondsSinceEpoch;
  for (final suffix in _suffixes) {
    final f = File('$path$suffix');
    if (await f.exists()) await f.rename('$path.unreadable-$stamp$suffix');
  }
}

/// Browser-only: saves [bytes] through a download. Never called on a
/// device, where apps hand the file to the share sheet instead.
Future<void> ztDownloadFile(String fileName, Uint8List bytes) =>
    throw UnsupportedError('Downloads are for the web build only');

/// Removes everything this site keeps in the browser. Only browsers have
/// such a per-site store; phone and desktop apps remove their own files.
Future<void> ztWipeBrowserStorage({
  Duration patience = const Duration(seconds: 3),
}) =>
    throw UnsupportedError('Only browsers have site storage to wipe');

/// Loads the page again from the server. Browsers only.
void ztReloadPage() => throw UnsupportedError('Only browsers reload a page');

/// Whether this is a `flutter test` run. Tests run on a fake clock that
/// never fires a real timer, so work that gives the screen a turn (see
/// `Breather`) stays in one piece there.
final bool ztInFlutterTest = Platform.environment.containsKey('FLUTTER_TEST');

/// A small text file named [fileName] in the app's support folder, or null
/// when there is none.
Future<String?> ztReadTextFile(String fileName) async {
  final f = File(await ztDatabasePath(fileName));
  return await f.exists() ? f.readAsString() : null;
}

/// Writes [value] to [fileName] in the app's support folder, replacing it
/// in one step so a crash never leaves half a file.
Future<void> ztWriteTextFile(String fileName, String value) async {
  final path = await ztDatabasePath(fileName);
  final tmp = File('$path.tmp');
  await tmp.writeAsString(value, flush: true);
  await tmp.rename(path);
}

Future<void> ztDeleteTextFile(String fileName) async {
  final f = File(await ztDatabasePath(fileName));
  if (await f.exists()) await f.delete();
}

/// Deletes the folder [name] in the app's support folder, if it is there.
Future<void> ztDeleteSupportFolder(String name) async {
  final dir = Directory(await ztDatabasePath(name));
  if (await dir.exists()) await dir.delete(recursive: true);
}
