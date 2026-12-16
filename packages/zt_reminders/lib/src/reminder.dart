import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

/// A stable notification id for [key]: FNV-1a over its UTF-16 code units,
/// kept to 31 bits.
///
/// The same function ZT Meds, Calendar, Notes and Contacts use for their
/// ids (`String.hashCode` is not promised to be the same on every run). An
/// app that moves keeps building its keys exactly as before, so every id on
/// the phone stays the same.
int ztReminderId(String key) {
  var hash = 0x811c9dc5;
  for (final unit in key.codeUnits) {
    hash ^= unit;
    hash = (hash * 0x01000193) & 0xffffffff;
  }
  return hash & 0x7fffffff;
}

/// A notification channel (Android). Its [id] is the app's own and must
/// never change: a new id is a new channel, and the person's settings for
/// the old one (sound, importance, off) are lost.
@immutable
class ZtReminderChannel {
  const ZtReminderChannel({
    required this.id,
    required this.name,
    this.description,
    this.importance = Importance.defaultImportance,
    this.priority = Priority.defaultPriority,
    this.category,
    this.visibility,
  });

  /// The app's channel id, such as `dose_reminders`.
  final String id;

  /// What Android's notification settings call it, in the app's language.
  final String name;
  final String? description;

  /// Fixed by Android once the channel exists; the person may change it.
  final Importance importance;

  /// Before Android 8 (no channels), per notification.
  final Priority priority;
  final AndroidNotificationCategory? category;

  /// [NotificationVisibility.private] keeps the text off the lock screen.
  final NotificationVisibility? visibility;

  @override
  bool operator ==(Object other) =>
      other is ZtReminderChannel &&
      other.id == id &&
      other.name == name &&
      other.description == description &&
      other.importance == importance &&
      other.priority == priority &&
      other.category == category &&
      other.visibility == visibility;

  @override
  int get hashCode => Object.hash(
        id,
        name,
        description,
        importance,
        priority,
        category,
        visibility,
      );
}

/// A button on a reminder (Android).
@immutable
class ZtReminderAction {
  const ZtReminderAction(
    this.id,
    this.label, {
    this.opensApp = false,
    this.cancelsNotification = true,
  });

  /// Comes back as [ZtReminderTap.action].
  final String id;
  final String label;

  /// Opens the app (to unlock it) rather than running in the background.
  final bool opensApp;
  final bool cancelsNotification;
}

/// When a repeating reminder comes: every day, or one day of the week, at
/// a wall-clock time in the phone's own time zone (so it keeps its hour
/// across a daylight saving change).
@immutable
class ZtRepeat {
  /// Every day at [hour]:[minute].
  const ZtRepeat.daily(this.hour, this.minute)
      : weekday = null,
        assert(hour >= 0 && hour < 24),
        assert(minute >= 0 && minute < 60);

  /// Every [weekday] ([DateTime.monday] to [DateTime.sunday]) at
  /// [hour]:[minute].
  const ZtRepeat.weekly(int this.weekday, this.hour, this.minute)
      : assert(weekday >= DateTime.monday && weekday <= DateTime.sunday),
        assert(hour >= 0 && hour < 24),
        assert(minute >= 0 && minute < 60);

  /// Null for every day.
  final int? weekday;
  final int hour;
  final int minute;

  @override
  bool operator ==(Object other) =>
      other is ZtRepeat &&
      other.weekday == weekday &&
      other.hour == hour &&
      other.minute == minute;

  @override
  int get hashCode => Object.hash(weekday, hour, minute);

  @override
  String toString() {
    final hm = '${hour.toString().padLeft(2, '0')}'
        '${minute.toString().padLeft(2, '0')}';
    return weekday == null ? 'daily $hm' : 'weekly $weekday $hm';
  }
}

/// One reminder the app wants on the phone: once at [at], or repeating.
///
/// [id] is the app's own notification id. Keep building it as the app did
/// before moving (see [ztReminderId]); a changed id leaves the old reminder
/// set and shows both.
@immutable
class ZtReminder {
  /// Once, at the instant [at] (any zone; it is handed over as UTC, so the
  /// phone's zone setting can't move it).
  const ZtReminder.at({
    required this.id,
    required DateTime this.at,
    required this.title,
    required this.channel,
    this.body,
    this.payload,
    this.actions = const [],
    this.silent = false,
    this.exact = false,
  }) : repeat = null;

