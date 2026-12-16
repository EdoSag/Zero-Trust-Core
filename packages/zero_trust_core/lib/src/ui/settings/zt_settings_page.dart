import 'dart:io';

import 'package:dynamic_color/dynamic_color.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../l10n/zt_l10n.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../config/zt_app_config.dart';
import '../../backup/zt_backup_tiles.dart';
import '../../export/zt_data_export.dart';
import '../../export/zt_export_data_tile.dart';
import '../../attachments/attachment_cache.dart';
import '../../attachments/database_attachment_cache.dart';
import '../../config/zt_language.dart';
import '../../config/zt_preferences.dart';
import '../../config/zt_suite.dart';
import '../../crash/zt_crash_reporter.dart';
import '../brand/zt_brand_mark.dart';
import 'zt_change_email_screen.dart';
import 'zt_crash_reports_screen.dart';
import 'zt_data_protection_screen.dart';
import '../../core_providers.dart';
import '../../vault/vault_controller.dart';
import '../../account/biometric_key_store.dart';
import '../../account/password_check.dart';
import '../auth/zt_keep_account.dart';
import '../auth/zt_confirm_identity.dart';
import '../auth/zt_auth_messages.dart';
import '../auth/zt_password_strength.dart';
import '../../platform/zt_capabilities.dart';
import '../../platform/zt_platform.dart';
import '../../platform/zt_screen_guard.dart';
import '../../platform/zt_app_status.dart';
import '../../sync/zt_local_store.dart';
import '../auth/zt_recovery_key_screen.dart';
import '../../account/local_vault_providers.dart';
import '../../account/local_vault.dart';
import '../auth/zt_passcode_dialog.dart';
import 'zt_local_vault_tiles.dart';
import '../../billing/zt_plan.dart';
import '../../sync/sync_providers.dart';
import 'zt_plan_tile.dart';
import 'zt_settings_group.dart';
import 'zt_storage_tile.dart';
import 'zt_sync_status_tile.dart';
import 'zt_updates_tiles.dart';
import '../../update/zt_update.dart' show ztOpenExternalUrlProvider;
import '../layout/zt_adaptive.dart';

/// Privacy policy every Zero-Trust app links to from Settings.
final Uri ztPrivacyPolicyUrl = Uri.parse('https://zerotrust.bz/privacy/');

/// Terms of use every Zero-Trust app links to from Settings.
final Uri ztTermsUrl = Uri.parse('https://zerotrust.bz/terms/');

/// Help page every Zero-Trust app links to from Settings.
final Uri ztSupportUrl = Uri.parse('https://zerotrust.bz/support/');

/// What "Sign out and remove data from this browser" runs once the account
/// is signed out: it empties this site's browser storage and loads the page
/// again, so nothing stays in memory either. Tests override it.
final ztBrowserWipeProvider = Provider<Future<void> Function()>(
  (ref) => () async {
    await ztWipeBrowserStorage();
    ztReloadPage();
  },
);

/// The settings screen every Zero-Trust app shows: a short home with a
/// search box, the account, the app's own groups and the shared groups
/// (Security and privacy, Appearance and language, Backup, About, the other
/// apps). Each group opens a page of its own; on a wide window the page
/// shows beside the list. The shared groups and their order are fixed so
/// the apps feel like one product; an app adds its own through [groups].
class ZtSettingsPage extends ConsumerStatefulWidget {
  const ZtSettingsPage({
    super.key,
    required this.onSignedOut,
    this.groups = const [],
    this.appSection = const [],
    this.backupSection = const [],
    this.backupRows = const [],
    this.onDataExported,
    this.version,
    this.privacyPolicyUrl,
    this.termsUrl,
    this.supportUrl,
    this.onOpenUrl,
    this.showSyncStatus = false,
    this.showStorageUsage = false,
    this.showPlan = false,
    this.onOpenPlans,
    this.showOtherApps = true,
    this.showSponsor = true,
    this.accountOptional = false,
    this.onSignIn,
  });

  /// Called after sign-out and after account deletion. Route to sign-in.
  final VoidCallback onSignedOut;

  /// The app's own settings, sorted into groups. They show right under the
  /// account, each as a row that opens its page (or, with
  /// [ZtSettingsGroup.inline], as rows on the home itself), and the search
  /// box finds every row in them.
  final List<ZtSettingsGroup> groups;

  /// App-specific rows shown directly on the home under the app's name.
  /// The older way to add settings: it still works, but search does not
  /// find these rows. Prefer [groups].
  final List<Widget> appSection;

  /// Export / import rows, shown on the Backup page. Search does not find
  /// them; prefer [backupRows].
  final List<Widget> backupSection;

  /// The app's export / import rows on the Backup page, found by search.
  final List<ZtSettingsRow> backupRows;

  /// Shows "Export my data" ([ZtExportDataTile]) at the top of Backup and
  /// receives the ZIP file, usually to open the share sheet.
  final Future<void> Function(File file, ZtExport export)? onDataExported;

  final String? version;

  /// Store requirement. Defaults to [ztPrivacyPolicyUrl] on zerotrust.bz.
  final Uri? privacyPolicyUrl;

  /// Terms of use. Defaults to [ztTermsUrl].
  final Uri? termsUrl;

  /// Help and feedback: a web page or a `mailto:` link. Defaults to
  /// [ztSupportUrl].
  final Uri? supportUrl;

  /// Opens the links (help, privacy, terms, other apps, sponsor). Defaults
  /// to the browser or the app that handles the link
  /// ([ztOpenExternalUrlProvider]).
  final void Function(Uri url)? onOpenUrl;

  /// Shows [ZtSyncStatusTile] on the Account page and the sync state on
  /// the account card. Needs the core's sync providers
  /// (`ztSyncControllerProvider`).
  final bool showSyncStatus;

  /// Shows [ZtStorageTile] (how much of the account's server storage is
  /// used) on the Account page. Reads `zt_my_storage()`, core 0.9.
  final bool showStorageUsage;

  /// Shows [ZtPlanTile] (the account's plan) on the Account page and the
  /// plan's name on the account card. Reads `zt_my_plan()`, core 0.11.
  final bool showPlan;

  /// Opens the app's plans screen from the plan row. Leave null where the
  /// build may not sell (see [ZtPlanTile]).
  final VoidCallback? onOpenPlans;

  /// Lists the suite's other apps (same account) with a link to each
  /// ([ZtSuiteApp.storeUrl]: the website's install page until the app is on
  /// Google Play), opened through [onOpenUrl].
  final bool showOtherApps;

  /// Shows "Support the project" (GitHub Sponsors) in About. It appears
  /// only in builds whose
  /// [ZtAppConfig.channel] allows outside payments (direct APKs), because
  /// Google Play and the App Store forbid such links in store builds.
  final bool showSponsor;

  /// For an app that also works without an account (ZT Clock). While
  /// nobody is signed in, the rows that need an account (password, sign
  /// out, sync, plan, storage, lock, recovery key, export, delete account)
  /// are hidden, and Appearance, the app's own rows and About stay.
  final bool accountOptional;

  /// With [accountOptional] and nobody signed in: shows "Sign in or create
  /// an account" at the top and opens the app's sign-in from it. Leave
  /// null to show no account card while signed out.
  final VoidCallback? onSignIn;

  /// Ids of the shared groups, for tests and deep links.
  static const accountGroup = 'zt.account';
  static const securityGroup = 'zt.security';
  static const appearanceGroup = 'zt.appearance';
  static const backupGroup = 'zt.backup';
  static const aboutGroup = 'zt.about';
  static const otherAppsGroup = 'zt.apps';

  @override
  ConsumerState<ZtSettingsPage> createState() => _ZtSettingsPageState();
}

class _ZtSettingsPageState extends ConsumerState<ZtSettingsPage> {
  /// The open group: on a phone it covers the home, on a wide window it
  /// shows beside the list. It is drawn inside this screen rather than as
  /// a pushed page, so its rows are rebuilt with the app's state like the
  /// home's are (a covered page stops following providers).
  String? _selected;

