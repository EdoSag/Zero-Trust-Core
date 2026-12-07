import 'package:flutter/material.dart';

/// One setting on a group's page: the widget that shows it, and the words
/// that find it from the search box on the settings home.
class ZtSettingsRow {
  /// A setting. [title] is what the search result shows and matches; it is
  /// usually the same text as the row's own title. [keywords] are extra
  /// words people may type for it ("dark" for Theme, "PIN" for Auto-lock),
  /// in the app's current language.
  const ZtSettingsRow({
    required String this.title,
    required this.child,
    this.subtitle,
    this.keywords = const [],
  })  : searchable = true,
        onOpen = null;

  /// Something that lives outside settings (a list the person manages,
  /// such as blocked numbers, in the app's own menu) but that people look
  /// for here. It shows on no page; the search box lists it and [onOpen]
  /// takes the person there.
  const ZtSettingsRow.elsewhere({
    required String this.title,
    required VoidCallback this.onOpen,
    this.subtitle,
    this.keywords = const [],
  })  : child = null,
        searchable = true;

  /// A setting shown as a [ListTile], [SwitchListTile] or
  /// [CheckboxListTile] whose title is a plain [Text]: the search title
  /// and subtitle are read from the tile, so they are written once.
  factory ZtSettingsRow.tile(Widget tile, {List<String> keywords = const []}) {
    final (title, subtitle) = switch (tile) {
      ListTile t => (t.title, t.subtitle),
      SwitchListTile t => (t.title, t.subtitle),
      CheckboxListTile t => (t.title, t.subtitle),
      _ => (null, null),
    };
    final name = title is Text ? title.data : null;
    if (name == null) {
      throw ArgumentError.value(tile, 'tile',
          'ZtSettingsRow.tile needs a list tile whose title is a Text');
    }
    return ZtSettingsRow(
      title: name,
      subtitle: subtitle is Text ? subtitle.data : null,
      keywords: keywords,
      child: tile,
    );
  }

  /// A header that splits a long page ("Advanced"). Not found by search.
  const ZtSettingsRow.header(String this.title)
      : child = null,
        subtitle = null,
        keywords = const [],
        searchable = false,
        onOpen = null;

  /// A widget shown on the page that search should not list: an
  /// explanation, a status line, or a row that hides itself.
  const ZtSettingsRow.plain(Widget this.child)
      : title = null,
        subtitle = null,
        keywords = const [],
        searchable = false,
        onOpen = null;

  final String? title;
  final String? subtitle;
  final List<String> keywords;
  final Widget? child;
  final bool searchable;

  /// Set only by [ZtSettingsRow.elsewhere].
  final VoidCallback? onOpen;

  bool get isHeader => child == null && onOpen == null;

  /// Found by search only; not drawn on the group's page.
  bool get isElsewhere => onOpen != null;
}

/// A named group of settings. On the settings home it is one row (icon,
/// name, a line with its current state) that opens a page with [rows].
///
/// An app passes its groups to `ZtSettingsPage(groups: ...)`, built in its
/// own `build` so the rows follow the app's state: the open page is redrawn
/// whenever the settings page is.
class ZtSettingsGroup {
  const ZtSettingsGroup({
    required this.id,
    required this.icon,
    required this.title,
    required this.rows,
    this.summary,
    this.inline = false,
  });

  /// Stable name, unique among the app's groups (not shown).
  final String id;
  final IconData icon;
  final String title;

  /// The line under the name on the settings home: the group's current
  /// state in a few words ("Ask first · Wi-Fi only").
  final String? summary;

  final List<ZtSettingsRow> rows;

  /// Shows [rows] directly on the settings home, under the app's name,
  /// with no page to open. For an app with only a handful of settings.
  final bool inline;
}
