# Changelog

Apps depend on the core by the full commit of a release tag
(`ref: <40-character sha>  # vX.Y.Z`; a tag can be moved, a commit cannot).
Upgrade notes list what an app must change.

## Unreleased (safety list backup)

### A backup of ZT Browser's safety list in the database

Migrations `20261231120000_safety_list_backup` and
`20261231123000_safety_list_backup_run_marker`, additive. No app change
needed: only ZT Browser's daily "Safety list" job uses them.

- **Every site name the phishing and malware list is built from is kept.**
  `zt_safety_hosts` holds one row per name with the first and last day a
  source listed it; a name that leaves the source stays. `zt_safety_runs`
  logs each run of the job. Only public site names are stored, nothing
  about who visits what.
- **A lost source no longer loses the list.** `zt_safety_record` takes a
  day's names and refuses a list that is empty or less than half as long
  as the previous good one; `zt_safety_latest` gives the names of the
  latest good run for the job to build from. `zt_safety_seed` loads a
  source's archive once.
- **Two runs on one day don't blur the list.** Each name carries the run
  that last listed it, so after a run by hand and the daily one the latest
  list is the second run's, not both together.
- **One role, four functions.** The job signs in as `zt_safety_writer`,
  which holds no grant on any table and may only call these functions and
  `zt_safety_source_failed`. The API roles reach neither the tables nor
  the functions. The role cannot sign in until the project owner sets its
  password by hand (`alter role zt_safety_writer login password '...'`).
- The phishing names come from Phishing.Database (MIT); its copyright
  notice is in the migration and on the table's comment.

## 1.6.0

Release D: shared pieces that replace each app's own copies, and the
database fixes from the Dec 30 security review. Three packages are new or
changed: `zt_keyboard_pick` (new), `zt_qr_scan` (new) and `zt_sharing_ui`
0.2.0. All 19 apps that use them were moved on Dev from Core commit
`f96b1b0` and move to this release by changing that pin. The other apps
only change the pin.

### Database fixes from the Dec 30 security review

Migration `20261230090000_security_review_fixes`, additive. No app change
needed.

- **Storage limits can't be bypassed.** `vault_items` gets length limits on
  `item_id` (200), `device_id` (100) and `signature` (80 bytes), and
  `zt_space_items` on `device_id`. New tombstones are still taken when an
  account is full, but only up to twice its item limit (a space: 200,000).
  The checks are `NOT VALID`, so stored rows are left as they are.
- **Shared spaces count against the creator's plan.** All the spaces an
  account created must fit its synced-data limits together, besides the
  50 MiB per space, so 100 spaces no longer give 100 times the plan.
  Growth in one creator's spaces is serialized, so parallel writes can't
  pass the total together.
- **Booking pages can't be locked by one visitor.** Cancelled bookings no
  longer count toward a page's 10 an hour, and each visitor may make 3 an
  hour on a page (cancelled ones count). The visitor is a hash of their
  address and the page, kept for an hour in `zt_booking_visitors`, which
  only the booking function can read or write; `zt_purge_booking_visitors`
  clears it hourly where pg_cron is available.
- **Leaving a space is safe when two members leave together.** Leaving,
  removing a member and the after-delete trigger take the space's lock
  first, so the space always keeps an admin, or is deleted when empty.
- **Email change counts every guess.** `change-email` uses up a try with
  `zt_email_change_try` (service role only) before comparing the code, so
  parallel guesses can't get past the 5 tries.

### Pick for the keyboard and the same-signer check

- **Pick for the keyboard** (`packages/zt_keyboard_pick`, new). The
  Android side of `bz.zerotrust.action.PICK_TEXT` (ZT Keyboard's "Insert
  from ZT apps" key and its card and code chips, ZT Browser's "Fill card",
  ZT Time linking an entry) and the pick page, in place of the
  `TextPick.kt` and pick page of ZT Calendar, Contacts, Meds, Notes, Tasks
  and Wallet and ZT Authenticator's `CodePick.kt`. The app's MainActivity
  calls `ZtKeyboardPick.onCreate(this)` from `onCreate`, where the asker is
  checked; the Dart side has `ZtKeyboardPick.instance` (`request`,
  `answer`), `ztTakeKeyboardPick` and `ZtPickPage` with the app's own
  `ZtPickSection`s and `ZtPickEntry`s. What goes back is limited to what
  the request asked for: the item only with `WANT_ITEM`, card details only
  for a card request.
- **One same-signer check** (`bz.zerotrust.core.ZtSameSigner`): `matches`,
  `isSibling` (another app, not this one), `matchesUid` and
  `trustedCaller` (from `onCreate`), all `checkSignatures`, false on any
  error. The core's status provider, the app-status reader and "Sign in
  once per phone" use it; their behaviour is unchanged.
- **One list of the suite's intent names** (`ZtIntents`, in Java and Dart,
  kept equal by a test): the actions `PICK_TEXT`, `OPEN_ITEM`,
  `TRACK_TIME`, `RUN`, `READ_MEDICAL_ID`, the two pick categories, the
  extras and the ZT Assist meta-data. No name changed.
- Upgrade: nothing until an app moves. An app that moves adds
  `zt_keyboard_pick` (same commit as its core pin), calls
  `ZtKeyboardPick.onCreate(this)` and `isPick` where it called `TextPick`,
  and drops `TextPick.kt` (or `CodePick.kt`) and its pick channel.

### Sharing screens and family circles (`zt_sharing_ui` 0.2.0)

