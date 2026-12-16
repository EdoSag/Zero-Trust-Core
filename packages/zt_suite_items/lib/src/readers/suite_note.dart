import 'package:flutter/foundation.dart';

import 'json_fields.dart';

/// A ZT Notes note, read from its JSON (ZT Notes' `Note.toItemJson`).
/// Notes have no `kind`; notebooks and tags do.
@immutable
class SuiteNote {
  const SuiteNote({
    required this.id,
    required this.title,
    required this.body,
    required this.updatedAt,
    this.notebookId,
    this.tagIds = const [],
    this.checklist = const [],
    this.pinned = false,
    this.archived = false,
    this.locked = false,
    this.trashed = false,
  });

  final String id;
  final String title;
  final String body;

  /// When the item last changed (the item's own time, not a JSON field).
  final DateTime updatedAt;
  final String? notebookId;
  final List<String> tagIds;

  /// The text of each checklist line.
  final List<String> checklist;
  final bool pinned;
  final bool archived;

  /// Locked notes are kept out of sight on purpose: readers don't show or
  /// search their text.
  final bool locked;
  final bool trashed;

  /// Not archived, locked or in the trash.
  bool get isLive => !archived && !locked && !trashed;

  /// The body and checklist lines, as one text.
  String get text => [body, ...checklist].where((s) => s.isNotEmpty).join('\n');

  /// [title], else the first line of [text], else [untitled] in the reader's
  /// language (ZT Calendar used to show English "Untitled note" in every
  /// language).
  String displayTitle(String untitled) {
    if (title.isNotEmpty) return title;
    final first = text.split('\n').first.trim();
    return first.isEmpty ? untitled : first;
  }

  static SuiteNote? fromItem(
    String id,
    Map<String, Object?>? json,
    DateTime updatedAt,
  ) {
    if (json == null || json['kind'] != null) return null;
    final notebook = str(json['notebookId']);
    return SuiteNote(
      id: id,
      title: str(json['title']),
      body: json['body'] is String ? (json['body'] as String).trim() : '',
      updatedAt: updatedAt,
      notebookId: notebook.isEmpty ? null : notebook,
      tagIds: strs(json['tagIds']),
      checklist: [
        if (json['checklist'] case final List lines)
          for (final l in lines)
            if (l is Map && str(l['text']).isNotEmpty) str(l['text']),
      ],
      pinned: json['pinned'] == true,
      archived: json['archived'] == true,
      locked: json['locked'] == true,
      trashed: json['trashedAt'] != null,
    );
  }

  /// JSON for a new note another app creates in ZT Notes, the same shape as
  /// a plain note made in ZT Notes. ZT Notes writes no format version, so
  /// neither does this.
  static Map<String, Object?> newJson({
    required String title,
    required String body,
    required DateTime now,
  }) =>
      {
        'title': title,
        'body': body,
        'notebookId': null,
        'tagIds': <String>[],
        'createdAt': now.toUtc().toIso8601String(),
      };
}
