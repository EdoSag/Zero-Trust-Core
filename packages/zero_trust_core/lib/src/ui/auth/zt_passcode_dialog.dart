import 'package:flutter/material.dart';

import '../../account/local_vault.dart';
import '../../l10n/zt_l10n.dart';

/// Asks for a new app passcode, twice. Returns it, or null when cancelled.
/// [message] says why it is needed; the warning that a forgotten passcode
/// can't be reset is always shown.
Future<String?> ztChoosePasscode(BuildContext context, {String? message}) =>
    showDialog<String>(
      context: context,
      builder: (_) => _ChoosePasscodeDialog(message: message),
    );

class _ChoosePasscodeDialog extends StatefulWidget {
  const _ChoosePasscodeDialog({this.message});

  final String? message;

  @override
  State<_ChoosePasscodeDialog> createState() => _ChoosePasscodeDialogState();
}

class _ChoosePasscodeDialogState extends State<_ChoosePasscodeDialog> {
  final _form = GlobalKey<FormState>();
  final _passcode = TextEditingController();
  final _confirm = TextEditingController();

  @override
  void dispose() {
    _passcode.dispose();
    _confirm.dispose();
    super.dispose();
  }

  void _submit() {
    if (_form.currentState!.validate()) Navigator.pop(context, _passcode.text);
  }

  @override
  Widget build(BuildContext context) {
    final l = ZtL10n.of(context);
    final theme = Theme.of(context);
    return AlertDialog(
      title: Text(l.choosePasscodeTitle),
      content: SingleChildScrollView(
        child: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (widget.message != null) ...[
                Text(widget.message!),
                const SizedBox(height: 12),
              ],
              Text(l.passcodeForgetWarning,
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: theme.colorScheme.error)),
              const SizedBox(height: 16),
              TextFormField(
                controller: _passcode,
                autofocus: true,
                obscureText: true,
                decoration: InputDecoration(labelText: l.newPasscode),
                textInputAction: TextInputAction.next,
                validator: (v) =>
                    (v ?? '').length < LocalVault.minPasscodeLength
                        ? l.passcodeTooShort(LocalVault.minPasscodeLength)
                        : null,
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _confirm,
                obscureText: true,
                decoration: InputDecoration(labelText: l.confirmPasscode),
                validator: (v) =>
                    v == _passcode.text ? null : l.passcodesDontMatch,
                onFieldSubmitted: (_) => _submit(),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context), child: Text(l.cancel)),
        FilledButton(onPressed: _submit, child: Text(l.setPasscode)),
      ],
    );
  }
}