- **Room for an app's own parts on the shared screens.** `ZtSpacePage`
  takes `settings` (the app's own rows), `note`, `onChanged` (after every
  role change, removal, person let in or turned down, and leaving) and
  `onLeft` (the app's clean-up once left or deleted). `ZtInvitePage`,
  `ztConfirmJoin` and `ZtJoinRequestCards` take `onChanged`.
  `ZtJoinSpacePage` takes `scan` (the app's QR scanner), `readName` and
  `saveName` (where the name lives, default `ztSharingNameProvider`) and
  `onJoined`. Members are listed owners first, then by name.
- **An app's own words.** `ZtSharingStrings.from(base)` and
  `ZtSharingStringsScope` let an app keep its wording ("Admin",
  "Caregiver") for any of the sharing strings.
- **One name dialog**, `ztAskName` / `ZtNameDialog`, for naming a shared
  list, album, address book or team; `ztAskSharingName` uses it.
- **`ZtShareOutPage`**, with `ZtPickOne` and `ZtPickMany`, for handing one
  thing out of the app after a single press (Medical ID, a report).
- **Family circles:** `ztFamilyCirclesProvider` (`ZtFamilyCircle`: name,
  owner or not, members, items), `ztFamilyLoadingProvider`,
  `ztFamilyRevisionProvider`, and `ztFamilyPublisherProvider` with `save`,
  `delete`, `read` and `publish(ZtFamilyPublication)`; `ztFamilyDiff`,
  `ztFamilyWrittenBy` and `ztFamilyCircleName` for tests. Empty and
  write-free while locked; refreshed after every write; one publication at
  a time.
- Upgrade: nothing changes for apps that don't use the new parts. Apps
  moving to them drop their own copies (see the pull request).

### QR scan page

- **One QR scan page** (`packages/zt_qr_scan`), for the eight apps that
  each had their own: `ZtQrScanPage<T>` / `ZtQrScanPage.open<T>` with a
  reader the app passes (`accept`, null or a `FormatException` for a code it
  can't use), QR codes only unless `formats` says otherwise, a message once
  on a wrong code, a refused-camera state with Try again, a "no camera"
  state on desktop and web instead of an error, and an optional light
  button. `ztReadQrFromPicture` reads a QR code from a picked picture (ZT
  Authenticator's and Wallet's reader). On qr_code_scanner_plus
  `>=2.1.2 <2.2.0`, what every app already pins.
- Upgrade: see "Moving an app" in the package's README (pubspec, the
  camera lines in the Android manifest, `NSCameraUsageDescription` on iOS).

## 1.5.0

One Android build for every app: the reusable workflow and its shared steps.
No package code changed since 1.4.0, so an app's Dart and Android code need
nothing; only its `android-apk.yml` moves. All 25 apps already call the
workflow on Dev from Core commit `52ea3a0` and move to this release by
changing that pin.

- **One Android build for every app.** `.github/workflows/android-apk.yml`
  (`workflow_call`) does what each app's 250 to 320 line `android-apk.yml`
  did: `.env`, signing key (throwaway for pull requests), Gradle with
  retries, release checks with a throwaway Postgres, analyze and tests, the
  APK as an artifact, and with `publish` the Google Play bundle and a GitHub
  Release from a job that alone may write. Inputs cover what differs between
  apps: `app-id` (empty skips the release checks), `database`, `build-args`
  for both builds (flavors), `apk-args` for the APK only (default
  `ZT_CHANNEL=direct`), `bundle-args` for the Play bundle only (no channel
  by default, so it stays the Play channel), `play-bundle`, `tracker-check`, `java-version`,
  `flutter-version`, `working-directory`. A flavored build's
  `app-<flavor>-release.apk` is found by itself.
- **Room for each app's own steps** without leaving the shared workflow:
  `before-checks` (after `pub get`, e.g. fetching model files),
  `after-tests` (extra database checks, with the throwaway Postgres;
  Gradle's wrapper does not exist yet here, so Gradle tasks go in
  `after-apk`), `after-apk` and `after-bundle` (check the built
  files, or build more: a name appended to `$ZT_EXTRA_FILES` is kept as an
  artifact and attached to the release, like an Offline edition or a Wear
  OS APK), `analyze-args`, and `release-notes` (a paragraph added to the
  notes, with `{version}`, `{build}` and `{slug}` filled in). The workflow
  now also returns the release's `tag`, for jobs that add more files to it
  afterwards (Browser and Doctor's Windows builds).
- **The same steps one by one** in `.github/actions/` for apps with their
  own job layout (Keyboard): `write-env`,
  `signing-key`, `gradle-fetch`, `publish-release`.
- Upgrade: replace the app's `android-apk.yml` with the short call in the
  workflow's header. Check names change from `apk` to `apk / apk` (and the
  publish job to `apk / Publish the GitHub Release`); update branch rules
  that require them. Release tags, file names and release notes stay the
  same.

## 1.4.0

Most of what every app wrote for itself now lives in the core: one startup
call and app frame, settings grouped with search, links from account emails
and invites, reading other apps' items, repeating-event rules, a calendar-file
reader, quick add, reminders, and exact alarms and background jobs on Android.
Nothing changes for an app until it moves to a new piece; the upgrade notes
below are each optional. Two things touch every app that updates its pin: its
settings screen tests must open the settings group before looking for a shared
row, and its merged manifest gains one exported `<provider>`
(`bz.zerotrust.core.ZtStatusProvider`).

- **Exact alarms and background jobs on Android** (`ZtAlarms`, `ZtJobs`,
  `ZtBackground`). `ZtAlarms` sets, cancels and lists alarms by the app's
  own id; when one fires it posts the app's notification, sends the app's
  own action to the app's own receiver, or runs a Dart entrypoint. The
  core keeps each alarm on the phone, sealed with a Keystore key (as ZT
  Phone and Messages keep theirs), and sets it again after a restart, an
  update, a clock change or "Alarms & reminders" being allowed, and when
  the app opens. Without "Alarms & reminders" an exact alarm is set to be
  allowed while the phone dozes, a few minutes late at most, as in ZT
  Phone, Messages and Clock; `alarmClock` uses Android's alarm clock API
  and `beforeUnlock` rings before the first unlock, as ZT Clock does.
  `ZtJobs` runs a Dart entrypoint once or periodically with conditions
  (connection, battery not low, charging, idle), back-off and a timeout,
  on Android's JobScheduler; `ZtBackground` is the entrypoint's side
  (what the run is, post a notification, finish or retry). This is what ZT
  Mail and Privacy each built on WorkManager, without adding WorkManager
  (and its start-up work and merged permissions) to every app.
  `ZtNotification` describes the notifications of both, with the app's
  own channel and notification ids.
  **Permissions:** none. The core's manifest gains two receivers that are
  off until the app sets its first alarm, the alarm receiver and the job
  service, none exported; an app that doesn't call the new API behaves as
  before and its permission list doesn't change. An app that uses them
  declares what it needs in its own manifest: `RECEIVE_BOOT_COMPLETED`
  (back after a restart), `SCHEDULE_EXACT_ALARM` or `USE_EXACT_ALARM`
  (on the minute), `POST_NOTIFICATIONS`, `USE_FULL_SCREEN_INTENT`.
  **Upgrade notes:** optional; an app builds unchanged. To move (later,
  per app): ZT Phone, Messages and Clock replace their AlarmManager,
  restart receiver and store with `ZtAlarms.schedule` (passing their own
  channel ids, notification ids and action names; `ZtAlarms.javaHashCode`
  keeps ids worked out in Kotlin), and keep the permissions they declare.
  Alarms set by the old code must be set again through `ZtAlarms` once
  (the core can't read the app's old store). ZT Mail and Privacy schedule
  their entrypoints with `ZtJobs`, call `ZtBackground` instead of their
  `zt_mail/notify` and `zt_privacy/daily` channels, cancel their old
  WorkManager work once, and declare `RECEIVE_BOOT_COMPLETED` (WorkManager
  added it for them before).
- **One quick-add reader for a typed line** (new pure-Dart package
  `packages/zt_quick_add`). `parseQuickAdd` reads "Lunch with Dana
  tomorrow at 1" or "להתקשר לאמא מחר ב-18:00" into a `QuickAdd`: title,
  start and end (or a task's `due`), length, `RecurrenceRule`, place, and
  for tasks a `Priority` and tags. It is ZT Calendar's and ZT Tasks'
  readers made one, with both apps' tests; where they read a line
  differently the safer reading is kept (listed in its README). ZT
  Assist's `findDay`, `findTime` and `findLength` move in beside it
  unchanged, with Assist's tests.
  **Upgrade notes:** optional; an app builds unchanged. To move: ZT
  Calendar calls `parseQuickAdd(..., readTags: false)` and reads
  `minutes` where it read `lengthMinutes`; ZT Tasks calls
  `parseQuickAdd(..., readPlace: false)` and maps `rule` and `priority` to
  its own types; ZT Assist imports the readers from here and deletes
  `lib/actions/words.dart`. A few lines read differently from before in
  Calendar (a short weekday like "sun" needs "on", a weekday is never
  today, "next friday" skips this week, "1.5" and "13.30" stay text) and
  in Tasks (a range like "1-2pm" is read, "tonight 9pm" is 21:00).

- **One calendar-file reader and one holiday feed list** (in
  `packages/zt_recurrence`). `IcsFile.parse` reads an .ics export, feed
  or emailed invite into `IcsEvent`s (with `IcsTime`, `IcsPerson`,
  `IcsAlarm`, `IcsZone`), and `icsLines`, `icsText`, `icsEscape`,
  `icsParam` and `icsFold` are the line layer for reading and writing. It
  replaces ZT Calendar's `lib/ics/ics.dart` reader, ZT Mail's
  `lib/suite/invite.dart` reader and ZT Clock's holiday parser, taking the
  strictest handling of each case: escapes in one pass, zone names from
  the database (with Outlook's and Thunderbird's forms) and then from the
  file's own VTIMEZONE, alarm lines kept apart from the event's, days that
  don't exist refused. `HolidayFeed.all` is the feed list Calendar and
  Clock both carried, and `Holiday.parseAll` Clock's reading of a feed
  into days off, with the same stored keys.
  **Upgrade notes:** optional; an app builds unchanged. To move: Calendar,
  Mail and Clock map `IcsFile` events to their own models and delete their
  readers; Calendar and Clock use `HolidayFeed.all` (Clock: `uri` where it
  used `url`). ZT Mail now reads a zone the invite doesn't describe but the
  database knows (`Asia/Jerusalem`) in that zone, where it showed the
  written time.

- **Repeating-event rules in their own pure-Dart package**
  (`packages/zt_recurrence`). `RecurrenceRule`, `Frequency` and
  `WeekdayNum` move out of zt_suite_items, which now depends on the new
  package and re-exports it, so every import keeps working. It is ZT
  Calendar's copy with ZT Phone's way of starting near the range asked for:
  two periods short instead of one, whole weeks counted from the start so
  the week's first day can't push it too far, and the step cap counted from
  where it starts, so a daily series from centuries back still reaches
  today. The dates are the same as before; a fixed set of rules from the
  Calendar, Clock and Phone tests checks them.
  **Upgrade notes:** optional; an app builds unchanged. To move: ZT
  Calendar, Clock and Phone can delete their own `recurrence.dart` and
  import `package:zt_recurrence/zt_recurrence.dart` (or zt_suite_items).
- **One reminders package** (`zt_reminders`, new). Calendar, Contacts,
  Fitness, Meds, Notes, Quests, Tasks, Time and Wallet each wrap
  flutter_local_notifications themselves, on three majors. `ZtReminders`
  does what they repeat, on version 23: it sets the phone's time zone once
  (only Tasks did; Fitness repeated its reminders on UTC), creates the
  app's channels from the ids and names it passes, asks for permission
  (and exact alarms when wanted), and `sync` makes the phone's pending
  reminders match the app's list with the guard only Meds and Wallet had:
  one sync at a time, and a sign-out stops a running sync before it sets
  anything more. It also sets a reminder again when only its time moved.
  Repeating reminders (`ZtRepeat.daily`, `ZtRepeat.weekly`) keep their
  wall-clock time across daylight saving. Taps, the launching one first,
  wait for the unlocked app. `ztReminderId` is the FNV-1a id four apps
  share; `ZtMemoryNotifications` stands in for tests and desktop.
  **Upgrade notes:** optional; an app builds unchanged. To move: add the
  package, keep every notification id and channel id exactly as the app
  builds them, pass the full wanted list to `sync`, and delete the app's
  wrapper and its own `initializeTimeZones` calls (see the package's
  README). Pilots: Meds and Fitness.

- **Settings links open without the app passing an opener.** Every app
  passed the same `onOpenUrl: (url) => launchUrl(url, mode:
  LaunchMode.externalApplication)`. `ZtSettingsPage` and `ZtPlansScreen` now
  do that themselves through `ztOpenExternalUrlProvider` when `onOpenUrl` is
  null, so help, privacy, terms, the other apps and the sponsor row show in
  every app. This turns on the links in ZT Messages' web settings, which
  passed no opener and so showed none.
  **Upgrade notes:** optional; an app builds unchanged. To move: drop
  `onOpenUrl` from `ZtSettingsPage` and `ZtPlansScreen`, and the
  `url_launcher` import if nothing else uses it. An app that wants the links
  hidden can no longer leave out `onOpenUrl` for that; none does today.

- **One screen behind the unlock while the app's store opens**
  (`ZtOpeningHome`). Contacts, Notes, Tasks and Fitness each carry the same
  screen: a spinner, the error with a Try again button, then the home. It
  now takes the provider that opens the store, the app's own error words
  and, if it wants one, its own loading screen. The button is off while a
  new try is running. Core gains the `tryAgain` string (English and Hebrew).
  **Upgrade notes:** optional; an app builds unchanged. To move: replace
  the `switch` on the store provider in the app's gate with
  `ZtOpeningHome(opening: ..., errorText: ..., home: ...)`. Keep the app's
  own `tryAgain` string if other screens use it.

- **`ZtAccountGate` for apps where the account is optional or on its own
  page.** `signedOutHome` opens the app signed out and shows the sign-in
  screen, with a close button, once `ztWantsSignInProvider` asks for it
  (ZT Gallery, Clock). `onClose` puts a close button on the sign-in and
  unlock screens, and `popOnLock: false` stops a lock from popping the page
  that holds the gate (ZT Camera, Keyboard). ZT Wallet's gate needs nothing
  new: `allowLocal: false` and `onSignedOut` cover it.
  **Upgrade notes:** optional; the defaults behave as before. ZT Clock's
  silent first-run vault on this phone is not covered yet; it keeps its own
  gate until its pilot.
- **One startup call** (`ztRunApp`). It replaces the body of each app's
  `main()`: `beforeStart`, the language from Settings, the account server
  (`ZtServer`, `ZtServer.fromEnv`), `ZtEmailLinks` with the app's
  `linkHandlers`, `prepare` for set-up that returns overrides, then
  `runApp` with the app's config. The language now always loads before the
  server, as ZT Family, Meds and Browser already do; it only reads this
  phone's settings. No `server` means no account: `ZtNoAccountBackend`
  replaces the `NoAccountBackend` that ZT Weather, Doctor and Clock each
  carry. `needsServer: false` starts an app that works signed out without
  its server (ZT Clock, Gallery); `onStartupError` shows a screen when the
  start fails (ZT Tasks).
  **Upgrade notes:** optional; an app builds unchanged. To move: make
  `main()` one `ztRunApp(...)` call, put work that must come first in
  `beforeStart` and the rest in `prepare`, and delete the app's own
  `NoAccountBackend`. Use `publishableKey` (`fromEnv` does); ZT Contacts and
  Tasks still pass the old `anonKey` name.
- **One app frame** (`ZtAppFrame`). It replaces the `ZtThemeBuilder` →
  `MaterialApp` block in each app's `main.dart`: theme, language, the app's
  strings in front of the suite's, the sign-in hand-off around `home`, and
  auto-lock's touch listener on every route. `builder`, `navigatorKey` and
  `debugShowCheckedModeBanner` cover what ZT Notes, Fitness, Messages,
  Phone and Camera add; `signInHandoff: false` and `autoLock: false` are for
  an app with no account (ZT Weather, Doctor). The touch listener now also
  counts a touch on a part of the screen that nothing draws on, as ZT Tasks'
  does.
  **Upgrade notes:** optional; an app builds unchanged. To move: return
  `ZtAppFrame(title: ..., localizationsDelegates: [AppL10n.delegate],
  home: ...)` from the app widget and delete its `ZtThemeBuilder`,
  `MaterialApp` and `Listener`.
- **Invite links are kept by the core** (`ZtJoinLinks`). On Android the
  core's plugin keeps the `https://zerotrust.bz/join/...` links the app was
  opened with until the unlocked app takes them, as the `zt_<app>/links`
  channel in ZT Family, Fitness, Meds and Tasks did, with a stricter check
  (only `https`, only `/join` and below) and a cap of 8 waiting links. The
  intent is no longer cleared to mark a link as taken, so `app_links` (and
  `ZtEmailLinks`) still see it.
  **Upgrade notes:** optional; an app builds unchanged. To move: replace
  `IncomingLinks.instance` with `ZtJoinLinks.instance`, delete
  `lib/platform/links.dart` and the links channel and `handleLink` from
  `MainActivity`. Keep the App Links intent filter.
- **One listener for the links in account emails** (`ZtEmailLinks`). It
  replaces the `email_links.dart` / `incoming_links.dart` each app carries.
  It takes the strictest of the app copies (ZT Keyboard's): only `https`
  links to `zerotrust.bz/auth/` count, a badly encoded link is ignored, the
  same link is used once, and a link that failed to sign in for lack of a
  connection works when opened again. `handlers` take an app's other links
  (invites, `otpauth`). `ztPasswordRecoveryProvider` now also sees a reset
  link that finished signing in before any screen listened, the timing
  problem that ZT Home, Mail, Camera, Keyboard, Wallet, Clock and Gallery
  each worked around in their own way.
  **Upgrade notes:** optional; an app builds unchanged. To move: call
  `ZtEmailLinks.listen(handlers: [...])` instead of `EmailLinks.listen()`,
  pass `ZtEmailLinks.confirmed` and `ZtEmailLinks.passwordResetFor(appId)`
  to `ZtAccountGate`, delete the app's own links file and its recovery
  provider override or subclass. Keep the App Links intent filter.
  `zero_trust_core` now depends on `app_links` (">=6.4.0 <8.0.0", as the
  apps do).
- **Reading another app's items is one package** (`packages/zt_suite_items`,
  new). `ZtSiblingKeys` derives the sibling apps' keys at unlock and zeroes
  them on lock (a derive that finishes after a lock is dropped).
  `ReadOnlySyncBackend` lets an engine pull but never upload.
  `ZtSiblingMirror` and `openSiblingMirror` keep the app's own encrypted copy
  of a sibling's items, pull on start and on resume, follow live changes,
  report `lastRefreshOk`, and move aside a copy the key can't read. These
  replace the read-only backend and mirror setup that ZT Calendar, Clock,
  Contacts, Assist, Messages, Phone, Quests and Tasks each carry.
  **Upgrade notes:** optional. An app that moves keeps its copy's file name
  (`ZtSiblingMirror.nameFor`, or `name:` for one that doesn't follow
  `<reader>_<app>`), so nothing is pulled again; it adds `zt_suite_items` at
  the same commit as `zero_trust_core` and deletes its own
  `ReadOnlySyncBackend`, key notifier and mirror provider.
- **Typed readers for the items apps read from each other** (in
  `zt_suite_items`): `SuiteTask`/`SuiteTaskList`, `SuiteNote`,
  `SuiteContact`, `SuiteEvent` with `SuiteEvents.between` and ZT Calendar's
  `RecurrenceRule`, and `CameraMedia`/`CameraAlbum` with their collections.
  They settle where the app copies disagreed: an archived task is not live
  (ZT Quests counted it), a repeating event made in another time zone keeps
  that zone's wall clock (ZT Phone expanded it on the phone's clock), a
  changed occurrence replaces the series' own even when the series doesn't
  list it, and an untitled task or note takes the reader's own word for
  "Untitled" (ZT Calendar showed English). New tasks keep ZT Tasks' format
  mark (`_v: 1`); new notes have none, as in ZT Notes.
  **Upgrade notes:** optional. `zt_suite_items` now depends on `timezone`
  (^0.11.2, as ZT Calendar, Phone and Clock do). An app that moves deletes
  its own copy of the reader and of `recurrence.dart`.
- **Test fakes and small helpers every app copied.** New, with nothing to
  change in an app:
  - `package:zero_trust_core/testing.dart`: `FakeAccountBackend`,
    `FakeAccountBackendWithEvents` (sign-in and sign-out on
    `sessionEvents`, plus an `onUserChanged` hook), `FakeSyncBackend` and
    `fastKdf`, the fakes the core's own tests use. `FakeSyncBackend`'s
    server clock is the real time unless a test sets `serverNow`.
  - `ZtCollection.watchAny(store)` and `ztWatchCollection(ref, collection)`:
    watch on a store that reports changes, one read on one that doesn't.
  - `ZtItemIds`: keyed item ids (HMAC-SHA256 of a name, 16 bytes in hex),
    ZT Fitness's scheme, so an id made from a name shows nothing to the
    server.
  - `ztConfirm` and `ztShowSnack`.
  **Upgrade notes:** optional. An app may delete its own copies:
  `test/support/fake_account_backend.dart` and `fake_sync_backend.dart`
  where they match (the core's account fake also counts sign-ins and needs
  a fresh sign-in before deleting the account, like the server), its
  `_watch` helper, and `showSnack` and `confirm` in `ui/common.dart`.

- ZT Files joins the suite list (`ZtSuite.files`, app id `files`,
  `dev.sagron.zerotrustfiles`, deep blue accent), not offered in "Other
  Zero-Trust apps" until it is released. It can take part in signing in
  once per phone (the Android package query is added). Its vault is part
  of a full backup. The release checks know its keys.
- **Each app names itself on the account's sign-ins, and tells ZT Privacy
  how it is protected.** With nothing to change in the app:
  - Its account server requests carry `ZT <App>/<version> (<system>)` as
    their User-Agent (`ztSignInName`), so the ZT account page in ZT
    Privacy names the app in the list of sign-ins. An app that already set
    a `ZT ...` User-Agent keeps its own. Nothing about the phone is sent.
  - On Android it keeps a small status (how soon it locks, "stay unlocked",
    fingerprint unlock, no-account mode, version; `ZtAppStatus`) and
    answers it, with whether screenshots are allowed, through a content
    provider (`<applicationId>.ztstatus`) to apps signed with the same key
    only; any other app gets nothing. It is updated when the app unlocks,
    locks, or a lock setting changes. `ZtAppStatusChannel.read(package)`
    reads another app's (ZT Privacy). An app that is not updated, or a test
    build signed with another key, answers "no hook" or "other key".
  **Upgrade notes:** none. The merged manifest gains one exported
  `<provider>`; an app's own manifest checks that list providers must
  allow `bz.zerotrust.core.ZtStatusProvider`.

- **Settings are grouped, with search** (`ZtSettingsPage`). The one long
  list became a short home: a search box, the account card, the app's own
  groups, then the shared groups (Security and privacy, Appearance and
  language, Backup, import and export, About and help, Other Zero-Trust
  apps). Each opens a page of its own, beside the list on a wide window.
  Changes a person sees: the app's own settings come right after the
  account instead of after 20 shared rows; Delete account is the last row
  of the Account page ("Danger zone" is gone); the theme is one row with a
  picker; crash reports sit in Security and privacy; the other apps have a
  page instead of 20 rows on the home. No setting was removed and no
  stored value or preference key changed.
  New API: `ZtSettingsPage(groups: [...], backupRows: [...])` with
  `ZtSettingsGroup` and `ZtSettingsRow` (README, "Settings").
  **Upgrade notes:** an app builds unchanged: `appSection` rows show on the
  home under the app's name and `backupSection` rows on the Backup page,
  but search does not find them, so move them into `groups` /
  `backupRows`. An app's screen tests that looked for a shared row
  ("Change password", "Auto-lock", "Language", "Delete account") on the
  settings screen must open its group first (tap "Security and privacy",
  the account card, and so on). `onSignedOut` and `onSignIn` are called
  from the settings home, as before.

- **Database: the account's own overview** (migration
  `20261206090000_account_overview.sql`, for ZT Privacy's ZT account
  page). `zt_my_sessions()` lists where the account is signed in (start,
  last use, the app's user agent, address, which one is asking);
  `zt_end_session(id)` ends one of them, never the asking one;
  `zt_my_account_overview()` returns, as counts, sizes and dates only,
  what each app keeps on the server, the shared spaces the account is in
  and their member counts, its own open invites, Family circles holding
  its place, live trip links, booking pages and open polls. Only the
  caller's own rows; no other person's id or address. No app change is
  needed.
- Settings search lists only what the device can show: "Unlock with
  biometrics", "Use wallpaper colours" and "Allow screenshots" are left
  out where the phone cannot offer them. A result that sits on the
  settings home itself (an `inline` group) is scrolled into view and
  flashed, as a result on a group page already was.
- ZT Weather joins the suite list (`ZtSuite.weather`, app id `weather`,
  sky blue, `dev.sagron.zerotrustweather`), not offered in "Other
  Zero-Trust apps" until it is released. Like ZT Doctor it has no account
  (`hasAccount: false`): its places stay on the phone, so a full backup and
  the sign-in handoff leave it out. It has no keys, so the release checks do
  not list it.

## 1.3.0

Apps can now be used with no account. Nothing changes for an app until it
opts in, and nothing changes for people who use an account: their sign-in,
keys, stores and sync work exactly as in 1.2.0.

- **Local vault** (`LocalVault`, `ztLocalVaultProvider`): a random 32-byte
  key made on the device for this app only, kept in the phone's key store
  (Android Keystore, iOS Keychain "this device only", Linux Secret
  Service). It never leaves the device and is never derived from anything
  a person types. Where there is no key store (a Linux desktop or phone
  with no keyring) the key is sealed under an app passcode in a file next
  to the data; a bare key is never written to a file.
- **How it unlocks.** With an app passcode: the passcode, every time.
  Otherwise the device's own screen lock (PIN, pattern, fingerprint, face)
  through `local_auth`. A device with neither opens straight away and
  Settings shows a warning. Auto-lock works as before.
- **Nothing reaches a server.** `VaultController.unlock(dek, local: true)`
  (or `open(result)`) opens the vault with owner id `local`: its own store
  file (`zt_<app>_local.db`) and attachment folder, no sharing identity, no
  suite key. The sync engine and attachments are given backends that throw
  `LocalOnlyVault` on any server call, whatever the app overrides, and the
  sync controller stays idle. Shared spaces throw `LocalOnlyVault`.
- **Shared screens.** `ZtSignInScreen(allowLocal: true)` offers "Use
  without an account" (the main button on a device that never had an
  account in the app, a secondary one otherwise). New
  `ZtLocalUnlockScreen`, `ZtMoveToAccountScreen`, `ztChoosePasscode`, and
  `ZtAccountGate`, which routes between all of them and the app the same
  way everywhere, for both ways of using it. Its `signedOutBuilder` puts
  an app's own first screen (an intro, or an explanation of why the app
  needs an account) in front of sign-in, and `beforeOpen` lets an app
  derive more from the account key before the vault opens.
