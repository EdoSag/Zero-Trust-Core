import 'package:flutter/material.dart';

import 'sharing_strings.dart';

/// Asks for a name: a shared list's, album's, address book's or team's
/// (or, through `ztAskSharingName`, the one the others see). Pre-filled
/// with [initial]. Null when cancelled; never empty, and trimmed.
///
/// The app passes its own words: [title], the field's [label], [hint] and
/// [helper], an [explain] line above the field, and the [action] button
/// (default "Continue"). [maxLength] limits the name, as albums do.
/// [fieldKey] and [actionKey] keep the keys the app's tests use.
Future<String?> ztAskName(
  BuildContext context, {
  required String title,
  String? label,
  String? hint,
  String? helper,
  String? explain,
  String initial = '',
  String? action,
  int? maxLength,
  TextCapitalization capitalization = TextCapitalization.sentences,
  Key fieldKey = const Key('zt-name'),
  Key actionKey = const Key('zt-name-ok'),
}) async {
  final name = await showDialog<String>(
    context: context,
    builder: (_) => ZtNameDialog(
      title: title,
      label: label,
      hint: hint,
      helper: helper,
      explain: explain,
      initial: initial,
      action: action,
      maxLength: maxLength,
      capitalization: capitalization,
      fieldKey: fieldKey,
      actionKey: actionKey,
    ),
  );
  final trimmed = name?.trim();
  return trimmed == null || trimmed.isEmpty ? null : trimmed;
}

/// The dialog behind [ztAskName]. Pops the trimmed name, or nothing when
/// cancelled; an empty name can't be sent.
class ZtNameDialog extends StatefulWidget {
  const ZtNameDialog({
    super.key,
    required this.title,
    this.label,
    this.hint,
    this.helper,
    this.explain,
    this.initial = '',
    this.action,
    this.maxLength,
    this.capitalization = TextCapitalization.sentences,
    this.fieldKey = const Key('zt-name'),
    this.actionKey = const Key('zt-name-ok'),
  });

  final String title;
  final String? label;
  final String? hint;
  final String? helper;
  final String? explain;
  final String initial;
  final String? action;
  final int? maxLength;
  final TextCapitalization capitalization;
  final Key fieldKey;
  final Key actionKey;

  @override
  State<ZtNameDialog> createState() => _ZtNameDialogState();
}

class _ZtNameDialogState extends State<ZtNameDialog> {
  late final _name = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _name.text.trim();
    if (name.isEmpty) return;
    Navigator.pop(context, name);
  }

  @override
  Widget build(BuildContext context) {
    final s = ZtSharingStrings.of(context);
    final field = TextField(
      key: widget.fieldKey,
      controller: _name,
      autofocus: true,
      maxLength: widget.maxLength,
      textCapitalization: widget.capitalization,
      decoration: InputDecoration(
        labelText: widget.label,
        hintText: widget.hint,
        helperText: widget.helper,
        helperMaxLines: 3,
      ),
      onSubmitted: (_) => _submit(),
    );
    final explain = widget.explain;
    return AlertDialog(
      title: Text(widget.title),
      content: explain == null
          ? field
          : Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(explain),
                const SizedBox(height: 16),
                field,
              ],
            ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context), child: Text(s.cancel)),
        TextButton(
            key: widget.actionKey,
            onPressed: _submit,
            child: Text(widget.action ?? s.continueLabel)),
      ],
    );
  }
}