  /// The row a search result pointed at: (group id, row index, a counter
  /// so that picking the same row twice flashes it again).
  (String, int, int)? _highlight;

  /// The groups as last built, for the search page.
  List<ZtSettingsGroup> _groups = const [];

  /// Whether this device can show these two rows at all. Each hides itself
  /// where it cannot; search must not list a row that no page shows.
  bool _wallpaperColours = false;
  bool _biometrics = false;

  @override
  void initState() {
    super.initState();
    DynamicColorPlugin.getCorePalette().then((p) {
      if (mounted && p != null) setState(() => _wallpaperColours = true);
    }, onError: (Object _) {});
    ref.read(accountServiceProvider).biometricsAvailable().then((can) {
      if (mounted && can) setState(() => _biometrics = true);
    }, onError: (Object _) {});
  }

  VoidCallback get onSignedOut => widget.onSignedOut;
  VoidCallback? get onSignIn => widget.onSignIn;
  void Function(Uri url) get onOpenUrl =>
      widget.onOpenUrl ??
      (url) => ref.read(ztOpenExternalUrlProvider)(url).ignore();

  /// Back to the settings home, so that what the app does next (sign-in,
  /// sign-out, lock) starts from there, as it always has.
  void _closePages() {
    if (mounted && _selected != null) setState(() => _selected = null);
  }

  void _open(String id, {int? row}) {
    setState(() {
      _highlight = row == null ? null : (id, row, (_highlight?.$3 ?? 0) + 1);
      _selected = id;
    });
  }

  Future<void> _search() async {
    final groups = _groups;
    final picked = await Navigator.of(context).push<(String, int)>(
        MaterialPageRoute(builder: (_) => _SearchPage(groups: groups)));
    if (picked == null || !mounted) return;
    final id = picked.$1;
    final group = _groups.where((g) => g.id == id).firstOrNull;
    if (group == null) return;
    // The groups may have changed while the search was open (a row that
    // depends on the device can arrive late): find the picked row again
    // by its name, not by where it was.
    final title = groups
        .where((g) => g.id == id)
        .firstOrNull
        ?.rows
        .elementAtOrNull(picked.$2)
        ?.title;
    final at = group.rows.indexWhere((r) => r.searchable && r.title == title);
    if (at < 0) return group.inline ? null : _open(id);
    final row = group.rows[at];
    // Something kept outside settings: go there.
    if (row.isElsewhere) return row.onOpen!();
    if (group.inline) {
      // Its rows are on the home itself: bring the row into view there.
      setState(() => _highlight = (id, at, (_highlight?.$3 ?? 0) + 1));
      return;
    }
    _open(id, row: at);
  }

