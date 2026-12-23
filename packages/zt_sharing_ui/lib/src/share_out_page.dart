import 'package:flutter/material.dart';
import 'package:zero_trust_core/zero_trust_core.dart';

import 'sharing_strings.dart';

/// A page for handing something out of the app, once, to a person or
/// another app: ZT Meds' Medical ID for ZT Phone's lock screen, ZT
/// Fitness' report. The person picks what goes ([children]: a person, the
/// metrics, a date range), reads what leaves and how ([notice]), and only
/// then presses the button. Nothing leaves before that press, and going
/// back shares nothing.
///
/// [onShare] does the sharing (pops with the card, writes the file); null
/// turns the button off, while nothing is picked. It runs one press at a
/// time. [check] can refuse a press with a message ("Select at least one
/// metric"). A failure shows [errorText] (default "Couldn't share").
/// [empty] replaces the choices and the button when there is nothing to
/// share; [loading] shows a spinner until there is.
class ZtShareOutPage extends StatefulWidget {
  const ZtShareOutPage({
    super.key,
    required this.title,
    this.intro,
    this.children = const [],
    this.notice,
    required this.actionLabel,
    this.busyLabel,
    this.actionIcon = Icons.share_outlined,
    this.actionKey = const Key('zt-share-out'),
    required this.onShare,
    this.check,
    this.errorText,
    this.loading = false,
    this.empty,
  });

  final String title;
  final String? intro;
  final List<Widget> children;
  final String? notice;
  final String actionLabel;
  final String? busyLabel;
  final IconData actionIcon;
  final Key actionKey;
  final Future<void> Function(BuildContext context)? onShare;
  final String? Function()? check;
  final String Function(Object error)? errorText;
  final bool loading;
  final String? empty;

  @override
  State<ZtShareOutPage> createState() => _ZtShareOutPageState();
}

class _ZtShareOutPageState extends State<ZtShareOutPage> {
  bool _busy = false;

  void _snack(String text) => ScaffoldMessenger.maybeOf(context)
    ?..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(text)));

  Future<void> _share(Future<void> Function(BuildContext) share) async {
    if (_busy) return;
    final refused = widget.check?.call();
    if (refused != null) {
      _snack(refused);
      return;
    }
    setState(() => _busy = true);
    try {
      await share(context);
    } on Object catch (e) {
      if (mounted) {
        _snack(widget.errorText?.call(e) ??
            ZtSharingStrings.of(context).shareFailed);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final share = widget.onShare;
    final notice = widget.notice;
    final empty = widget.empty;
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: widget.loading
          ? const Center(child: CircularProgressIndicator())
          : ZtReadableListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
              children: [
                if (widget.intro case final intro?) ...[
                  Text(intro),
                  const SizedBox(height: 8),
                ],
                if (empty != null)
                  Padding(
                    padding: const EdgeInsets.all(24),
                    child:
                        Center(child: Text(empty, textAlign: TextAlign.center)),
                  )
                else ...[
                  ...widget.children,
                  if (notice != null) ...[
                    const SizedBox(height: 16),
                    Container(
                      key: const Key('zt-share-out-notice'),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.surfaceContainerHighest
                            .withValues(alpha: 0.4),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(Icons.info_outline,
                              size: 18, color: theme.hintColor),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(notice,
                                style: theme.textTheme.bodySmall
                                    ?.copyWith(color: theme.hintColor)),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    key: widget.actionKey,
                    style:
                        FilledButton.styleFrom(minimumSize: const Size(0, 48)),
                    onPressed:
                        share == null || _busy ? null : () => _share(share),
                    icon: _busy
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2))
                        : Icon(widget.actionIcon),
                    label: Text(_busy
                        ? widget.busyLabel ?? widget.actionLabel
                        : widget.actionLabel),
                  ),
                ],
              ],
            ),
    );
  }
}

/// One choice out of a few, as a list of radio rows (whose Medical ID to
/// share). [value] null picks nothing.
class ZtPickOne<T> extends StatelessWidget {
  const ZtPickOne({
    super.key,
    required this.options,
    required this.value,
    required this.onChanged,
    this.heading,
  });

  final List<ZtPickOption<T>> options;
  final T? value;
  final ValueChanged<T?> onChanged;

  /// Shown above the rows, only when there is more than one to pick from.
  final String? heading;

  @override
  Widget build(BuildContext context) {
    final heading = this.heading;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (heading != null && options.length > 1)
          Padding(
            padding: const EdgeInsetsDirectional.only(top: 8),
            child: Text(heading, style: Theme.of(context).textTheme.titleSmall),
          ),
        RadioGroup<T>(
          groupValue: value,
          onChanged: onChanged,
          child: Column(
            children: [
              for (final o in options)
                RadioListTile<T>(
                  key: o.key,
                  value: o.value,
                  contentPadding: EdgeInsets.zero,
                  secondary: o.leading,
                  title: Text(o.title),
                  subtitle: o.subtitle == null
                      ? null
                      : Text(o.subtitle!,
                          maxLines: 2, overflow: TextOverflow.ellipsis),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// Several choices, as chips (which metrics go in a report).
class ZtPickMany<T> extends StatelessWidget {
  const ZtPickMany({
    super.key,
    required this.options,
    required this.selected,
    required this.onChanged,
    this.heading,
  });

  final List<ZtPickOption<T>> options;
  final Set<T> selected;

  /// The whole new selection.
  final ValueChanged<Set<T>> onChanged;
  final String? heading;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final heading = this.heading;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (heading != null) ...[
          Text(heading,
              style:
                  theme.textTheme.titleSmall?.copyWith(color: theme.hintColor)),
          const SizedBox(height: 8),
        ],
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final o in options)
              FilterChip(
                key: o.key,
                label: Text(o.title),
                selected: selected.contains(o.value),
                onSelected: (on) => onChanged({
                  for (final v in selected)
                    if (v != o.value) v,
                  if (on) o.value,
                }),
              ),
          ],
        ),
      ],
    );
  }
}

/// One option of [ZtPickOne] or [ZtPickMany].
class ZtPickOption<T> {
  const ZtPickOption({
    required this.value,
    required this.title,
    this.subtitle,
    this.leading,
    this.key,
  });

  final T value;
  final String title;
  final String? subtitle;
  final Widget? leading;
  final Key? key;
}
