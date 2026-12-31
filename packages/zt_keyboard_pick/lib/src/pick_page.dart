import 'dart:async';

import 'package:flutter/material.dart';

import 'pick_request.dart';

/// One row of a [ZtPickPage]: a note, a contact, a task, an event, a
/// medicine, or one thing of it to type.
///
/// A tap answers with [text] at once, or opens a sheet of [choices] (read
/// fresh with [loadChoices] when set) to pick from, or runs [onPick] (a
/// date picker, a fingerprint prompt, a page of the app's own). With
/// [item], a request that wants the item ([ZtPickRequest.wantsItem]) is
/// answered at once with its title, and every answer that comes from this
/// row carries it.
@immutable
class ZtPickEntry {
  const ZtPickEntry({
    required this.title,
    this.subtitle,
    this.leading,
    this.trailing,
    this.text,
    this.choices = const [],
    this.loadChoices,
    this.onPick,
    this.item,
    this.key,
  });

  /// A thing to type, as a sheet row: [text] as the title and what it is
  /// ([label]) under it.
  ZtPickEntry.value(
    String this.text, {
    String? label,
    IconData? icon,
    this.item,
    this.key,
  })  : title = text,
        subtitle = label,
        leading = icon == null ? null : Icon(icon),
        trailing = null,
        choices = const [],
        loadChoices = null,
        onPick = null;

  final String title;
  final String? subtitle;
  final Widget? leading;
  final Widget? trailing;

  /// Typed as is when tapped.
  final String? text;

  /// Offered in a sheet when tapped. Also what is offered when
  /// [loadChoices] fails.
  final List<ZtPickEntry> choices;

  /// Reads the choices when tapped (from the phone, say), instead of
  /// [choices].
  final Future<List<ZtPickEntry>> Function()? loadChoices;

  /// Works out the answer itself when tapped: null answers nothing yet and
  /// leaves the page open.
  final Future<ZtPickAnswer?> Function(BuildContext context)? onPick;

  final ZtPickItem? item;
  final Key? key;
}

/// A group of rows under an optional [title] (a person's medicines, say).
@immutable
class ZtPickSection {
  const ZtPickSection({this.title, required this.entries, this.emptyText});

  final String? title;
  final List<ZtPickEntry> entries;

  /// Shown in place of the rows when there are none; with no text the
  /// section is left out.
  final String? emptyText;
}

/// The page another Zero-Trust app's pick opens, once the vault is
/// unlocked: the app's own items, a search when it has one, and a sheet of
/// what to type of an item. Pops with the [ZtPickAnswer] the user tapped,
/// or with nothing when they go back. Only the tapped text leaves the app.
///
/// The app gives what to list ([sections], for what was typed in the
/// search) and the words; the page is the same in every app.
class ZtPickPage extends StatefulWidget {
  const ZtPickPage({
    super.key,
    required this.title,
    required this.sections,
    this.hint,
    this.searchHint,
    this.emptyText,
    this.wantsItem = false,
    this.loading = false,
    this.oneChoiceAtOnce = true,
  });

  /// The app bar's title ("Insert into ZT Keyboard").
  final String title;

  /// What to list for the text in the search field ('' with no search).
  final List<ZtPickSection> Function(String query) sections;

  /// What to do, under the search field, or at the top with no search.
  final String? hint;

  /// The search field's hint; no search field when null.
  final String? searchHint;

  /// Shown when there is nothing to list (no section has a row or its own
  /// [ZtPickSection.emptyText]), for the text in the search field.
  final String Function(String query)? emptyText;

  /// The request wants the item ([ZtPickRequest.wantsItem]).
  final bool wantsItem;

  /// The app's items are still being read: a spinner instead of the rows.
  final bool loading;

  /// An item with a single choice answers it at once, without a sheet.
  final bool oneChoiceAtOnce;

  @override
  State<ZtPickPage> createState() => _ZtPickPageState();
}

class _ZtPickPageState extends State<ZtPickPage> {
  String _query = '';

  /// A tap is being worked out (a sheet, a prompt): others wait.
  bool _busy = false;