  @override
  Widget build(BuildContext context) {
    final l = ZtL10n.of(context);
    final config = ref.watch(ztAppConfigProvider);
    final account = ref.watch(accountServiceProvider);
    final theme = Theme.of(context);
    // The open data is kept on this device only, with no account.
    final local = ref.watch(ztLocalVaultOpenProvider);
    // An app that works without an account, and nobody is signed in.
    final signedOut =
        !local && widget.accountOptional && account.currentEmail == null;

    final accountGroup = signedOut ? null : _accountGroup(context, local);
    final appGroups = widget.groups;
    final shared = [
      _securityGroup(context, local: local, signedOut: signedOut),
      _appearanceGroup(context),
      _backupGroup(context, local: local, signedOut: signedOut),
      _aboutGroup(context),
      _otherAppsGroup(context),
    ].nonNulls.toList();
    final all = [
      if (accountGroup != null) accountGroup,
      ...appGroups,
      ...shared
    ];
    _groups = all;

    final wide = ZtTwoPane.showsBoth(context);
    final chosen = all.where((g) => g.id == _selected && !g.inline).firstOrNull;
    // A wide window always shows a group beside the list.
    final selected =
        chosen ?? (wide ? all.where((g) => !g.inline).firstOrNull : null);

    Widget tile(ZtSettingsGroup g) => ListTile(
          leading: Icon(g.icon),
          title: Text(g.title),
          subtitle: g.summary == null
              ? null
              : Text(g.summary!, maxLines: 2, overflow: TextOverflow.ellipsis),
          trailing: wide ? null : const Icon(Icons.chevron_right),
          selected: wide && selected?.id == g.id,
          onTap: () => _open(g.id),
        );

    final inline = appGroups.where((g) => g.inline).toList();
    final paged = appGroups.where((g) => !g.inline).toList();
    final home = <Widget>[
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        child: Semantics(
          button: true,
          child: Material(
            color: theme.colorScheme.surfaceContainerHigh,
            shape: const StadiumBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: _search,
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                child: Row(
                  children: [
                    Icon(Icons.search,
                        color: theme.colorScheme.onSurfaceVariant),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(l.searchSettings,
                          style: theme.textTheme.bodyLarge?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant)),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
      if (signedOut && onSignIn != null)
        _AccountCard(
          icon: Icons.account_circle_outlined,
          title: l.signInOrCreateAccount,
          subtitle: l.signInToBackUpAndSync,
          onTap: onSignIn!,
        ),
      if (accountGroup != null)
        _AccountCard(
          icon: local
              ? Icons.phonelink_lock_outlined
              : Icons.account_circle_outlined,
          title: local
              ? l.onThisDeviceOnly
              : account.currentEmail ?? l.notSignedIn,
          subtitle: accountGroup.summary,
          selected: wide && selected?.id == accountGroup.id,
          onTap: () => _open(accountGroup.id),
        ),
      // A scheduled deletion must not wait behind a tap.
      if (accountGroup != null && !local)
        ZtPendingDeletionTile(account: account),
      if (appGroups.isNotEmpty || widget.appSection.isNotEmpty) ...[
        _Header(config.displayName),
        for (final g in inline)
          for (final (i, r) in g.rows.indexed)
            if (r.isHeader)
              _Header(r.title!)
            else if (r.isElsewhere)
              const SizedBox.shrink()
            else if (_highlight?.$1 == g.id && _highlight?.$2 == i)
              _FlashRow(key: ValueKey(_highlight!.$3), child: r.child!)
            else
              r.child!,
        ...widget.appSection,
        for (final g in paged) tile(g),
      ],
      _Header(l.settingsForEveryApp),
      for (final g in shared) tile(g),
      const SizedBox(height: 24),
    ];

    Widget body(ZtSettingsGroup group, {required bool showTitle}) => _GroupBody(
          key: ValueKey((group.id, _highlight)),
          group: group,
          showTitle: showTitle,
          highlightRow: _highlight?.$1 == group.id ? _highlight!.$2 : null,
        );

    if (wide) {
      return Scaffold(
        appBar: AppBar(title: Text(l.settings)),
        body: ZtTwoPane(
          list: _HomeList(readable: false, children: home),
          detail: selected == null
              ? const SizedBox.shrink()
              : body(selected, showTitle: true),
        ),
      );
    }
    // On a phone the open group covers the home, which stays in place
    // underneath (and keeps its scroll position) until Back.
    return PopScope(
      canPop: selected == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _closePages();
      },
      // One Scaffold for both, so a snackbar shows once.
      child: Scaffold(
        appBar: selected == null
            ? AppBar(title: Text(l.settings))
            : AppBar(
                leading: BackButton(onPressed: _closePages),
                title: Text(selected.title),
              ),
        body: Stack(
          children: [
            Offstage(
              offstage: selected != null,
              child: _HomeList(readable: true, children: home),
            ),
            if (selected != null)
              _SlideIn(
                key: ValueKey(selected.id),
                child: Material(
                  color: theme.scaffoldBackgroundColor,
                  child: body(selected, showTitle: false),
                ),
              ),
          ],
        ),
      ),
    );
  }

  // ---- The shared groups ------------------------------------------------

  /// The account: who is signed in, plan, storage, sync, password, email,
  /// sign out and, last, delete account. With data kept on this device
  /// only: what that means and the way to an account.
  ZtSettingsGroup _accountGroup(BuildContext context, bool local) {
    final l = ZtL10n.of(context);
    final account = ref.watch(accountServiceProvider);
    final caps = ref.watch(ztCapabilitiesProvider);
    final theme = Theme.of(context);
    if (local) {
      return ZtSettingsGroup(
        id: ZtSettingsPage.accountGroup,
        icon: Icons.phonelink_lock_outlined,
        title: l.account,
        summary: l.signInToSync,
        rows: [
          ZtSettingsRow.plain(ListTile(
            leading: const Icon(Icons.phonelink_lock_outlined),
            title: Text(l.onThisDeviceOnly),
            subtitle: Text(l.onThisDeviceOnlySubtitle),
          )),
          ZtSettingsRow(
            title: l.signInToSync,
            subtitle: l.signInToSyncSubtitle,
            keywords: _words(l.kwAccount),
            child: ListTile(
              leading: const Icon(Icons.account_circle_outlined),
              title: Text(l.signInToSync),
              subtitle: Text(l.signInToSyncSubtitle),
              trailing: const Icon(Icons.chevron_right),
              onTap: () {
                _closePages();
                if (onSignIn != null) return onSignIn!();
                // Locks the data on this device; `ZtAccountGate` then
                // shows sign-in.
                Navigator.of(context).popUntil((route) => route.isFirst);
                ref.read(ztWantsSignInProvider.notifier).ask();
              },
            ),
          ),
          ZtSettingsRow.plain(ListTile(
            leading: const Icon(Icons.info_outline),
            subtitle: Text(l.localNoCopyElsewhere),
          )),
        ],
      );
    }
    final plan = widget.showPlan ? ref.watch(ztPlanProvider).value : null;
    final planName = plan == null
        ? null
        : l.planName(
            plan.nameFor(Localizations.localeOf(context).languageCode) ??
                l.planFree);
    final sync = widget.showSyncStatus
        ? syncStatusLabel(ref.watch(ztSyncControllerProvider), DateTime.now())
        : null;
    final summary =
        [if (planName != null) planName, if (sync != null) sync].join(' · ');
    return ZtSettingsGroup(
      id: ZtSettingsPage.accountGroup,
      icon: Icons.account_circle_outlined,
      title: l.account,
      summary: summary.isEmpty ? l.oneAccountForEveryApp : summary,
      rows: [
        ZtSettingsRow.plain(ListTile(
          leading: const Icon(Icons.account_circle_outlined),
          title: Text(account.currentEmail ?? l.notSignedIn),
          subtitle: Text(l.oneAccountForEveryApp),
        )),
        ZtSettingsRow.plain(ZtPendingDeletionTile(account: account)),
        if (widget.showSyncStatus)
          ZtSettingsRow(
            title: l.settingsSync,
            keywords: _words(l.kwSync),
            child: const ZtSyncStatusTile(),
          ),
        if (widget.showPlan)
          ZtSettingsRow(
            title: l.settingsPlan,
            keywords: _words(l.kwPlan),
            child: ZtPlanTile(onTap: widget.onOpenPlans),
          ),
        if (widget.showStorageUsage)
          ZtSettingsRow(
            title: l.settingsStorage,
            keywords: _words(l.kwStorage),
            child: const ZtStorageTile(),
          ),
        ZtSettingsRow(
          title: l.changePassword,
          keywords: _words(l.kwAccount),
          child: ListTile(
            leading: const Icon(Icons.password),
            title: Text(l.changePassword),
            onTap: () => _changePassword(context, ref),
          ),
        ),
        if (account.canChangeEmail)
          ZtSettingsRow(
            title: l.changeEmail,
            subtitle: l.changeEmailSubtitle,
            keywords: _words(l.kwAccount),
            child: ListTile(
              leading: const Icon(Icons.alternate_email),
              title: Text(l.changeEmail),
              subtitle: Text(l.changeEmailSubtitle),
              onTap: () async {
                final email = await Navigator.push<String>(
                  context,
                  MaterialPageRoute(
                      builder: (_) => const ZtChangeEmailScreen()),
                );
                if (email == null || !context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                    content: Text(ZtL10n.of(context).emailChangedTo(email))));
                setState(() {});
              },
            ),
          ),
        ZtSettingsRow(
          title: l.signOut,
          keywords: _words(l.kwAccount),
          child: ListTile(
            leading: const Icon(Icons.logout),
            title: Text(l.signOut),
            onTap: () => _signOut(context, ref),
          ),
        ),
        if (caps.browserSession)
          ZtSettingsRow(
            title: l.signOutAndRemoveData,
            subtitle: l.forSharedOrPublicComputers,
            child: ListTile(
              leading: const Icon(Icons.cleaning_services_outlined),
              title: Text(l.signOutAndRemoveData),
              subtitle: Text(l.forSharedOrPublicComputers),
              onTap: () => _signOutAndWipe(context, ref),
            ),
          ),
        const ZtSettingsRow.plain(Divider(height: 32)),
        ZtSettingsRow(
          title: l.deleteAccount,
          subtitle: l.deletesYourDataInEveryZero,
          keywords: _words(l.kwDeleteAccount),
          child: ListTile(
            leading: Icon(Icons.delete_forever_outlined,
                color: theme.colorScheme.error),
            title: Text(l.deleteAccount,
                style: TextStyle(color: theme.colorScheme.error)),
            subtitle: Text(l.deletesYourDataInEveryZero),
            onTap: () => _deleteAccount(context, ref),
          ),
        ),
      ],
    );
  }

  ZtSettingsGroup? _securityGroup(BuildContext context,
      {required bool local, required bool signedOut}) {
    final l = ZtL10n.of(context);
    final autoLock = ref.watch(ztAutoLockProvider);
    final stayUnlocked = ref.watch(ztStayUnlockedProvider);
    final caps = ref.watch(ztCapabilitiesProvider);
    final crash = ref.watch(ztCrashReporterProvider) != null;
    final screenshots = ZtSettingsRow(
      title: l.allowScreenshots,
      keywords: _words(l.kwScreenshots),
      child: const _ScreenGuardTile(),
    );
    final crashRow = ZtSettingsRow(
      title: l.crashReports,
      keywords: _words(l.kwCrashReports),
      child: const ZtCrashReportsTile(),
    );
    final lockNow = ZtSettingsRow(
      title: l.lockNow,
      child: ListTile(
        leading: const Icon(Icons.lock_outline),
        title: Text(l.lockNow),
        onTap: () {
          _closePages();
          ref.read(vaultControllerProvider.notifier).lock();
        },
      ),
    );
    if (signedOut) {
      // Screenshot protection and crash reports need no account. Without
      // either there is nothing to show.
      if (!crash && !ZtScreenGuard.supported) return null;
      return ZtSettingsGroup(
        id: ZtSettingsPage.securityGroup,
        icon: Icons.shield_outlined,
        title: l.securityAndPrivacy,
        rows: [if (ZtScreenGuard.supported) screenshots, if (crash) crashRow],
      );
    }
    final autoLockText = local || !stayUnlocked
        ? _autoLockLabel(autoLock)
        : caps.browserSession
            ? l.neverRememberedOnThisBrowser
            : l.neverStaysOpenAfterClosing;
    final autoLockRow = ZtSettingsRow(
      title: l.autoLock,
      keywords: _words(l.kwAutoLock),
      child: ListTile(
        leading: const Icon(Icons.lock_clock_outlined),
        title: Text(l.autoLock),
        subtitle: Text(autoLockText),
        onTap: () => _pickAutoLock(
            context, ref, autoLock, !local && stayUnlocked,
            local: local),
      ),
    );
    return ZtSettingsGroup(
      id: ZtSettingsPage.securityGroup,
      icon: Icons.shield_outlined,
      title: l.securityAndPrivacy,
      // The short form of the choice: the home has one line for it.
      summary: l.autoLockSummary(
          local || !stayUnlocked ? _autoLockChoice(autoLock) : autoLockText),
      rows: local
          ? [
              autoLockRow,
              const ZtSettingsRow.plain(ZtLocalLockTiles()),
              if (ZtScreenGuard.supported) screenshots,
              lockNow,
              ZtSettingsRow(
                title: l.howYourDataIsProtected,
                keywords: _words(l.kwEncryption),
                child: ListTile(
                  leading: const Icon(Icons.verified_user_outlined),
                  title: Text(l.howYourDataIsProtected),
                  onTap: () => showDialog<void>(
                    context: context,
                    builder: (context) => AlertDialog(
                      title: Text(ZtL10n.of(context).howYourDataIsProtected),
                      content: SingleChildScrollView(
                          child: Text(ZtL10n.of(context).localDataProtection)),
                      actions: [
                        TextButton(
                            onPressed: () => Navigator.pop(context),
                            child: Text(ZtL10n.of(context).ok)),
                      ],
                    ),
                  ),
                ),
              ),
              if (crash) crashRow,
            ]
          : [
              autoLockRow,
              if (caps.browserSession)
                ZtSettingsRow(
                  title: l.rememberOnThisBrowser,
                  child: SwitchListTile(
                    secondary: const Icon(Icons.bookmark_added_outlined),
                    title: Text(l.rememberOnThisBrowser),
                    subtitle: Text(stayUnlocked
                        ? l.rememberOnThisBrowserOn
                        : l.rememberOnThisBrowserOff),
                    value: stayUnlocked,
                    onChanged: (on) => on
                        ? _turnOnStayUnlocked(context, ref)
                        : _turnOffStayUnlocked(ref),
                  ),
                ),
              if (_biometrics)
                ZtSettingsRow(
                  title: l.unlockWithBiometrics,
                  subtitle: l.fingerprintOrFaceOnThisDevice,
                  keywords: _words(l.kwBiometrics),
                  child: const _BiometricTile(),
                ),
              if (ZtScreenGuard.supported) screenshots,
              lockNow,
              ZtSettingsRow(
                title: l.newRecoveryKey,
                subtitle: l.yourCurrentRecoveryKeyWillStop,
                child: ListTile(
                  leading: const Icon(Icons.key_outlined),
                  title: Text(l.newRecoveryKey),
                  subtitle: Text(l.yourCurrentRecoveryKeyWillStop),
                  onTap: () => _newRecoveryKey(context, ref),
                ),
              ),
              ZtSettingsRow(
                title: l.howYourDataIsProtected,
                subtitle: l.endToEndEncryptionInPlain,
                keywords: _words(l.kwEncryption),
                child: ListTile(
                  leading: const Icon(Icons.verified_user_outlined),
                  title: Text(l.howYourDataIsProtected),
                  subtitle: Text(l.endToEndEncryptionInPlain),
                  onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                          builder: (_) => const ZtDataProtectionScreen())),
                ),
              ),
              if (crash) crashRow,
            ],
    );
  }

  ZtSettingsGroup _appearanceGroup(BuildContext context) {
    final l = ZtL10n.of(context);
    final themeMode = ref.watch(themeModeProvider);
    final language = ref.watch(ztLanguageProvider);
    final languageName =
        language == null ? l.languagePhone : ZtLanguages.nativeName(language);
    return ZtSettingsGroup(
      id: ZtSettingsPage.appearanceGroup,
      icon: Icons.palette_outlined,
      title: l.appearanceAndLanguage,
      summary: '$languageName · ${_themeLabel(l, themeMode)}',
      rows: [
        ZtSettingsRow(
          title: l.language,
          keywords: _words(l.kwLanguage),
          child: ListTile(
            leading: const Icon(Icons.language),
            title: Text(l.language),
            subtitle: Text(languageName),
            onTap: () => _pickLanguage(context, ref, language),
          ),
        ),
        ZtSettingsRow(
          title: l.theme,
          keywords: _words(l.kwTheme),
          child: ListTile(
            leading: const Icon(Icons.brightness_6_outlined),
            title: Text(l.theme),
            subtitle: Text(_themeLabel(l, themeMode)),
            onTap: () => _pickTheme(context, themeMode),
          ),
        ),
        if (_wallpaperColours)
          ZtSettingsRow(
            title: l.useWallpaperColours,
            subtitle: l.matchYourPhonesThemeInsteadOf,
            keywords: _words(l.kwTheme),
            child: const _DynamicColorTile(),
          ),
      ],
    );
  }

  static String _themeLabel(ZtLocalizations l, ThemeMode mode) =>
      switch (mode) {
        ThemeMode.system => l.systemDefault,
        ThemeMode.light => l.light,
        ThemeMode.dark => l.dark,
      };

  Future<void> _pickTheme(BuildContext context, ThemeMode current) async {
    final picked = await showDialog<ThemeMode>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(ZtL10n.of(context).theme),
        children: [
          RadioGroup<ThemeMode>(
            groupValue: current,
            onChanged: (m) => Navigator.pop(context, m),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final m in ThemeMode.values)
                  RadioListTile(
                      value: m,
                      title: Text(_themeLabel(ZtL10n.of(context), m))),
              ],
            ),
          ),
        ],
      ),
    );
    if (picked == null) return;
    await ref.read(themeModeProvider.notifier).set(picked);
  }

  ZtSettingsGroup? _backupGroup(BuildContext context,
      {required bool local, required bool signedOut}) {
    final l = ZtL10n.of(context);
    final files = ref.watch(ztBackupFilesProvider) != null;
    final export = widget.onDataExported != null && !signedOut && !local;
    final backupFile = !signedOut && files;
    if (!export &&
        !backupFile &&
        widget.backupSection.isEmpty &&
        widget.backupRows.isEmpty) {
      return null;
    }
    return ZtSettingsGroup(
      id: ZtSettingsPage.backupGroup,
      icon: Icons.settings_backup_restore,
      title: l.backupImportExport,
      summary: l.backupSummary,
      rows: [
        if (export)
          ZtSettingsRow(
            title: l.exportMyData,
            keywords: _words(l.kwBackup),
            child: ZtExportDataTile(onExported: widget.onDataExported!),
          ),
        if (backupFile)
          ZtSettingsRow(
            title: l.backupFile,
            keywords: _words(l.kwBackup),
            child: const ZtBackupTiles(),
          ),
        ...widget.backupRows,
        for (final w in widget.backupSection) ZtSettingsRow.plain(w),
      ],
    );
  }

  ZtSettingsGroup _aboutGroup(BuildContext context) {
    final l = ZtL10n.of(context);
    final config = ref.watch(ztAppConfigProvider);
    final version = widget.version;
    return ZtSettingsGroup(
      id: ZtSettingsPage.aboutGroup,
      icon: Icons.help_outline,
      title: l.aboutAndHelp,
      summary: version == null ? null : l.versionLabel(version),
      rows: [
        ZtSettingsRow.plain(ListTile(
          leading: const Icon(Icons.shield_outlined),
          title: Text(config.displayName),
          subtitle: Text([
            if (version != null) l.versionLabel(version),
            l.endToEndEncryptedWeCant,
          ].join(' · ')),
        )),
        ZtSettingsRow(
          title: l.settingsUpdates,
          keywords: _words(l.kwUpdates),
          child: const ZtUpdatesTiles(),
        ),
        ZtSettingsRow(
          title: l.helpAndFeedback,
          keywords: _words(l.kwHelp),
          child: ListTile(
            leading: const Icon(Icons.help_outline),
            title: Text(l.helpAndFeedback),
            onTap: () => onOpenUrl(widget.supportUrl ?? ztSupportUrl),
          ),
        ),
        if (widget.showSponsor && config.channel.allowsExternalPayments)
          ZtSettingsRow(
            title: l.sponsorProject,
            subtitle: l.sponsorProjectSubtitle,
            child: ListTile(
              leading: const Icon(Icons.favorite_outline),
              title: Text(l.sponsorProject),
              subtitle: Text(l.sponsorProjectSubtitle),
              trailing: const Icon(Icons.open_in_new, size: 20),
              onTap: () => onOpenUrl(ZtSuite.sponsorUrl),
            ),
          ),
        ZtSettingsRow(
          title: l.privacyPolicy,
          child: ListTile(
            leading: const Icon(Icons.policy_outlined),
            title: Text(l.privacyPolicy),
            onTap: () =>
                onOpenUrl(widget.privacyPolicyUrl ?? ztPrivacyPolicyUrl),
          ),
        ),
        ZtSettingsRow(
          title: l.termsOfUse,
          child: ListTile(
            leading: const Icon(Icons.gavel_outlined),
            title: Text(l.termsOfUse),
            onTap: () => onOpenUrl(widget.termsUrl ?? ztTermsUrl),
          ),
        ),
        ZtSettingsRow(
          title: l.openSourceLicences,
          child: ListTile(
            leading: const Icon(Icons.description_outlined),
            title: Text(l.openSourceLicences),
            onTap: () => showLicensePage(
              context: context,
              applicationName: config.displayName,
              applicationVersion: version,
              applicationIcon: Padding(
                padding: const EdgeInsets.all(8),
                child: ZtBrandMark(app: ZtSuite.byId(config.appId), size: 48),
              ),
            ),
          ),
        ),
      ],
    );
  }

  ZtSettingsGroup? _otherAppsGroup(BuildContext context) {
    if (!widget.showOtherApps) return null;
    final l = ZtL10n.of(context);
    final config = ref.watch(ztAppConfigProvider);
    final apps = [
      for (final app in ZtSuite.apps)
        if (app.appId != config.appId && app.available) app,
    ];
    return ZtSettingsGroup(
      id: ZtSettingsPage.otherAppsGroup,
      icon: Icons.apps,
      title: l.otherZeroTrustApps,
      summary: l.otherAppsSummary(apps.length),
      rows: [
        for (final app in apps)
          ZtSettingsRow(
            title: app.fullName,
            subtitle: _tagline(context, app),
            child: ListTile(
              leading: ZtBrandMark(app: app, size: 40),
              title: Text(app.fullName),
              subtitle: Text(app.hasAccount
                  ? l.taglineSameAccount(_tagline(context, app))
                  : _tagline(context, app)),
              trailing: const Icon(Icons.open_in_new, size: 20),
              onTap: () => onOpenUrl(app.storeUrl(config.channel)),
            ),
          ),
      ],
    );
  }

  /// Search words kept as one translated, space-separated string.
  static List<String> _words(String text) => text.split(' ');

  /// The app's one-line description in the current language.
  static String _tagline(BuildContext context, ZtSuiteApp app) {
    final l = ZtL10n.of(context);
    return switch (app.appId) {
      'notes' => l.taglineNotes,
      'tasks' => l.taglineTasks,
      'fitness' => l.taglineFitness,
      'contacts' => l.taglineContacts,
      'clock' => l.taglineClock,
      'time' => l.taglineTime,
      'quests' => l.taglineQuests,
      'calendar' => l.taglineCalendar,
      'browser' => l.taglineBrowser,
      'phone' => l.taglinePhone,
      'messages' => l.taglineMessages,
      'camera' => l.taglineCamera,
      'gallery' => l.taglineGallery,
      'home' => l.taglineHome,
      'family' => l.taglineFamily,
      'meds' => l.taglineMeds,
      'keyboard' => l.taglineKeyboard,
      'authenticator' => l.taglineAuthenticator,
      'wallet' => l.taglineWallet,
      'mail' => l.taglineMail,
      'assist' => l.taglineAssist,
      'privacy' => l.taglinePrivacy,
      'doctor' => l.taglineDoctor,
      'files' => l.taglineFiles,
      'weather' => l.taglineWeather,
      _ => app.tagline,
    };
  }

  static String _autoLockLabel(Duration? d) {
    if (d == null) return ZtL10n.current.never;
    if (d == Duration.zero) return ZtL10n.current.immediatelyWhenYouLeaveTheApp;
    if (d.inMinutes >= 1) {
      return ZtL10n.current.autoLockAfterMinutesIdle(d.inMinutes);
    }
    return ZtL10n.current.autoLockAfterSecondsIdle(d.inSeconds);
  }

  static String _autoLockChoice(Duration? d) => switch (d) {
        null => ZtL10n.current.never,
        Duration.zero => ZtL10n.current.immediately,
        _ when d.inMinutes >= 1 => ZtL10n.current.afterMinutes(d.inMinutes),
        _ => ZtL10n.current.afterSeconds(d.inSeconds),
      };

  /// The Auto-lock picker. The timed choices and "Never" work as they
  /// always have; "Never, even after closing the app" is an extra choice
  /// that only phones with a screen lock offer (see `SessionKeyStore`).
  ///
  /// With [local] (data kept on this device only) that extra choice isn't
  /// offered: the key already lives in the phone's key store, and what
  /// guards it is the phone's screen lock or the app's passcode.
  Future<void> _pickAutoLock(
      BuildContext context, WidgetRef ref, Duration? current, bool stayUnlocked,
      {bool local = false}) async {
    final account = ref.read(accountServiceProvider);
    // Browsers have their own switch for it, "Remember on this browser".
    final offerStay = !local &&
        !ref.read(ztCapabilitiesProvider).browserSession &&
        (SecureBiometricKeyStore.platformSupported || stayUnlocked);
    final canStay =
        !local && (stayUnlocked || await account.stayUnlockedAvailable());
    if (!context.mounted) return;
    final choices = {...AutoLockController.choices, current}.toList();
    // The stay-open choice is `(null, true)`; every other is `(d, false)`.
    final picked = await showDialog<(Duration?, bool)>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(ZtL10n.of(context).autoLock),
        children: [
          RadioGroup<(Duration?, bool)>(
            groupValue: stayUnlocked ? (null, true) : (current, false),
            onChanged: (c) => Navigator.pop(context, c),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final d in choices)
                  RadioListTile<(Duration?, bool)>(
                      value: (d, false), title: Text(_autoLockChoice(d))),
                if (offerStay)
                  RadioListTile<(Duration?, bool)>(
                    value: (null, true),
                    enabled: canStay,
                    title: Text(ZtL10n.of(context).neverEvenAfterClosing),
                    subtitle: canStay
                        ? null
                        : Text(ZtL10n.of(context).needsAScreenLock),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
    if (picked == null || !context.mounted) return;
    final (after, stay) = picked;
    if (stay) {
      if (!stayUnlocked) await _turnOnStayUnlocked(context, ref);
      return;
    }
    if (stayUnlocked && !local) {
      await ref.read(ztStayUnlockedProvider.notifier).set(false);
      await account.forgetSession();
    }
    await ref.read(ztAutoLockProvider.notifier).set(after);
  }

  /// Explains what "Never, even after closing the app" (on the web:
  /// "Remember on this browser") means, then asks for the fingerprint or
  /// password: loosening the lock is itself a sensitive action, and it
  /// yields the key to keep.
  Future<void> _turnOnStayUnlocked(BuildContext context, WidgetRef ref) async {
    final name = ref.read(ztAppConfigProvider).displayName;
    final browser = ref.read(ztCapabilitiesProvider).browserSession;
    final account = ref.read(accountServiceProvider);
    if (browser && !await account.stayUnlockedAvailable()) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(ZtL10n.of(context).rememberNotAvailable)));
      }
      return;
    }
    if (!context.mounted) return;
    final l = ZtL10n.of(context);
    final title = browser
        ? l.rememberOnThisBrowserQuestion(name)
        : l.keepAppOpenQuestion(name);
    final action = browser ? l.remember : l.keepOpen;
    final go = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(
          child: Text(browser
              ? l.rememberOnThisBrowserExplanation(name)
              : l.keepAppOpenExplanation(name)),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(ZtL10n.of(context).cancel)),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(action)),
        ],
      ),
    );
    if (go != true || !context.mounted) return;
    final result = await ztConfirmIdentity(
      context,
      ref,
      title: title,
      message: browser
          ? l.enterYourPasswordToRemember(name)
          : l.enterYourPasswordToKeepOpen(name),
      action: action,
    );
    if (result == null) return;
    try {
      await ref.read(ztStayUnlockedProvider.notifier).set(true);
      await ref.read(ztAutoLockProvider.notifier).set(null);
      await account.rememberSession(result.dek, legacyDek: result.legacyDek);
    } finally {
      result.dek.fillRange(0, result.dek.length, 0);
    }
  }

  /// "Remember on this browser" switched off: the kept key is removed and
  /// the app's usual auto-lock comes back, so the next visit asks for the
  /// password again.
  Future<void> _turnOffStayUnlocked(WidgetRef ref) async {
    await ref.read(ztStayUnlockedProvider.notifier).set(false);
    await ref.read(accountServiceProvider).forgetSession();
    await ref
        .read(ztAutoLockProvider.notifier)
        .set(ref.read(ztAppConfigProvider).autoLockAfter);
  }

  /// Signs out. In an app that can be used without an account, on a
  /// device with no data of that kind yet, it first offers to keep a copy
  /// of the account's data on the device, so the app stays usable.
  Future<void> _signOut(BuildContext context, WidgetRef ref) async {
    final account = ref.read(accountServiceProvider);
    var offer = false;
    if (!kIsWeb && ref.read(ztLocalModeOfferedProvider)) {
      try {
        offer = !await ref.read(ztLocalVaultProvider).exists();
      } on Object {
        offer = false;
      }
    }
    if (offer) {
      if (!context.mounted) return;
      final keep = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(ZtL10n.of(context).keepCopyQuestion),
          content: SingleChildScrollView(
              child: Text(ZtL10n.of(context).keepCopyBody)),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(ZtL10n.of(context).cancel)),
            TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(ZtL10n.of(context).signOut)),
            FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(ZtL10n.of(context).keepCopyAndSignOut)),
          ],
        ),
      );
      if (keep == null || !context.mounted) return;
      if (keep) {
        final copied = await showDialog<bool>(
          context: context,
          barrierDismissible: false,
          builder: (_) => const _KeepCopyDialog(),
        );
        // Not copied: stay signed in rather than sign out without it.
        if (copied != true) return;
      }
    }
    final done = onSignedOut;
    _closePages();
    ref.read(vaultControllerProvider.notifier).lock();
    await account.signOut();
    done();
  }

  /// For a shared or public computer: signs out, then removes everything
  /// this site kept in the browser (the encrypted local copy, the sign-in
  /// session, a remembered key, preferences).
  Future<void> _signOutAndWipe(BuildContext context, WidgetRef ref) async {
    final go = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(ZtL10n.of(context).removeYourDataFromThisBrowser),
        content: SingleChildScrollView(
          child: Text(ZtL10n.of(context).removeFromBrowserExplanation),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(ZtL10n.of(context).cancel)),
          FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(ZtL10n.of(context).signOutAndRemove)),
        ],
      ),
    );
    if (go != true) return;
    final account = ref.read(accountServiceProvider);
    final wipe = ref.read(ztBrowserWipeProvider);
    final done = onSignedOut;
    _closePages();
    // Locking closes the local store, which the browser needs before it
    // can delete it.
    ref.read(vaultControllerProvider.notifier).lock();
    try {
      await account.signOut();
    } on Object {
      // Offline: the session is removed from this browser all the same.
    }
    await wipe();
    done();
  }

  Future<void> _pickLanguage(
      BuildContext context, WidgetRef ref, Locale? current) async {
    const phone = 'phone';
    final picked = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(ZtL10n.of(context).language),
        children: [
          RadioGroup<String>(
            groupValue: current?.languageCode ?? phone,
            onChanged: (code) => Navigator.pop(context, code),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final locale in ZtLanguages.supported)
                  RadioListTile<String>(
                    value: locale.languageCode,
                    // Each name in its own language, so it can be found
                    // whatever the app is showing now.
                    title: Text(ZtLanguages.nativeName(locale)),
                  ),
                RadioListTile<String>(
                    value: phone,
                    title: Text(ZtL10n.of(context).languagePhone)),
              ],
            ),
          ),
        ],
      ),
    );
    if (picked == null) return;
    await ref
        .read(ztLanguageProvider.notifier)
        .set(picked == phone ? null : Locale(picked));
  }

  Future<void> _changePassword(BuildContext context, WidgetRef ref) async {
    final done = await showDialog<bool>(
      context: context,
      builder: (_) => const _ChangePasswordDialog(),
    );
    if (done == true && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content:
              Text(ZtL10n.of(context).passwordChangedYourOtherDevicesWere)));
    }
  }

  Future<void> _newRecoveryKey(BuildContext context, WidgetRef ref) async {
    final password = await showDialog<String>(
      context: context,
      builder: (_) => _ConfirmPasswordDialog(
        title: ZtL10n.of(context).newRecoveryKey,
        message: ZtL10n.of(context).enterYourPasswordYourCurrentRecovery,
        action: ZtL10n.of(context).continueButton,
      ),
    );
    if (password == null || !context.mounted) return;
    final account = ref.read(accountServiceProvider);
    try {
      final key = await account.newRecoveryKey(password);
      if (!context.mounted) return;
      await Navigator.of(context).push(MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (ctx) => ZtRecoveryKeyScreen(
          recoveryKey: key,
          onDone: () => Navigator.of(ctx).pop(),
        ),
      ));
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(ztAuthErrorMessage(e))));
      }
    }
  }

  /// Removes this app's local store for a deleted account. Best effort: the
  /// file is encrypted under keys that no longer exist anywhere.
  static Future<void> _deleteLocalData(String appId, String userId) async {
    try {
      await ZtLocalStore.deleteFiles(
          await ZtLocalStore.pathFor(appId: appId, userId: userId));
      if (kIsWeb) {
        await DatabaseAttachmentCache.deleteFor(appId: appId, userId: userId);
      } else {
        await FileAttachmentCache.deleteFor(appId: appId, userId: userId);
      }
    } on Object {
      // No platform storage (tests), or already gone.
    }
  }

  Future<void> _deleteAccount(BuildContext context, WidgetRef ref) async {
    final password = await showDialog<String>(
      context: context,
      builder: (_) => _ConfirmPasswordDialog(
        title: ZtL10n.of(context).deleteAccountQuestion,
        message: ZtL10n.of(context).thisPermanentlyDeletesYourAccountAnd,
        action: ZtL10n.of(context).delete,
        destructive: true,
      ),
    );
    if (password == null || !context.mounted) return;
    final account = ref.read(accountServiceProvider);
    try {
      final userId = account.currentUserId;
      final when = await account.deleteAccount(password: password);
      if (when != null && context.mounted) {
        await showDialog<void>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(ZtL10n.of(context).accountDeletionRequestedTitle),
            content: Text(ZtL10n.of(context)
                .accountDeletionRequestedBody(ztDeletionDate(when))),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(ZtL10n.of(context).ok),
              ),
            ],
          ),
        );
      }
      final done = onSignedOut;
      final appId = ref.read(ztAppConfigProvider).dataAppId;
      _closePages();
      ref.read(vaultControllerProvider.notifier).lock();
      if (userId != null) await _deleteLocalData(appId, userId);
      done();
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(ztAuthErrorMessage(e))));
      }
    }
  }
}

