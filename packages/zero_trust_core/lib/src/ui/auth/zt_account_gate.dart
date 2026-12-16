import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../account/account_lifecycle.dart';
import '../../account/account_service.dart';
import '../../account/local_vault_providers.dart';
import '../../core_providers.dart';
import '../../vault/vault_controller.dart';
import 'zt_forgot_password_screen.dart';
import 'zt_local_unlock_screen.dart';
import 'zt_move_to_account_screen.dart';
import 'zt_recovery_key_screen.dart';
import 'zt_reset_password_screen.dart';
import 'zt_sign_in_screen.dart';
import 'zt_unlock_screen.dart';

/// Routes between the shared account screens and the app, the same way in
/// every app, for both ways of using it:
///
/// - **With an account.** Signed out: sign in or create an account. Signed
///   in but locked (cold start, auto-lock): unlock with the password. A new
///   recovery key is always shown, and confirmed, before the vault opens.
/// - **Without an account** ([allowLocal]). "Use without an account" makes
///   a key on the device and opens the app; later launches unlock with the
///   device's screen lock or the app's passcode. Signing in later offers to
///   move that data into the account.
///
/// [home] is built only while the vault is unlocked. Put the app's own
/// work that needs open data there.
///
/// Two more shapes, for apps where the account is not the way in:
///
/// - **Optional account** ([signedOutHome]). Signed out, the app opens
///   anyway (ZT Gallery shows the phone's photos). Sign-in is one tap away:
///   `ref.read(ztWantsSignInProvider.notifier).ask()` shows it, with a
///   close button that goes back.
/// - **Account on its own page** ([onClose], [popOnLock] false). The gate
///   is pushed from the app (ZT Camera's and Keyboard's account page): the
///   sign-in and unlock screens get a close button, and a lock doesn't pop
///   the page that holds the gate.
class ZtAccountGate extends ConsumerStatefulWidget {
  const ZtAccountGate({
    super.key,
    required this.home,
    this.allowLocal = true,
    this.emailRedirectTo,
    this.passwordResetRedirectTo,
    this.offerBiometrics = false,
    this.onSignedOut,
    this.onLeavingScreen,
    this.signedOutBuilder,
    this.beforeOpen,
    this.signedOutHome,
    this.onClose,
    this.popOnLock = true,
  });

  final WidgetBuilder home;

  /// Offer "Use without an account". False for an app that can't work
  /// without one (ZT Mail, ZT Meet). Always off on the web.
  final bool allowLocal;

  /// Where the "confirm your email" link opens (the app's deep link).
  final String? emailRedirectTo;

  /// Where the "reset password" link opens. Null hides "Forgot password?".
  final String? passwordResetRedirectTo;

  /// See [ZtSignInScreen.offerBiometrics].
  final bool offerBiometrics;

  /// After the account signed out (here or from another device): drop what
  /// belongs to it on this device (widgets, reminders).
  final VoidCallback? onSignedOut;

  /// The app left the foreground: delete temporary plaintext.
  final VoidCallback? onLeavingScreen;

  /// Replaces the sign-in screen while nobody is signed in, for an app
  /// that first explains why it needs an account (ZT Family). It receives
  /// the sign-in screen to show when the person continues.
  final Widget Function(BuildContext context, Widget signIn)? signedOutBuilder;

  /// Runs with the key in hand just before the vault opens (and before a
  /// new recovery key is shown), for an app that derives more from the
  /// account key (ZT Tasks: the keys of the apps it links to). It must not
  /// keep or zero `result.dek`. Check `result.local`: a key for data kept
  /// on this device only opens nothing in the account.
  final Future<void> Function(UnlockResult result)? beforeOpen;

  /// What the app shows while nobody is signed in and nothing is kept on
  /// this device, for an app that works without an account (ZT Gallery,
  /// Clock). Null: the sign-in screen, as before. With it, the sign-in
  /// screen shows once `ztWantsSignInProvider` asks for it, and its close
  /// button comes back here.
  final WidgetBuilder? signedOutHome;

