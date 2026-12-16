import 'package:flutter/foundation.dart';

import 'json_fields.dart';

/// A ZT Tasks task, read from its JSON (ZT Tasks' `Task.toJson`). Tasks are
/// ZT Tasks' items without a `kind`; lists, templates and comments have one.
@immutable
class SuiteTask {
  const SuiteTask({
    required this.id,
    required this.title,
    this.description = '',
    this.notes = '',
    this.listId = SuiteTaskList.defaultId,
    this.priority = 'medium',
    this.due,
    this.completed = false,
    this.completedAt,
    this.repeats = false,
    this.archived = false,
    this.deleted = false,
    this.tags = const [],
    this.subTasks = const [],
    this.noteIds = const [],
    this.contactIds = const [],
  });

  final String id;

  /// As written; may be empty. See [displayTitle].
  final String title;
  final String description;
  final String notes;
  final String listId;

  /// `critical`, `high`, `medium` or `low`.
  final String priority;

  /// Local time. A due day without a time is stored at midnight (or 23:59
  /// by older versions); [hasTime] tells them apart.
  final DateTime? due;
  final bool completed;
  final DateTime? completedAt;

  /// ZT Tasks rolls a repeating task on to its next due date when it is
  /// ticked off, so readers leave that to ZT Tasks.
  final bool repeats;
  final bool archived;

  /// In ZT Tasks' trash.
  final bool deleted;
  final List<String> tags;

  /// Titles of the task's steps.
  final List<String> subTasks;
  final List<String> noteIds;
  final List<String> contactIds;

  /// Shown in lists: not archived and not in the trash. Every reader should
  /// keep to these (ZT Quests used to count archived tasks too).
  bool get isLive => !archived && !deleted;

  /// Whether [due] has a time of day, not just a day.
  bool get hasTime {
    final d = due;
    if (d == null) return false;
    return !(d.hour == 0 && d.minute == 0) && !(d.hour == 23 && d.minute == 59);
  }

  /// The due day (`yyyy-MM-dd`), or null.
  String? get dueDay => due == null ? null : dayKey(due!);

  /// [title], or [untitled] (in the reader's language) when it's empty.
  String displayTitle(String untitled) => title.isEmpty ? untitled : title;

  static SuiteTask? fromItem(String id, Map<String, Object?>? json) {
    if (json == null || json['kind'] != null) return null;
    final list = str(json['listId']);
    return SuiteTask(
      id: id,
      title: str(json['title']),
      description: str(json['description']),
      notes: str(json['notes']),
      listId: list.isEmpty ? SuiteTaskList.defaultId : list,
      priority:
          str(json['priority']).isEmpty ? 'medium' : str(json['priority']),
      due: localTime(json['dueDate']),
      completed: json['isCompleted'] == true,
      completedAt: localTime(json['completedAt']),
      repeats: json['recurrence'] is Map,
      archived: json['isArchived'] == true,
      deleted: json['deletedAt'] != null,
      tags: strs(json['tags']),
      subTasks: [
        if (json['subTasks'] case final List steps)
          for (final s in steps)
            if (s is Map && str(s['title']).isNotEmpty) str(s['title']),
      ],
      noteIds: strs(json['noteIds']),
      contactIds: strs(json['contactIds']),
    );
  }

  /// JSON for a new task another app creates in ZT Tasks, the same shape as
  /// one made in ZT Tasks (format version 1). [due] is kept as local time,
  /// as ZT Tasks writes it; without [hasTime] only its day counts.
  static Map<String, Object?> newJson({
    required String title,
    DateTime? due,
    bool hasTime = false,
    String? notes,
    required DateTime now,
  }) {
    final at = due == null
        ? null
        : hasTime
            ? due
            : DateTime(due.year, due.month, due.day);
    return {
      'title': title,
      'description': null,
      'category': null,
      'priority': 'medium',
      'startDate': null,
      'dueDate': at?.toIso8601String(),
      'reminderAt': null,
      'recurrence': null,
      'tags': <String>[],
      'notes': notes,
      'links': <String>[],
      'isCompleted': false,
      'isArchived': false,
      'deletedAt': null,
      'completedAt': null,
      'subTasks': <Object?>[],
      'createdAt': now.toIso8601String(),
      'updatedAt': now.toIso8601String(),
      '_v': 1,
    };
  }

  /// A stored task's [json] ticked off or back on; every other field kept.
  static Map<String, Object?> completedJson(
    Map<String, Object?> json,
    bool completed,
    DateTime now,
  ) =>
      {
        ...json,
        'isCompleted': completed,
        'completedAt': completed ? now.toIso8601String() : null,
        'updatedAt': now.toIso8601String(),
      };
}

/// A ZT Tasks list ("Work"). Tasks without a list are in the default one,
/// which exists before it is renamed and stored.
@immutable
class SuiteTaskList {
  const SuiteTaskList({required this.id, required this.name});

  static const defaultId = 'default';

  final String id;

  /// Empty for the default list never renamed (shown as "My Tasks" in the
  /// reader's language).
  final String name;

  static SuiteTaskList? fromItem(String id, Map<String, Object?>? json) {
    if (json == null || json['kind'] != 'task_list') return null;
    return SuiteTaskList(id: id, name: str(json['name']));
  }
}
