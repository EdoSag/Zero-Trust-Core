# zt_keyboard_pick

"Pick for the keyboard". Another Zero-Trust app opens this one with
`bz.zerotrust.action.PICK_TEXT`: ZT Keyboard's "Insert from ZT apps" key and
its card and code chips, ZT Browser's "Fill card", ZT Time linking an entry.
The user unlocks the app as usual, taps what to hand over, and only that
text goes back. ZT Calendar, Contacts, Meds, Notes, Tasks and Wallet each
carried a `TextPick.kt` and a pick page, and ZT Authenticator a
`CodePick.kt`; this is the one they share. Android only.

- **Who may ask.** Only another app signed with this app's key, checked
  with the core's `ZtSameSigner` when the screen is created, the only
  moment Android names the asking app. Anyone else is answered "nothing"
  and the screen closes before the app shows anything. The app itself is
  never a caller (as ZT Wallet's copy had it).
- **What goes back.** The one text the user tapped. The item (id, title,
  times) only when the request asked for it (`WANT_ITEM`, ZT Time); card
  details only for a card request, and only `NUMBER`, `EXPIRY_MONTH`,
  `EXPIRY_YEAR`, `NAME` and `CVV`; a one-time code's `VALID_UNTIL`.
- **The page.** `ZtPickPage` takes the app's own items (`ZtPickSection`,
  `ZtPickEntry`: a label, the text to insert, or a sheet of choices, read
  fresh when tapped if needed, or the app's own prompt) and its words. The
  app keeps only its data.

## In an app

The main activity keeps its `PICK_TEXT` intent filter, then:

```kotlin
override fun onCreate(savedInstanceState: Bundle?) {
    super.onCreate(savedInstanceState)
    ZtKeyboardPick.onCreate(this)   // checks the asker; closes on a stranger
}

override fun onNewIntent(intent: Intent) {
    // A pick is only taken when it creates the screen.
    if (ZtKeyboardPick.isPick(intent)) return
    super.onNewIntent(intent)
    setIntent(intent)
}
```

Once unlocked:

```dart
await ztTakeKeyboardPick(context, (request) => ZtPickPage(
  title: l10n.insertIntoKeyboard,
  searchHint: l10n.searchNotes,
  hint: l10n.insertPickHint,
  wantsItem: request.wantsItem,
  emptyText: (_) => l10n.insertNoNotes,
  sections: (query) => [
    ZtPickSection(entries: [
      for (final note in matching(query))
        ZtPickEntry(
          title: note.title,
          choices: [for (final line in note.lines) ZtPickEntry.value(line)],
        ),
    ]),
  ],
));
```

An app with its own screen for the pick (ZT Authenticator's code picker)
reads `ZtKeyboardPick.instance.request()` and answers with
`ZtKeyboardPick.instance.answer(ZtPickAnswer(code, validUntil: until))`;
its Kotlin can call `ZtKeyboardPick.request(activity)` and
`ZtKeyboardPick.answer(activity, text, details)` directly.

The names are the core's `ZtIntents` (Java and Dart). Tests use
`FakeZtKeyboardPick` from `package:zt_keyboard_pick/testing.dart`.