/// Copies the account's data onto the device before signing out, showing
/// progress; pops true once the copy is complete.
class _KeepCopyDialog extends ConsumerStatefulWidget {
  const _KeepCopyDialog();

  @override
  ConsumerState<_KeepCopyDialog> createState() => _KeepCopyDialogState();
}

class _KeepCopyDialogState extends ConsumerState<_KeepCopyDialog> {
  double? _progress;
  String? _error;

  @override
  void initState() {
    super.initState();
    _copy();
  }

  Future<void> _copy({String? passcode}) async {
    try {
      await ztKeepCopyOnDevice(ref, passcode: passcode,
          onProgress: (done, total) {
        if (mounted && total > 0) setState(() => _progress = done / total);
      });
      if (mounted) Navigator.pop(context, true);
    } on LocalVaultNeedsPasscode {
      // No key store on this device: the copy's key is sealed under a
      // passcode instead.
      if (!mounted) return;
      final chosen = await ztChoosePasscode(context,
          message: ZtL10n.of(context).choosePasscodeNoKeyStore);
      if (!mounted) return;
      if (chosen == null) {
        Navigator.pop(context, false);
      } else {
        await _copy(passcode: chosen);
      }
    } on Object {
      if (mounted) setState(() => _error = ZtL10n.current.keepCopyFailed);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = ZtL10n.of(context);
    final error = _error;
    return AlertDialog(
      title: Text(l.keepCopyQuestion),
      content: error != null
          ? Semantics(liveRegion: true, child: Text(error))
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(l.keepingACopy),
                const SizedBox(height: 16),
                LinearProgressIndicator(
                    value: _progress, semanticsLabel: l.keepingACopy),
              ],
            ),
      actions: [
        if (error != null)
          TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(l.ok)),
      ],
    );
  }
}

