import 'package:flutter/material.dart';

import '../../l10n/zt_l10n.dart';

/// Shows [text] in a snack bar for four seconds, replacing the one showing.
void ztShowSnack(BuildContext context, String text) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(content: Text(text), duration: const Duration(seconds: 4)),
    );
}

/// Asks before an action: [title], [body], Cancel and [action]. True only
/// when [action] was tapped; closing the dialog any other way is a no.
/// [destructive] colours [action] as an error (delete, remove).
Future<bool> ztConfirm(
  BuildContext context, {
  required String title,
  required String body,
  required String action,
  bool destructive = false,
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Text(body),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: Text(ZtL10n.of(ctx).cancel),
        ),
        TextButton(
          style: destructive
              ? TextButton.styleFrom(
                  foregroundColor: Theme.of(ctx).colorScheme.error)
              : null,
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(action),
        ),
      ],
    ),
  );
  return ok ?? false;
}
