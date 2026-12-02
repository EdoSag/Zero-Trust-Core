import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../account/local_vault.dart';
import '../../core_providers.dart';
import '../../l10n/zt_l10n.dart';
import '../auth/zt_auth_messages.dart';
import '../auth/zt_confirm_identity.dart';
import '../auth/zt_passcode_dialog.dart';

/// Settings rows for how data kept on this device only is locked: the
/// optional app passcode, and a warning on a device with no screen lock
/// and no passcode. Shown by `ZtSettingsPage` while a local vault is open.
class ZtLocalLockTiles extends ConsumerStatefulWidget {
  const ZtLocalLockTiles({super.key});

  @override
  ConsumerState<ZtLocalLockTiles> createState() => _ZtLocalLockTilesState();
}

class _ZtLocalLockTilesState extends ConsumerState<ZtLocalLockTiles> {
  LocalVaultLock? _lock;
  bool _keyStore = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final vault = ref.read(ztLocalVaultProvider);
    try {
      final lock = await vault.lock();
      final keyStore = await vault.keyStoreAvailable();
      if (mounted) {
        setState(() {
          _lock = lock;
          _keyStore = keyStore;
        });
      }
    } on Object {
      // Rows stay hidden.
    }
  }

  void _say(String message) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(message)));

  /// Sets or changes the passcode ([remove] false), or removes it. Either
  /// way the current lock is asked for first.
  Future<void> _change({required bool remove}) async {
    if (_busy) return;
    final l = ZtL10n.of(context);
    setState(() => _busy = true);
    try {
      final proof = await ztConfirmLocalIdentity(context, ref,
          title: l.confirmItsYou,
          message: l.confirmToChangePasscode,
          action: l.continueButton);
      if (proof == null) return;
      try {
        String? passcode;
        if (!remove) {
          if (!mounted) return;
          passcode = await ztChoosePasscode(context);
          if (passcode == null) return;
        }
        await ref.read(ztLocalVaultProvider).setPasscode(proof.dek, passcode);
      } finally {
        proof.dek.fillRange(0, proof.dek.length, 0);
      }
      await _load();
      if (mounted) _say(remove ? l.passcodeRemoved : l.passcodeSet);
    } catch (e) {
      if (mounted) _say(ztAuthErrorMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _tap() async {
    if (_lock != LocalVaultLock.passcode) return _change(remove: false);
    final l = ZtL10n.of(context);
    final remove = await showDialog<bool>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(l.appPasscode),
        children: [
          SimpleDialogOption(
              onPressed: () => Navigator.pop(context, false),
              child: Text(l.changePasscode)),
          // With no key store the passcode is the only thing protecting
          // the key, so it can't be removed.
          if (_keyStore)
            SimpleDialogOption(
                onPressed: () => Navigator.pop(context, true),
                child: Text(l.removePasscode)),
        ],
      ),
    );
    if (remove != null) await _change(remove: remove);
  }

  @override
  Widget build(BuildContext context) {
    final lock = _lock;
    if (lock == null) return const SizedBox.shrink();
    final l = ZtL10n.of(context);
    final theme = Theme.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ListTile(
          leading: const Icon(Icons.pin_outlined),
          title: Text(l.appPasscode),
          subtitle: Text(lock == LocalVaultLock.passcode
              ? l.appPasscodeOn
              : l.appPasscodeOff),
          enabled: !_busy,
          onTap: _tap,
        ),
        if (lock == LocalVaultLock.none)
          ListTile(
            leading: Icon(Icons.warning_amber_outlined,
                color: theme.colorScheme.error),
            title: Text(l.noScreenLock),
            subtitle: Text(l.noScreenLockWarning),
          ),
      ],
    );
  }
}