/// "Use wallpaper colours" (Material You). Hidden where the platform has
/// no wallpaper palette (iOS, Android before 12).
class _DynamicColorTile extends ConsumerStatefulWidget {
  const _DynamicColorTile();

  @override
  ConsumerState<_DynamicColorTile> createState() => _DynamicColorTileState();
}

class _DynamicColorTileState extends ConsumerState<_DynamicColorTile> {
  bool _available = false;

  @override
  void initState() {
    super.initState();
    DynamicColorPlugin.getCorePalette().then((p) {
      if (mounted && p != null) setState(() => _available = true);
    }, onError: (Object _) {});
  }

  @override
  Widget build(BuildContext context) {
    if (!_available) return const SizedBox.shrink();
    return SwitchListTile(
      secondary: const Icon(Icons.palette_outlined),
      title: Text(ZtL10n.of(context).useWallpaperColours),
      subtitle: Text(ZtL10n.of(context).matchYourPhonesThemeInsteadOf),
      value: ref.watch(ztDynamicColorProvider),
      onChanged: (on) => ref.read(ztDynamicColorProvider.notifier).set(on),
    );
  }
}

/// "Allow screenshots". While it is off the app stays out of screenshots,
/// screen recordings and the recent-apps preview ([ZtScreenGuard]). Hidden
/// where there is no such guard (everything but Android).
class _ScreenGuardTile extends StatefulWidget {
  const _ScreenGuardTile();