  /// Puts a close button on the sign-in and unlock screens, for a gate on
  /// a page of its own; it should pop that page.
  final VoidCallback? onClose;

  /// Pops every page above the first one when the vault locks, so no
  /// editor stays open over locked data. False for a gate on a pushed
  /// page, which would pop itself; the app then closes its own pages.
  final bool popOnLock;

  @override
  ConsumerState<ZtAccountGate> createState() => _ZtAccountGateState();
}

class _ZtAccountGateState extends ConsumerState<ZtAccountGate>
    with WidgetsBindingObserver {
  /// Stays on the sign-in screen until it hands back a result, even though
  /// the session is reported a moment earlier.
  late bool _signingIn = ref.read(accountServiceProvider).currentUserId == null;

  /// While the sign-in screen waits on the account, it can't be closed:
  /// the account would sign in with nothing left to open the vault.
  final _signInBusy = ValueNotifier<bool>(false);
  UnlockResult? _awaitingRecoveryKey;

  /// "Not now" on the offer to move this device's data into the account;
  /// asked again at the next unlock.
  bool _movePutOff = false;
  bool _moveOpen = false;
  bool? _hadAccount;

  bool get _allowLocal => widget.allowLocal && !kIsWeb;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Not during the first build: providers can't change while widgets do.
    Future.microtask(() {
      if (mounted) {
        ref.read(ztLocalModeOfferedProvider.notifier).set(_allowLocal);
      }
    });
    ref.read(ztHadAccountProvider).read().then((had) {
      if (mounted) setState(() => _hadAccount = had);
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _signInBusy.dispose();
    super.dispose();
  }

  /// A key still waiting behind the recovery-key screen is zeroed when the
  /// app leaves the screen, so coming back asks for the password again.
  /// Locking the open vault follows the Auto-lock setting (the core's job).
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.detached) {
      final pending = _awaitingRecoveryKey;
      if (pending != null) {
        pending.dek.fillRange(0, pending.dek.length, 0);
        setState(() => _awaitingRecoveryKey = null);
      }
      widget.onLeavingScreen?.call();
    }
  }

  Future<void> _onUnlocked(UnlockResult result) async {
    final beforeOpen = widget.beforeOpen;
    if (beforeOpen != null) {
      try {
        await beforeOpen(result);
      } on Object {
        // The app goes without its extras; the vault still opens.
      }
      if (!mounted) {
        result.dek.fillRange(0, result.dek.length, 0);
        return;
      }
    }
    if (!result.local) unawaited(ref.read(ztHadAccountProvider).mark());
    ref.read(ztWantsSignInProvider.notifier).done();
    setState(() {
      _signingIn = false;
      _movePutOff = false;
      _moveOpen = false;
      if (!result.local) _hadAccount = true;
      if (result.newRecoveryKey != null) _awaitingRecoveryKey = result;
    });
    if (result.newRecoveryKey == null) {
      unawaited(ref.read(vaultControllerProvider.notifier).open(result));
    }
  }

  void _forgotPassword() => Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) =>
          ZtForgotPasswordScreen(redirectTo: widget.passwordResetRedirectTo)));

  Widget _signIn({required bool localExists}) {
    final signIn = ZtSignInScreen(
      emailRedirectTo: widget.emailRedirectTo,
      offerBiometrics: widget.offerBiometrics,
      onUnlocked: _onUnlocked,
      onForgotPassword:
          widget.passwordResetRedirectTo == null ? null : _forgotPassword,
      allowLocal: _allowLocal && !localExists,
      localFirst: _hadAccount == false,
      onKeepLocal: localExists
          ? () => ref.read(ztWantsSignInProvider.notifier).done()
          : null,
      onBusyChanged: (busy) {
        if (mounted) _signInBusy.value = busy;
      },
    );
    final builder = widget.signedOutBuilder;
    return builder == null || localExists ? signIn : builder(context, signIn);
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(vaultControllerProvider, (_, next) {
      if (next is VaultLocked && widget.popOnLock) {
        // Don't leave an editor or settings page open over a locked vault.
        Navigator.of(context).popUntil((route) => route.isFirst);
      }
    });
    ref.listen(ztSessionEventsProvider, (_, next) {
      if (next.value != AccountSessionEvent.signedOut) return;
      // Data kept on this device has no session to lose.
      if (!ref.read(ztLocalVaultOpenProvider)) {
        ref.read(vaultControllerProvider.notifier).lock();
      }
      widget.onSignedOut?.call();
      setState(() => _signingIn = true);
    });

    final pending = _awaitingRecoveryKey;
    if (pending != null) {
      return ZtRecoveryKeyScreen(
        recoveryKey: pending.newRecoveryKey!,
        onDone: () {
          setState(() => _awaitingRecoveryKey = null);
          ref.read(vaultControllerProvider.notifier).open(pending);
        },
      );
    }

    if (ref.watch(ztPasswordRecoveryProvider)) {
      return ZtResetPasswordScreen(
        onUnlocked: (result) {
          ref.read(ztPasswordRecoveryProvider.notifier).done();
          _onUnlocked(result);
        },
      );
    }

    final vault = ref.watch(vaultControllerProvider);
    final localExists = ref.watch(ztLocalVaultExistsProvider);

    if (vault is VaultUnlocked) {
      // Once shown it stays until answered: a finished move removes the
      // local vault, and its result should still be read.
      if (!vault.local &&
          !_movePutOff &&
          (_moveOpen || localExists.value == true)) {
        _moveOpen = true;
        return ZtMoveToAccountScreen(
            onDone: () => setState(() {
                  _movePutOff = true;
                  _moveOpen = false;
                }));
      }
      return widget.home(context);
    }

    final userId = ref.watch(ztSignedInUserIdProvider);
    if (userId != null && !_signingIn) {
      return _closable(
        ZtUnlockScreen(
          email: ref.read(accountServiceProvider).currentEmail,
          onUnlocked: _onUnlocked,
          onSignOut: () => ref.read(accountServiceProvider).signOut(),
          onForgotPassword:
              widget.passwordResetRedirectTo == null ? null : _forgotPassword,
        ),
        widget.onClose,
      );
    }

    // Which first screen to show depends on two small reads from the
    // device; a blank frame beats flashing the wrong one.
    if (localExists.isLoading || _hadAccount == null) {
      return const Scaffold(body: SizedBox.shrink());
    }
    final hasLocal = localExists.value == true;
    final wantsSignIn = ref.watch(ztWantsSignInProvider);
    if (hasLocal && !wantsSignIn) {
      return ZtLocalUnlockScreen(
        onUnlocked: _onUnlocked,
        onSignIn: () => ref.read(ztWantsSignInProvider.notifier).ask(),
      );
    }
    final signedOutHome = widget.signedOutHome;
    if (signedOutHome != null && !hasLocal) {
      if (!wantsSignIn) return signedOutHome(context);
      return _closable(
        _signIn(localExists: false),
        widget.onClose ?? () => ref.read(ztWantsSignInProvider.notifier).done(),
      );
    }
    return _closable(_signIn(localExists: hasLocal), widget.onClose);
  }

  /// [screen] with a close button in its top corner, when there is
  /// somewhere to go back to.
  Widget _closable(Widget screen, VoidCallback? onClose) {
    if (onClose == null) return screen;
    return Stack(
      children: [
        screen,
        SafeArea(
          child: Align(
            alignment: AlignmentDirectional.topStart,
            child: Padding(
              padding: const EdgeInsets.all(4),
              child: ValueListenableBuilder<bool>(
                valueListenable: _signInBusy,
                builder: (context, busy, _) => IconButton(
                  icon: const Icon(Icons.close),
                  tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                  onPressed: busy ? null : onClose,
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