- **Signing in later moves the data.** After an account unlocks on a
  device that holds a local vault, `ZtMoveToAccountScreen` offers to move
  it: items are saved into the account's store with their edit times and
  uploaded by the usual sync, attachment files move still encrypted and
  wait for upload. On a clash the account's item is kept. The local store,
  its files and (last) its key are deleted only after everything arrived,
  so an interrupted move loses nothing and runs again. Apps whose ids
  depend on the vault key, or that want to merge, override
  `ztLocalMoveProvider` (`ZtLocalMove.remapId`, `.merge`).
- **Settings.** While a local vault is open `ZtSettingsPage` shows "On
  this device only", "Sign in to back up and sync", Auto-lock, App
  passcode (`ZtLocalLockTiles`), Lock now and a plain explanation, and
  hides what needs an account. "Export my data" works as before.
- New for gates: `AccountService.sessionEvents`, `ztSignedInUserIdProvider`,
  `ztPasswordRecoveryProvider`, `ztLocalVaultExistsProvider`,
  `ztVaultOwnerProvider`, `ztLocalVaultOpenProvider`,
  `UnlockResult.local`.

Upgrade notes:

- To offer it, an app replaces its own gate with `ZtAccountGate` (or passes
  `allowLocal: true` to `ZtSignInScreen` and routes `ZtLocalUnlockScreen`
  itself), and opens the vault with
  `vaultControllerProvider.notifier.open(result)` so `result.local` is
  passed on.
- Read whose data is open from `ztVaultOwnerProvider`, not from
  `accountServiceProvider.currentUserId` (null in a local vault).
- Features that need a server or another app's data (sharing, linked apps,
  full backup, plan, storage) must be hidden or explained while
  `ztLocalVaultOpenProvider` is true.
- Android: `local_auth` needs the app's activity to be a
  `FlutterFragmentActivity` and `USE_BIOMETRIC` in the manifest. Apps that
  already offer fingerprint unlock have both.