  @override
  State<_ScreenGuardTile> createState() => _ScreenGuardTileState();
}

class _ScreenGuardTileState extends State<_ScreenGuardTile> {
  /// Null until known, and where the guard doesn't exist.
  bool? _guarded;

  @override
  void initState() {
    super.initState();
    ZtScreenGuard.isOn().then((on) {
      if (mounted) setState(() => _guarded = on);
    });
  }

  Future<void> _set(bool allow) async {
    setState(() => _guarded = !allow);
    try {
      await ZtScreenGuard.allowScreenshots(allow);
    } on Object {
      final now = await ZtScreenGuard.isOn();
      if (mounted) setState(() => _guarded = now);
    }
  }

  @override
  Widget build(BuildContext context) {
    final guarded = _guarded;
    if (guarded == null) return const SizedBox.shrink();
    final l = ZtL10n.of(context);
    return SwitchListTile(
      secondary: const Icon(Icons.screenshot_outlined),
      title: Text(l.allowScreenshots),
      subtitle: Text(guarded ? l.allowScreenshotsOff : l.allowScreenshotsOn),
      value: !guarded,
      onChanged: _set,
    );
  }
}

/// Turns biometric unlock on (with the password) or off. Hidden on devices
/// without enrolled biometrics.
class _BiometricTile extends ConsumerStatefulWidget {
  const _BiometricTile();

