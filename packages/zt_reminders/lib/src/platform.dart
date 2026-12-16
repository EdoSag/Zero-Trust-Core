import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;

import 'reminder.dart';

/// One reminder as [ZtReminders] hands it to the phone: the time worked
/// out, the payload with the sync's mark.
@immutable
class ZtScheduledReminder {
  const ZtScheduledReminder({
    required this.id,
    required this.title,
    required this.channel,
    this.when,
    this.body,
    this.payload,
    this.actions = const [],
    this.silent = false,
    this.match,
    this.exact = false,
  });

  final int id;
  final String title;
  final String? body;

  /// As the phone keeps it.
  final String? payload;
  final ZtReminderChannel channel;
  final List<ZtReminderAction> actions;
  final bool silent;

  /// When it comes (the first time, for a repeating one). Null: show now.
  final tz.TZDateTime? when;

  /// What repeats: [DateTimeComponents.time] daily,
  /// [DateTimeComponents.dayOfWeekAndTime] weekly. Null: once.
  final DateTimeComponents? match;

  /// An exact alarm (Android). Only set when the phone allows them.
  final bool exact;

  @override
  String toString() =>
      'ZtScheduledReminder($id, $when${match == null ? '' : ' $match'}, '
      '$title)';
}

/// The notifications plugin, kept small so the sync can be tested without
/// a phone. [ZtLocalNotifications] is the real one;
/// [ZtMemoryNotifications] keeps everything in memory.
abstract interface class ZtNotificationsPlatform {
  /// Starts the plugin. [onTap] gets taps while the app runs. Returns the
  /// tap that launched the app, if one did.
  Future<ZtReminderTap?> initialize(void Function(ZtReminderTap tap) onTap);

  /// Creates [channel], or renames it if it exists (Android 8 and later).
  Future<void> createChannel(ZtReminderChannel channel);

  /// Asks to show notifications. False when refused.
  Future<bool> requestPermission();

  /// Whether exact alarms are allowed ("Alarms & reminders"). True where
  /// the platform has no such setting.
  Future<bool> canScheduleExact();

  /// Opens the setting that allows exact alarms.
  Future<void> requestExactAlarms();

  /// The reminders the phone holds, payloads as stored.
  Future<List<ZtPendingReminder>> pending();

  /// Sets [reminder], replacing one with the same id.
  Future<void> schedule(ZtScheduledReminder reminder);

  Future<void> cancel(int id);

  /// Every pending and shown notification of the app.
  Future<void> cancelAll();
}

/// Notifications kept in memory: for tests, and for platforms that have
/// none (web, desktop), where nothing is shown.
class ZtMemoryNotifications implements ZtNotificationsPlatform {
  ZtMemoryNotifications({
    this.granted = true,
    this.exactAllowed = true,
    this.launchTap,
  });

  /// What [requestPermission] answers.
  bool granted;

  /// What [canScheduleExact] answers.
  bool exactAllowed;

  /// The tap that "launched the app", handed over by [initialize].
  ZtReminderTap? launchTap;

  /// What the phone would hold, by id.
  final scheduled = <int, ZtScheduledReminder>{};

  /// Notifications shown at once (`when` null), in order.
  final shown = <ZtScheduledReminder>[];

  /// Channels by id, as last created.
  final channels = <String, ZtReminderChannel>{};

  int initializeCalls = 0;
  int permissionAsks = 0;
  int exactAlarmAsks = 0;

  /// Every schedule and cancel, in order: `schedule 7`, `cancel 7`,
  /// `cancelAll`.
  final log = <String>[];

  /// Called inside [pending] and [schedule] before they finish, so a test
  /// can hold the plugin in the middle of a sync.
  Future<void> Function()? onCall;

  void Function(ZtReminderTap tap)? _onTap;

  /// A tap on a shown reminder while the app runs.
  void tap(ZtReminderTap tap) => _onTap?.call(tap);

  @override
  Future<ZtReminderTap?> initialize(
    void Function(ZtReminderTap tap) onTap,
  ) async {
    initializeCalls++;
    _onTap = onTap;
    final launched = launchTap;
    launchTap = null;
    return launched;
  }

  @override
  Future<void> createChannel(ZtReminderChannel channel) async =>
      channels[channel.id] = channel;

  @override
  Future<bool> requestPermission() async {
    permissionAsks++;
    return granted;
  }

  @override
  Future<bool> canScheduleExact() async => exactAllowed;

  @override
  Future<void> requestExactAlarms() async => exactAlarmAsks++;

  @override
  Future<List<ZtPendingReminder>> pending() async {
    await onCall?.call();
    return [
      for (final r in scheduled.values)
        if (r.when != null)
          ZtPendingReminder(
            id: r.id,
            title: r.title,
            body: r.body,
            payload: r.payload,
          ),
    ];
  }

  @override
  Future<void> schedule(ZtScheduledReminder reminder) async {
    await onCall?.call();
    log.add('schedule ${reminder.id}');
    if (reminder.when == null) {
      shown.add(reminder);
    } else {
      scheduled[reminder.id] = reminder;
    }
  }

  @override
  Future<void> cancel(int id) async {
    log.add('cancel $id');
    scheduled.remove(id);
  }

  @override
  Future<void> cancelAll() async {
    log.add('cancelAll');
    scheduled.clear();
  }
}
