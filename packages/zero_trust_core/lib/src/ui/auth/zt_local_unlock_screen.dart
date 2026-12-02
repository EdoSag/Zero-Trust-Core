import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../account/account_service.dart';
import '../../account/local_vault.dart';
import '../../config/zt_app_config.dart';
import '../../config/zt_suite.dart';
import '../../core_providers.dart';
import '../../l10n/zt_l10n.dart';
import '../brand/zt_brand_mark.dart';
import 'zt_auth_messages.dart';

/// Unlocks the data kept on this device only (no account): with the app's
/// passcode when one is set, otherwise with the device's own screen lock,
/// asked as soon as the screen opens. A device with neither opens straight
/// away. Works with no network at all.
class ZtLocalUnlockScreen extends ConsumerStatefulWidget {
  const ZtLocalUnlockScreen({
    super.key,
    required this.onUnlocked,
    this.onSignIn,
  });

  final void Function(UnlockResult result) onUnlocked;

  /// Shows "Sign in to back up and sync".
  final VoidCallback? onSignIn;

  @override
  ConsumerState<ZtLocalUnlockScreen> createState() =>
      _ZtLocalUnlockScreenState();
}

class _ZtLocalUnlockScreenState extends ConsumerState<ZtLocalUnlockScreen> {
  final _passcode = TextEditingController();
  final _focus = FocusNode();
  LocalVaultLock? _lock;
  bool _busy = false;
  String? _error;
  AppLifecycleListener? _resume;

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void dispose() {
    _resume?.dispose();
    _passcode.dispose();
    _focus.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    final LocalVaultLock lock;
    try {
      lock = await ref.read(ztLocalVaultProvider).lock();
    } catch (e) {
      if (mounted) setState(() => _error = ztAuthErrorMessage(e));
      return;
    }
    if (!mounted) return;
    setState(() => _lock = lock);
    if (lock == LocalVaultLock.passcode) {
      _focus.requestFocus();
      return;
    }
    // The device's prompt can only show over a visible app: after an
    // auto-lock in the background it waits for the app to come back.
    final state = WidgetsBinding.instance.lifecycleState;
    if (state == null || state == AppLifecycleState.resumed) {
      await _unlock();
    } else {
      _resume = AppLifecycleListener(onResume: () {
        _resume?.dispose();
        _resume = null;
        _unlock();
      });
    }
  }

  Future<void> _unlock() async {
    if (_busy) return;
    final withPasscode = _lock == LocalVaultLock.passcode;
    if (withPasscode && _passcode.text.isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await ref.read(ztLocalVaultProvider).unlock(
          passcode: withPasscode ? _passcode.text : null,
          reason: ZtL10n.current.unlockToOpenYourData);
      _passcode.clear();
      if (result == null) return; // Cancelled: the button asks again.
      if (mounted) {
        widget.onUnlocked(result);
      } else {
        result.dek.fillRange(0, result.dek.length, 0);
      }
    } catch (e) {
      if (mounted) setState(() => _error = ztAuthErrorMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = ZtL10n.of(context);
    final theme = Theme.of(context);
    final config = ref.watch(ztAppConfigProvider);
    final withPasscode = _lock == LocalVaultLock.passcode;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                      child: ZtBrandMark(
                          app: ZtSuite.byId(config.appId),
                          icon: Icons.lock_outline)),
                  const SizedBox(height: 16),
                  Semantics(
                    header: true,
                    child: Text(l.appIsLocked(config.displayName),
                        textAlign: TextAlign.center,
                        style: theme.textTheme.headlineSmall),
                  ),
                  const SizedBox(height: 8),
                  Text(l.onThisDeviceOnly,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant)),
                  const SizedBox(height: 32),
                  if (withPasscode) ...[
                    TextField(
                      controller: _passcode,
                      focusNode: _focus,
                      obscureText: true,
                      decoration: InputDecoration(
                          labelText: l.passcode, errorText: _error),
                      onSubmitted: (_) => _unlock(),
                    ),
                    const SizedBox(height: 24),
                  ] else if (_error != null) ...[
                    Semantics(
                      liveRegion: true,
                      child: Text(_error!,
                          textAlign: TextAlign.center,
                          style: TextStyle(color: theme.colorScheme.error)),
                    ),
                    const SizedBox(height: 24),
                  ],
                  FilledButton(
                    onPressed: _busy || _lock == null ? null : _unlock,
                    child: _busy
                        ? SizedBox.square(
                            dimension: 20,
                            child: CircularProgressIndicator(
                                strokeWidth: 2, semanticsLabel: l.unlocking))
                        : Text(l.unlock),
                  ),
                  if (widget.onSignIn != null) ...[
                    const SizedBox(height: 8),
                    TextButton(
                        onPressed: _busy ? null : widget.onSignIn,
                        child: Text(l.signInToSync)),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