  @override
  ConsumerState<_BiometricTile> createState() => _BiometricTileState();
}

class _BiometricTileState extends ConsumerState<_BiometricTile> {
  bool _available = false;
  bool _enabled = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final account = ref.read(accountServiceProvider);
    final available = await account.biometricsAvailable();
    final enabled = available && await account.biometricsEnabled();
    if (mounted) {
      setState(() {
        _available = available;
        _enabled = enabled;
      });
    }
  }

  Future<void> _toggle(bool on) async {
    final account = ref.read(accountServiceProvider);
    if (!on) {
      await account.disableBiometrics();
      await ref.read(ztStatusPublisherProvider).publish();
      if (mounted) setState(() => _enabled = false);
      return;
    }
    final password = await showDialog<String>(
      context: context,
      builder: (_) => _ConfirmPasswordDialog(
        title: ZtL10n.of(context).unlockWithBiometrics,
        message: ZtL10n.of(context).enterYourPasswordToTurnOn,
        action: ZtL10n.of(context).turnOn,
      ),
    );
    if (password == null || password.isEmpty || !mounted) return;
    setState(() => _busy = true);
    try {
      await account.enableBiometrics(password);
      await ref.read(ztStatusPublisherProvider).publish();
      if (mounted) setState(() => _enabled = true);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(ztAuthErrorMessage(e))));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_available) return const SizedBox.shrink();
    return SwitchListTile(
      secondary: const Icon(Icons.fingerprint),
      title: Text(ZtL10n.of(context).unlockWithBiometrics),
      subtitle: Text(ZtL10n.of(context).fingerprintOrFaceOnThisDevice),
      value: _enabled,
      onChanged: _busy ? null : _toggle,
    );
  }
}

class _Header extends StatelessWidget {
  const _Header(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      header: true,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 24, 16, 8),
        child: Text(text,
            style: theme.textTheme.titleSmall
                ?.copyWith(color: theme.colorScheme.primary)),
      ),
    );
  }
}

/// Returns the entered password, or null when cancelled.
class _ConfirmPasswordDialog extends StatefulWidget {
  const _ConfirmPasswordDialog({
    required this.title,
    required this.message,
    required this.action,
    this.destructive = false,
  });

  final String title;
  final String message;
  final String action;
  final bool destructive;

  @override
  State<_ConfirmPasswordDialog> createState() => _ConfirmPasswordDialogState();
}

class _ConfirmPasswordDialogState extends State<_ConfirmPasswordDialog> {
  final _password = TextEditingController();

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final error = Theme.of(context).colorScheme.error;
    return AlertDialog(
      title: Text(widget.title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(widget.message),
          const SizedBox(height: 16),
          TextField(
            controller: _password,
            decoration: InputDecoration(labelText: ZtL10n.of(context).password),
            obscureText: true,
            autofocus: true,
            onSubmitted: (v) {
              if (v.isNotEmpty) Navigator.pop(context, v);
            },
          ),
        ],
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(ZtL10n.of(context).cancel)),
        FilledButton(
          style: widget.destructive
              ? FilledButton.styleFrom(backgroundColor: error)
              : null,
          // Ignored while empty: an empty password would only run the slow
          // key derivation to fail.
          onPressed: () {
            if (_password.text.isNotEmpty) {
              Navigator.pop(context, _password.text);
            }
          },
          child: Text(widget.action),
        ),
      ],
    );
  }
}

class _ChangePasswordDialog extends ConsumerStatefulWidget {
  const _ChangePasswordDialog();

  @override
  ConsumerState<_ChangePasswordDialog> createState() =>
      _ChangePasswordDialogState();
}