  /// Every day, or every week, at a wall-clock time in the phone's zone.
  const ZtReminder.repeating({
    required this.id,
    required ZtRepeat this.repeat,
    required this.title,
    required this.channel,
    this.body,
    this.payload,
    this.actions = const [],
    this.silent = false,
    this.exact = false,
  }) : at = null;

  final int id;

  /// Set for a one-time reminder.
  final DateTime? at;

  /// Set for a repeating one.
  final ZtRepeat? repeat;

  /// The only text the phone holds while the app is locked.
  final String title;
  final String? body;

  /// Comes back with a tap ([ZtReminderTap.payload]). Keep secrets out: the
  /// phone keeps it in the clear. An empty payload comes back as null.
  final String? payload;
  final ZtReminderChannel channel;
  final List<ZtReminderAction> actions;

  /// Shown without sound or vibration (quiet hours).
  final bool silent;

  /// On time to the minute when Android allows exact alarms ("Alarms &
  /// reminders"); a few minutes late otherwise, rather than failing.
  final bool exact;

  @override
  String toString() =>
      'ZtReminder($id, ${at?.toUtc().toIso8601String() ?? repeat}, $title)';
}

/// A tap on a reminder, or on one of its buttons.
@immutable
class ZtReminderTap {
  const ZtReminderTap({
    this.id,
    this.payload,
    this.action,
    this.input,
    this.type = NotificationResponseType.selectedNotification,
  });

  /// From the plugin's response, with the payload as the app set it.
  factory ZtReminderTap.fromResponse(NotificationResponse response) {
    final action = response.actionId;
    return ZtReminderTap(
      id: response.id,
      payload: ztReminderPayload(response.payload),
      action: action == null || action.isEmpty ? null : action,
      input: response.input,
      type: response.notificationResponseType,
    );
  }

  final int? id;

  /// [ZtReminder.payload].
  final String? payload;

  /// The button's [ZtReminderAction.id]; null for a tap on the reminder.
  final String? action;

  /// Text typed into a button that takes text.
  final String? input;
  final NotificationResponseType type;

  /// The plugin's own form, for handlers written for it.
  NotificationResponse get response => NotificationResponse(
        notificationResponseType: type,
        id: id,
        actionId: action,
        input: input,
        payload: payload,
      );

  @override
  bool operator ==(Object other) =>
      other is ZtReminderTap &&
      other.id == id &&
      other.payload == payload &&
      other.action == action &&
      other.input == input &&
      other.type == type;

  @override
  int get hashCode => Object.hash(id, payload, action, input, type);

  @override
  String toString() => 'ZtReminderTap($id, $payload, $action)';
}

/// A reminder the phone holds now, as the app set it.
@immutable
class ZtPendingReminder {
  const ZtPendingReminder({
    required this.id,
    this.title,
    this.body,
    this.payload,
  });

  final int id;
  final String? title;
  final String? body;

  /// From a [ZtNotificationsPlatform]: as the phone keeps it, with the
  /// sync's mark. Handed to `keep` in [ZtReminders.sync]: as the app set it
  /// (see [ztReminderPayload]).
  final String? payload;

  @override
  String toString() => 'ZtPendingReminder($id, $title)';
}

/// Between the app's payload and the sync's mark. A control character that
/// JSON and the apps' own payload formats never contain raw.
const _markStart = '\u001fzt:';

/// [payload] as the phone keeps it: with a mark that says when the
/// reminder comes and on which channel, so a sync sees a reminder whose
/// time moved even when its id, text and payload did not. Not exported.
String ztMarkPayload(String? payload, String mark) =>
    '${payload ?? ''}$_markStart$mark';

/// The payload as the app set it, from what the phone keeps. Payloads set
/// before the app moved to this package have no mark and come back as they
/// are. Read a tap's payload in a background handler through this:
///
/// ```dart
/// @pragma('vm:entry-point')
/// void onButtonInBackground(NotificationResponse r) {
///   final payload = ztReminderPayload(r.payload);
///   ...
/// }
/// ```
String? ztReminderPayload(String? stored) {
  if (stored == null) return null;
  final at = stored.lastIndexOf(_markStart);
  final payload = at < 0 ? stored : stored.substring(0, at);
  return payload.isEmpty ? null : payload;
}