- Not on the web: there is no safe place for the key in a browser.
- Signing out asks "Keep a copy on this device?" in apps that work without
  an account (those using `ZtAccountGate` with `allowLocal`, not on the
  web). "Keep a copy and sign out" copies the account's items and files
  into a new local vault (`ztKeepCopyOnDevice`,
  `LocalDataMover.toDevice`); the account keeps everything. If the copy
  fails (a file can't be fetched, for example) the half-made copy is
  removed and nobody is signed out. Nothing for apps to do.
- Data kept without an account can be backed up to a file: the local
  settings section shows "Back up this app" and "Restore from a backup"
  (the same `ZtBackupTiles`, so only in apps that give
  `ztBackupFilesProvider`). The file holds this app's items and files,
  sealed with a backup password, in the same `.ztbackup` format as the
  account's full backup (`ZtBackup.createLocal`, `ZtBackup.restoreLocal`):
  it restores into a local vault or into an account, and an account backup
  restores this app's part into a local vault. Newer changes on the device
  are kept. The row shows when the last backup was made. After a restore
  `ztSyncEngineProvider` is rebuilt, so screens built on it load again.
- **Server limits for two account actions** (security audit 2026-12). The
  `sign-in-handoff` function gives at most 40 sign-in tokens per account
  per hour and 80 per day. `change-email` emails at most 3 codes per hour
  and 10 per day, and asking for another code for the same address no
  longer resets the 5 wrong guesses. Both answer 429 past the limit, which
  `ztErrorMessage` shows as "Too many attempts". Needs the migration
  `20261203090000_account_action_limits.sql` BEFORE the two functions are
  deployed again: without `zt_rate_allow` they refuse every call.
- **Screenshot protection** (`ZtScreenGuard`, security audit 2026-12). On
  Android the core can keep an app out of screenshots, screen recordings,
  casts and the recent-apps preview (`FLAG_SECURE`). It is applied by the
  core's Android plugin when the app starts, so an app needs no code. An
  app that should be guarded before the person has chosen adds one line
  inside `<application>` in its manifest:
  `<meta-data android:name="bz.zerotrust.core.SCREEN_GUARD" android:value="true" />`.
  Without the line the guard is off until the person turns it on.
  `ZtSettingsPage` shows "Allow screenshots" under Security in every app,
  so the person can always allow them or block them; the choice is kept
  per app on the device. An activity that sets `FLAG_SECURE` itself keeps
  it at start; an app that clears the flag at other moments (ZT Browser's
  private tabs) should ask `ZtScreenGuard.isOn(context)` (Java) first.
- **Release check: no Android backup** (`zt_release_checks`). The static
  checks now fail an app whose main manifest leaves Android backup on:
  `<application>` needs `android:allowBackup="false"`, or backup rules for
  both backup systems (`android:fullBackupContent` and
  `android:dataExtractionRules`). **Upgrade note:** add
  `android:allowBackup="false"` before moving an app to this core, or its
  release checks fail.
- **Database: no automatic grants** (security audit 2026-12; migration
  `20261203100000_default_privileges.sql`). A new table or sequence in
  `public` is no longer handed to `anon` and `authenticated` by default:
  **a migration must grant what it creates**
  (`grant select, insert, update, delete on public.x to authenticated;`).
  The migration also takes back grants nobody used (TRUNCATE, REFERENCES
  and TRIGGER for the API roles, every table grant of `anon` except
  reading the plan and product lists, EXECUTE on trigger functions) and
  limits the two oldest `profiles` policies to signed-in accounts. Nothing
  an app does today changes. New functions are still open to everyone
  until revoked (a Postgres default), so
  `supabase/tests/default_privileges_test.sql` lists every function the
  API roles may call: a new function fails CI until it is closed or added
  to the list.
- **A key row with too few rounds is refused** (`WeakKeySettings`,
  security audit 2026-12). The server's key row names the number of
  password-stretching rounds. `AccountService` now refuses a row that
  names fewer than this app ever writes (`params`, `previousParams`,
  `legacyParams`; 600,000 in the apps) before anything is derived from
  the password with it, at sign-in and at unlock, and does not fall back
  to the device's copy. A tampered server can no longer make the password
  cheap to guess. `ztErrorMessage` explains it. Nothing changes for real
  accounts.
- **Release check: the core is pinned by commit, not by tag**
  (`zt_release_checks`). A tag can be moved to another commit. **Upgrade
  note:** when an app moves to this core, write the pin as
  `ref: <full commit sha>  # v1.3.0` for every core package; a `vX.Y.Z`
  ref now fails the static checks.

## 1.2.0

Nothing for apps to change: move to `ref: v1.2.0` like to 1.1.0. Apps
should move together, so every app's "Other Zero-Trust apps" opens the
same pages.

- "Other Zero-Trust apps" no longer opens Google Play, where no app is
  listed yet: each row opens the app's install page on the website
  (`https://zerotrust.bz/install/#<app id>`, `ZtSuiteApp.installUrl`), with
  the APK from GitHub releases and its checksum. New
  `ZtSuiteApp.onPlay` (false for every app today) and
  `ZtSuiteApp.storeUrl(channel)`: once an app's Play listing is live, set
  `onPlay: true` and Play builds link to Play again.
- ZT Messages, ZT Assist, ZT Privacy and ZT Doctor are now offered in
  "Other Zero-Trust apps" (`available` is true): each has had a GitHub
  release since 2026-11-30. Still held back: Mail, Authenticator, Wallet.
- ZT Mail joins the suite list (`ZtSuite.mail`, app id `mail`,
  `dev.sagron.zerotrustmail`, cyan accent), right after ZT Messages and not
  offered until it is released. It can now take part in signing in once
  per phone (the Android package query is added). Its data was already part
  of a full backup and the release checks already knew its keys. ZT Mail
  can drop its own `mailSuiteApp` and use `ZtSuite.mail`.
- ZT Wallet joins the suite list (`ZtSuite.wallet`, app id `wallet`,
  `dev.sagron.zerotrustwallet`, gold accent), after ZT Authenticator and not
  offered in "Other Zero-Trust apps" until it is released. Its data is part
  of a full backup. The release checks know its keys.

## 1.1.0

Nothing for apps to change: move to `ref: v1.1.0` like to 1.0.1. The new
packages below are opt-in.

- ZT Messages joins the suite list (`ZtSuite.messages`, app id `messages`),
  next to ZT Phone and not offered in "Other Zero-Trust apps" until it is
  released. Its data was already part of a full backup. The release checks
  know its keys.
- `zt_release_checks` 0.2.0: the zero-tracker check. After the release
  build, `dart run zt_release_checks:zt_tracker_check <app.apk>` reads the
  class names in the APK (or app bundle) and fails when any is from a
  tracker on Exodus Privacy's list, the same list and the same rules as ZT
  Privacy's scan. An app turns it on by adding that step to its workflow.
- ZT Doctor joins the suite list (`ZtSuite.doctor`, app id `doctor`), not
  offered in "Other Zero-Trust apps" until it is released. It is the first
  app with no account: `ZtSuiteApp.hasAccount` is false for it, so a full
  backup and the sign-in handoff leave it out and its line in "Other
  Zero-Trust apps" does not say "same account". It has no keys, so the
  release checks do not list it.
- ZT Privacy joins the suite list (`ZtSuite.privacy`, app id `privacy`),
  not offered in "Other Zero-Trust apps" until it is released. What the
  user ticked or accepted on each phone is part of a full backup. The
  release checks know its keys.
- ZT Assist joins the suite list (`ZtSuite.assist`, app id `assist`), not
  offered in "Other Zero-Trust apps" until it is released. Its chats are
  part of a full backup. The release checks know its keys.
- New package `packages/zt_assist` (Flutter plugin, Android): an app hands
  a text to ZT Assist on the same phone and gets a summary, a rewrite, a
  correction, a translation or a title back, piece by piece. Only apps
  that want it depend on it:

  ```yaml
  zt_assist:
    git:
      url: https://github.com/EdoSag/Zero-Trust-Core.git
      ref: <the same ref as zero_trust_core>
      path: packages/zt_assist
  ```
- `zt_assist` 0.2.0: quick add. `ZtAssistTask.quickAdd` has ZT Assist read
  a typed line ("dentist tomorrow at 9") into a title, a day, a time, a
  length, a reminder and a place, and `ZtAssistQuickAdd.fromAnswer` checks
  the answer before an app uses it. A ZT Assist from before this job
  answers "needs an update".
- New package `packages/zt_actions` 0.1.0 (Flutter plugin, Android): ZT
  Assist hands an action, such as "add a task" or "log a dose", to the app
  that owns the data. The app checks the details, shows its own filled
  preview and saves only after the user's tap. See the "ZT Assist actions"
  section of the README.

## 1.0.1

Nothing for apps to change: move to `ref: v1.0.1` like to 1.0.0.

### Review fixes (`zero_trust_core`)

- With "Check for updates" off, opening Settings no longer asks GitHub: the
  row says "Tap to check now." and checks only when tapped (S-1).
- Restoring a full backup into the same account puts back files the server
  lost or damaged for items that are unchanged since the backup. Files of
  items changed or deleted since are still never uploaded (S-5).

## 1.0.0

The first stable release. Every app moves to this tag. It holds sign in
once per phone (S-2), the full backup file (S-5), one family space for the suite (S-10), tablet and
foldable layouts (S-11), the in-app update check with an Obtainium link
(S-1), email change (Z14), crash reports (Z15), the 7-day account deletion
grace (Z22), the retired raw-password sign-in (Z21), every app in the
suite list, and the fix for sync freezing after a large import. Old and
pre-core accounts sign in and see their data as before.

Moving an app from 0.13.0, or from a `backport/import-freeze-fix-on-core-*`
branch, to `ref: v1.0.0`:

- Nothing has to change for the app to build and run. The upgrade notes in
  each section below are optional improvements.
- Worth doing in the same bump: pass
  `sink: ZtHttpCrashReportSink.supabase(supabaseUrl)` for crash reports
  (Z15), build release APKs with `--dart-define=ZT_CHANNEL=direct` for the
  update check (S-1), and override `ztBackupFilesProvider` to offer the full
  backup on phones (S-5), and wrap the first screen in
  `ZtSignInHandoffScope` so other apps can sign in with this one (S-2).
- Database: all migrations up to `20261123130000_core_review_fixes` are
  live. Edge functions `delete-account`, `account-deletion`, `change-email`,
  `crash-report` and `sign-in-handoff` must be deployed for Z14, Z15, Z22
  and S-2 sign-in to work (S-2 unlock works without it).

### Sign in once per phone (S-2)

- New: when another Zero-Trust app on the phone is signed in, the sign-in
  screen offers **Sign in with ZT Notes** and the lock screen **Unlock with
  ZT Notes**. That app asks its user (fingerprint or password) and hands
  over the account's key and, to sign in, a one-time token, so the asking
  app gets a session of its own without the password. Only apps signed
  with the same key take part, and everything that travels between them is
  sealed with a secret only the asking app has. Old accounts keep their
  pre-core key (`legacyDek`).
- The core now has an Android part (`android/`, plain Java), registered by
  Flutter like any plugin. Its manifest adds `<queries>` for the suite's
  packages.
- New `AccountService.handoffGrant`, `signInWithHandoff` and
  `unlockWithHandoff`; optional backend interface `AccountHandoffBackend`
  (the Supabase backend implements it; test fakes don't need to).
- New edge function `sign-in-handoff` (with the session): a one-time
  magic-link token for the signed-in account, made without sending email.
  Deploy with `supabase functions deploy sign-in-handoff`.
- Upgrade: wrap the app's first screen in `ZtSignInHandoffScope`, inside
  the `MaterialApp` (`home: const ZtSignInHandoffScope(child: AppGate())`),
  so it can answer other apps. Without it the app can still ask, but never
  answers.

### Every app in the suite list (`ZtSuite`)

- `ZtSuite.apps` now has all 17 apps, in the website's order: Calendar,
  Browser, Phone, Camera, Gallery, Home, Family, Meds, Keyboard and ZT
  Authenticator join Notes, Tasks, Fitness, Contacts, Time, Quests and
  Clock. Each has its accent, icon, tagline (English and Hebrew) and
  Android package `dev.sagron.zerotrust<id>`.
- New `ZtSuiteApp.available` (default true). ZT Authenticator
  (`authenticator`, `dev.sagron.zerotrustauthenticator`) is `false` until
  it's out: it isn't offered under "Other Zero-Trust apps" yet, but its
  data is in full backups and its own app gets its brand.
- These apps now get their brand mark on the sign-in, unlock and about
  screens. An app that sets `ZtAppConfig.accent` keeps it; one that
  doesn't now gets its suite accent (the same colour as on the website).

### Sync no longer freezes the app after a large import (`zero_trust_core`)

- Every sync re-reads the last 30 seconds before the newest row it has
  seen. After an import that uploads hundreds of items at once, that window
  holds the whole import, so every later sync downloaded it again, and the
  engine checked the signature of and decrypted each row before noticing it
  already had it. On a phone that blocked the screen for many seconds on
  every open, resume and edit ("isn't responding"). A row the device
  already holds, or has a newer version of, is now skipped before any
  crypto.
- Fixed: a pull of more than 500 changed rows read the newest 500 twice and
  never reached the older ones (`order` sorts newest first unless told
  otherwise). Pulls now page oldest first, for the account's own items and
  for shared spaces.
- `bytea` blobs are read and written without making a string per byte.
- The screen keeps drawing and taking taps during an import and a large
  sync. Sealing, signing, checking and decrypting run on the UI isolate, and
  so does the local store; a few hundred items in a row used to run in one
  piece. `ItemSyncEngine` now lets the event loop run every 8 ms of such
  work: while it reads a pull, while it seals and records a push, and while
  an app saves or deletes items one after another (new `Breather`).
- `ZtCollection.watch` reads and decodes only the items that changed, not
  the whole collection on every change. Saving 850 events one by one used
  to decode about 360,000 items along the way.
- `ZtLocalStore.changes` announces a long run of writes (24 or more with
  less than 50 ms between them) in batches about 120 ms apart instead of
  once per item, so an app's own listener that reloads a list isn't run
  hundreds of times in a row. Single writes are announced at once, as
  before.
- A row skipped because the device already holds it still moves the edit
  clock (found in review): after a restart with the device's clock set
  back, the next edit could be stamped older than the version it replaces
  and lose to it.

- A save, a delete or a sync row that needs no pause runs exactly as it did
  before the breather: `Breather.step` and `Breather.enter` return null
  instead of a finished future, so nothing waits an extra turn of the
  microtask queue. (ZT Notes has widget tests that start a save under
  `runAsync` while the engine is still starting on the test's fake clock;
  the extra turn made three of them hang.)

Upgrade notes: nothing to change in apps. No database change. Under
`flutter test` the pauses and the batching are off (the fake clock never
fires their timers), so tests behave as before; pass `Breather(enabled:
true)` or `ZtLocalStore.open(mergeBursts: true)` to test them.

### Encrypted full backup file (S-5; `zero_trust_core`)

- New: Settings, Backup has "Back up everything" and "Restore from a
  backup". One `.ztbackup` file holds every Zero Trust app's data and
  attached files, encrypted with a backup password (at least 12
  characters; PBKDF2 600,000 rounds, then AES-256-GCM in 1 MiB chunks).
  It can be restored into the same account or a new one, on any phone.
  Restoring never overwrites newer changes; a wrong password and a damaged
  or cut file give different messages.
- Each attached file is checked (opened with its own key, at its own size)
  before it goes into the backup; a damaged one is reported as missing.
  Items that can't be opened are left out and the message says how many.
  A restore uploads only the files of the items it restores.
- New API: `ZtBackup.create`, `ZtBackup.checkHeader`, `ZtBackup.open`,
  `ZtBackup.restore`, `ZtBackupTiles`, `ZtBackupFiles` and
  `ztBackupFilesProvider`. `ZtDataExport.findAttachmentRefs` is now public.

Upgrade notes: the rows show on the web by themselves. On phones, an app
turns them on by overriding `ztBackupFilesProvider` with a save and pick
function (for example from `file_picker`); see the `ZtBackupFiles` docs.

### Review fixes for account deletion, crash reports, sessions and families

- Account deletion (Z22): the hourly purge now claims each account just
  before deleting it (`zt_claim_account_deletion`), so "Keep my account"
  can no longer race the purge. A claimed account can't be kept; a claim
  older than 30 minutes (a purge that died) is retried. Migration
  `20261123130000_core_review_fixes.sql`.
- "Keep my account" no longer says the account is kept when the purge has
  already started: it says it's too late, and the warning stays
  (`accountTooLateToKeep`).
- Meeting polls (K-5): the 30-live-poll limit is also counted when an
  expired poll is moved back into the future.
- Crash reports (Z15): `zt_crash_groups` shows the newest whole stack
  instead of merging frames across rows, and parallel reports of one bug
  merge into one row (advisory lock) instead of failing.
- `change-email` and `delete-account` answer browser preflights
  (`withSessionCors` in `_shared/cors.ts`), so web and desktop builds can
  call them.
- ZT Family uses the shared family circle rules (`ZtFamilySpace.policy`)
  like every other app, so a member can't write another member's
  `family.me/<id>/` items there.

No app changes needed. Edge functions `account-deletion`, `change-email`
and `delete-account` need a redeploy.

### Release checks follow Z21 (`zt_release_checks`)

- The shared release checks no longer expect a never-upgraded pre-core
  account to sign in with its raw password (retired in Z21; re-checked live
  on 2026-11-22: 0 such accounts, Edo's pre-core account is upgraded). They
  now check that an upgraded pre-core account signs in to every app with
  its old data key, and that a never-upgraded one is refused without the
  raw password being sent. This turns Core CI green again.

### Tablet and foldable layouts (S-11; `zero_trust_core`, `zt_sharing_ui`)

- New: `ZtWindowClass` (Material 3 size classes), `ZtLayout`
  (`readableWidth` 720, `formWidth` 560, `readablePadding`,
  `verticalHinge`), `ZtReadableListView`, and `ZtTwoPane` (list and detail
  side by side on tablets, split at the hinge on an open foldable, list
  only on phones; right-to-left aware).
- Every shared screen now stays readable on tablets and unfolded phones:
  settings, change email, recovery key, forgot and reset password, data
  protection, plans, crash reports, and the sharing pages. Phones look the
  same as before.
- Upgrade: nothing required. Apps adopt `ZtTwoPane` / `ZtReadableListView`
  for their own screens.

### sqlite3mc.wasm follows the app's sqlite3 (`tool/`)

- `tool/fetch_sqlite3mc_wasm.sh` now fetches the `sqlite3mc.wasm` of the
  `sqlite3` version in the app's `pubspec.lock` (3.9.1 or 3.9.2; 3.9.2 when
  there is no lock yet), each checked against its own pinned checksum. CI
  broke when `sqlite3` 3.9.2 came out, because the example has no committed
  lock and the script only knew 3.9.1. An unknown version still stops the
  build, with a message saying to add its checksum.

### One family space for the whole suite (S-10; `zero_trust_core`)

- The ZT Family circle (space app `family`) is now every app's family
  space: `ztFamilySpacesProvider` opens and syncs it from any app,
  `ztFamilySharedSpacesProvider` gives its `SharedSpaces`.
- `ZtFamilySpace`: item ids `<app>/<kind>/<id>` (`itemId`, `appOf`,
  `belongsTo`), one shared `policy` (ZT Family's: `family.circle` admin
  only, `family.me/` owned) and `summaryKey`. `ZtFamilySummary` (`t`, `at`,
  `due`, `done`, `list`, `kind`) is what ZT Family's hub shows.
- Suite notes: `ZtSuiteNotes` (`vault_items` app `suite`) under the new
  `VaultUnlocked.suiteKey`, the same in every app of an account and zeroed
  on lock. `ZtFamilyPrivateStore` keeps the circle's trust notes there as
  well as in the app's own store, so other apps can open a circle ZT Family
  made, including circles made before this change.
- `SpacesController` takes an optional source (the family circles).
- No database change: `vault_items` already accepts app `suite`.
- Upgrade: ZT Family needs nothing but should use `ZtFamilySpace.policy`
  as its `ztSpacePolicyProvider`. Other apps opt in by using
  `ztFamilySpacesProvider`.

### ZT Family "share my trip" links (L-1; database)

- Migration `20261123090000_family_trip_shares` (written by the Family
  thread, copy of `/mnt/project-files/sql/family-trip-shares.sql`):
  `family_trip_shares` holds only sealed text (the key is in the link
  after `#`), owner-only RLS, at most 3 running shares per account and 4
  hours each; anyone with the link reads a running share through
  `family_trip_get(id)`; ended rows are purged every 10 minutes; rows go
  with the account.
- Upgrade: nothing in Core; ZT Family uses it.

### In-app update check and Obtainium link (S-1; `zero_trust_core`)

- Direct Android builds (`ZT_CHANNEL=direct`) tell the person when a newer
  signed release is on GitHub: once on launch (at most daily, once per
  version, after the deletion-grace check) and in Settings › About, with
  "What's new" and a Download button that hands the APK to the browser and
  Android's installer. Store builds show and check nothing.
- Settings › About also gets a "Check for updates" switch (on by default)
  and "Get updates with Obtainium" (adds the app's GitHub repo to
  Obtainium). English and Hebrew.
- New: `ZtUpdates`, `ZtReleaseSource`, `ZtRelease`, `ztIsNewerVersion`,
  `ZtUpdatesTiles`, `ztCheckForUpdateAfterUnlock`, providers
  `ztUpdatesProvider`, `ztInstalledVersionProvider`,
  `ztReleaseSourceProvider`, `ztOpenExternalUrlProvider`;
  `ZtAppConfig.releaseRepo` (defaults to `EdoSag/Zero-Trust-<App>`).
- New dependencies: `url_launcher`, `package_info_plus`.
- Upgrade: build release APKs with `--dart-define=ZT_CHANNEL=direct`
  (without it the build counts as a store build and the rows stay hidden).
  Apps whose repository name doesn't follow the display name pass
  `releaseRepo`.

### Retire the raw-password sign-in fallback (Z21; database, `zero_trust_core`)

- Checked live on 2026-11-22: every pre-core account was already upgraded
  (its old key is the data key, `legacy_dek`), so `AccountService.signIn`
  no longer falls back to sending the raw password. A wrong password is
  simply "incorrect email or password".
- Migration `20261122130000_retire_legacy_sign_in`: `zt_needs_legacy_sign_in`
  always answers false, so older app versions stop sending raw passwords
  too, and it no longer reveals which emails had a pre-core account.
- Kept on purpose: upgraded accounts sign in and unlock as before, the
  vault still hands apps the legacy key (`VaultUnlocked.legacyKey`), and
  `LegacyImporter` still imports data left on a phone by a pre-core app.
- `AccountBackend.needsLegacySignIn` and `AccountService.legacyParams` stay
  for compatibility but are no longer used.
- Upgrade: nothing to do.

### Change the account's email (Z14; database, edge function, `zero_trust_core`)

- Settings › **Change email** (English and Hebrew): new address + current
  password, then the 6-digit code emailed to the new address.
- The sign-in secret depends on the email, so the server switches the
  email and the Supabase password in one admin call (edge function
  `change-email`); there is never a moment when neither address signs in.
  The encryption keys are not touched, so other devices and apps keep
  working and just sign in with the new address next time. The old address
  gets a notice.
- Migration `20261122110000_email_change`: `zt_email_changes` (hashed code,
  15 minutes, 5 tries; service role only), `zt_email_in_use`, daily purge.
- `AccountService`: `canChangeEmail`, `startEmailChange`,
  `finishEmailChange`. A password change now wraps the data key under the
  stored salt and derives the sign-in secret from the current email (they
  differ only after an email change). New errors `EmailInUse`,
  `EmailChangeCodeWrong`, `EmailChangeExpired`.
- Shared `_shared/mail.ts` (Brevo) now sends the deletion and email-change
  emails.
- Upgrade: nothing to do; the setting appears with the Supabase backend.

### Account deletion waits 7 days (Z22; database, edge functions, `zero_trust_core`)

- Migration `20261122100000_account_deletion_grace`: `zt_account_deletions`
  (the person sees only their own date), scheduling, "keep" by session or
  by the email link's token (only its SHA-256 is stored), and an hourly
  pg_cron job that asks `account-deletion` to delete accounts whose 7 days
  are over (needs pg_net and two Vault secrets, see the function's header).
- `delete-account` now schedules instead of deleting and emails the date
  (EN + HE) with a "Keep my account" link to zerotrust.bz/account/keep/.
  Asking again never postpones the date. Older apps keep working: they
  sign out after any 2xx, as before.
- New `account-deletion` function (deploy with `--no-verify-jwt`): "keep"
  from the website, and the hourly purge (storage files, then the auth
  user; shared code in `_shared/delete_user.ts`).
- `AccountLifecycleBackend` (implemented by `SupabaseAccountBackend`):
  optional, so apps' test fakes of `AccountBackend` need no change.
  `AccountService.deleteAccount` returns the deletion date (null without the
  grace period); `pendingDeletion()` and `keepAccount()` are new.
- Screens: after delete, a dialog says the date; after sign-in or unlock,
  an account set to be deleted gets "Keep my account / Delete as planned"
  (in the background, never delaying the app); settings show a row with the
  date while it is pending. English and Hebrew.
- Upgrade: nothing to do; apps get it when they move their core pin.

### Crash reports have a destination (Z15; database, edge function, `zero_trust_core`)

- Migration `20261122090000_crash_reports`: `zt_crash_reports` (one counted
  row per bug, app version, platform and day; owner only), the
  `zt_crash_groups` view, `zt_record_crash_report` (service role only, 5,000
  new rows a day at most) and a daily purge of rows older than 90 days.
- Edge function `supabase/functions/crash-report` (deploy with
  `--no-verify-jwt`): refuses anything but a scrubbed report, logs nothing.
- `ZtHttpCrashReportSink.supabase(supabaseUrl)` posts there with no key or
  token.
- Upgrade: pass `sink: ZtHttpCrashReportSink.supabase(supabaseUrl)` to the
  app's `ZtCrashReporter` (see README "Crash reports (opt-in)"). Settings
  then offer "Ask me before sending" and "Send automatically".

### ZT Time and ZT Quests in "Other Zero-Trust apps" (`zero_trust_core`)

- `ZtSuite.time` and `ZtSuite.quests` join `ZtSuite.apps`, so every app's
  settings list them under "Other Zero-Trust apps" (English and Hebrew),
  and their own sign-in, unlock and onboarding screens get their brand mark
  from the core.
- Upgrade: nothing to do. ZT Quests can drop its own `questsSuiteApp` for
  `ZtSuite.quests` once it moves its core pin.

### ZT Clock in "Other Zero-Trust apps" (`zero_trust_core`)

- `ZtSuite.clock` joins `ZtSuite.apps`, so the settings of every app list
  Zero-Trust Clock under "Other Zero-Trust apps" (English and Hebrew), and
  Clock's own sign-in, unlock and onboarding screens get its brand mark.
- Upgrade: nothing to do. An app shows the new row once it moves its core
  pin. ZT Clock can then drop its own `clockSuiteApp` for `ZtSuite.clock`.

### Companion apps and shared album files (`zero_trust_core`, database)

- `ZtAppConfig.dataAppId` (optional, defaults to `appId`): whose synced
  items, local store and attachments the app opens. ZT Gallery sets
  `appId: 'gallery', dataAppId: 'camera'` to show and add to the photos ZT
  Camera backs up, with the same keys. Shared spaces, crash reports and the
  brand still use `appId`. The release checks accept `dataAppId:` for the
  app id they run with (Gallery runs them as `camera`).
- Database `20261122120000_space_files_and_app_folders.sql`: zt-attachments
  now accepts any app folder (it accepted only notes, tasks, fitness and
  contacts, so ZT Camera's backup was refused), and files of a shared space
  under `<uploader id>/space_<space id hex>/`, readable by every member of
  that space and by nobody else. Live: run
  `sql/space-files-and-app-folders.sql` once.
- Upgrade: nothing to do. Apps that leave `dataAppId` out behave exactly as
  before.

## 0.13.0

The planning engine and the optional AI helper for ZT Calendar's Planner,
the web kit and the web deploy workflow, the Plans screen with the billing
backbone, optional "stay unlocked", settings for an app that works without
an account, ZT Family's location tables, and release checks for ZT Quests,
Family, Home, Camera and Clock. Apps move their core pin only when they
want one of these; nothing here forces an upgrade.

### Planner AI helper, off by default (database, edge function)

- Migration `20261119190000_planner_ai`: `zt_ai_config` (one row, owner
  only, `enabled` starts false) and `zt_ai_usage` (per user and month:
  requests, tokens and cost, never text).
- Edge function `supabase/functions/planner-ai`: checks the plan, the
  user's monthly limit and the project's monthly budget, forwards the
  request and records the counts. It also needs the `ANTHROPIC_API_KEY`
  secret; the steps to switch it on are in the function's README.
- Upgrade: nothing to do. The apps hide the helper while it is off.

### Plus includes the Planner and longer Family history (database)

- Migration `20261119180000_core_plus_planner_feature`: Plus gets the
  `planner` feature (the automatic Planner in ZT Calendar; "Find a time for
  a task" stays free).
- Migration `20261119100000_family_history_plus`: Plus gets the `family`
  feature. A circle's owner needs Plus to keep more than 7 days of history
  (up to 30); a circle keeps its window if the owner's Plus ends.

### Release checks know ZT Clock and ZT Camera (`zt_release_checks`)

- New suite app ids `clock` and `camera`, with vectors like the other apps.
  Nothing changes for the existing apps.

### Reusable web deploy workflow

- `.github/workflows/web-deploy.yml` (`workflow_call`): builds an app for
  the web with the web kit, self-hosted fonts and a `SHA256SUMS` of every
  file, and on a release publishes it to Cloudflare Pages. Apps add a
  ten-line workflow that calls it, plus the repository secrets
  `CLOUDFLARE_API_TOKEN` and `CLOUDFLARE_ACCOUNT_ID`.
- Until an app's repository has both secrets, the publish step is skipped
  with a warning and the run stays green, so a release that only ships
  Android is not marked as failed. The site is still built and kept as an
  artifact.
- `tool/fetch_sqlite3mc_wasm.sh` stops with a clear message when the app's
  locked `sqlite3` package is not the version the wasm file was built for.
  A mismatch used to build fine and then never open the store in the
  browser.
- The web kit's content security policy allows `api.pwnedpasswords.com`,
  so the breached password check at sign-up works in a browser (only the
  first five characters of a hash are sent, as on the phone).

### ZT Family: hourly event cap holds for requests sent together (database)

- Migration `20261118130000_family_events_cap_lock`. `family_events_guard()`
  takes a lock per member and circle before counting, so two inserts sent at
  the same moment can no longer both pass the 1200 an hour cap.

### Settings for an app that works without an account (`zero_trust_core`)

- `ZtSettingsPage(accountOptional: true)`: while nobody is signed in, the
  rows that need an account are hidden (password, sign out, sync, plan,
  storage, auto-lock, biometrics, lock now, recovery key, export, delete
  account) and Appearance, the app's own rows, About and the other apps
  stay. `onSignIn` adds "Sign in or create an account" under Account.
  Crash reports need no account, so that row stays too (alone under
  Security) in apps that set up a reporter.
  Made for ZT Clock, which rings alarms without an account. New strings
  `signInOrCreateAccount` and `signInToBackUpAndSync`, English and Hebrew.
- Upgrade: nothing to do. Both are off by default, so every other app's
  settings screen is unchanged.

### The planning engine for ZT Calendar's Planner (`zt_scheduler`, new package)

- New pure Dart package `packages/zt_scheduler`: `plan()` fits tasks and
  habits into the free time around a calendar's events and returns the
  blocks to add, move and remove. No AI, no network, no storage: it runs
  on the device and the same inputs always give the same plan.
- Rules: done, locked and current blocks stay; habits go nearest their
  ideal time; tasks go most important first, then nearest due date, in
  whole blocks where they fit; a task short of time for its due date may
  use more blocks in a day and go ahead of tasks with time to spare;
  what doesn't fit is planned after the due date and reported.
- Blocks stay where they are from one plan to the next unless they must
  move, and a moved block keeps its id, so the app updates one event.
  Planning again from a plan's own blocks changes nothing.
- Tested with 74 tests: named scenarios for every rule, and randomized
  calendars checked against the rules. New CI job `zt_scheduler`.
- Upgrade: nothing to do in apps. Nothing uses the package yet; ZT
  Calendar will depend on it when the Planner screens are built. See
  `packages/zt_scheduler/README.md`.
### Web kit, platform capabilities and the web lock policy (`zero_trust_core`)

- `tool/apply_web_kit.sh` writes a web app's `index.html` (strict Content
  Security Policy, loading screen), `manifest.json`, `zt_boot.js`,
  `flutter_bootstrap.js`, `_headers` and the pinned `sqlite3mc.wasm` from
  the templates in `web-kit/`.
- Fonts: Flutter on the web fetched Noto fonts from Google Fonts for Hebrew,
  emoji and other scripts. The kit serves them from the app's own site
  (`fallback-fonts/`, filled by `tool/fetch_fallback_fonts.sh build/web`),
  so a web app calls no third party at all.
- `ZtCapabilities` / `ztCapabilitiesProvider`: what the running platform can
  do (widgets, reminders, biometrics, on-device speech and OCR, camera
  scanning, phone integration), so apps hide phone-only features on the web
  and desktop.
- Web lock policy: password on every visit by default. Settings gains, in a
  browser only, "Remember on this browser" (opt-in; the key is kept sealed
  by a non-extractable browser key, `WebSessionKeyStore`) and "Sign out and
  remove data from this browser" (`ztWipeBrowserStorage`). New strings in
  English and Hebrew. Phones and desktop apps look and behave as before.
- `accountServiceProvider` now takes its session key store from
  `ztPlatformSessionKeyStore()`.
- Upgrade: nothing for phone apps. A web app runs the two scripts above and
  gates phone-only features with `ztCapabilitiesProvider`.
### ZT Family: release checks and location tables (`zt_release_checks`, database)

- New suite app id `family` (ZT Family). Its data key, signing key and a
  synced item were made with core and checked independently with Python
  (hashlib, hmac, cryptography), like the other apps' vectors. Nothing
  changes for the existing apps.
- Migration `20261118120000_family_location_tables`. Two tables for the
  sealed location updates of a family circle (a shared space of app
  `family`): `family_latest` (one row per member device, what the map
  reads) and `family_events` (history: points, arrivals, check-ins, SOS),
  plus `family_settings` (days of history a circle keeps, 7 by default,
  1 to 30, set by an owner with `family_set_history_days`). Ciphertext
  only. Only the circle's members read them; everyone writes only as
  themselves (the server sets the sender and the time, so nothing can be
  backdated or put in someone else's name); rows must be sealed under the
  circle's current key; events can't be edited; a member's rows go when
  they leave, are removed or delete their account. `family_purge_history`
  runs hourly (pg_cron) and deletes history past the window and devices
  silent for 30 days. Both tables are in the realtime publication.
- Upgrade: nothing to do in the existing apps. Live database: paste
  `family-location-tables.sql` once (needs the shared spaces migration).

### Release checks know ZT Home (`zt_release_checks`)

- New suite app id `home` (ZT Home, the smart home app). Its data key,
  signing key and a synced item were made with core and checked
  independently with Python (cryptography: HKDF, AES-GCM, Ed25519), like the
  other apps' vectors. Nothing changes for the existing apps.

### Unlimited plan for the owner (`zero_trust_core`, database)

- Migration `20261118090000_core_unlimited_plan`. New hidden plan
  `unlimited`, ranked above Plus, never sold: the project owner gives it
  by hand with `zt_grant_plan('<user id>', 'unlimited', null, 'owner')`.
  No storage limit (every limit is 2^53 - 1) and every feature, also ones
  added later: its `features` are `*`, which `zt_has_feature()` now treats
  as "all of them". The 1 MiB cap per synced item stays, as on every plan.
- Nobody can give it to themselves: plans, subscriptions and
  `zt_grant_plan` stay closed to apps. A bought Plus on the same account
  changes nothing, because the highest-ranked plan wins.
- Dart: `ZtPlan.has()` is true for every feature on that plan
  (`ZtPlan.hasEverything`, `ZtPlan.everyFeature`). `ZtStorageUsage` gains
  `itemsUnlimited` and `attachmentsUnlimited`; the Storage row then reads
  "2.4 MB used, no limit" without a bar. `ZtPlansScreen` hides the Plus
  offer for an account on a plan other than Plus.
- Upgrade: nothing to do in apps. Gate paid features with `plan.has(...)`
  and `zt_has_feature(...)` only, never by comparing the plan id, so the
  Unlimited plan keeps including them. Live database: paste
  `core-unlimited-plan.sql` once (needs the plans migrations).

### Sign-up says when the email could not be sent (`zero_trust_core`)

- When the account server can't send a confirmation, reset or change-email
  message (its mail provider refused or failed), sign-up and Forgot password
  now show "We couldn't send the email. The problem is on our side, not
  yours. Try again later." instead of "Our server isn't responding right
  now". New string `errEmailNotSent`, English and Hebrew. No app changes
  needed.

### Billing backbone and Plans screen (`zero_trust_core`, database)

- Migration `20261117090000_core_billing_backbone`. New `zt_billing_products`
  (what each store sells, inactive until launch; Play products
  `zt_plus:monthly` and `zt_plus:yearly` are seeded switched off) and
  `zt_billing_events` (every store notification, stored once). Neither is
  writable by apps.
- `zt_apply_billing_event(...)`, callable only with the service role (store
  webhooks and verification edge functions). It is idempotent (a repeated
  event returns `duplicate`), ignores events older than what is already
  stored (`stale`), refuses to move a purchase to another account
  (`owner_mismatch`) and records the result on the event row.
- Reconcile helpers for a nightly job: `zt_billing_due_for_check`,
  `zt_billing_expire_lapsed` (manual grants are left alone) and
  `zt_billing_purge_events` (13 months). Owner views `zt_billing_summary`
  and `zt_billing_problems`.
- `zt_subscriptions` gains `product_id` and `provider_updated_at`.
- Dart: `ZtBillingStore` interface with `ztBillingStoreProvider` (null by
  default, so nothing can be bought until a store is wired in) and
  `FakeBillingStore` for tests and demos.
- `ZtPlansScreen`: current plan, Plus benefits, prices from the store,
  buy, pending and failed states, Manage subscription, Restore purchases,
  and the "renews automatically, no free trial" note. English and Hebrew.
- Upgrade: nothing to do in apps yet. Live database: paste
  `core-billing-backbone.sql` once (needs the plans migrations).

### Settings links default to zerotrust.bz (`zero_trust_core`)

- `ZtSettingsPage` now shows Help and feedback, Privacy policy and Terms
  of use whenever `onOpenUrl` is set. Without their URLs they open
  https://zerotrust.bz/support/, /privacy/ and /terms/
  (`ztSupportUrl`, `ztPrivacyPolicyUrl`, `ztTermsUrl`).
### Install channel and "Support the project" (`zero_trust_core`)

- New `ZtInstallChannel` (`direct`, `play`, `appStore`), set at build time
  with `--dart-define=ZT_CHANNEL=...` and readable as
  `ZtAppConfig.channel`. A build without the flag counts as a store build
  (`play`, or `appStore` on Apple), so nothing that store rules forbid can
  appear by accident.
- Settings → About shows **Support the project** (GitHub Sponsors) only
  in `direct` builds with `onOpenUrl` set. Google Play and the App Store
  forbid links to other ways of paying, so store builds never show it.
  Turn it off with `ZtSettingsPage(showSponsor: false)`.
- Upgrade: add `--dart-define=ZT_CHANNEL=direct` to the APK build in each
  app's release workflow (the GitHub release APK), and leave it off for the
  Play `.aab`. No other change needed.

### Release checks know ZT Quests (`zt_release_checks`)

- New suite app id `quests` (ZT Quests). Its data key, signing key and a
  synced item were made with core and checked independently with Python
  (hashlib, hmac, cryptography), like the other apps' vectors. Nothing
  changes for the existing apps.

### Optional "stay unlocked" (`zero_trust_core`)

- Settings → Auto-lock has a new last choice, **Never, even after closing
  the app**. It keeps the key in the phone's key store
  (`SecureSessionKeyStore`) so `ZtUnlockScreen` opens the vault on its own
  after the app is closed. Opt-in: the default and the existing choices
  (Immediately, 1, 5, 15 min, Never) are unchanged.
- Turning it on explains the trade-off and asks for the fingerprint or
  password. Only offered on phones with a screen lock; dropped if the
  screen lock is removed. "Lock now", sign-out, account deletion and any
  other choice remove the kept key.
- "Export my data" now asks for the fingerprint or password
  (`ztConfirmIdentity`). Changing the password, a new recovery key and
  deleting the account already asked.
- New: `SessionKeyStore`, `AccountService(sessionKeys:)`,
  `rememberSession`, `resumeSession`, `forgetSession`,
  `stayUnlockedAvailable`, `ztStayUnlockedProvider`.

**Upgrade note:** move the core pin. Apps that build `ZtUnlockScreen` and
`ZtSettingsPage` need no other change.

## 0.12.0

Release checks every app runs in CI, Google Play's location disclosure for
place reminders, more widget kit icons, and the database side of ZT
Calendar booking pages. `zero_trust_core` itself has no code change, so
apps do not need to move their core pin for this release.

### Release checks for every app (`packages/zt_release_checks`)

A new pure-Dart package that each app runs in CI with
`dart run zt_release_checks --app <id> --database`: fixed key and sync
vectors for all nine apps run inside the app's own dependencies, cross-app
and pre-core sign-in, app setup checks (no cryptography_flutter, pinned
core, encrypted SQLite, INTERNET permission, no committed secrets) and the
database rules plus every table and function the app calls, built from the
app's pinned core. No change to `zero_trust_core` or the database.

**Upgrade note:** add `zt_release_checks` as a dev dependency (any commit
from this one on) and the CI steps from the package README.

### Place reminder disclosure

- zt_places: the place-reminder permission banner now reads as Google
  Play's background location "prominent disclosure" (what the location is
  for, that it is used while the app is closed or not in use, and that it
  stays on the phone). Notes and Tasks need it before their Play review.

### Widget kit

- **Widget kit: more icons and lists** (roadmap W4, W6, W7, W9). New kit
  icons checklist, image, message, pin, dropdown and chevron start/end
  (mirrored in Hebrew), an accent ring for "today", and a README section on
  scrolling list widgets (`RemoteViewsCompat`). Resources only: apps copy
  them with `apply.sh`, no Dart change.

### Calendar booking pages (database only)

- New tables and public functions for ZT Calendar booking pages (roadmap
  K15): `supabase/migrations/20261112090000_calendar_booking_pages.sql`.
- Free slot fixes: buffers after meetings that already ended, and days when
  the clocks change (`20261112100000_booking_slots_buffer_and_dst.sql`).

## 0.11.0

Sharing between Zero-Trust users, plans groundwork, web and desktop
support, opt-in crash reports and the fixes found while reviewing them.
Apps that share must all be on this version: older ones cannot read the
member records it writes.

### Shared spaces trust chain

Each admin now vouches for a member in a row of their own,
`zt.member/<userId>/by/<adminId>`, which only that admin may write. Before,
a second admin confirming someone re-signed every member row, and a new
device of the creator could no longer learn who is in the space.

**Upgrade note:** every app that shares must move to this version together.
Older builds cannot read the new rows.

### Invite links per app

Invite links are now `https://zerotrust.bz/join/<app>#zt1.…` (the app id
was only after the `#` before). All sharing apps claimed the same `/join`
path, so on a phone with two of them Android opened every invite in the one
installed last. Links in the old form are still read when pasted or scanned.

Upgrade notes: in `AndroidManifest.xml`, change the invite intent filter to
`android:pathPrefix="/join/<appId>"` (for example `/join/meds`). The website
serves `/join/<app>/` from Zero-Trust-Website.
### Space stores and locking

Fix: a vault lock while a shared space's local store was opening could use
the already zeroed key, see the file as unreadable and move it aside (with
any unsynced edits), and leave a store open that nothing closed. The opener
now copies the key first, stops when locked, closes a store that finished
opening too late, and opens each space only once. No app change.

### Invite proof check

Database fix (migration `20261111200000_invite_null_proof`): answering a
shared-space invite with no proof is now refused. Before, it used up the
invite without the link's token. No app change; run the SQL once live.

### Crash fingerprint on the web

Fix: `ZtCrashReport.fingerprintOf` used a 64-bit integer literal, which does
not compile for the web, so the web build of anything using the core failed.
It now computes the same FNV-1a hash with BigInt and always returns 16 hex
digits (it could return a leading minus sign before). No app change.

### Sharing screens

New package `packages/zt_sharing_ui` with the sharing screens, lifted from
Tasks and made app-neutral so Notes, Tasks, Calendar and later apps look the
same: `ZtSpacePage` (members, roles, remove, leave, delete for everyone,
waiting-to-join code), `ZtInvitePage` (QR, copy, send, invite as owner),
`ZtJoinSpacePage` (paste or scan, refuses other apps' links, shows the code),
`ztConfirmJoin`, `ZtJoinRequestCards`, `ztAskSharingName` and
`ztSharingNameProvider` (the shared name, kept in the account's own store as
kind `zt.sharing_name`). English and Hebrew. No change to `zero_trust_core`.

### Z26: web and desktop

The core now builds and runs on the web and on Windows, macOS and Linux.
Additive: Android and iOS apps change nothing.

- **Encrypted local store in the browser.** `ZtLocalStore` opens SQLite3
  Multiple Ciphers as WebAssembly with the file in IndexedDB, encrypted under
  the same key as on a phone. Web apps ship `web/sqlite3mc.wasm` from
  `tool/fetch_sqlite3mc_wasm.sh` (pinned version and checksum).
- **Biometric unlock only where hardware gates the key** (Android, iOS).
  Desktop and web report it unavailable instead of keeping the key in an
  ordinary keychain.
- **One browser tab at a time** per account store (Web Locks); another tab
  gets `LocalStoreInUse`, shown as "already open in another tab" (English and
  Hebrew).
- **Attachments on the web** go into `DatabaseAttachmentCache` (IndexedDB), so
  attachments added offline and their waiting uploads and deletes survive a
  reload.
- **Export on the web** downloads the zip.
- `example/`: a smoke-check app; CI builds it for the web.

### Z25: plan groundwork

Plans and what each allows, with no payment provider yet. Needs migration
`20261111130000_core_v11_plans` on the database. Every account stays on the
free plan, whose limits are exactly the Z17 defaults, so nothing changes for
users. Additive: apps change nothing unless they show the plan.

- **Plans.** `zt_plans` (public catalogue: limits, translated names,
  feature switches such as `drive` or `vpn`) and `zt_subscriptions` (who is
  on which plan, from where: manual, Google Play, App Store or web; status
  and period end). Clients only read; the owner or a later billing webhook
  writes. No payment details are stored, only the store's reference.
- **Limits follow the plan.** `zt_storage_limits_for` now takes a
  per-account override first, then the account's plan, then free. A lapsed
  period keeps the plan for 3 more days so late store renewals don't drop
  anyone to free.
- **Server checks.** `zt_has_feature('drive')` for later features' policies
  and edge functions; `zt_grant_plan(user, plan, until, note)` for the owner
  to give a plan by hand (SQL editor only).
- **In the apps.** `ztPlanProvider` / `ZtPlan` (`has('drive')`, `nameFor`),
  and `ZtPlanTile` ("Plan: Free", renewal date, payment problem), shown by
  `ZtSettingsPage(showPlan: true, onOpenPlans: ...)`. English and Hebrew.
- **Plus plan, hidden.** Migration `20261111150000_core_v11_plus_plan` adds
  `plus` (one plan for every app: 1 GiB synced data, 20 GiB attachments) with
  `offered = false` until payments exist; the owner grants it to beta
  testers with `zt_grant_plan`.

### zt_places: on-device place reminders

New package `packages/zt_places` (Flutter plugin, Android): "remind me when
I arrive at / leave a place" for Notes (N16), Tasks (T11) and later apps.
Separate from `zero_trust_core`, so only apps that use it ask for location.

- **On the phone only.** Android's own `LocationManager` proximity alerts
  (AOSP, no Google Play services). No map tiles and no address search, since
  both send the location to a server. The OS keeps only the place, the
  reminder's title and text, and an app payload.
- **API.** `ZtPlaceReminders.sync(reminders, style:)` makes the watched list
  exactly what the app passes (apps keep reminders and "My places" in their
  own encrypted store). A reminder fires once; a new id arms it again.
  `ZtPlaceTrigger.arrive / leave`; "arrive" set while already there waits
  until the phone has left once. Re-registered after reboot and app update.
- **Per-app look.** `ZtPlaceNotificationStyle`: channel, small icon, lock
  screen title and an optional "Done" button.
- **Events.** `events` stream of fired / done / tap (with the payload),
  including ones queued while the app was closed (`collect()` on unlock and
  resume).
- **Place picker.** `ZtPlacePickerPage`: arrive or leave, "My places", the
  current location, or pasted coordinates and map links (`ZtLatLng.tryParse`
  reads geo:, Google, Apple and OpenStreetMap links), name and radius. English
  and Hebrew (`ZtPlacesStrings`), right to left.
- **Permissions.** `permissions()`, `requestLocation()`,
  `requestBackground()` ("Allow all the time"), `requestNotifications()`,
  `openSettings()`. Tests use `ZtPlaceRemindersFake`.
- **Fixes after review.** An "arrive" reminder set while known to be
  outside, or that has seen the phone leave, now fires on the next arrival
  even within the first two minutes. Events read from the phone's queue
  while no app code listens (before unlock) wait for the first listener
  instead of being dropped. `ZtLatLng.tryParse` returns null instead of
  throwing on a broken %-escape.

Using it from an app:

```yaml
  zt_places:
    git:
      url: https://github.com/EdoSag/Zero-Trust-Core.git
      path: packages/zt_places
      ref: <tag or commit>
```

iOS (region monitoring) is not built yet; `supported` is false there.

### Z24: sharing between Zero-Trust users

Shared spaces: encrypted items several accounts share (a child in Meds; later
shared notes, task lists, calendars, address books). Needs migration
`20261111090000_core_v10_shared_spaces` on the database. Additive: apps that
don't use sharing change nothing.

- **Sharing identity.** `ZtIdentity` (zt_crypto): an X25519 + Ed25519 pair
  derived from the account DEK, the same in every app and on every device,
  never stored on the server. `VaultUnlocked.identity` holds it while
  unlocked; locking zeroes it.
- **Key handover.** `KeyWrap` seals a space key for one person (X25519 with a
  fresh ephemeral key, HKDF, AES-GCM bound to space, epoch and recipient);
  the admin's identity signs every handover.
- **Invites by link and QR code.** `SpaceInviteLink`: the token and the
  inviter's key fingerprint travel only in the link's fragment; the server
  keeps the token's hash. The invitee's answer is sealed under the token, so
  the server can't swap their key. `VerificationCode` gives both phones the
  same 8 digits to compare before the admin confirms.
- **Member list inside the space.** Names and public keys are encrypted,
  admin-signed `zt.member/<userId>` items. Trust starts from the inviter's
  fingerprint and follows admins' signatures; rows from unknown authors,
  forged rows, keys nobody trusted signed, admin-only rows from members and
  rows from removed members are all refused.
- **Roles.** Admin (members, admin-only items) and member. Apps mark their
  admin-only kinds with `SpacePolicy`; the server enforces it too.
- **Removal rotates the key** in the same step (`zt_remove_space_member`);
  when someone leaves or deletes their account, an admin's device rotates on
  its next sync. The last admin leaving promotes the longest-standing member.
- **Sync** reuses `ItemSyncEngine` (now with a pluggable `ItemCodec`; the
  account's own items are byte-for-byte unchanged): offline edits, hybrid
  clock, last-writer-wins, tombstones, live updates, per-space storage limits
  (1 MiB per item, 50 MiB and 100,000 items per space).
- **App wiring.** `ztSpacesProvider` (`SpacesController`) lists, opens and
  syncs the app's spaces (live, on resume, after edits, every 5 minutes, and
  when memberships or keys change), with create, invite, answer, pending
  joins, confirm, remove, roles, rename, leave and delete. Each space has its
  own encrypted local store. `InMemorySpaceServer` stands in for Supabase in
  app tests.
### Owned items in shared spaces

Additive, client side only (no database change).

- **Items owned by one member.** `SpacePolicy(ownedPrefixes: {...})`: an item
  `<prefix><userId>` (or `<prefix><userId>/...`) can be written or deleted
  only by that member, not even by an admin. `SharedSpace.save`/`delete`
  refuse it locally, and other members' devices reject such rows from anyone
  else (the author is signed into every row), so a changed app can't post
  numbers in someone else's name. Fitness challenges use it for each
  person's progress.

## 0.10.0

Hebrew and English in every app.

- **Hebrew** for every core screen (sign-in, unlock, recovery, onboarding,
  "How your data is protected", settings, errors), right-to-left.
- **Language setting** under Settings → Appearance → Language: English (the
  default), עברית, or the phone's language. Kept per install, like the theme
  (`ztLanguageProvider`, `ZtLanguageController.preload()`).
- `ZtLanguages.supported` and `ZtLanguages.delegates` for `MaterialApp`.
- Loading a language sets `Intl.defaultLocale`, so dates and numbers follow
  the app's language.
- Email and recovery key fields stay left-to-right in Hebrew.

Upgrade: in `main()` call `await ZtLanguageController.preload();` before
`runApp`, and give `MaterialApp`
`locale: ref.watch(ztLanguageProvider)`,
`supportedLocales: ZtLanguages.supported` and
`localizationsDelegates: [AppL10n.delegate, ...ZtLanguages.delegates]`.
An app that skips this keeps working in English.

## Unreleased (Android widget kit)

- **Home screen widget kit** (`android-widget-kit/`, roadmap W1-W3). Shared
  Android resources for every app's widgets: rounded corners that follow the
  launcher, Material You colours on Android 12+, light and dark, text styles,
  buttons and icons, plus the rules for the header, the locked state, sizes
  and the "Show details on the home screen" switch. Copied into an app with
  `android-widget-kit/apply.sh <app> <accent>`. No Dart code changes, so no
  new tag is needed.

## Unreleased (database only)

- **Old tables removed.** Migration `20261110120000_drop_unused_tables` drops
  the pre-core tables (`encrypted_vault`, `encrypted_tasks`,
  `encrypted_task_items`, `encrypted_notes`, `encrypted_contacts`, plus the
  never-used `encrypted_sms`, `encrypted_note_items`,
  `encrypted_contact_items`), the old Contacts photo bucket policies and the
  PostGIS extension. No Dart code changes. Apps whose old-data import reads
  these tables must treat a missing table as "nothing to import".

## 0.9.0

Storage limits and server cleanup (Z17), and Supabase advisor fixes (Z18).
Needs the three `20261110…` migrations on the database; until they are
applied the new code behaves exactly like 0.8.1 (no limits are reported, the
storage row stays hidden). No key or sign-in changes.

- **Per-account storage limits.** The server counts each account's synced
  data (`zt_storage_usage`) and refuses growth past its limits: 1 MiB per
  item, 50 MiB and 100,000 items of synced data, 500 MiB of attachments
  (overridable per account in `zt_storage_limits`). Deleting is never
  refused.
- **Sync handles a full account.** Deletes are pushed before edits, so a
  full account can always free space. When the server refuses a batch, the
  engine pushes item by item so everything that fits still goes up; refused
  edits stay on the device, waiting. `SyncResult` / `SyncStatus` gain
  `storageFull` and `tooLarge`, and `ZtSyncStatusTile` says so.
- **Storage row.** `ZtSettingsPage(showStorageUsage: true)` adds
  `ZtStorageTile` ("2.4 MB of 50 MB used", with a bar), backed by
  `ztStorageUsageProvider` (`zt_my_storage()`).
- **Tombstone cleanup.** The server removes deleted-item tombstones after 180
  days (daily `pg_cron` job). A device that hasn't synced for 150 days does a
  full re-sync and drops items the server no longer has
  (`ItemSyncEngine.fullResyncAfter`); its own unpushed edits are kept.
- **Advisor fixes.** The key-history trigger function is no longer callable
  over the API, and PostGIS's `spatial_ref_sys` is read-only to app users.

Upgrade: change the ref to `v0.9.0`. Optionally pass `showStorageUsage: true`
to `ZtSettingsPage`.

## 0.8.1

Faster password unlock. No API, key or database changes: every key comes out
byte for byte the same.

- **Key stretching about 4x faster.** The 600k-round PBKDF2 now runs on a
  dedicated pure-Dart PBKDF2-HMAC-SHA256 (`fast_pbkdf2.dart`) that hashes
  HMAC's key pads once and allocates nothing per round. Since 0.7.1 pinned
  key derivation to the generic pure-Dart classes, a password unlock took
  10-15 seconds on a mid-range phone; this brings it to a few. Checked
  against RFC 7914 vectors, the existing golden vectors and `DartPbkdf2` on
  random inputs. The web keeps the library code.
- **Unlock derives while it fetches.** `AccountService.unlock` with a key
  copy on the device runs the derivation while the server's copy is
  fetched (up to `onlineTimeout`), instead of one after the other. The
  server's copy still wins when it differs.

Upgrade: change the ref to `v0.8.1`.

## 0.8.0

Polish before launch. No breaking changes, no database changes; every
addition is opt-in, and sign-in, keys and sync work exactly as before.

- **Onboarding** (Z12): `ZtOnboardingScreen`, three pages shown once
  (`ztOnboardingSeenProvider`). `ZtSignInScreen(offerBiometrics: true)` offers
  biometric unlock straight after sign-in
  (`AccountService.enableBiometricsAfterSignIn`, no second key derivation).
- **Export my data** (Z4): `ZtSettingsPage(onDataExported: ...)` adds the row;
  it warns, builds a ZIP (`data.json` grouped by kind, decrypted attachments,
  a README) and hands the file to the app, usually for the share sheet.
- **Settings links** (Z5): `termsUrl`, `supportUrl` ("Help and feedback")
  next to `privacyPolicyUrl`, and an "Open-source licences" row.
- **Languages** (Z9): every core string now comes from
  `lib/l10n/zt_en.arb` via `ZtL10n`. English only for now; the wording is
  unchanged. New dependencies: `flutter_localizations`, `intl` (any version),
  `archive`.
- **Accessibility** (Z10): tests on every shared screen, light and dark,
  for tap-target size, labels and text contrast, plus layout at 200% text.
  Headings are marked as headings, sign-in errors are announced, the
  recovery key is read out letter by letter, and the strength meter reads
  its tip.
- **Tests and CI** (Z19): fixed key vectors (checked against Python's
  hashlib) so a dependency bump can't silently change keys; tests that an
  account made in any app, or a pre-core account upgraded in one, opens all
  four; format checks; pinned Flutter 3.47.9; a Deno lint/type-check job for
  the delete-account function; a check that generated strings match the ARB.
- The password dialogs ignore an empty password instead of running the slow
  key derivation.

Upgrade: change `ref:` to `v0.8.0`. Optional: add `ZtL10n.delegate` to
`localizationsDelegates`, pass the new settings parameters, show
`ZtOnboardingScreen` and set `offerBiometrics: true`.

## 0.7.2

- **New Tasks mark**: a checklist on cyan instead of a check in a circle on
  blue, which looked too much like Google Tasks. Shows on sign-in, unlock and
  in "Other Zero-Trust apps" in every app.
- **`ZtLauncherIcons`**: draws an app's launcher icons (Android adaptive and
  themed, older Android, iOS, web) from the same brand mark. Upgrade: add
  `tool/launcher_icon_test.dart` and run `flutter test tool/launcher_icon_test.dart`.

## 0.7.1

Fixes sign-in and unlock in apps that include `cryptography_flutter`
(Fitness and Notes): they showed "Something went wrong" before contacting
the server.

- Key derivation (PBKDF2, HKDF, the email salt, the recovery-key checksum)
  now always uses the pure-Dart implementations. With `cryptography_flutter`
  installed, HMAC ran through Android's javax.crypto, which rejects the
  empty HMAC key that HKDF uses when there's no salt. The derived keys are
  byte-for-byte the same as before, so no account or data changes.
- No upgrade steps. Apps can also drop `cryptography_flutter` if they don't
  use it.

## 0.7.0

Shared building blocks the other apps need before they move onto the core.
No breaking changes; pre-core accounts sign in and keep their data exactly
as before.

- **Typed collections** (`ZtCollection<T>`): each kind of item (notes,
  notebooks, tasks, lists, contacts…) gets `fromJson`/`toJson`, `list`,
  `get`, `watch`, `save`, `delete`. Items carry `kind` and a schema version
  (`_v`); older items go through `upgrade` on read, items from a newer app
  version are listed by `newerItems` and never overwritten, and fields the
  app doesn't know are kept on save. A collection with `kind: null` owns
  items without a `kind`, so everything Notes has written stays readable.
- **Encrypted attachments** (`ZtAttachments`, `ztAttachmentsProvider`):
  images, photos and files up to 20 MB, encrypted on the device with their
  own key (kept inside the item) in authenticated 256 KiB chunks
  (`AttachmentCipher` in `zt_crypto`). Stored locally first so they show
  offline; uploads and deletes wait for the network and are retried after
  every sync. Private bucket `zt-attachments`, own folder only.
- **Auto-lock and system screens**: `VaultController.whileShowingSystemUi`
  keeps the vault unlocked while a file/photo picker, permission prompt or
  share sheet covers the app (up to 15 minutes away).
- **"How your data is protected"** screen (`ZtDataProtectionScreen`), linked
  from Settings → Security.
- **Clearer errors**: `ztErrorMessage` also covers sync, storage and
  attachment errors; the sync row says why it failed.
- **New passwords** (sign-up, change, reset) show a strength meter, must
  rate "Good" or better, and are checked against known breaches (Have I Been
  Pwned, k-anonymity: only 5 hex characters of the SHA-1 leave the device;
  skipped when offline). Signing in is never checked.
- **One brand look**: `ZtSuite` lists the four apps with their accents and
  store ids; `ZtBrandMark` on sign-in, unlock and settings; `ZtThemeBuilder`
  applies the app's accent, remembers light/dark/system, and offers
  wallpaper colours (Material You) under Appearance; `ZtSpacing` tokens.
- **Other Zero-Trust apps** section in Settings (needs `onOpenUrl`).

Upgrade notes:

- Wrap `MaterialApp` in `ZtThemeBuilder` instead of passing `ZtTheme.light()`
  yourself (optional, but it's what remembers the theme choice).
- Wrap file pickers, camera and permission prompts in
  `vaultControllerProvider.notifier.whileShowingSystemUi(...)`.
- `ZtTheme.light(accent:)` now uses the accent's tonal colours for the
  secondary roles instead of the raw colour.
- Server: `20261109103420_core_v7_attachments_bucket.sql` (the
  `zt-attachments` bucket) is live since 2026-11-09.
- Android: `api.pwnedpasswords.com` must be reachable (no network-security
  config blocks it by default).

## 0.6.0

Lock and account hardening.

- **Auto-lock on background.** The vault locks when the app returns after
  the auto-lock delay in the background, checked against the clock so it
  works even when the OS suspended the app, or as soon as the app is hidden
  when set to "Immediately". Apps no longer need to call `lock()` themselves.
- **Auto-lock picker** in `ZtSettingsPage`: Immediately, 1, 5, 15 minutes or
  Never, kept in secure storage (`ztAutoLockProvider`,
  `ztPreferencesStoreProvider`). `ZtAppConfig.autoLockAfter` is the default.
- **Email confirmation works.** `AccountService.signUp` throws
  `EmailConfirmationSent` when Supabase requires confirmation, and keys are
  created at the first sign-in instead. `signIn` throws `EmailNotConfirmed`
  before then; `resendConfirmation` sends the link again.
  `ZtSignInScreen` handles both and takes `emailRedirectTo`.
- **Password change and recovery sign out every other device.** Recovery
  also replaces the recovery key that was just used, returned as
  `UnlockResult.newRecoveryKey`.
- **Sensitive actions re-check the password with the server.**
  `changePassword`, the new `newRecoveryKey(password)` and
  `deleteAccount(password:)` sign in again first. The `delete-account`
  function refuses a session without a password sign-in in the last 10
  minutes.
- **Faster unlock.** The password KDF runs on a background isolate, so the
  UI no longer freezes for seconds, and sign-up derives it once instead of
  twice. The unlock button shows a spinner, and `ZtUnlockScreen` takes
  `onForgotPassword`.
- **Clearer errors**: offline, too many attempts, server down, and session
  ended each get their own message.

Upgrade notes:

- `deleteAccount()` is now `deleteAccount(password: ...)`.
- `AccountBackend` has `signUp` returning `bool`, `resendConfirmation` and
  `signOutOtherDevices` (only matters for custom backends).
- Remove any `lock()` call on `AppLifecycleState.paused`; it now overrides
  the user's auto-lock choice.
- Handle `newRecoveryKey` from `ZtResetPasswordScreen` like after sign-up.
- Server: redeploy the `delete-account` function. To require email
  confirmation, turn on "Confirm email" in Supabase Auth.

## 0.5.1

- Locking the vault now really stops sync. Before, `SyncController` picked
  up the engine that had just been closed and kept retrying with it (and
  reopened its realtime subscription) until the next unlock.

No app changes needed.

## 0.5.0

Shared app plumbing, so each app stops building its own.

- `ZtLocalStore`: the on-device store, a SQLite file encrypted as a whole
  (SQLite3 Multiple Ciphers) under a key derived from the app key, one file
  per account. `ztLocalStoreProvider` opens it on unlock and closes it on
  lock; an unreadable file is set aside and re-synced.
- `SyncController` (`ztSyncControllerProvider`): syncs on unlock, on resume,
  2 s after edits, every 5 minutes, and backs off after failures (5 s
  doubling to 5 minutes), plus realtime. Its `SyncStatus` drives the shared
  `ZtSyncStatusTile` ("Synced 2 min ago"), shown by
  `ZtSettingsPage(showSyncStatus: true)`.
- `ztDeviceIdProvider`: a stable per-install id in secure storage.
- `ItemSyncEngine.fromVault` derives the signing keys itself. The engine now
  keeps its own copy of the app key and refuses to run after `close()`, so a
  sync still running when the vault locks can't seal data with a zeroed key.
- `LegacyImporter` and `SyncController.importLegacy`: moves pre-core data
  into synced items once per device, then drops the legacy key
  (`VaultController.forgetLegacyKey`). Imported items are dated 2000-01-01,
  so any real edit wins over them, even one made while another device was
  importing. `ItemSyncEngine.save` takes an optional `at` for this.
- Deleting the account also deletes this app's local store.

Upgrade notes: add to the app's `pubspec.yaml`

```yaml
hooks:
  user_defines:
    sqlite3:
      source: sqlite3mc
```

(without it `ZtLocalStore.open` throws rather than writing plain text).
Apps that keep their own `LocalItemStore` override `ztLocalStoreProvider`.

## 0.4.0

Sync reliability.

- Edit times use a hybrid logical clock, so a phone whose clock is behind no
  longer loses with a later edit.
- Database (`20261022180100_vault_items_future_guard.sql`): `vault_items`
  skips writes dated more than 10 minutes ahead of the server.
- Pulls overlap the last 30 s, so out-of-order commits aren't missed.
- Rows that fail verification or decryption are retried on every sync
  (`SyncResult.rejected` now lists all of them, not just this sync's).
- Changes upload in batches of 200 (`SyncBackend.pushAll` replaces `push`;
  new `SyncBackend.fetch`).
- Migration files renamed to the versions recorded in the live database;
  the deferred Fitness policy fix moved to `supabase/deferred/`.

Upgrade notes: implement `LocalItemStore.dirtyItems`, `rejectedIds` and
`setRejectedIds`. The migration is live since 2026-10-22.

## 0.3.0

- Sign-in sends the raw password only to not-yet-upgraded pre-core accounts
  (`zt_needs_legacy_sign_in`).
- `profiles` key guard and `profile_key_history`.
- Offline unlock from the device's copy of the sealed keys; biometric
  unlock.

Upgrade notes: `flutter_secure_storage ^11`; Android
`FlutterFragmentActivity` and `minSdk` 28; iOS `NSFaceIDUsageDescription`.

## 0.2.0

- `ItemSyncEngine` over `vault_items`; shared sign-in, unlock, recovery and
  settings screens.

## 0.1.0

- `zt_crypto` and the account service.
