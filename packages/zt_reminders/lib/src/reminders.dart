import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/timezone.dart' as tz;

import 'local_notifications.dart';
import 'platform.dart';
import 'reminder.dart';
import 'time_zone.dart';

/// An app's reminders: the phone's time zone, the app's channels,
/// permission, and a [sync] that makes the phone's pending reminders match
/// the app's list. Nothing leaves the phone: no push service is involved.
///
/// Syncs, cancels and [cancelAll] run one at a time, in the order they were
/// called. [cancelAll] (sign-out) also stops a sync already running before
/// it schedules anything more, so nothing planned before it can be set
/// after it.
class ZtReminders {
  ZtReminders({
    required ZtNotificationsPlatform platform,
    Future<String> Function()? deviceZone,
    bool Function(ZtReminderTap tap)? handleTap,
  })  : _platform = platform,
        _deviceZone = deviceZone,
        _handleTap = handleTap;

  /// The notifications plugin on Android and iOS; [ZtMemoryNotifications]
  /// elsewhere (web, desktop, widget tests), where nothing is shown.
  ///
  /// [handleTap] sees every tap first: true means the app dealt with it
  /// (a Snooze button, say) and it is not kept for [takeTaps].
  /// [onBackgroundResponse] must be a top-level function marked
  /// `@pragma('vm:entry-point')`; read the payload in it through
  /// [ztReminderPayload].
  factory ZtReminders.forThisPlatform({
    String androidIcon = '@mipmap/ic_launcher',
    DidReceiveBackgroundNotificationResponseCallback? onBackgroundResponse,
    bool Function(ZtReminderTap tap)? handleTap,
  }) {
    final phone = !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS);
    return ZtReminders(
      platform: phone
          ? ZtLocalNotifications(
              androidIcon: androidIcon,
              onBackgroundResponse: onBackgroundResponse,
            )
          : ZtMemoryNotifications(),
      handleTap: handleTap,
    );
  }

  final ZtNotificationsPlatform _platform;
  final Future<String> Function()? _deviceZone;
  final bool Function(ZtReminderTap tap)? _handleTap;

  final _tapped = StreamController<void>.broadcast();
  final _taps = <ZtReminderTap>[];
  Future<void>? _ready;
  tz.Location? _zone;

  /// Syncs and cancels run one at a time, in order.
  Future<void> _queue = Future.value();

  /// Bumped by [cancelAll]: a sync from before it stops scheduling.
  int _generation = 0;

  Future<void> _serial(Future<void> Function() job) {
    final next = _queue.then((_) => job());
    _queue = next.catchError((Object _) {});
    return next;
  }

  /// The phone's zone, once [initialize] has run (UTC when it can't be
  /// read). Repeating reminders keep their wall-clock time in it.
  tz.Location get zone => _zone ?? tz.UTC;

  /// Sets up the time zone, starts the plugin and keeps the tap that
  /// launched the app. Call once at launch, before the app is unlocked, so
  /// that tap is kept; every other method calls it too. A failed start is
  /// tried again on the next call.
  Future<void> initialize() => _ready ??= () async {
        try {
          _zone = await ztSetUpLocalTimeZone(deviceZone: _deviceZone);
          final launched = await _platform.initialize(_onTap);
          if (launched != null) _onTap(launched);
        } on Object {
          _ready = null;
          rethrow;
        }
      }();

  void _onTap(ZtReminderTap tap) {
    if (_handleTap?.call(tap) ?? false) return;
    _taps.add(tap);
    _tapped.add(null);
  }

  /// Taps and button presses (the one that launched the app first), kept
  /// until the unlocked app takes them.
  List<ZtReminderTap> takeTaps() {
    final out = [..._taps];
    _taps.clear();
    return out;
  }

  /// Puts taps taken with [takeTaps] back, first, to take again later.
  void putBack(List<ZtReminderTap> taps) => _taps.insertAll(0, taps);

  /// Fires when [takeTaps] has something new.
  Stream<void> get tapped => _tapped.stream;

  /// Every tap, the kept ones first, for an app that handles them as they
  /// come. One listener at a time: it takes them from [takeTaps].
  Stream<ZtReminderTap> get taps {
    late final StreamController<ZtReminderTap> out;
    StreamSubscription<void>? news;
    void drain() {
      for (final t in takeTaps()) {
        out.add(t);
      }
    }

    out = StreamController<ZtReminderTap>(
      onListen: () async {
        news = tapped.listen((_) => drain());
        try {
          await initialize();
        } on Object {
          // No notifications here: nothing will be tapped.
        }
        drain();
      },
      onCancel: () => news?.cancel(),
    );
    return out.stream;
  }

  /// Creates the app's channels, or renames them in the app's language
  /// (Android 8 and later). A channel's importance is fixed once it exists.
  Future<void> createChannels(Iterable<ZtReminderChannel> channels) async {
    await initialize();
    final byId = {for (final c in channels) c.id: c};
    for (final c in byId.values) {
      await _platform.createChannel(c);
    }
  }

  /// Asks to show notifications; false when refused. With [exactAlarms],
  /// and notifications allowed, also opens "Alarms & reminders" when exact
  /// alarms are off (Android 14 leaves them off).
  Future<bool> requestPermission({bool exactAlarms = false}) async {
    await initialize();
    final granted = await _platform.requestPermission();
    if (granted && exactAlarms && !await _platform.canScheduleExact()) {
      await _platform.requestExactAlarms();
    }
    return granted;
  }

  /// Makes the phone's pending reminders exactly [reminders]: cancels the
  /// ones no longer wanted, sets the new and changed ones, and leaves the
  /// rest alone. A reminder counts as changed when its title, body,
  /// payload, time, repeat, channel, buttons or silence differs, or when
  /// exact alarms were allowed or taken away since it was set. One-time reminders already past are
  /// not set.
  ///
  /// Pending reminders for which [keep] is true are left as they are, and
  /// not set again: ones the app sets itself (a snoozed reminder, an
  /// hourly one). Each id should appear once in [reminders]; the last one
  /// wins.
  Future<void> sync(
    List<ZtReminder> reminders, {
    bool Function(ZtPendingReminder pending)? keep,
  }) {
    final generation = _generation;
    return _serial(() => _sync(reminders, keep, generation));
  }

  Future<void> _sync(
    List<ZtReminder> reminders,
    bool Function(ZtPendingReminder pending)? keep,
    int generation,
  ) async {
    await initialize();
    // Signed out since this list was made: nothing of it may be set.
    if (generation != _generation) return;
    final now = clock.now();
    final live = <int, ZtReminder>{};
    for (final r in reminders) {
      final at = r.at;
      if (at != null && !at.isAfter(now)) {
        live.remove(r.id);
        continue;
      }
      live[r.id] = r;
    }
    final exactAllowed =
        live.values.any((r) => r.exact) && await _platform.canScheduleExact();
    final wanted = {
      for (final r in live.values)
        r.id: _resolve(r, now, exact: r.exact && exactAllowed),
    };
    for (final p in await _platform.pending()) {
      if (generation != _generation) return;
      if (keep != null &&
          keep(
            ZtPendingReminder(
              id: p.id,
              title: p.title,
              body: p.body,
              payload: ztReminderPayload(p.payload),
            ),
          )) {
        wanted.remove(p.id);
        continue;
      }
      final want = wanted[p.id];
      if (want == null) {
        await _platform.cancel(p.id);
      } else if (p.title == want.title &&
          (p.body ?? '') == (want.body ?? '') &&
          p.payload == want.payload) {
        wanted.remove(p.id); // Already set as it should be.
      }
    }
    for (final r in wanted.values) {
      if (generation != _generation) return;
      // Passed while this sync ran: the plugin refuses a past time.
      if (r.match == null && !r.when!.isAfter(clock.now())) continue;
      await _platform.schedule(r);
    }
  }

  /// Cancels the reminder [id], after any sync before it.
  Future<void> cancel(int id) => _serial(() async {
        await initialize();
        await _platform.cancel(id);
      });

  /// Drops every reminder and shown notification (sign-out, reminders
  /// off). A sync still running stops before scheduling anything more.
  Future<void> cancelAll() {
    _generation++;
    return _serial(() async {
      await initialize();
      await _platform.cancelAll();
    });
  }

  /// Shows a notification now (someone booked a slot, a task was assigned),
  /// on its own [channel]. A tap comes back like a reminder's.
  Future<void> show({
    required int id,
    required String title,
    required ZtReminderChannel channel,
    String? body,
    String? payload,
    List<ZtReminderAction> actions = const [],
  }) async {
    await initialize();
    await _platform.schedule(
      ZtScheduledReminder(
        id: id,
        title: title,
        body: body,
        payload: payload,
        channel: channel,
        actions: actions,
      ),
    );
  }

  ZtScheduledReminder _resolve(
    ZtReminder r,
    DateTime now, {
    required bool exact,
  }) {
    final at = r.at;
    final tz.TZDateTime when;
    final DateTimeComponents? match;
    final String mark;
    if (at != null) {
      // An absolute instant, so the phone's zone setting doesn't matter.
      when = tz.TZDateTime.from(at.toUtc(), tz.UTC);
      match = null;
      mark = 'at=${at.millisecondsSinceEpoch}';
    } else {
      final repeat = r.repeat!;
      when = nextOccurrence(repeat, tz.TZDateTime.from(now, zone));
      match = repeat.weekday == null
          ? DateTimeComponents.time
          : DateTimeComponents.dayOfWeekAndTime;
      mark = '$repeat@${zone.name}'.replaceAll(' ', '=');
    }
    final how = [
      'ch=${r.channel.id}',
      if (exact) 'x=1',
      if (r.silent) 'q=1',
      if (r.actions.isNotEmpty) 'a=${_actionsKey(r.actions)}',
    ];
    return ZtScheduledReminder(
      id: r.id,
      title: r.title,
      body: r.body,
      payload: ztMarkPayload(r.payload, [mark, ...how].join(';')),
      channel: r.channel,
      actions: r.actions,
      silent: r.silent,
      when: when,
      match: match,
      exact: exact,
    );
  }
}

/// The buttons, as one short number: a new label (another language) or
/// button sets the reminder again.
int _actionsKey(List<ZtReminderAction> actions) => ztReminderId([
      for (final a in actions)
        [a.id, a.label, a.opensApp, a.cancelsNotification].join('\u0000'),
    ].join('\u0001'));

/// The first time after [now] that [repeat] comes, in [now]'s zone.
@visibleForTesting
tz.TZDateTime nextOccurrence(ZtRepeat repeat, tz.TZDateTime now) {
  final zone = now.location;
  var at = tz.TZDateTime(
    zone,
    now.year,
    now.month,
    now.day,
    repeat.hour,
    repeat.minute,
  );
  // A day whose clocks skip the time (spring forward) is passed over: the
  // phone repeats the first occurrence's wall-clock time, so it must be
  // the time asked for. A year of days at most.
  for (var i = 0; i < 400; i++) {
    if (at.isAfter(now) &&
        (repeat.weekday == null || at.weekday == repeat.weekday) &&
        at.hour == repeat.hour &&
        at.minute == repeat.minute) {
      break;
    }
    at = tz.TZDateTime(
      zone,
      at.year,
      at.month,
      at.day + 1,
      repeat.hour,
      repeat.minute,
    );
  }
  return at;
}