class _ChangePasswordDialogState extends ConsumerState<_ChangePasswordDialog> {
  final _form = GlobalKey<FormState>();
  final _current = TextEditingController();
  final _next = TextEditingController();
  final _confirm = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    // Use exactly what was validated, even if a field changes meanwhile.
    final current = _current.text;
    final next = _next.text;
    try {
      final breached = await ztBreachedPasswordError(
          ref.read(ztBreachedPasswordCheckerProvider), next);
      if (breached != null) {
        if (mounted) setState(() => _error = breached);
        return;
      }
      await ref
          .read(accountServiceProvider)
          .changePassword(currentPassword: current, newPassword: next);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => _error = ztAuthErrorMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(ZtL10n.of(context).changePassword),
      content: Form(
        key: _form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              controller: _current,
              decoration: InputDecoration(
                  labelText: ZtL10n.of(context).currentPassword),
              obscureText: true,
            ),
            TextFormField(
              controller: _next,
              decoration:
                  InputDecoration(labelText: ZtL10n.of(context).newPassword),
              obscureText: true,
              validator: (v) => ztValidateNewPassword(v,
                  email: ref.read(accountServiceProvider).currentEmail),
            ),
            ZtPasswordStrengthMeter(
                controller: _next,
                email: ref.read(accountServiceProvider).currentEmail),
            TextFormField(
              controller: _confirm,
              decoration: InputDecoration(
                  labelText: ZtL10n.of(context).confirmNewPassword),
              obscureText: true,
              validator: (v) => v == _next.text
                  ? null
                  : ZtL10n.of(context).passwordsDontMatch,
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
            onPressed: _busy ? null : () => Navigator.pop(context, false),
            child: Text(ZtL10n.of(context).cancel)),
        FilledButton(
            onPressed: _busy ? null : _submit,
            child: Text(ZtL10n.of(context).change)),
      ],
    );
  }
}

/// The account at the top of the settings home.
class _AccountCard extends StatelessWidget {
  const _AccountCard({
    required this.icon,
    required this.title,
    required this.onTap,
    this.subtitle,
    this.selected = false,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
      child: Material(
        color: selected ? scheme.primaryContainer : scheme.secondaryContainer,
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          leading: CircleAvatar(
            backgroundColor: scheme.primary,
            foregroundColor: scheme.onPrimary,
            child: Icon(icon),
          ),
          title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
          subtitle: subtitle == null
              ? null
              : Text(subtitle!, maxLines: 2, overflow: TextOverflow.ellipsis),
          trailing: const Icon(Icons.chevron_right),
          textColor: scheme.onSecondaryContainer,
          iconColor: scheme.onSecondaryContainer,
          onTap: onTap,
        ),
      ),
    );
  }
}

/// A short fade and slide for a group opening over the settings home.
class _SlideIn extends StatelessWidget {
  const _SlideIn({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeOut,
        builder: (context, t, child) => Opacity(
          opacity: t,
          child: FractionalTranslation(
            translation: Offset(
                (Directionality.of(context) == TextDirection.rtl ? -1 : 1) *
                    0.06 *
                    (1 - t),
                0),
            child: child,
          ),
        ),
        child: child,
      );
}

/// The rows of one group, in a readable column. [highlightRow] is scrolled
/// into view and flashed once: the row a search result pointed at.
class _GroupBody extends StatefulWidget {
  const _GroupBody({
    super.key,
    required this.group,
    this.highlightRow,
    this.showTitle = false,
  });

  final ZtSettingsGroup group;
  final int? highlightRow;

  /// Beside the list on a wide window there is no app bar to name the
  /// group.
  final bool showTitle;

  @override
  State<_GroupBody> createState() => _GroupBodyState();
}

class _GroupBodyState extends State<_GroupBody> {
  @override
  Widget build(BuildContext context) {
    final rows = widget.group.rows;
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        padding: ZtLayout.readablePadding(constraints,
            base: const EdgeInsets.only(top: 8, bottom: 24)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (widget.showTitle) _Header(widget.group.title),
            for (final (i, r) in rows.indexed)
              if (r.isElsewhere)
                const SizedBox.shrink()
              else if (r.isHeader)
                _Header(r.title!)
              else if (i == widget.highlightRow)
                _FlashRow(child: r.child!)
              else
                r.child!,
          ],
        ),
      ),
    );
  }
}

/// The settings home. Short, so every row is built, on screen or not: a
/// search result further down can then be scrolled into view.
class _HomeList extends StatelessWidget {
  const _HomeList({required this.readable, required this.children});

  /// Keeps the rows in a readable column on a wide window.
  final bool readable;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, constraints) => SingleChildScrollView(
          padding: readable
              ? ZtLayout.readablePadding(constraints, base: EdgeInsets.zero)
              : EdgeInsets.zero,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children,
          ),
        ),
      );
}

/// The row a search result pointed at: scrolled into view and flashed
/// once.
class _FlashRow extends StatefulWidget {
  const _FlashRow({super.key, required this.child});

  final Widget child;

  @override
  State<_FlashRow> createState() => _FlashRowState();
}

class _FlashRowState extends State<_FlashRow>
    with SingleTickerProviderStateMixin {
  late final AnimationController _flash = AnimationController(
      vsync: this, duration: const Duration(milliseconds: 1600));

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Scrollable.ensureVisible(context, alignment: 0.3);
      _flash.forward();
    });
  }

  @override
  void dispose() {
    _flash.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tint = Theme.of(context).colorScheme.primaryContainer;
    return AnimatedBuilder(
      animation: _flash,
      builder: (context, child) => Material(
        color: tint.withValues(
            alpha: _flash.isAnimating || _flash.isCompleted
                ? 1 - Curves.easeIn.transform(_flash.value)
                : 1),
        child: child,
      ),
      child: widget.child,
    );
  }
}

/// Search over every setting in the app. Pops with (group id, row index)
/// of the picked result.
class _SearchPage extends StatefulWidget {
  const _SearchPage({required this.groups});

  final List<ZtSettingsGroup> groups;

  @override
  State<_SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<_SearchPage> {
  final _query = TextEditingController();

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l = ZtL10n.of(context);
    return Scaffold(
      appBar: AppBar(
        title: TextField(
          controller: _query,
          autofocus: true,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            hintText: l.searchSettings,
            border: InputBorder.none,
            enabledBorder: InputBorder.none,
            focusedBorder: InputBorder.none,
            filled: false,
          ),
          onChanged: (_) => setState(() {}),
        ),
        actions: [
          if (_query.text.isNotEmpty)
            IconButton(
              tooltip: l.clear,
              icon: const Icon(Icons.close),
              onPressed: () => setState(_query.clear),
            ),
        ],
      ),
      body: Builder(
        builder: (context) {
          final hits = ztSearchSettings(widget.groups, _query.text);
          if (_query.text.trim().isEmpty) return const SizedBox.shrink();
          if (hits.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child:
                    Semantics(liveRegion: true, child: Text(l.noSettingsFound)),
              ),
            );
          }
          return ZtReadableListView(
            children: [
              for (final (group, index) in hits)
                ListTile(
                  leading: Icon(group.icon),
                  title: Text(group.rows[index].title!),
                  subtitle: Text(group.title),
                  onTap: () => Navigator.pop(context, (group.id, index)),
                ),
            ],
          );
        },
      ),
    );
  }
}

/// The rows of [groups] that match [query]: every word of the query must
/// appear in the row's title, subtitle, search words or its group's name.
/// Rows whose title matches come first.
List<(ZtSettingsGroup, int)> ztSearchSettings(
    List<ZtSettingsGroup> groups, String query) {
  final words = query.toLowerCase().split(RegExp(r'\s+'))
    ..removeWhere((w) => w.isEmpty);
  if (words.isEmpty) return const [];
  final inTitle = <(ZtSettingsGroup, int)>[];
  final elsewhere = <(ZtSettingsGroup, int)>[];
  for (final group in groups) {
    for (final (i, row) in group.rows.indexed) {
      if (!row.searchable) continue;
      final title = row.title!.toLowerCase();
      final rest = [row.subtitle ?? '', ...row.keywords, group.title]
          .join(' ')
          .toLowerCase();
      if (words.every(title.contains)) {
        inTitle.add((group, i));
      } else if (words.every((w) => title.contains(w) || rest.contains(w))) {
        elsewhere.add((group, i));
      }
    }
  }
  return [...inTitle, ...elsewhere];
}
