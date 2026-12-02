import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../account/local_vault.dart';
import '../../account/local_vault_providers.dart';
import '../../config/zt_app_config.dart';
import '../../config/zt_suite.dart';
import '../../l10n/zt_l10n.dart';
import '../brand/zt_brand_mark.dart';
import 'zt_auth_messages.dart';
import 'zt_confirm_identity.dart';

/// Shown after signing in on a device that already holds data kept without
/// an account: offers to move that data into the account. The data on the
/// device is deleted only after all of it is in the account's store; "Not
/// now" leaves it untouched and the offer returns at the next unlock.
///
/// Needs the account's vault open (it saves into it).
class ZtMoveToAccountScreen extends ConsumerStatefulWidget {
  const ZtMoveToAccountScreen({super.key, required this.onDone});

  /// Moved, or put off: continue into the app.
  final VoidCallback onDone;

  @override
  ConsumerState<ZtMoveToAccountScreen> createState() =>
      _ZtMoveToAccountScreenState();
}

class _ZtMoveToAccountScreenState extends ConsumerState<ZtMoveToAccountScreen> {
  bool _busy = false;
  double? _progress;
  String? _error;
  int? _moved;

  Future<void> _move() async {
    final l = ZtL10n.of(context);
    setState(() {
      _busy = true;
      _error = null;
      _progress = null;
    });
    try {
      final key = await ztConfirmLocalIdentity(context, ref,
          title: l.confirmItsYou,
          message: l.unlockToOpenYourData,
          action: l.moveItNow);
      if (key == null) return;
      final moved =
          await ztMoveLocalDataIntoAccount(ref, key, onProgress: (done, total) {
        if (mounted && total > 0) setState(() => _progress = done / total);
      });
      if (mounted) setState(() => _moved = moved);
    } catch (e) {
      if (mounted) {
        setState(() => _error = switch (e) {
              WrongPasscode() || LocalVaultKeyLost() => ztAuthErrorMessage(e),
              _ => ZtL10n.current.moveFailed,
            });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = ZtL10n.of(context);
    final theme = Theme.of(context);
    final config = ref.watch(ztAppConfigProvider);
    final moved = _moved;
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
                          icon: Icons.cloud_upload_outlined)),
                  const SizedBox(height: 16),
                  Semantics(
                    header: true,
                    child: Text(
                        moved == null
                            ? l.moveToAccountTitle
                            : l.movedIntoAccount(moved),
                        textAlign: TextAlign.center,
                        style: theme.textTheme.headlineSmall),
                  ),
                  if (moved == null) ...[
                    const SizedBox(height: 12),
                    Text(l.moveToAccountBody, textAlign: TextAlign.center),
                  ],
                  if (_busy) ...[
                    const SizedBox(height: 24),
                    LinearProgressIndicator(
                        value: _progress, semanticsLabel: l.movingYourData),
                    const SizedBox(height: 8),
                    Text(l.movingYourData, textAlign: TextAlign.center),
                  ],
                  if (_error != null) ...[
                    const SizedBox(height: 16),
                    Semantics(
                      liveRegion: true,
                      child: Text(_error!,
                          textAlign: TextAlign.center,
                          style: TextStyle(color: theme.colorScheme.error)),
                    ),
                  ],
                  const SizedBox(height: 32),
                  if (moved != null)
                    FilledButton(
                        onPressed: widget.onDone, child: Text(l.continueButton))
                  else ...[
                    FilledButton(
                        onPressed: _busy ? null : _move,
                        child: Text(l.moveItNow)),
                    const SizedBox(height: 8),
                    TextButton(
                        onPressed: _busy ? null : widget.onDone,
                        child: Text(l.notNow)),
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
