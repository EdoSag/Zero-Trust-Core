import 'dart:async';

import 'package:flutter/material.dart';

import '../../l10n/zt_l10n.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../account/account_backend.dart';
import '../../account/account_handoff.dart';
import '../../account/account_service.dart';
import '../../account/local_vault.dart';
import '../../account/local_vault_providers.dart';
import '../../account/password_check.dart';
import '../../config/zt_app_config.dart';
import '../../core_providers.dart';
import '../../config/zt_suite.dart';
import '../../handoff/zt_sign_in_handoff.dart';
import '../brand/zt_brand_mark.dart';
import 'zt_auth_messages.dart';
import 'zt_keep_account.dart';
import 'zt_passcode_dialog.dart';
import 'zt_password_strength.dart';
import 'zt_sign_in_handoff_ui.dart';

/// Sign in or create a Zero-Trust account. Identical in every app.
///
/// [onUnlocked] receives the result; when it carries a new recovery key the
/// app must show `ZtRecoveryKeyScreen` before anything else.
///
/// When the project requires email confirmation, creating an account sends
/// the link and switches to sign-in; signing in before confirming offers to
/// resend it.
///
/// With [allowLocal] it also offers "Use without an account": the data
/// then stays on this device, under a key made on the device (see
/// `LocalVault`), and [onUnlocked] receives a result whose `local` is set.
class ZtSignInScreen extends ConsumerStatefulWidget {
  const ZtSignInScreen({
    super.key,
    required this.onUnlocked,
    this.onForgotPassword,
    this.emailRedirectTo,
    this.offerBiometrics = false,
    this.allowLocal = false,
    this.localFirst = false,
    this.onKeepLocal,
    this.onBusyChanged,
  });

  final void Function(UnlockResult result) onUnlocked;
  final VoidCallback? onForgotPassword;

  /// Where the confirmation link opens (the app's deep link). Defaults to
  /// the project's Site URL.
  final String? emailRedirectTo;

  /// After signing in, offer to turn on fingerprint or face unlock when the
  /// device has it and it isn't on yet (part of the shared onboarding).
  final bool offerBiometrics;

  /// Offers "Use without an account". Never on the web.
  final bool allowLocal;

  /// With [allowLocal]: opens on a short welcome whose main button is "Use
  /// without an account", with the account form one tap away. For a device
  /// that never had an account in this app.
  final bool localFirst;

  /// For someone who already uses the app without an account and came here
  /// to sign in: shows "Keep using without an account" to go back.
  final VoidCallback? onKeepLocal;

  /// Told when a sign-in, sign-up or hand-off starts and ends, so whoever
  /// shows this screen can keep it up until the account answers.
  final ValueChanged<bool>? onBusyChanged;

  @override
  ConsumerState<ZtSignInScreen> createState() => _ZtSignInScreenState();
}