  /// Still the page on top: not gone back from while a choice was being
  /// read or a prompt was open (the page stays mounted while it slides
  /// away), so a late answer never closes the screen under it.
  bool get _onTop => ModalRoute.isCurrentOf(context) != false;

  Future<void> _tap(ZtPickEntry entry) async {
    if (_busy) return;
    _busy = true;
    try {
      final answer = await _resolve(entry);
      if (answer != null && mounted && _onTop) {
        Navigator.of(context).pop(answer);
      }
    } finally {
      _busy = false;
    }
  }

  /// What a tap on [entry] answers, or null for nothing (yet).
  Future<ZtPickAnswer?> _resolve(ZtPickEntry entry) async {
    final item = entry.item;
    final itemTitle = item?.title?.trim() ?? '';
    if (widget.wantsItem && item != null && itemTitle.isNotEmpty) {
      return ZtPickAnswer(itemTitle, item: item);
    }
    final onPick = entry.onPick;
    if (onPick != null) {
      return (await onPick(context))?.withItem(item);
    }
    final text = entry.text;
    if (text != null) {
      return text.isEmpty ? null : ZtPickAnswer(text, item: item);
    }
    var choices = entry.choices;
    final load = entry.loadChoices;
    if (load != null) {
      try {
        choices = await load();
      } on Object {
        // Not readable now: offer what the row has.
      }
      if (!mounted || !_onTop) return null;
    }
    if (choices.isEmpty) return null;
    final ZtPickEntry? picked;
    if (choices.length == 1 && widget.oneChoiceAtOnce) {
      picked = choices.single;
    } else {
      picked = await _sheet(choices);
    }
    if (picked == null || !mounted || !_onTop) return null;
    return (await _resolve(picked))?.withItem(item);
  }

  Future<ZtPickEntry?> _sheet(List<ZtPickEntry> choices) =>
      showModalBottomSheet<ZtPickEntry>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        builder: (sheet) => SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(sheet).size.height * 0.7,
            ),
            child: ListView(
              shrinkWrap: true,
              children: [
                for (final choice in choices)
                  ListTile(
                    key: choice.key,
                    leading: choice.leading,
                    title: Text(
                      choice.title,
                      maxLines: 4,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle:
                        choice.subtitle == null ? null : Text(choice.subtitle!),
                    trailing: choice.trailing,
                    onTap: () => Navigator.of(sheet).pop(choice),
                  ),
              ],
            ),
          ),
        ),
      );

  Widget _row(ZtPickEntry entry) => ListTile(
        key: entry.key,
        leading: entry.leading,
        title: Text(entry.title, maxLines: 1, overflow: TextOverflow.ellipsis),
        subtitle: entry.subtitle == null || entry.subtitle!.isEmpty
            ? null
            : Text(
                entry.subtitle!,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
        trailing: entry.trailing,
        onTap: () => unawaited(_tap(entry)),
      );

  Widget _note(String text) => Padding(
        padding: const EdgeInsets.all(24),
        child: Center(child: Text(text, textAlign: TextAlign.center)),
      );

  @override
  Widget build(BuildContext context) {
    final hint = widget.hint;
    final searchHint = widget.searchHint;
    final sections = widget.loading
        ? const <ZtPickSection>[]
        : [
            for (final s in widget.sections(_query))
              if (s.entries.isNotEmpty || s.emptyText != null) s,
          ];
    final empty = widget.emptyText;
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          if (searchHint != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              child: TextField(
                decoration: InputDecoration(
                  prefixIcon: const Icon(Icons.search),
                  hintText: searchHint,
                  helperText: hint,
                ),
                onChanged: (value) => setState(() => _query = value),
              ),
            )
          else if (hint != null)
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 16, 4),
              child: Text(hint),
            ),
          if (widget.loading)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (sections.isEmpty && empty != null)
            _note(empty(_query))
          else
            for (final (index, section) in sections.indexed) ...[
              if (index > 0) const Divider(),
              if (section.title case final title?)
                ListTile(
                    title: Text(title, style: theme.textTheme.titleMedium)),
              if (section.entries.isEmpty)
                _note(section.emptyText!)
              else
                for (final entry in section.entries) _row(entry),
            ],
        ],
      ),
    );
  }
}
