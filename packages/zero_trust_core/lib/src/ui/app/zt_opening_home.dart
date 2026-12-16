import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../l10n/zt_l10n.dart';
import '../../sync/sync_providers.dart';
import '../auth/zt_auth_messages.dart';

/// The screen behind the unlock: shows [home] once [opening] (the app's
/// own store, opened with the vault's key) is ready.
///
/// While it opens, it shows [loading], or a spinner. If opening fails, it
/// shows what went wrong with a Try again button that opens it again.
/// [VaultIsLocked] is not a failure (the vault locked while it was opening),
/// so it keeps showing [loading] while the account gate takes over.
///
/// ```dart
/// ZtAccountGate(
///   home: (_) => ZtOpeningHome(
///     opening: vaultRepositoryProvider,
///     errorText: (context, error) =>
///         context.l10n.cantOpenContacts(ztErrorMessage(error)),
///     home: (_) => const HomePage(),
///   ),
/// )
/// ```
class ZtOpeningHome extends ConsumerWidget {
  const ZtOpeningHome({
    super.key,
    required this.opening,
    required this.home,
    this.errorText,
    this.loading,
  });

  /// What has to open before [home] can show, such as the app's store.
  final FutureProvider<Object?> opening;

  /// The app, once [opening] is ready.
  final WidgetBuilder home;

  /// What to say when [opening] fails. Defaults to [ztErrorMessage].
  final String Function(BuildContext context, Object error)? errorText;

  /// What to show while [opening] opens, such as a branded screen.
  /// Defaults to a spinner.
  final WidgetBuilder? loading;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(opening);
    return switch (state) {
      AsyncData() => home(context),
      AsyncError(:final error) when error is! VaultIsLocked => _OpeningFailed(
          message: errorText?.call(context, error) ?? ztErrorMessage(error),
          retrying: state.isLoading,
          onRetry: () => ref.invalidate(opening),
        ),
      _ => loading?.call(context) ??
          const Scaffold(body: Center(child: CircularProgressIndicator())),
    };
  }
}

class _OpeningFailed extends StatelessWidget {
  const _OpeningFailed({
    required this.message,
    required this.retrying,
    required this.onRetry,
  });

  final String message;
  final bool retrying;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(message, textAlign: TextAlign.center),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: retrying ? null : onRetry,
                child: Text(ZtL10n.of(context).tryAgain),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
