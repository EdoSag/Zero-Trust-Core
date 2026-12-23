# Zero-Trust Core

Shared foundation for every Zero-Trust app: one account, one key hierarchy,
one vault lock, one look. Part of the [Zero-Trust suite](https://zerotrust.bz).

Apps built on it: [Notes](https://github.com/EdoSag/Zero-Trust-Notes), [Tasks](https://github.com/EdoSag/Zero-Trust-Tasks), [Calendar](https://github.com/EdoSag/Zero-Trust-Calendar), [Contacts](https://github.com/EdoSag/Zero-Trust-Contacts), [Phone](https://github.com/EdoSag/Zero-Trust-Phone), [Fitness](https://github.com/EdoSag/Zero-Trust-Fitness), [Meds](https://github.com/EdoSag/Zero-Trust-Meds), [Time](https://github.com/EdoSag/Zero-Trust-Time), [Quests](https://github.com/EdoSag/Zero-Trust-Quests), [Browser](https://github.com/EdoSag/Zero-Trust-Browser), [Clock](https://github.com/EdoSag/Zero-Trust-Clock), [Camera](https://github.com/EdoSag/Zero-Trust-Camera), [Gallery](https://github.com/EdoSag/Zero-Trust-Gallery), [Home](https://github.com/EdoSag/Zero-Trust-Home), [Family](https://github.com/EdoSag/Zero-Trust-Family), [Keyboard](https://github.com/EdoSag/Zero-Trust-Keyboard), [Authenticator](https://github.com/EdoSag/Zero-Trust-Authenticator), [Assist](https://github.com/EdoSag/Zero-Trust-Assist),
[Privacy](https://github.com/EdoSag/Zero-Trust-Privacy),
[Messages](https://github.com/EdoSag/Zero-Trust-Messages),
[Wallet](https://github.com/EdoSag/Zero-Trust-Wallet),
[Files](https://github.com/EdoSag/Zero-Trust-Files),
and the early [Mail](https://github.com/EdoSag/Zero-Trust-Mail). On the phone
each is called "ZT <App>"; in stores and on release pages, "Zero-Trust <App>".

**Zero-knowledge.** Everything an app stores is encrypted on the device, with
keys made from the password, before it is sent. The server holds only
ciphertext, and the password itself is never sent (see
[Key hierarchy](#key-hierarchy) and
[Sign-in never sends the real password](#sign-in-never-sends-the-real-password)).
The recovery key shown at sign-up is the only way back in when the password
is forgotten. What this does and doesn't protect against:
[zerotrust.bz/security](https://zerotrust.bz/security/).

| Path | What |
|---|---|
| `packages/zt_crypto` | Pure Dart: canonical base64, AES-256-GCM sealed boxes, Ed25519, PBKDF2/HKDF, key hierarchy, recovery key |
| `packages/zt_places` | Flutter plugin: on-device place reminders (arrive / leave) and the shared place picker |
| `packages/zt_assist` | Flutter plugin: ask ZT Assist, the private AI on the same phone, to summarize, rewrite, proofread, translate or title a text |
| `packages/zt_actions` | Flutter plugin: ZT Assist hands an action ("add a task", "log a dose") to the app that owns the data, which saves it after the user's tap |
| `packages/zero_trust_core` | Flutter: account service (sign-up, sign-in with legacy upgrade, change password, recovery, delete account), vault lock with auto-lock, shared theme |
| `packages/zt_sharing_ui` | Flutter: the sharing screens every app uses (space members, invite with QR, join, compare codes, the name dialog, handing one thing out of the app) and the family circles every app reads and writes (one publisher), English and Hebrew |
| `packages/zt_qr_scan` | Flutter: the QR scan page eight apps repeated (a reader the app passes checks each code, the refused camera, an optional light) and reading a QR code out of a picked picture |
| `packages/zt_suite_items` | Flutter: reading another Zero-Trust app's items from the same account (its key, a read-only sync backend, a live encrypted copy, and typed readers for tasks, notes, contacts, events and camera media) |
| `packages/zt_recurrence` | Pure Dart: repeating-event rules (`RecurrenceRule`, the RRULE subset calendars use), one calendar-file (.ics) reader (`IcsFile`) and the public holiday feeds, shared by ZT Calendar, Clock, Phone and Mail (see its README) |
| `packages/zt_quick_add` | Pure Dart: one reader for a typed line (`parseQuickAdd`: "Lunch with Dana tomorrow at 1" into a title, day, time, length, repeat, place, priority and tags, English and Hebrew) for ZT Calendar and Tasks, and ZT Assist's day, time and length readers (see its README) |
| `packages/zt_reminders` | Flutter: local reminders (the phone's time zone, the app's notification channels, permission, and a sync that makes the phone's pending reminders match the app's list, one sync at a time) |
| `packages/zt_scheduler` | Pure Dart: the planner behind ZT Calendar's Planner. Fits tasks and habits into free time around events, on the device, and says which blocks to add, move and remove (see its README) |
| `packages/zt_release_checks` | Release checks every app runs in CI: key, sync and sign-in vectors, app setup, database rules (see its README) |
| `supabase/migrations` | The only schema source of truth for the shared Supabase project |
| `supabase/functions` | Edge Functions: `delete-account` and `account-deletion` (account deletion with a 7-day grace and a "Keep my account" link), `change-email`, `sign-in-handoff` (sign in once per phone), `crash-report` (opt-in, not tied to an account) and `planner-ai` (ZT Calendar's optional AI helper, off unless switched on) |
| `android-widget-kit` | The shared look of every app's Android home screen widgets |
| `web-kit`, `tool` | What every web build ships (strict Content Security Policy page, manifest, headers) and the scripts that apply it |

## Key hierarchy

```
password -PBKDF2(600k, salt=H(email))-> master key -HKDF-> auth secret  (the only thing Supabase sees)
                                                   -HKDF-> KEK
random DEK, sealed under the KEK and under the recovery key (profiles.wrapped_dek / recovery_wrapped_dek)
DEK -HKDF("zt/app/<id>/v1")-> per-app data key
```

Changing the password re-wraps the DEK; no data is re-encrypted. Accounts created by pre-core app versions are upgraded on first sign-in and keep their existing key as the DEK, so existing data stays readable.

## Using it from an app

```yaml
dependencies:
  zero_trust_core:
    git:
      url: https://github.com/EdoSag/Zero-Trust-Core.git
      path: packages/zero_trust_core
      # The full commit of a release tag (a tag can be moved, a commit
      # cannot). Keep the tag in the comment; see CHANGELOG.md.
      ref: 0123456789abcdef0123456789abcdef01234567  # v1.5.0
```

```dart
ProviderScope(
  overrides: [ztAppConfigProvider.overrideWithValue(
    const ZtAppConfig(appId: 'notes', displayName: 'Zero-Trust Notes'))],
  child: ZtAppFrame(
    title: 'ZT Notes',
    localizationsDelegates: const [AppL10n.delegate],
    home: const AppGate(),
  ),
);
```

### The app frame

`ZtAppFrame` is the `MaterialApp` every app draws itself in: the suite's
theme (`ZtThemeBuilder`: accent, dynamic colour, dark mode), the language
from Settings (`ztLanguageProvider`, English and Hebrew), the app's own
strings in front of the suite's, the sign-in hand-off
(`ZtSignInHandoffScope` around `home`), and auto-lock's touch listener on
every route. `builder` wraps every route inside that listener, for an app
that keeps something in step above its screens; `navigatorKey` is for an
app that pushes a screen from outside the tree. An app with no account
sets `signInHandoff: false` and `autoLock: false`.

### Shared screens

`ZtSignInScreen`, `ZtUnlockScreen`, `ZtRecoveryKeyScreen`,
`ZtForgotPasswordScreen`, `ZtResetPasswordScreen` and `ZtSettingsPage` are the
same in every app. Each auth screen hands back an `UnlockResult`; pass its
`dek` to `vaultControllerProvider.notifier.unlock`, and when
`newRecoveryKey` is set, show `ZtRecoveryKeyScreen` first.

### Settings

`ZtSettingsPage` is a short home, the same shape in every app: a search
box, the account card, the app's own groups, then the shared groups
(Security and privacy, Appearance and language, Backup, import and export,
About and help, Other Zero-Trust apps). Each row shows its current state in
one line and opens a page of its own; on a tablet or desktop window the
page shows beside the list. Delete account is the last row of the Account
page.

An app sorts its settings into groups by subject and passes them in
`build`, so the rows follow its state:

```dart
ZtSettingsPage(
  onSignedOut: ...,
  groups: [
    ZtSettingsGroup(
      id: 'downloads',
      icon: Icons.download_outlined,
      title: l.downloads,
      summary: s.wifiOnly ? l.wifiOnly : l.anyNetwork, // the line on the home
      rows: [
        ZtSettingsRow(
          title: l.downloadWifiOnly,          // what search shows and matches
          keywords: l.kwDownloads.split(' '), // extra words, translated
          child: SwitchListTile(...),
        ),
        // A list tile with a Text title: title and subtitle are read from it.
        ZtSettingsRow.tile(ListTile(title: Text(l.saveDownloadsTo), ...)),
        ZtSettingsRow.header(l.advanced),     // splits a long page
        ZtSettingsRow.plain(...),             // shown, not searched
        // Kept in the app's own menu, but people look for it here:
        // on no page, found by search, and the result opens it.
        ZtSettingsRow.elsewhere(title: l.downloadedFiles, onOpen: ...),
      ],
    ),
  ],
  backupRows: [...], // the app's imports and exports, on the Backup page
)
```

Rules that keep the apps alike: two to seven groups; about seven rows on a
page, rarely used ones under an "Advanced" header; the names
"Notifications", "Home screen widget", "Connected apps" and "Import" for
groups that repeat across apps; lists a person manages (templates,
folders, blocked numbers) belong in the app's own menu, not in settings.
An app with five or fewer settings marks its one group `inline: true`, and
the rows show on the home itself under the app's name.

The search box finds every `ZtSettingsRow` (the shared ones and the
app's) by title, subtitle, `keywords` and group name, opens the group and
flashes the row. `ztSearchSettings` is the matching, for tests.

`appSection` and `backupSection` (plain lists of widgets) still work: the
first shows on the home under the app's name, the second on the Backup
page. Search does not find those rows.

`ZtOnboardingScreen` (privacy promise, recovery key, biometrics) runs once
before the first sign-in; `ztOnboardingSeenProvider` says whether it has.
`ZtSignInScreen(offerBiometrics: true)` offers fingerprint or face unlock
right after signing in, without asking for the password again.

Settings links: `privacyPolicyUrl`, `termsUrl` and `supportUrl`; "Open-source
licences" is always there. The links open in the browser (or the app that
handles them, such as mail for a `mailto:` link) through
`ztOpenExternalUrlProvider`; pass `onOpenUrl` only to open them another way.
`ZtPlansScreen` opens its terms link the same way.
`onDataExported` adds "Export my data": a decrypted ZIP of every item and
attachment (`ZtDataExporter`), handed to the app to share.

### Languages

Every app is in English (the default) and Hebrew, chosen under
Settings → Appearance → Language (English, עברית, or the phone's language).
The core's own strings are in `packages/zero_trust_core/lib/l10n/zt_en.arb`
and `zt_he.arb`. An app wires the choice into `MaterialApp` once:

```dart
// main(), before runApp, so the first frame is already in the right language:
await ZtLanguageController.preload();

MaterialApp(
  locale: ref.watch(ztLanguageProvider),
  supportedLocales: ZtLanguages.supported,
  localizationsDelegates: [AppL10n.delegate, ...ZtLanguages.delegates],
)
```

The app's own strings go in its own `lib/l10n/app_en.arb` and `app_he.arb`
(same `flutter gen-l10n` setup). Hebrew turns the app right-to-left: use
`EdgeInsetsDirectional`, `AlignmentDirectional` and `start`/`end` rather than
`left`/`right`, and keep emails, URLs, phone numbers and codes in
`TextDirection.ltr` fields. Loading a language also sets
`Intl.defaultLocale`, so `DateFormat` and `NumberFormat` follow it.

### Starting the app

`ztRunApp` is the whole of an app's `main()`. It runs `beforeStart` (load
`.env`, open a channel that must come first), loads the language picked in
Settings so the first frame is already in it, connects to the account
server, starts `ZtEmailLinks` with the app's own `linkHandlers` before the
first screen, runs `prepare` (set-up that may return more overrides), and
calls `runApp` with the app's config and overrides.

```dart
Future<void> main() => ztRunApp(
      config: filesAppConfig,
      beforeStart: () => dotenv.load(fileName: '.env'),
      server: () => ZtServer.fromEnv(dotenv.env),
      app: const ZeroTrustFilesApp(),
    );
```

An app with no account (ZT Weather, Doctor) passes no `server`; the account
backend is then `ZtNoAccountBackend` and no link listener starts. An app that
works signed out (ZT Clock, Gallery) sets `needsServer: false`, so a missing
`.env` or an unreachable server still opens the app. `onStartupError` shows a
screen in place of the app when the start fails (ZT Tasks).
`ZtServer.fromEnv` reads `SUPABASE_URL` and `SUPABASE_ANON_KEY` and names
the one that is missing; `headers` adds headers to every request.

### Without an account (local vault)

An app can let people use it with no account at all. The data then lives
only on the device, in the same encrypted store format, under a key that
is made on the device and kept in its key store:

```dart
home: ZtAccountGate(
  emailRedirectTo: ZtEmailLinks.confirmed,
  passwordResetRedirectTo: ZtEmailLinks.passwordResetFor('notes'),
  home: (_) => const NotesHome(),
),
```

`ZtAccountGate` shows "Use without an account" on the first screen, unlocks
a local vault with the device's screen lock (or the app passcode set in
Settings), and, when someone signs in later, offers to move the data on
the device into the account. An app that can't work without an account
passes `allowLocal: false`.

- The key is random, per app and per device (`LocalVault`). It is never
  uploaded, synced, or derived from something typed. Without a key store
  (Linux with no keyring) it is sealed under a passcode instead.
- A local vault never talks to a server: sync, attachments and sharing get
  backends that throw `LocalOnlyVault`.
- Whose data is open: `ztVaultOwnerProvider` (`local` or the user id).
  `ztLocalVaultOpenProvider` is true for a local vault; hide what needs an
  account while it is.
- There is no recovery: losing the device, or its key store, loses the
  data unless it was exported or moved into an account. Settings says so.
- Apps with key-derived item ids, or that want to merge on a clash,
  override `ztLocalMoveProvider`.

### When the account is not the way in

Two more shapes of `ZtAccountGate`:

- **The app works signed out** (ZT Gallery, Clock): pass `signedOutHome`.
  While nobody is signed in and nothing is kept on the device, the gate
  shows it instead of the sign-in screen. A "Sign in" row there calls
  `ref.read(ztWantsSignInProvider.notifier).ask()`; the sign-in screen
  then has a close button that comes back. Signed in but locked still asks
  to unlock.
- **The account sits on its own page** (ZT Camera, Keyboard): push a page
  holding the gate, with `onClose` to pop it and `popOnLock: false`. The
  sign-in and unlock screens get a close button, and a lock no longer pops
  every page, which would close the gate's own page; the app closes its
  other pages itself.

### Unlock: offline and biometrics

`ZtUnlockScreen` works offline: `AccountService.unlock` keeps the device's
copy of the (sealed) key row and uses it when Supabase doesn't answer within
`onlineTimeout`. When the user turns on **Unlock with biometrics** in
`ZtSettingsPage`, the DEK is kept in the Android Keystore / iOS Keychain
behind strong biometrics, and the unlock screen prompts for it on open.
Enrolling a new fingerprint or face drops the key; the password still works.
Signing out or deleting the account removes both copies.

Each app needs, once:

- Android: `MainActivity` extends `FlutterFragmentActivity`, and
  `minSdkVersion` is at least 28.
- iOS: `NSFaceIDUsageDescription` in `Info.plist`.

### Sign in once per phone (S-2)

When another Zero-Trust app on the phone is signed in, `ZtSignInScreen`
shows **Sign in with ZT Notes** (or "with another ZT app" and a list), and
`ZtUnlockScreen` shows **Unlock with ZT Notes**. Tapping it opens that app,
which asks "Sign in to ZT Calendar?", then for the fingerprint or the
password (`ztConfirmIdentity`), and sends back the account's data key and,
to sign in, a one-time sign-in token from the `sign-in-handoff` edge
function. The asking app then has a session of its own; neither app signs
the other out. Accounts from before the core keep their old key
(`legacyDek`).

How it stays private: the request carries a fresh random secret and the
answer is sealed (AES-256-GCM) with a key derived from it. Requests and
answers go over the apps' launch intents, only between apps signed with the
same key (`PackageManager.checkSignatures`); the answer always goes to the
app named as the asker. A made-up request can only make an app ask its
user; a made-up answer doesn't open. A session made this way doesn't count
as a password sign-in, so deleting the account or changing the email still
asks for the password.

Each app needs, once, the answering side around its first screen, inside
the `MaterialApp`:

```dart
MaterialApp(home: const ZtSignInHandoffScope(child: AppGate()))
```

The asking side needs nothing: the buttons appear on their own on Android
when a sibling app is installed. The Android part lives in this package
(`android/`, Java, registered by Flutter like any plugin); its manifest
lists every `ZtSuite` package under `<queries>` (a test keeps them in step).
Other platforms don't show the buttons.

### Auto-lock

The vault locks by itself; apps only call `touch()` on user input. It locks
after the delay the user picks under **Settings → Auto-lock** (Immediately,
1, 5 or 15 minutes, Never; `ZtAppConfig.autoLockAfter` until they pick):
after that long idle, and when the app comes back after that long in the
background (checked against the clock, since a suspended app runs no
timers). "Immediately" locks as soon as the app leaves the screen. The
choice is kept in secure storage, per install. Pass `onForgotPassword` to
`ZtUnlockScreen` to offer the reset flow there too.

**Never, even after closing the app** is an extra, opt-in choice for people
who find unlocking on every open a hassle (Phone, for example). Picking it
explains what it means, asks for the fingerprint or password, and then keeps
the DEK in the Android Keystore / iOS Keychain (`SessionKeyStore`;
`unlocked_this_device` on iOS). `ZtUnlockScreen` uses that copy to open the
vault without asking after the app is closed or the phone restarts (once the
phone itself is unlocked). Data stays encrypted at rest. It is only offered
on phones with a screen lock, and is dropped if the screen lock is removed.
"Lock now", sign-out, account deletion and picking any other choice remove
the kept key. The default and every other choice behave as before; apps need
no code change beyond moving their core pin.

### Links in account emails

`ZtEmailLinks` is the one listener for the links in account emails. Call it
once at startup, after `Supabase.initialize`:

```dart
unawaited(ZtEmailLinks.listen(
  // Optional: the app's own links (invites, otpauth), in order, until one
  // returns true.
  handlers: [ChatInviteLinks.take],
));
```

- A password-reset link (`https://zerotrust.bz/auth/<appId>/#token_hash=…&type=recovery`)
  signs in for recovery, and `ZtAccountGate` then shows the reset-password
  screen. A link that starts the app can finish this before any screen
  listens; `ztPasswordRecoveryProvider` still sees it
  (`ZtEmailLinks.recoveryPending`), so apps need no recovery provider of
  their own.
- Only `https` links to `zerotrust.bz/auth/` count; a badly encoded link is
  ignored. The same link arriving twice (start and stream) is used once,
  and a link that failed to sign in (no connection) works when opened again.
- `ZtEmailLinks.passwordResetFor(appId)` and `ZtEmailLinks.confirmed` are
  the addresses to pass to `ZtAccountGate`. The app keeps its App Links
  intent filter for `https://zerotrust.bz/auth/<appId>/`.
- On the web it does nothing; the Site URL is used.

Invite links (`https://zerotrust.bz/join/...`: a ZT Family circle, a ZT
Fitness challenge) usually arrive before the person has unlocked. On
Android the core keeps them until the app takes them:

```dart
ZtJoinLinks.instance.arrived.listen((_) => openWaitingInvites());
// Once unlocked, and on each `arrived`:
for (final link in await ZtJoinLinks.instance.take()) { ... }
```

Only `https` links to `zerotrust.bz/join` are kept, each once (a rotation
doesn't add it again). The app keeps its App Links intent filter for them
and needs no Android code of its own.

### Account safety

- **Email confirmation.** With "Confirm email" on in Supabase Auth,
  `signUp` throws `EmailConfirmationSent`; keys are created at the first
  sign-in after the user opens the link. Signing in before that throws
  `EmailNotConfirmed`, and `ZtSignInScreen` offers to resend the link. Pass
  the app's deep link as `ZtSignInScreen(emailRedirectTo: ...)`.
- **Sensitive actions re-check the password with the server**: changing
  the password, a new recovery key, and deleting the account. Exporting
  data asks for the fingerprint or password on the device
  (`ztConfirmIdentity`), whatever the auto-lock setting. The
  `delete-account` function also refuses a session whose last password
  sign-in is older than 10 minutes.
- **After a password change or a recovery**, every other device is signed
  out. A recovery also issues a new recovery key (the old one was just typed
  in), returned as `UnlockResult.newRecoveryKey`: show `ZtRecoveryKeyScreen`.

### Sign-in never sends the real password

Pre-core accounts still have their raw password as the Supabase password,
so the first sign-in after updating must send it once to upgrade. The client
does that only when `zt_needs_legacy_sign_in(email)` says the account is a
not-yet-upgraded pre-core one; any other failed sign-in stops there. Apply
the `core_v3_*` migrations (live since 2026-10-22) before shipping, or
pre-core accounts can't upgrade.

The same migration guards `profiles`: key material can't be erased or
downgraded, and every replaced key row is kept in `profile_key_history`
(owner read-only, newest 50) so a bad write can be rolled back.

### Opening the app's store after unlock

Most apps open their own store when the vault unlocks, and show their home
only once it is open. `ZtOpeningHome` does that: a spinner (or the app's own
`loading` screen) while it opens, then `home`. If opening fails, it says why
with a Try again button that opens it again. A vault that locks while the
store is opening is not a failure; the gate takes over.

```dart
ZtAccountGate(
  home: (_) => ZtOpeningHome(
    opening: vaultRepositoryProvider, // any FutureProvider
    errorText: (context, error) =>
        context.l10n.cantOpenContacts(ztErrorMessage(error)),
    home: (_) => const HomePage(),
  ),
)
```

### Sync

Add the encrypted SQLite build to the app's `pubspec.yaml` once:

```yaml
hooks:
  user_defines:
    sqlite3:
      source: sqlite3mc
```

Then the core runs sync for the app. While the vault is unlocked,
`ztSyncControllerProvider` opens the account's encrypted local store, syncs
on unlock, on resume, 2 s after edits and every 5 minutes, retries with
backoff after failures, and applies other devices' changes live:

```dart
final sync = ref.read(ztSyncControllerProvider.notifier);
await sync.save(note.id, note.toJson());   // pushed shortly after
await sync.delete(note.id);
final store = await ref.read(ztLocalStoreProvider.future) as ZtLocalStore;
final notes = await store.liveItems();     // store.changes to refresh
ref.watch(ztSyncControllerProvider);       // SyncStatus: lastSyncedAt,
                                           // error, rejected, conflicts
```

`ZtSettingsPage(showSyncStatus: true)` shows the shared "Synced 2 min ago"
row. Keep a provider listening to `ztSyncControllerProvider` (the app's root
widget, for example) so sync runs while the app is open.

- **Local store** (`ZtLocalStore`): one SQLite file per account, encrypted as
  a whole (ChaCha20-Poly1305) under a key derived from the app key, so item
  text, ids and timestamps are unreadable while locked. It closes when the
  vault locks. A file the key can't open is renamed `.unreadable-<time>` and the
  store re-syncs. Apps with their own store override `ztLocalStoreProvider`
  with any `LocalItemStore`.
- **Device id** (`ztDeviceIdProvider`): random per install, kept in secure
  storage.
- **Rows**: every item is its own encrypted, signed row in `vault_items`;
  conflicts are last-writer-wins, and the losing local edit is kept in
  `SyncStatus.conflicts` so the app can offer to restore it.
- **Edit times** come from a hybrid logical clock: never earlier than any
  version the device has seen, so a phone whose clock is behind still wins
  with a later edit. The server skips writes dated more than 10 minutes
  ahead of its own time; they stay dirty and go up once that time arrives.
- **Pulls** reach back 30 s behind the last high-water mark, so rows that
  committed out of order aren't missed.
- **Unreadable rows** (bad signature, failed decryption) are listed in
  `SyncStatus.rejected` and retried on every sync; the status row says so.
- **Uploads** go 200 rows per request.

To drive sync by hand instead, build `ItemSyncEngine.fromVault(...)` and call
`sync()`, `startLive()` and `close()` yourself.

### Typed collections

Each kind of item an app keeps is a `ZtCollection<T>`; several share the
app's store, told apart by the item's `kind`:

```dart
final notes = ZtCollection<Note>(
  kind: null,            // the app's default: items with no kind
  version: 2,            // schema version this build writes
  fromJson: (id, json, updatedAt) => Note.fromJson(id, json, updatedAt),
  toJson: (n) => n.toJson(),   // every field, null for cleared ones
  idOf: (n) => n.id,
  upgrade: (json, from) => {...json, 'pinned': false},  // 1 -> 2
);
final notebooks = ZtCollection<Notebook>(kind: 'notebook', ...);

notes.watch(store);                     // Stream<List<Note>>
await notes.save(sync, store, note);    // synced to every device
await notes.newerItems(store);          // "Update the app to see N items"
```

For a provider, `ztWatchCollection(ref, notes)` watches the unlocked vault's
store (one read on a test's in-memory store, which reports no changes);
`notes.watchAny(store)` does the same for a store in hand.

An item that is one per name (a day's totals, a call in the history) needs
the same id on every device without showing the name to the server:
`ZtItemIds.keyed(idKey, 'day:2026-11-09')`, with the key from
`ZtItemIds.deriveKey(appKey, 'zt/<app>/item-id/v1')`. A plain hash of the
name would let the server test guesses.

For simple questions and notices, `ztConfirm(context, title:, body:,
action:, destructive:)` and `ztShowSnack(context, text)` look the same in
every app.

### Sharing between Zero-Trust users (shared spaces)

A *space* is a set of items several accounts share: a child in Meds, later a
shared notebook, list or calendar. The server sees only who belongs to which
space and sealed, signed rows; names, keys and content stay encrypted.

```dart
final spaces = ref.read(ztSpacesProvider.notifier);
final space = await spaces.create(myName: 'Dana');           // you are admin
await spaces.save(space.id, 'child', {'kind': 'child', ...}); // synced to all

// Invite: share the link, or show link.qrData as a QR code.
final link = await spaces.invite(space.id, role: SpaceRole.member);

// On the other phone (link pasted or scanned):
final join = await spaces.answer(SpaceInviteLink.parse(text), myName: 'Grandpa');
// join.verificationCode, e.g. "4821 0937"

// Back on the admin's phone, after both read out the same code:
final pending = await spaces.pendingJoins(space.id);
await spaces.confirm(pending.single);   // or revokeInvite(...) if it differs

await spaces.remove(space.id, userId);  // new key for everyone else
ref.watch(ztSpacesProvider)             // spaces, their stores and status
```

- Read a space's items from `entry.space!.store` (a `ZtLocalStore`; use a
  `ZtCollection` on it like on the app's own store).
- Mark what only admins may write with `ztSpacePolicyProvider`
  (`SpacePolicy(adminOnlyKinds: {...})`).
- Every member holds every key epoch they were given, so history stays
  readable; a removed member gets nothing written after their removal.
- Invite links look like `https://zerotrust.bz/join#zt1.<app>.…`; register
  that link (or let users paste it) in the app.

#### One family space for the whole suite (S-10)

The ZT Family circle (a space with app `family`) is the family space of
every app. ZT Family creates it and handles members and invites; any other
app opens the same circle and keeps its family items there, and ZT
Family's hub lists them together.

```dart
// Any app: the circles this account belongs to, kept in sync.
final family = ref.watch(ztFamilySpacesProvider);
final circle = family.entries.firstOrNull;

// Save a family item: id "<app>/<kind>/<id>", app-qualified kind, and a
// summary the hub can show without knowing the app's model.
await ref.read(ztFamilySpacesProvider.notifier).save(
  circle!.info.id,
  ZtFamilySpace.itemId('calendar', 'event', event.id),
  ZtFamilySummary(title: event.title, kind: 'calendar.event', at: event.start)
      .addTo({'kind': 'calendar.event', ...event.toJson()}),
);

// Read only your own items back.
final mine = (await circle.space!.store.all())
    .where((i) => ZtFamilySpace.belongsTo(i.itemId, 'calendar'));
```

- Everyone checks the circle with `ZtFamilySpace.policy` (ZT Family's rules:
  only admins write `family.circle`, only a member writes `family.me/<id>/…`).
  Change it only in Core, so all apps agree.
- How to trust the circle travels between the account's apps in its *suite
  notes* (`vault_items` app `suite`, sealed and signed under a key every app
  of the account derives: `VaultUnlocked.suiteKey`). ZT Family copies its
  notes there (circles from before S-10 too, the next time it opens them);
  another app copies them into its own synced store the first time, so it
  opens the circle offline afterwards.

#### Sharing screens (`packages/zt_sharing_ui`)

The screens on top of `ztSpacesProvider`, the same in every app. A separate
package, so apps that don't share don't get the camera permission the QR
scanner needs. Pin it to the same commit as `zero_trust_core`:

```yaml
zt_sharing_ui:
  git: { url: https://github.com/EdoSag/Zero-Trust-Core.git, path: packages/zt_sharing_ui, ref: <sha> }
```

```dart
final name = await ztAskSharingName(context, ref, title: 'Share “Trip”');
final space = await ref.read(ztSpacesProvider.notifier).create(myName: name!);
ZtSpacePage.open(context, spaceId: space.id, title: 'Trip', inviteNow: true);
ZtJoinSpacePage.open(context, initialLink: link);   // from a pasted/opened link
ZtJoinRequestCards(titleOf: (spaceId) => ...);      // on the home screen
```

`ZtSpacePage` lists members (owners first; owners can make owner, make
member, remove), people waiting to join, Invite, Leave and Delete for
everyone; a person who answered but isn't let in yet sees the code to
compare. `ZtInvitePage` makes a one-person invite (optionally as owner, once,
for 7 days) with a QR code, Copy and Send. `ZtJoinSpacePage` refuses links for
another app. The name others see is remembered in the account's own store
(`ztSharingNameProvider`). Text comes from `ZtSharingStrings` (English and
Hebrew, by the app's locale); the app's name comes from
`ZtAppConfig.displayName`.

What an app adds of its own (ZT Calendar, ZT Meds):

```dart
ZtSpacePage.open(context,
    spaceId: id, title: name,
    settings: (context, entry) => [/* own colour, busy times, rename */],
    note: l.sharedPrivacyNote,
    onChanged: () => ref.read(sharedRevisionProvider.notifier).bump(),
    onLeft: ({required deleted}) => forgetMyChoice(id));
ZtJoinSpacePage.open(context,
    scan: (context) => scanInviteQr(context),          // the app's scanner
    readName: (ref) async => (await ref.read(meProvider.future)).name,
    saveName: (ref, name) => saveMyName(ref, name),
    onJoined: (_) => bump());
```

An app keeps its own words for some strings ("Admin", "Caregiver") by
extending `ZtSharingStrings` with `ZtSharingStrings.from(base)` and putting
`ZtSharingStringsScope(strings: (context, base) => MyWords(context.l10n, base))`
in `MaterialApp.builder`, so dialogs see it too.

`ztAskName(context, title:, label:, hint:, action:, maxLength:)` asks for a
name (a shared list's, album's, book's or team's): trimmed, never empty, null
when cancelled. `ztAskSharingName` uses it for the name the others see.

`ZtShareOutPage` hands one thing out of the app (ZT Meds' Medical ID for ZT
Phone, ZT Fitness' report): the app's choices (`ZtPickOne`, `ZtPickMany`), a
notice of what leaves and how, and one button that runs one press at a time;
nothing leaves before it, going back shares nothing.

Family circles (S-10), for every app that keeps items in ZT Family's
circle:

```dart
ref.watch(ztFamilyCirclesProvider);      // open circles: name, members, items
ref.watch(ztFamilyLoadingProvider);      // until they are read
final publisher = ref.read(ztFamilyPublisherProvider);
await publisher.save(circleId, ZtFamilySpace.itemId('calendar', 'event', id), json);
await publisher.publish(ZtFamilyPublication(
    app: 'tasks', want: (circle) => itemsFor(circle.spaceId, circle.myUserId)));
```

Locked, the circles are empty (without opening the family spaces) and
nothing is written; a run stops before its next write when the vault locks.
Every write here bumps `ztFamilyRevisionProvider`, so the circles are read
again at once, offline too. `publish` saves only what changed, removes only
this account's items (or what the app's `mayDelete` allows), and runs one at
a time: asked while one runs, only the newest waiting one runs after it.

#### QR scan page (`packages/zt_qr_scan`)

One scan page for every app that reads a QR code with the camera (Assist,
Authenticator, Calendar, Contacts, Fitness, Meds, Messages, Wallet). The
app passes a reader; the page pops with the first code the reader takes and
keeps scanning, with a message, on any other. A refused camera gets a
message and a Try again button. A separate package, so only apps that scan
ask for the camera.

```dart
final link = await ZtQrScanPage.open<String>(context, accept: (code) {
  SpaceInviteLink.parse(code.text); // a FormatException keeps scanning
  return code.text;
});
final text = await ztReadQrFromPicture(bytes); // a picture the app picked
```

See the package's README for the options and what an app changes when it
moves.

### Reading another app's items (`packages/zt_suite_items`)

Some apps show a sibling's items: ZT Phone and ZT Messages read ZT Contacts,
ZT Quests reads ZT Tasks, ZT Calendar reads Notes, Tasks and Contacts. The
package does the part every one of them repeated: derive the sibling's key at
unlock and zero it on lock, keep a separate encrypted copy of its items
(`<reader>_<app>`, such as `phone_contacts`, so the copy already on a phone
carries over), keep it up to date, and make sure the reader never uploads to
the sibling. Pin it to the same commit as `zero_trust_core`:

```yaml
zt_suite_items:
  git: { url: https://github.com/EdoSag/Zero-Trust-Core.git, path: packages/zt_suite_items, ref: <sha> }
```

```dart
final contactsKeyProvider =
    NotifierProvider<ZtSiblingKeys, Map<String, Uint8List>>(
        () => ZtSiblingKeys({'contacts'}));

// Where the app unlocks its own vault, with the account key:
await ref.read(contactsKeyProvider.notifier).deriveFrom(dek);

final contactsMirrorProvider = FutureProvider<ZtSiblingMirror>((ref) =>
    openSiblingMirror(ref,
        reader: 'phone',
        appId: 'contacts',
        key: ref.watch(contactsKeyProvider)['contacts']));

final mirror = await ref.watch(contactsMirrorProvider.future);
mirror.watch();        // the live items, again after every change
mirror.lastRefreshOk;  // null until the first pull, then true or false
```

The engine runs on a `ReadOnlySyncBackend`, so an upload throws instead of
reaching the account. `writable: true` is only for an app that writes the
sibling's items itself (ZT Calendar creating a note). A copy the key can't
read is moved aside and pulled again; deleting it loses nothing.

The items themselves have typed readers, so every app reads a sibling's JSON
the same way (and keeps reading it when a newer version adds fields):

| Reader | Items | Notes |
| --- | --- | --- |
| `SuiteTask`, `SuiteTaskList` | ZT Tasks | `isLive` leaves out archived and trashed tasks; `hasTime`; `newJson` and `completedJson` write what ZT Tasks writes |
| `SuiteNote` | ZT Notes | `isLive` leaves out archived, locked and trashed notes; `newJson` |
| `SuiteContact` | ZT Contacts | one naming rule (display name, first and last, company, email, phone); trashed contacts skipped; birthdays with or without a year |
| `SuiteEvent`, `SuiteEvents.between` | ZT Calendar | repeating events expand in their own time zone, keep all-day lengths in days, and leave out changed occurrences; `RecurrenceRule` is ZT Calendar's, from `packages/zt_recurrence` (re-exported) |
| `CameraMedia`, `CameraAlbum` | ZT Camera vault backup | with `cameraMediaCollection` and `cameraAlbumCollection` |

```dart
final tasks = [
  for (final i in await mirror.read())
    if (SuiteTask.fromItem(i.itemId, i.json) case final t? when t.isLive) t,
];
final title = task.displayTitle(l10n.untitledTask); // the reader's language
final week = SuiteEvents.between(events, now, now.add(const Duration(days: 7)));
```

### Alarms and background jobs (Android)

`ZtAlarms` sets exact alarms by the app's own id. They fire while the app is
closed or locked and come back after a restart or an app update: the core
keeps each one on the phone, encrypted with a Keystore key, and sets it
again. When one fires it does what the app chose:

```dart
await ZtAlarms.instance.schedule(ZtAlarm(
  id: callBack.id,
  at: callBack.at,
  payload: callBack.id,
  action: ZtAlarmAction.notify(ZtNotification(
    channelId: 'call_backs',              // the app's own ids, unchanged
    channelName: l10n.callBackChannel,
    id: 5000 + (ZtAlarms.javaHashCode(callBack.id) & 0xffff),
    title: l10n.callBackReminder(name),
    publicTitle: l10n.callBackChannel,    // all the lock screen shows
    importance: ZtNotificationImportance.high,
    category: ZtNotificationCategory.reminder,
  )),
));
ZtAlarms.instance.opened.listen((_) async {
  for (final tap in await ZtAlarms.instance.takeOpened()) { ... }
});
```

- `ZtAlarmAction.notify` posts a notification (with up to three buttons
  that broadcast to the app's own receivers); `ZtAlarmAction.broadcast`
  sends the app's own action to the app's own receiver, for work that must
  happen in Android code at once (send the text, start ringing);
  `ZtAlarmAction.runDart` runs a Dart entrypoint in the background (see
  below). A running app also hears every alarm on `fired`.
- `timing`: `exact` (on the minute once "Alarms & reminders" is allowed,
  otherwise a few minutes late at most), `alarmClock` (Android's alarm
  clock API, shown as the next alarm) or `inexact`. `exactState()`,
  `openExactSettings()` and `markExactAsked()` ask for "Alarms & reminders"
  once, as ZT Phone does. An alarm whose time passed while the phone was
  off fires right after the restart; `fired` and the broadcast carry both
  times, so the app decides what a late alarm still does.
- `beforeUnlock: true` keeps the alarm in device-protected storage, so it
  rings before the first unlock after a restart (ZT Clock).
- `cancel(id)`, `cancelAll()` (signing out) and `list()`.
  `setRestartReceiver` names an app receiver that hears each restart, for
  an app that also works out alarms of its own.

`ZtJobs` runs a Dart entrypoint once or every so often when its conditions
hold, on Android's JobScheduler (no WorkManager in every app):

```dart
await ZtJobs.instance.schedule(const ZtJob.periodic(
  name: 'zt_mail_new_mail_check', entrypoint: 'newMailCheck',
  every: Duration(minutes: 15),
  constraints: ZtJobConstraints(network: ZtJobNetwork.connected),
  backoff: ZtJobBackoff.linear, backoffDelay: Duration(minutes: 15),
));

@pragma('vm:entry-point')            // in lib/main.dart
Future<void> newMailCheck() async {
  WidgetsFlutterBinding.ensureInitialized();
  DartPluginRegistrant.ensureInitialized();
  try {
    final run = await ZtBackground.instance.run();
    ...
    await ZtBackground.instance.notify(ZtNotification(...));
  } finally {
    await ZtBackground.instance.finish();   // or finish(retry: true)
  }
}
```

`ZtExistingJob.keep` (the default for a periodic job) leaves a waiting job
alone, so opening the app doesn't push it back; `ZtJob.once` replaces. A
run ends at `finish` or after its `timeout` (at most 9 minutes). Android
code the background needs (an app's own channels) is set up with
`ZtBackgroundEngine.setSetup(...)` in the app's `Application.onCreate`.

**Permissions.** The core's manifest adds no permission, so an app that
doesn't use alarms or jobs is unchanged; its new receivers are off until
the app sets its first alarm. An app that uses them declares, in its own
`AndroidManifest.xml`:

- `RECEIVE_BOOT_COMPLETED`: alarms come back after a restart, and jobs are
  kept over one. Without it, alarms come back when the app is next opened
  and jobs must be scheduled again then.
- `SCHEDULE_EXACT_ALARM` (asked of the person on Android 12+, as ZT Phone
  and Messages do) or `USE_EXACT_ALARM` (alarm clock and calendar apps
  only, as ZT Clock does): alarms on the minute.
- `POST_NOTIFICATIONS`, and `USE_FULL_SCREEN_INTENT` for `fullScreen`.

A notification icon named in `smallIcon` is found by name, so keep it from
resource shrinking (`tools:keep="@drawable/ic_notification"` in
`res/raw/keep.xml`). The extras an app's receiver reads are
`bz.zerotrust.extra.ALARM_ID`, `ALARM_PAYLOAD`, `ALARM_AT`,
`ALARM_FIRED_AT`, `ALARM_NOTIFICATION_ID`, `ALARM_BUTTON` and
`ALARM_RESTART_REASON` (`ZtAlarms.EXTRA_*` in Java). Job ids are taken
from 0x5A540000 to 0x5A54FFFF.

### Place reminders (`packages/zt_places`)

"Remind me when I arrive at / leave a place", watched by the phone itself
(Android's `LocationManager` proximity alerts; no Google Play services, no
map tiles, no address search), so the location never leaves the phone. A
separate package, so only apps that use it ask for location.

```dart
final places = ZtPlaceRemindersAndroid();       // ZtPlaceRemindersFake in tests
final choice = await ZtPlacePickerPage.show(context,
    reminders: places, savedPlaces: myPlaces, newId: newUuid);
await places.sync([
  ZtPlaceReminder(id: '$noteId@$setAt', place: choice!.place,
      trigger: choice.trigger, title: note.title, payload: noteId),
], style: const ZtPlaceNotificationStyle(
    channelId: 'place_reminders', channelName: 'Place reminders'));
places.events.listen((e) { /* fired, done, tap: e.payload */ });
await places.collect();                         // on unlock and resume
```

Keep reminders and "My places" in the app's own encrypted store and pass
the full list to `sync` whenever it changes. iOS is not built yet.

### Reminders (`packages/zt_reminders`)

The local notifications part every reminding app repeated, on
flutter_local_notifications 23: `initialize` sets the phone's time zone
once and keeps the tap that launched the app, `createChannels` takes the
app's own channel ids and names, `requestPermission` asks for notifications
(and exact alarms when wanted), and `sync` makes the phone's pending
reminders exactly the app's list, one sync at a time, with sign-out
(`cancelAll`) stopping a running one. A separate package, so only apps that
remind carry the plugin.

```dart
final reminders = ZtReminders.forThisPlatform(); // ZtMemoryNotifications in tests
await reminders.sync([
  ZtReminder.at(id: ztReminderId(key), at: due, title: title,
      payload: noteId, channel: noteChannel, exact: true),
  ZtReminder.repeating(id: 1010, repeat: const ZtRepeat.daily(22, 0),
      title: l.bedtimeSoon, channel: sleepChannel),
]);
for (final tap in reminders.takeTaps()) { /* tap.payload, tap.action */ }
```

Notification ids and channel ids stay the app's own; see the package's
README for moving an app.

### Ask ZT Assist (`packages/zt_assist`)

ZT Assist holds the suite's AI model and runs it on the phone. Any other
Zero-Trust app can hand it a text and get the answer back piece by piece.
The text goes from one app to the other on the same phone and nowhere
else. A separate package, so only apps that use it can see ZT Assist.

```dart
final assist = ZtAssist.instance;               // FakeZtAssist in tests
if (!await assist.isInstalled()) return;        // or offer ZtAssist.installUrl
final answer = assist.ask(const ZtAssistRequest(
    task: ZtAssistTask.summarize, text: noteText));
await for (final event in answer) {
  switch (event) {
    case ZtAssistChunk(:final text): shown += text;
    case ZtAssistDone(:final truncated): /* say so when only the start was read */
  }
}
```

`run` gives the whole answer at once. A failure arrives as a
`ZtAssistException` whose `error` says what to tell the user (not
installed, no model downloaded yet, ZT Assist needs an update, out of
memory). Cancelling the subscription stops the model. The wording of each
job lives in ZT Assist, so it improves for every app with one update of
ZT Assist. Only apps signed with the suite's key are answered, and the
package only talks to a ZT Assist signed with that key. Android only.

Quick add: `ZtAssistTask.quickAdd` reads a typed line ("dentist tomorrow at
9, remind me an hour before") into JSON, and `ZtAssistQuickAdd.fromAnswer`
checks it: a day that does not exist or is past, a time the line gives no
reason for and a place the line does not name are dropped. An app keeps its
own reading of the line and puts the two together: the day from its own
reading where it found one (code counts days exactly), the title, time,
length, reminder and place from ZT Assist where it has one. The result is
shown before anything is saved.

```dart
final answer = await assist.run(
    ZtAssistRequest(task: ZtAssistTask.quickAdd, text: line));
final read = ZtAssistQuickAdd.fromAnswer(answer, text: line, now: DateTime.now());
if (read == null) { /* not understood: keep the app's own reading */ }
```

### ZT Assist actions (`packages/zt_actions`)

ZT Assist turns a sentence like "add milk to my shopping list" into one
action and hands it to the app that owns the data. The app checks the
details again, shows its own filled preview and saves only after the
user's tap: ZT Assist never writes another app's data. `ZtActionCatalog`
is the shared list of actions, with the details each one takes and how
they are checked. A separate package, so the main package and the desktop
builds stay as they are. Android only.

An app that takes actions adds an intent filter and two meta-data lines to
its main activity (which must not be `singleTask` or `singleInstance`):

```xml
<intent-filter>
    <action android:name="bz.zerotrust.action.RUN"/>
    <category android:name="android.intent.category.DEFAULT"/>
</intent-filter>
<meta-data android:name="bz.zerotrust.actions" android:value="tasks.add,tasks.complete"/>
<meta-data android:name="bz.zerotrust.actions.protocol" android:value="1"/>
```

Then, after the normal unlock:

```dart
final call = await ZtActions.instance.incoming();   // FakeZtActions in tests
if (call == null) return;                            // opened the usual way
final spec = ZtActionCatalog.byId(call.action);
if (spec == null || call.protocol > ZtActionContract.protocol) {
  await ZtActions.instance.answer(const ZtActionResult(ZtActionStatus.needsUpdate));
  return;
}
final check = spec.check(call.values);   // drops anything wrong
// Show the app's own filled preview with check.values. On Save:
await ZtActions.instance.answer(const ZtActionResult(ZtActionStatus.done,
    message: 'Added to Shopping'));      // closes the screen, back to ZT Assist
```

Only ZT Assist (`dev.sagron.zerotrustassist`), signed with the suite's
key, can hand an action over; the plugin checks the caller when the screen
is created and closes it otherwise. ZT Assist hands actions only to apps
signed with its own key. Questions ("what's on tomorrow") need no code in
the app: ZT Assist reads its own read-only copy, once the user allows it
per app.

### Pick for the keyboard (`packages/zt_keyboard_pick`)

ZT Keyboard's "Insert from ZT apps" key, its card and code chips, ZT
Browser's "Fill card" and ZT Time linking an entry open another Zero-Trust
app with `bz.zerotrust.action.PICK_TEXT`. The user unlocks that app as
usual and taps what to hand over; only that text goes back. The package
holds the Android side (who may ask, the request, the answer) and
`ZtPickPage`, which each app fills with its own items. Android only.

The app's main activity keeps its `PICK_TEXT` intent filter and calls
`ZtKeyboardPick.onCreate(this)` from `onCreate`, after `super.onCreate`:
Android names the asking app only for a screen started for a result, and
only the screen's creation is sure to be that request. A pick that arrives
later (`onNewIntent`) is ignored (`ZtKeyboardPick.isPick(intent)`). Once
unlocked, `ztTakeKeyboardPick(context, (request) => ZtPickPage(...))` shows
the page and answers with what was tapped. See the package's README.

**One check, one list.** Every app trusts another only when it is signed
with the same key: `bz.zerotrust.core.ZtSameSigner` (`matches`,
`isSibling`, `matchesUid`, `trustedCaller`) is that check, for apps and the
core's plugins, with `PackageManager.checkSignatures` and nothing looser.
`ZtIntents` (Java `bz.zerotrust.core.ZtIntents`, Dart `ZtIntents`) lists the
actions, categories, extras and meta-data names the apps use with each
other; a name there is never changed.

### Attachments

```dart
final files = await ref.read(ztAttachmentsProvider.future);
final photo = await files.put(bytes, mimeType: 'image/jpeg');
note = note.copyWith(images: [...note.images, photo.toJson()]);  // ref in the item
final shown = await files.read(ZtAttachmentRef.fromJson(json));
await files.delete(ref);   // when the item or image is removed
```

Each file has its own key, stored in the item (so only the account can read
it), and is encrypted in authenticated chunks before it leaves the device.
Wrap pickers in `whileShowingSystemUi` so auto-lock doesn't fire while the
picker is open.

### Crash reports (opt-in)

Off by default. When the person turns them on (Settings → Security → Crash
reports), uncaught errors become short reports that carry the app and
version, the platform, the UTC date, the error class, a scrubbed message
for programming errors only, and `package:` stack frames. Never: user
content, error messages from exceptions (they can quote input), account,
email, device id or model, locale, time of day, file paths. The person can
read each report exactly as it would be sent, copy it or delete it.

```dart
final crashes = ZtCrashReporter(
  appId: 'notes',
  appVersion: packageVersion,
  // The suite's own destination: the `crash-report` edge function on the
  // same Supabase project the app signs in to. No key or token is sent.
  sink: ZtHttpCrashReportSink.supabase(supabaseUrl),
);
crashes.install(); // before runApp
await crashes.load();
runApp(ProviderScope(overrides: [
  ztCrashReporterProvider.overrideWithValue(crashes),
  // ...
], child: const App()));
```

Without a sink the choices are Off and "Keep on this phone" (read and
copy). With one, "Ask me before sending" and "Send automatically" appear;
call `maybeAskToSendZtCrashReports(context, crashes)` after unlock to offer
sending saved reports. `ZtHttpCrashReportSink` posts the JSON to any
endpoint without an account token.

Where they go: `supabase/functions/crash-report` checks each report (only
the fields above, printable text, sizes, a day in the last 60 days) and
calls `zt_record_crash_report`, which merges reports of the same bug, app
version and day into one counted row of `public.zt_crash_reports`. Only the
owner can read it; `public.zt_crash_groups` lists one row per bug. Rows are
deleted after 90 days, and at most 5,000 new rows a day are taken (past
that the function answers 503 and phones keep their reports). Deploy with
`supabase functions deploy crash-report --no-verify-jwt`.

### App updates (APKs from GitHub)

Builds installed from GitHub releases (`--dart-define=ZT_CHANNEL=direct`,
Android) check for a newer release themselves; store builds never do.

- On launch, at most once a day and once per version, the sign-in and
  unlock screens show "Update available" with the release notes. Settings ›
  About has the same row (tap to update or check again), a switch to turn
  the daily check off, and "Get updates with Obtainium".
- The check is one anonymous request to
  `api.github.com/repos/<repo>/releases/latest`; nothing about the person is
  sent. "Download" opens the signed APK in the browser, which hands it to
  Android's installer. Android only installs it over the app when it is
  signed with the same key, so a swapped file can't replace the app.
- The repository defaults to `EdoSag/<display name with dashes>`
  ("Zero-Trust Notes" -> `EdoSag/Zero-Trust-Notes`); pass
  `ZtAppConfig(releaseRepo: ...)` when it differs.

### Look and feel

`ZtThemeBuilder` gives every app the same theme: brand indigo, the app's
accent from `ZtSuite`, remembered light/dark/system, and optional wallpaper
colours. `ZtBrandMark(app: ZtSuite.notes)` is the app mark; `ZtSpacing` the
spacing steps. Settings shows "How your data is protected" and the other
Zero-Trust apps (`showOtherApps`).

### Tablets and foldables (S-11)

Every shared screen (settings, change email, recovery key, data protection,
plans, crash reports, sharing pages) keeps its content readable on wide
windows: `ZtReadableListView` centres it at most 720 dp wide (forms 560 dp)
while scrolling still works across the whole window. For an app's own
screens:

```dart
ZtWindowClass.of(context)            // compact < 600 <= medium < 840 <= expanded
ZtReadableListView(children: [...])  // instead of ListView for lists and forms

// List and detail: side by side on a tablet, one pane each side of the
// hinge on an open book-style foldable, list only on a phone.
ZtTwoPane(list: notesList, detail: selected ?? const PickANote());
if (!ZtTwoPane.showsBoth(context)) Navigator.push(...);  // phone: own page
```

`ZtTwoPane` follows the reading direction (in Hebrew the list is on the
right) and never puts content under the hinge (`ZtLayout.verticalHinge`).

### Data from before the core

Accounts upgraded from a pre-core app version unlock with
`VaultUnlocked.legacyKey`, the key the old data was encrypted with. Move
that data across once per device, then the key is dropped:

```dart
await ref.read(ztSyncControllerProvider.notifier).importLegacy([
  LegacyImporter(
    source: 'notes-drive-v1',
    read: (legacyKey) async => [
      for (final old in await readOldNotes(legacyKey))
        LegacyRecord(itemId: old.id, json: old.toJson()),
    ],
  ),
]);
```

It syncs first and never replaces an item that already exists (another
device may have imported and edited it), so use the old record's own id.
A failure leaves the import to run again on the next call.

## Web and desktop

The same core builds for the web (any modern browser) and for Windows, macOS
and Linux, with the same zero-trust model: keys are derived and used only in
the browser or on the computer, and the server only ever sees ciphertext.

What is different off the phone:

- **Local store on the web.** `ZtLocalStore` uses SQLite3 Multiple Ciphers
  compiled to WebAssembly and keeps the same encrypted file in the browser's
  IndexedDB, so the browser only holds ciphertext and the vault unlocks
  offline after the first sync. The app must ship the WebAssembly file:

  ```sh
  path/to/Zero-Trust-Core/tool/fetch_sqlite3mc_wasm.sh web/
  ```

  (pinned version and checksum; set `ztSqliteWasmUrl` if it lives elsewhere).
  A store the key can't open is deleted and re-synced, since browsers can't
  rename it aside.
- **One tab at a time.** An account's store can be open in only one browser
  tab (Web Locks); a second tab gets `LocalStoreInUse` ("already open in
  another tab"), so two tabs can't overwrite each other's changes.
- **Build web apps with `--no-web-resources-cdn`**, so the Flutter engine is
  served from the app's own site rather than fetched from Google's CDN.
- **Biometric unlock is Android and iOS only.** Only there is the stored key
  gated by biometrics in hardware; on desktop and the web
  `SecureBiometricKeyStore.isAvailable()` is false and the password unlocks.
- **Attachments on the web** (sealed files plus waiting uploads and deletes)
  are kept in a `DatabaseAttachmentCache` in IndexedDB, so ones added offline
  survive a reload.
- **Export my data on the web** downloads the zip through the browser;
  `onDataExported` is only called on devices.
- **Web kit.** `tool/apply_web_kit.sh <app>/web --name ... --supabase-url ...`
  writes the page every web app ships: `index.html` with a strict Content
  Security Policy (scripts only from the app's own site plus WebAssembly;
  network only to the app's site and the account server), a loading screen,
  `manifest.json` so the app installs from the browser, a `_headers` file
  for hosts that send response headers (Cloudflare Pages), and the pinned
  `sqlite3mc.wasm`. Run it again when the kit changes.
- **Fonts from the app's own site.** Flutter on the web downloads Noto fonts
  from Google Fonts for any script the app's font lacks, Hebrew and emoji
  included. The kit's `flutter_bootstrap.js` points that at
  `fallback-fonts/` on the app's site instead; fill it after each build:

  ```sh
  flutter build web --no-web-resources-cdn
  path/to/Zero-Trust-Core/tool/fetch_fallback_fonts.sh build/web
  ```

  (about 11 MB, fetched by the browser one script at a time, only when
  needed; `--with-cjk` adds Chinese, Japanese and Korean).
- **Deploying.** Apps call the reusable workflow
  `.github/workflows/web-deploy.yml` (usage in its header): it writes the
  kit, builds, fetches the fonts, publishes a `SHA256SUMS` of every file
  with the site, and on a release deploys to Cloudflare Pages, whose
  `_headers` support adds the response headers a `<meta>` policy can't
  (`frame-ancestors`, HSTS, COOP). Pull requests only build.
- **Hide what the platform can't do.** Read `ztCapabilitiesProvider`
  (`ZtCapabilities`): `homeScreenWidgets`, `scheduledNotifications`,
  `biometricUnlock`, `onDeviceSpeech`, `onDeviceTextRecognition`,
  `cameraScanning`, `phoneIntegration`, `shareSheet`. Ask for the feature,
  not the platform, and override the provider in tests.
- **Lock policy on the web.** The password is asked on every visit: nothing
  that opens the vault is kept once the page closes. Settings shows two
  rows only in a browser:
  - *Remember on this browser* (off by default). After a warning and the
    password, the DEK is kept in IndexedDB sealed with a **non-extractable**
    AES-GCM key the browser made (`WebSessionKeyStore`). Scripts of this
    site can ask the browser to unseal it; nobody can read the sealing key.
    It is weaker than a phone's hardware store, which the warning says.
    Lock now, sign-out and a timed auto-lock remove it.
  - *Sign out and remove data from this browser*, for shared computers:
    signs out, deletes every IndexedDB database and the site's storage
    (`ztWipeBrowserStorage`), then reloads the page.

`packages/zero_trust_core/example` is a small app that checks the encrypted
store on each platform; CI builds it for the web. Run it on Linux, Windows or macOS by hand (see its README); the Actions runners here cannot reach the Ubuntu package servers to install GTK.

## Android builds

Apps build their signed APK with the reusable workflow
`.github/workflows/android-apk.yml` (usage in its header): a short
`android-apk.yml` in the app calls it, pinned to a Core commit, and passes
its signing secrets. It writes `.env`, restores the release keystore (a pull
request gets a throwaway key, never the real one), fetches Gradle with
retries, runs the release checks, analyze and the tests, builds the APK and,
on a release, publishes it with the Google Play bundle as a GitHub Release
from a job of its own that alone may write. Steps that only one app needs go
in its hooks (`before-checks`, `after-tests`, `after-apk`, `after-bundle`,
`release-notes`); Gradle tasks belong in `after-apk`, because Gradle's
wrapper only exists after the first build. Apps with their own job layout
use the same steps one by one from `.github/actions/`: `write-env`,
`signing-key`, `gradle-fetch` and `publish-release`.

## Home screen widgets

Android widgets in every app use the shared look in
[`android-widget-kit/`](android-widget-kit/README.md): copy it in with
`android-widget-kit/apply.sh <app repo> <accent>`.

## Tests

An app's own tests use the core's fakes from
`package:zero_trust_core/testing.dart`: `FakeAccountBackend` (the account
server in memory; `FakeAccountBackendWithEvents` also reports sign-ins and
sign-outs), `FakeSyncBackend` (`vault_items` in memory, with the server's
guards) and `fastKdf`. Import it only from `test/`.

```bash
(cd packages/zt_crypto && dart pub get && dart test)
(cd packages/zt_scheduler && dart pub get && dart test)
(cd packages/zt_recurrence && dart pub get && dart test)
(cd packages/zt_quick_add && dart pub get && dart test)
(cd packages/zero_trust_core && flutter pub get && flutter test)
(cd packages/zt_sharing_ui && flutter pub get && flutter test)
(cd packages/zt_qr_scan && flutter pub get && flutter test)
(cd packages/zt_suite_items && flutter pub get && flutter test)
(cd packages/zt_reminders && flutter pub get && flutter test)
(cd packages/zt_keyboard_pick && flutter pub get && flutter test)
# Database: every migration plus the guard tests, on a plain Postgres 16
(cd supabase && psql -v ON_ERROR_STOP=1 -f tests/00_supabase_stub.sql \
  $(for f in migrations/*.sql; do echo -f "$f"; done) -f tests/key_guard_test.sql \
  -f tests/vault_items_test.sql -f tests/attachments_test.sql)
```

## Branches and releases

Work happens on `Dev`: pull requests target `Dev`, never `main`. A release is
one `Dev` → `main` pull request, tagged `vX.Y.Z` on `main` afterwards. Apps
depend on the core by the full commit a release tag points to; [CHANGELOG.md](CHANGELOG.md) says what an app must
change for each version. CI (`.github/workflows/ci.yml`) runs the tests above
with Flutter 3.47.9.

Never add `cryptography_flutter` to the core or an app: it breaks the key
derivation and sign-in fails.

## Support and security

- Help centre: [zerotrust.bz/help](https://zerotrust.bz/help/). Questions and
  account deletion: support@zerotrust.bz.
- Security problems: please report them privately to cyber@zerotrust.bz. What
  the encryption does and doesn't protect against is on
  [zerotrust.bz/security](https://zerotrust.bz/security/).
- [Privacy policy](https://zerotrust.bz/privacy/) and
  [terms](https://zerotrust.bz/terms/).

## Support the project

The Zero-Trust apps are free and open source, built by one developer. If they're
useful to you, you can sponsor the work on
[GitHub Sponsors](https://github.com/sponsors/EdoSag), once or every month.
Sponsoring is a thank-you, not a purchase: it doesn't unlock features or change
your account. More on [zerotrust.bz/support](https://zerotrust.bz/support/#sponsor).

## License

Copyright (C) 2026 Edo Sagron (https://zerotrust.bz)

Zero-Trust is open source under the [GNU Affero General Public License v3.0](LICENSE)
(AGPL-3.0-only), the same licence Signal uses.

- You may use, study, change and share the code, including in your own projects.
- If you share a changed version, or run it for other people over a network, you must
  publish your full source code under the same licence.
- This program comes with no warranty; see the licence for details.

Third-party libraries keep their own licences; every app built on this core lists them under
Settings > Open-source licences.

### Name and logo

The AGPL covers the code, not the brand. "Zero-Trust", "ZT", the app names and icons are
reserved. If you publish a fork, give it a different name and icon so nobody mistakes it
for an official Zero-Trust app.

### Servers

The official apps use the Zero-Trust servers. A fork must use its own backend (for
example its own Supabase project) and must not connect to the official servers.

### Contributing

Pull requests are welcome. By sending one you agree that your contribution is licensed
under the AGPL-3.0 and that the copyright holder may also license it under other terms,
including commercially. This keeps the project able to offer paid plans and other licences.
