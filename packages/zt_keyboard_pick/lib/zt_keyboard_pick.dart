/// "Pick for the keyboard": another Zero-Trust app (ZT Keyboard's "Insert
/// from ZT apps" key and its card and code chips, ZT Browser's "Fill card",
/// ZT Time linking an entry) opens this app, the user unlocks it as usual
/// and taps what to hand over, and only that text goes back.
///
/// The Android side checks, when the screen is created, that the asker is
/// another app signed with this app's key (the app's MainActivity calls
/// `ZtKeyboardPick.onCreate(this)`). Once unlocked:
///
/// ```dart
/// await ztTakeKeyboardPick(context, (request) => ZtPickPage(
///   title: l10n.insertIntoKeyboard,
///   searchHint: l10n.searchNotes,
///   hint: l10n.insertPickHint,
///   emptyText: (_) => l10n.insertNoNotes,
///   sections: (query) => [
///     ZtPickSection(entries: [
///       for (final note in matching(query))
///         ZtPickEntry(
///           title: note.title,
///           choices: [for (final line in note.lines) ZtPickEntry.value(line)],
///         ),
///     ]),
///   ],
/// ));
/// ```
///
/// Tests use `FakeZtKeyboardPick` from `package:zt_keyboard_pick/testing.dart`.
library;

export 'src/pick_page.dart';
export 'src/pick_request.dart';
export 'src/zt_keyboard_pick.dart';