class _ZtSignInScreenState extends ConsumerState<ZtSignInScreen> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  bool _creating = false;
  bool _busyNow = false;
  bool get _busy => _busyNow;
  set _busy(bool busy) {
    if (busy == _busyNow) return;
    _busyNow = busy;
    widget.onBusyChanged?.call(busy);
  }

  bool _obscure = true;
  String? _error;
  String? _info;
  bool _canResend = false;
  late bool _showForm = !(widget.allowLocal && widget.localFirst);

  /// Makes the key for data kept on this device and opens the app with it.
  /// A device with no key store (a desktop with no keyring) needs a
  /// passcode to seal the key under.
  Future<void> _useWithoutAccount() async {
    setState(() {
      _busy = true;
      _error = null;
      _info = null;
    });
    try {
      UnlockResult result;
      try {
        result = await ztCreateLocalVault(ref);
      } on LocalVaultNeedsPasscode {
        if (!mounted) return;
        setState(() => _busy = false);
        final passcode = await ztChoosePasscode(context,
            message: ZtL10n.of(context).choosePasscodeNoKeyStore);
        if (passcode == null || !mounted) return;
        setState(() => _busy = true);
        result = await ztCreateLocalVault(ref, passcode: passcode);
      }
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
  void dispose() {
    // Gone mid-way: no longer busy here. After this frame, as the tree is
    // being taken down now.
    final onBusyChanged = widget.onBusyChanged;
    if (_busyNow && onBusyChanged != null) {
      scheduleMicrotask(() => onBusyChanged(false));
    }
    _email.dispose();
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
      _info = null;
      _canResend = false;
    });
    final account = ref.read(accountServiceProvider);
    // What was validated is what gets used, even if a field changes while
    // the breach check or the KDF is running.
    final creating = _creating;
    final email = _email.text.trim();
    final password = _password.text;
    try {
      if (creating) {
        final breached = await ztBreachedPasswordError(
            ref.read(ztBreachedPasswordCheckerProvider), password);
        if (breached != null) {
          if (mounted) setState(() => _error = breached);
          return;
        }
      }
      final result = creating
          ? await account.signUp(
              email: email,
              password: password,
              redirectTo: widget.emailRedirectTo)
          : await account.signIn(email: email, password: password);
      if (widget.offerBiometrics) await _offerBiometrics(result);
      if (mounted) {
        ztCheckPendingDeletionAfterUnlock(context, account);
        widget.onUnlocked(result);
      }
    } on EmailConfirmationSent catch (e) {
      if (mounted) {
        setState(() {
          _info = ztAuthErrorMessage(e);
          _creating = false;
          _canResend = true;
          _confirm.clear();
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = ztAuthErrorMessage(e);
          _canResend = e is EmailNotConfirmed;
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Another Zero-Trust app on this phone handed its account over (S-2).
  Future<void> _signInWithGrant(ZtHandoffGrant grant) async {
    setState(() {
      _busy = true;
      _error = null;
      _info = null;
      _canResend = false;
    });
    final account = ref.read(accountServiceProvider);
    try {
      final result = await account.signInWithHandoff(grant);
      if (widget.offerBiometrics) await _offerBiometrics(result);
      if (mounted) {
        ztCheckPendingDeletionAfterUnlock(context, account);
        widget.onUnlocked(result);
      }
    } catch (e) {
      if (mounted) setState(() => _error = ztAuthErrorMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Never blocks sign-in: any failure just leaves biometrics off.
  Future<void> _offerBiometrics(UnlockResult result) async {
    final account = ref.read(accountServiceProvider);
    try {
      if (!await account.biometricsAvailable() ||
          await account.biometricsEnabled() ||
          !mounted) {
        return;
      }
      final yes = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (context) => AlertDialog(
          icon: const Icon(Icons.fingerprint),
          title: Text(ZtL10n.of(context).unlockWithBiometricsQuestion),
          content: Text(ZtL10n.of(context).useYourFingerprintOrFaceTo),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(ZtL10n.of(context).notNow)),
            FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(ZtL10n.of(context).turnOn)),
          ],
        ),
      );
      if (yes == true) await account.enableBiometricsAfterSignIn(result);
    } on Object {
      // Stays off; the Settings switch can turn it on later.
    }
  }

  Future<void> _resend() async {
    if (ztValidateEmail(_email.text) != null) return;
    setState(() => _busy = true);
    try {
      await ref.read(accountServiceProvider).resendConfirmation(
          _email.text.trim(),
          redirectTo: widget.emailRedirectTo);
      if (mounted) {
        setState(() {
          _error = null;
          _info = ZtL10n.of(context).sentAgainCheckYourInboxAnd;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = ztAuthErrorMessage(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final config = ref.watch(ztAppConfigProvider);
    final theme = Theme.of(context);
    if (!_showForm) return _welcome(context);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Form(
                key: _form,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(child: ZtBrandMark(app: ZtSuite.byId(config.appId))),
                    const SizedBox(height: 16),
                    Semantics(
                      header: true,
                      child: Text(config.displayName,
                          textAlign: TextAlign.center,
                          style: theme.textTheme.headlineSmall),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _creating
                          ? ZtL10n.of(context).signUpIntro
                          : ZtL10n.of(context).signInWithYourZeroTrust,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium
                          ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                    ),
                    const SizedBox(height: 32),
                    TextFormField(
                      controller: _email,
                      decoration:
                          InputDecoration(labelText: ZtL10n.of(context).email),
                      keyboardType: TextInputType.emailAddress,
                      // Addresses are Latin: keep them left-to-right in Hebrew.
                      textDirection: TextDirection.ltr,
                      autofillHints: const [AutofillHints.email],
                      textInputAction: TextInputAction.next,
                      validator: ztValidateEmail,
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: _password,
                      decoration: InputDecoration(
                        labelText: ZtL10n.of(context).password,
                        suffixIcon: IconButton(
                          tooltip: _obscure
                              ? ZtL10n.of(context).showPassword
                              : ZtL10n.of(context).hidePassword,
                          icon: Icon(_obscure
                              ? Icons.visibility
                              : Icons.visibility_off),
                          onPressed: () => setState(() => _obscure = !_obscure),
                        ),
                      ),
                      obscureText: _obscure,
                      autofillHints: [
                        _creating
                            ? AutofillHints.newPassword
                            : AutofillHints.password,
                      ],
                      // Accounts from pre-core app versions may have shorter passwords;
                      // they must still be able to sign in and upgrade.
                      validator: (v) => _creating
                          ? ztValidateNewPassword(v, email: _email.text.trim())
                          : ((v ?? '').isEmpty
                              ? ZtL10n.of(context).enterYourPassword
                              : null),
                      onFieldSubmitted: (_) => _creating ? null : _submit(),
                    ),
                    if (_creating) ...[
                      ZtPasswordStrengthMeter(
                          controller: _password, email: _email.text.trim()),
                      const SizedBox(height: 16),
                      TextFormField(
                        controller: _confirm,
                        decoration: InputDecoration(
                            labelText: ZtL10n.of(context).confirmPassword),
                        obscureText: _obscure,
                        validator: (v) => v == _password.text
                            ? null
                            : ZtL10n.of(context).passwordsDontMatch,
                        onFieldSubmitted: (_) => _submit(),
                      ),
                    ],
                    // Live regions: screen readers announce these when
                    // they appear, since focus stays on the button.
                    if (_info != null) ...[
                      const SizedBox(height: 16),
                      Semantics(
                          liveRegion: true,
                          child: Text(_info!, textAlign: TextAlign.center)),
                    ],
                    if (_error != null) ...[
                      const SizedBox(height: 16),
                      Semantics(
                        liveRegion: true,
                        child: Text(_error!,
                            style: TextStyle(color: theme.colorScheme.error),
                            textAlign: TextAlign.center),
                      ),
                    ],
                    if (_canResend)
                      TextButton(
                        onPressed: _busy ? null : _resend,
                        child: Text(ZtL10n.of(context).resendConfirmationEmail),
                      ),
                    const SizedBox(height: 24),
                    FilledButton(
                      onPressed: _busy ? null : _submit,
                      child: _busy
                          ? SizedBox.square(
                              dimension: 20,
                              child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  semanticsLabel: _creating
                                      ? ZtL10n.of(context).creatingAccount
                                      : ZtL10n.of(context).signingIn))
                          : Text(_creating
                              ? ZtL10n.of(context).createAccount
                              : ZtL10n.of(context).signIn),
                    ),
                    if (!_creating)
                      ZtHandoffButton(
                        mode: ZtHandoffMode.signIn,
                        enabled: !_busy,
                        onGrant: _signInWithGrant,
                        onError: (message) => setState(() {
                          _info = null;
                          _error = message;
                        }),
                      ),
                    const SizedBox(height: 8),
                    TextButton(
                      onPressed: _busy
                          ? null
                          : () => setState(() {
                                _creating = !_creating;
                                _error = null;
                                _info = null;
                                _canResend = false;
                              }),
                      child: Text(_creating
                          ? ZtL10n.of(context).iAlreadyHaveAnAccount
                          : ZtL10n.of(context).createAZeroTrustAccount),
                    ),
                    if (!_creating && widget.onForgotPassword != null)
                      TextButton(
                        onPressed: _busy ? null : widget.onForgotPassword,
                        child: Text(ZtL10n.of(context).forgotPasswordQuestion),
                      ),
                    if (widget.onKeepLocal != null)
                      TextButton(
                        onPressed: _busy ? null : widget.onKeepLocal,
                        child: Text(ZtL10n.of(context).keepUsingWithoutAccount),
                      )
                    else if (widget.allowLocal) ...[
                      const Divider(height: 32),
                      OutlinedButton(
                        onPressed: _busy ? null : _useWithoutAccount,
                        child: Text(ZtL10n.of(context).useWithoutAccount),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        ZtL10n.of(context).useWithoutAccountNote,
                        textAlign: TextAlign.center,
                        style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// The first screen on a device that never had an account here.
  Widget _welcome(BuildContext context) {
    final l = ZtL10n.of(context);
    final config = ref.watch(ztAppConfigProvider);
    final theme = Theme.of(context);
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
                  Center(child: ZtBrandMark(app: ZtSuite.byId(config.appId))),
                  const SizedBox(height: 16),
                  Semantics(
                    header: true,
                    child: Text(config.displayName,
                        textAlign: TextAlign.center,
                        style: theme.textTheme.headlineSmall),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    l.useWithoutAccountNote,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium
                        ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 16),
                    Semantics(
                      liveRegion: true,
                      child: Text(_error!,
                          style: TextStyle(color: theme.colorScheme.error),
                          textAlign: TextAlign.center),
                    ),
                  ],
                  const SizedBox(height: 32),
                  FilledButton(
                    onPressed: _busy ? null : _useWithoutAccount,
                    child: _busy
                        ? const SizedBox.square(
                            dimension: 20,
                            child: CircularProgressIndicator(strokeWidth: 2))
                        : Text(l.useWithoutAccount),
                  ),
                  const SizedBox(height: 24),
                  Text(l.orUseYourAccount,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant)),
                  const SizedBox(height: 8),
                  OutlinedButton(
                    onPressed: _busy
                        ? null
                        : () => setState(() {
                              _showForm = true;
                              _error = null;
                            }),
                    child: Text(l.signInOrCreateAccount),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
