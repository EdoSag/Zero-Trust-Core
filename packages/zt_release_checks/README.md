# zt_release_checks

The release checks every Zero-Trust app runs in CI, so a broken sign-in,
upgrade or sync is caught before a release instead of on a phone. One copy
here, the same checks in every app.

Run from the app folder after `flutter pub get`:

```sh
dart run zt_release_checks --app notes              # config + Flutter checks
dart run zt_release_checks --app notes --database   # + database, needs a throwaway Postgres (PGHOST etc.)
```

## What it checks

**Inside the app** (`templates/release_checks_test.dart`, copied into the
app's `test/` folder, run with the app's own dependencies, then removed):

- Keys: the email salt, sign-in secret, key-encryption key, pre-core data
  key, keys stored by core 0.7 (password and recovery key) and this app's
  data and signing keys all match fixed vectors. A dependency or core change
  that alters any of them would lock existing users out.
- Sync: an item sealed and signed by core 0.11 still opens in this app; a
  new item round-trips and is unreadable on the server; no other app's key
  can open or forge this app's data.
- Account: an account made in any of the suite apps signs in here with the
  same key; a pre-core account (both old salt formats) signs in, keeps its
  old data key and opens again after the upgrade; a wrong password never
  reaches the server.

**App setup** (no device, no network):

- `ZtAppConfig(appId: ...)` matches `--app` and is a suite app.
- `pubspec.yaml` version looks like `1.2.3+4`.
- No `cryptography_flutter` anywhere in `pubspec.lock` (it broke sign-in
  in Fitness and Notes, 2026-11-09).
- Core packages pinned to a full commit SHA (a branch or a tag can move),
  and all from the same commit.
- The encrypted SQLite build (`hooks: user_defines: sqlite3: source:
  sqlite3mc`).
- `android.permission.INTERNET` in the main manifest (release builds lack it
  otherwise; Notes, 2026-11-09).
- `android:allowBackup="false"` on `<application>` in the main manifest, or
  backup rules for both backup systems (`android:fullBackupContent` and
  `android:dataExtractionRules`), so Android never copies the app's files
  to a backup or to a new phone by default.
- No `.env`, keystore or `key.properties` committed, and no Supabase secret
  key in tracked files.

**Database** (`--database`): builds the shared schema from the app's
*pinned* core on an empty Postgres, runs core's database tests (row level
security, key guards, quotas, sharing) each on a fresh copy, then checks
every table (`.from('x')`) and function (`.rpc('x')`) the app calls itself:
it must exist, tables must have row level security, functions must be
callable by signed-in users. Tables the migrations dropped (the pre-core
data) must be read by code that treats a missing table as "nothing to
import", so old users never see an error.

## No tracker code

A Zero-Trust app must not contain code from advertising, analytics or
similar kits, its own crash reporter included. A dependency can bring one in
without anyone noticing, so the built app itself is read. Run from the app
folder after the release build:

```sh
dart run zt_release_checks:zt_tracker_check build/app/outputs/flutter-apk/app-release.apk
```

It takes any number of APKs or app bundles (`.aab`). For each it reads the
class names in the code files and fails when a name is from a tracker on
[Exodus Privacy](https://exodus-privacy.eu.org/)'s list, naming the tracker
and a few of the classes so the dependency can be found. A file with no
readable code fails too: a scan that read nothing has shown nothing.

The list (`data/exodus_trackers.json`) and the way names are matched are the
same as in ZT Privacy's own scan of the phone's apps, so the app that looks
for trackers finds none in ours. The list is under the Open Database
License; see `data/NOTICE.md`. To refresh it, rebuild it in the
Zero-Trust-Privacy repository (`tool/build_tracker_list.dart`) and copy the
file here.

It reads names only. Code whose names a build tool scrambled cannot be seen,
and finding a name does not prove the code runs.

## Adding it to an app

```yaml
dev_dependencies:
  zt_release_checks:
    git:
      url: https://github.com/EdoSag/Zero-Trust-Core.git
      path: packages/zt_release_checks
      ref: <same tag or commit as zero_trust_core, or newer>
```

The package does not depend on `zero_trust_core`, so it can be newer than
the app's core pin. Add `test/zt_release_checks_test.dart` to `.gitignore`.
In `.github/workflows/android-apk.yml`, give the job a Postgres service and
run the checks plus the app's own tests before the APK is built; see any
app's workflow for the exact steps. After the step that builds the release
APK, add the tracker check from the section above.

A new app: add its id to `suiteAppIds`, and its vectors to the template,
made with core and checked independently (see the template's header).
