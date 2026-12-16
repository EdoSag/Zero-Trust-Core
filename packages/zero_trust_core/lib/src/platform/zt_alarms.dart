import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'zt_notification.dart';

/// How an alarm keeps its time.
enum ZtAlarmTiming {
  /// On the minute where the app may set exact alarms (Android 12+ asks the
  /// person: "Alarms & reminders"); otherwise allowed while the phone
  /// dozes, a few minutes late at most. ZT Phone's call back reminders, ZT
  /// Messages' scheduled texts.
  exact,

  /// Android's alarm clock: always on the minute, may start a service from
  /// the background, and shows as the next alarm in the status bar. Needs
  /// the app's `USE_EXACT_ALARM` (alarm clock and calendar apps) or
  /// `SCHEDULE_EXACT_ALARM`; falls back like [exact] without. ZT Clock.
  alarmClock,

  /// Allowed while the phone dozes, a few minutes late at most. Needs no
  /// permission.
  inexact,
}

/// What an alarm does when it fires. It fires while the app is closed or
/// locked too, so this is decided when it is set.
sealed class ZtAlarmAction {
  const ZtAlarmAction();

  /// Posts [notification]. A tap opens the app and arrives in
  /// [ZtAlarms.takeOpened].
  const factory ZtAlarmAction.notify(ZtNotification notification) =
      ZtAlarmNotify;

  /// Sends an explicit broadcast with [action] to the app's own receiver
  /// [receiver] (its full class name), with the alarm's id, payload, time
  /// and firing time (`ZtAlarms.EXTRA_*` on the Android side). For work
  /// that must happen in Android code right away (ZT Messages sends the
  /// text; ZT Clock starts ringing).
  const factory ZtAlarmAction.broadcast({
    required String receiver,
    required String action,
  }) = ZtAlarmBroadcast;

  /// Runs the app's [entrypoint] (a top-level function in lib/main.dart
  /// marked `@pragma('vm:entry-point')`) in the background; it reads the
  /// alarm with [ZtBackground.run] and ends with [ZtBackground.finish].
  /// Runs as an expedited job on Android 12+; on older phones it may wait
  /// for the phone to wake from Doze. Not for alarms set [ZtAlarm.beforeUnlock].
  const factory ZtAlarmAction.runDart(String entrypoint, {Duration timeout}) =
      ZtAlarmRunDart;

  void check();

  Map<String, Object?> toMap();
}

class ZtAlarmNotify extends ZtAlarmAction {
  const ZtAlarmNotify(this.notification);

  final ZtNotification notification;

  @override
  void check() => notification.check();

  @override
  Map<String, Object?> toMap() =>
      {'type': 'notification', ...notification.toMap()};
}

class ZtAlarmBroadcast extends ZtAlarmAction {
  const ZtAlarmBroadcast({required this.receiver, required this.action});

  final String receiver;
  final String action;

  @override
  void check() {
    ztCheckClassName(receiver, 'receiver');
    if (action.isEmpty) throw ArgumentError.value(action, 'action', 'empty');
  }

  @override
  Map<String, Object?> toMap() =>
      {'type': 'broadcast', 'receiver': receiver, 'action': action};
}

class ZtAlarmRunDart extends ZtAlarmAction {
  const ZtAlarmRunDart(
    this.entrypoint, {
    this.timeout = const Duration(minutes: 5),
  });

  final String entrypoint;

  /// The run is ended after this, if it hasn't finished.
  final Duration timeout;

  @override
  void check() {
    ztCheckEntrypoint(entrypoint);
    ztCheckTimeout(timeout);
  }

  @override
  Map<String, Object?> toMap() => {
        'type': 'dart',
        'entrypoint': entrypoint,
        'timeoutMs': timeout.inMilliseconds,
      };
}

/// One alarm, by the app's own [id]. Setting an alarm with an id that is
/// already set replaces it.
@immutable
class ZtAlarm {
  const ZtAlarm({
    required this.id,
    required this.at,
    required this.action,
    this.timing = ZtAlarmTiming.exact,
    this.payload = '',
    this.beforeUnlock = false,
  });

  /// 1 to [ZtAlarms.maxIdLength] characters.
  final String id;

  /// When it fires. A time already past fires in a second.
  final DateTime at;
  final ZtAlarmAction action;
  final ZtAlarmTiming timing;

  /// Up to [ztMaxPayload] characters the app gets back when it fires. Kept
  /// on this phone encrypted with a Keystore key, but it rides on the
  /// broadcast and the notification's buttons: put an id here, not a secret.
  final String payload;

  /// Rings before the phone's first unlock after a restart (a wake-up
  /// alarm). Kept in device-protected storage, so it is readable then.
  /// Not with [ZtAlarmAction.runDart].
  final bool beforeUnlock;

  /// Throws [ArgumentError] where the Android side would refuse it.
  void check() {
    if (id.isEmpty || id.length > ZtAlarms.maxIdLength) {
      throw ArgumentError.value(
          id, 'id', '1 to ${ZtAlarms.maxIdLength} characters');
    }
    if (payload.length > ztMaxPayload) {
      throw ArgumentError.value(
          payload.length, 'payload', 'at most $ztMaxPayload characters');
    }
    if (beforeUnlock && action is ZtAlarmRunDart) {
      throw ArgumentError.value(
          beforeUnlock, 'beforeUnlock', 'Dart cannot run before the unlock');
    }
    action.check();
  }

  Map<String, Object?> toMap() => {
        'id': id,
        'at': at.millisecondsSinceEpoch,
        'timing': timing.name,
        'beforeUnlock': beforeUnlock,
        'payload': payload,
        'fire': action.toMap(),
      };
}

/// An alarm that is set, from [ZtAlarms.list].
@immutable
class ZtScheduledAlarm {
  const ZtScheduledAlarm({
    required this.id,
    required this.at,
    required this.timing,
    required this.fire,
    this.payload = '',
    this.beforeUnlock = false,
  });

  factory ZtScheduledAlarm.fromMap(Map<Object?, Object?> m) => ZtScheduledAlarm(
        id: m['id'] as String,
        at: DateTime.fromMillisecondsSinceEpoch((m['at'] as num).toInt()),
        timing: ZtAlarmTiming.values.firstWhere(
          (t) => t.name == m['timing'],
          orElse: () => ZtAlarmTiming.exact,
        ),
        fire: m['fire'] as String? ?? '',
        payload: m['payload'] as String? ?? '',
        beforeUnlock: m['beforeUnlock'] == true,
      );

  final String id;
  final DateTime at;
  final ZtAlarmTiming timing;

  /// notification, broadcast or dart.
  final String fire;
  final String payload;
  final bool beforeUnlock;
}

/// An alarm fired while this Dart side runs.
@immutable
class ZtAlarmFired {
  const ZtAlarmFired({
    required this.id,
    required this.at,
    required this.firedAt,
    this.payload = '',
    this.fire = '',
  });

  factory ZtAlarmFired.fromMap(Map<Object?, Object?> m) => ZtAlarmFired(
        id: m['id'] as String,
        at: DateTime.fromMillisecondsSinceEpoch((m['at'] as num).toInt()),
        firedAt:
            DateTime.fromMillisecondsSinceEpoch((m['firedAt'] as num).toInt()),
        payload: m['payload'] as String? ?? '',
        fire: m['fire'] as String? ?? '',
      );

  final String id;

  /// When it was set for, and when it fired: later after a restart (the
  /// app decides what a late alarm still does, as ZT Messages does).
  final DateTime at;
  final DateTime firedAt;
  final String payload;
  final String fire;
}

/// The notification of an alarm was tapped and opened the app.
@immutable
class ZtAlarmOpened {
  const ZtAlarmOpened({required this.id, this.payload = ''});

  final String id;
  final String payload;
}

/// Whether alarms ring on the minute.
@immutable
class ZtExactAlarmState {
  const ZtExactAlarmState({required this.canBeExact, required this.asked});

  /// Android 12+ allows the app exact alarms ("Alarms & reminders"); always
  /// true before Android 12.
  final bool canBeExact;

  /// The app already asked the person ([ZtAlarms.openExactSettings] or
  /// [ZtAlarms.markExactAsked]), to ask only once, as ZT Phone does.
  final bool asked;
}

/// Exact alarms by an app-chosen id, on Android. They fire while the app is
/// closed or locked, and come back after a restart or an app update (the
/// core keeps them, encrypted, and sets them again).
///
/// Replaces the alarm and restart code that ZT Phone, Messages and Clock
/// each carry. Nothing runs in an app that never sets an alarm. Elsewhere
/// (web, iOS) nothing is set: [schedule] returns false.
///
/// ```dart
/// await ZtAlarms.instance.schedule(ZtAlarm(
///   id: 'cb_1f2e',
///   at: DateTime.now().add(const Duration(hours: 1)),
///   payload: 'cb_1f2e',
///   action: ZtAlarmAction.notify(ZtNotification(
///     channelId: 'call_backs', channelName: 'Call back reminders',
///     id: 5000 + (ZtAlarms.javaHashCode('cb_1f2e') & 0xffff),
///     title: 'Call Dana back', importance: ZtNotificationImportance.high,
///     category: ZtNotificationCategory.reminder,
///     publicTitle: 'Call back reminder')),
/// ));
/// ```
///
/// The app declares the permissions it uses in its own manifest:
/// `RECEIVE_BOOT_COMPLETED` (to come back after a restart) and
/// `SCHEDULE_EXACT_ALARM` or `USE_EXACT_ALARM` (on the minute).
class ZtAlarms {
  ZtAlarms._() {
    _channel.setMethodCallHandler(_handle);
  }

  static final ZtAlarms instance = ZtAlarms._();

  static const _channel = MethodChannel('bz.zerotrust.core/alarms');

  /// The longest id.
  static const maxIdLength = 200;

  final _fired = StreamController<ZtAlarmFired>.broadcast();
  final _opened = StreamController<void>.broadcast();

  /// Alarms that fire while this Dart side runs (whatever they then do).
  Stream<ZtAlarmFired> get fired => _fired.stream;

  /// Fires when an alarm's notification opened the app; [takeOpened] then.
  Stream<void> get opened => _opened.stream;

  Future<void> _handle(MethodCall call) async {
    switch (call.method) {
      case 'fired':
        final args = call.arguments;
        if (args is Map) _fired.add(ZtAlarmFired.fromMap(args));
      case 'opened':
        _opened.add(null);
    }
  }

  /// Sets [alarm], replacing one with the same id. False where there are
  /// no alarms (not Android). Throws [ArgumentError] for an alarm the
  /// Android side would refuse, and [PlatformException] when Android
  /// refuses it (Android 5, a full store of 500 alarms).
  Future<bool> schedule(ZtAlarm alarm) async {
    alarm.check();
    if (kIsWeb) return false;
    try {
      return await _channel.invokeMethod<bool>('schedule', alarm.toMap()) ??
          false;
    } on MissingPluginException {
      return false;
    }
  }

  /// Cancels the alarm [id]. Whether one was set.
  Future<bool> cancel(String id) async {
    if (kIsWeb || id.isEmpty) return false;
    try {
      return await _channel.invokeMethod<bool>('cancel', {'id': id}) ?? false;
    } on MissingPluginException {
      return false;
    }
  }

  /// Cancels every alarm of the app (signing out). How many there were.
  Future<int> cancelAll() async {
    if (kIsWeb) return 0;
    try {
      return await _channel.invokeMethod<int>('cancelAll') ?? 0;
    } on MissingPluginException {
      return 0;
    }
  }

  /// The alarms that are set, soonest first.
  Future<List<ZtScheduledAlarm>> list() async {
    if (kIsWeb) return const [];
    try {
      final list = await _channel.invokeListMethod<Object?>('list') ?? const [];
      return [
        for (final m in list)
          if (m is Map) ZtScheduledAlarm.fromMap(m),
      ]..sort((a, b) => a.at.compareTo(b.at));
    } on MissingPluginException {
      return const [];
    }
  }

  /// Whether alarms ring on the minute; null where there are none.
  Future<ZtExactAlarmState?> exactState() async {
    if (kIsWeb) return null;
    try {
      final m = await _channel.invokeMapMethod<String, Object?>('exactState');
      if (m == null) return null;
      return ZtExactAlarmState(
        canBeExact: m['canBeExact'] == true,
        asked: m['asked'] == true,
      );
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  /// Remembers that the app asked for exact alarms.
  Future<void> markExactAsked() async {
    if (kIsWeb) return;
    try {
      await _channel.invokeMethod<void>('markExactAsked');
    } on MissingPluginException {
      // Nothing to remember.
    }
  }

  /// Opens Android's "Alarms & reminders" page for the app (and remembers
  /// that it asked). False where there is none (before Android 12).
  Future<bool> openExactSettings() async {
    if (kIsWeb) return false;
    try {
      return await _channel.invokeMethod<bool>('openExactSettings') ?? false;
    } on MissingPluginException {
      return false;
    }
  }

  /// Names the app's own receiver (full class name) that hears, with
  /// [action], when the core set the alarms again: after a restart, an
  /// update, a clock or time zone change, or exact alarms being allowed
  /// (`ZtAlarms.EXTRA_RESTART_REASON`). For an app that also keeps alarms
  /// of its own (ZT Clock works out its next ring). [beforeUnlock] also
  /// tells it before the first unlock; the receiver must then be
  /// `directBootAware`. Null stops it.
  Future<void> setRestartReceiver(
    String? receiver, {
    String action = '',
    bool beforeUnlock = false,
  }) async {
    if (receiver != null) {
      ztCheckClassName(receiver, 'receiver');
      if (action.isEmpty) {
        throw ArgumentError.value(action, 'action', 'is empty');
      }
    }
    if (kIsWeb) return;
    try {
      await _channel.invokeMethod<void>('setRestartReceiver', {
        'receiver': receiver,
        'action': receiver == null ? null : action,
        'beforeUnlock': beforeUnlock,
      });
    } on MissingPluginException {
      // No alarms here.
    }
  }

  /// The alarm notifications that opened the app, oldest first. Each is
  /// returned once.
  Future<List<ZtAlarmOpened>> takeOpened() async {
    if (kIsWeb) return const [];
    try {
      final list =
          await _channel.invokeListMethod<Object?>('takeOpened') ?? const [];
      return [
        for (final m in list)
          if (m is Map && m['id'] is String)
            ZtAlarmOpened(
              id: m['id'] as String,
              payload: m['payload'] as String? ?? '',
            ),
      ];
    } on MissingPluginException {
      return const [];
    } on PlatformException {
      return const [];
    }
  }

  /// Java's `String.hashCode()` of [s], so an app can keep notification
  /// ids it worked out in Kotlin (ZT Phone: `5000 + (id.hashCode() and
  /// 0xffff)`).
  static int javaHashCode(String s) {
    var h = 0;
    for (final unit in s.codeUnits) {
      h = (31 * h + unit) & 0xffffffff;
    }
    return h >= 0x80000000 ? h - 0x100000000 : h;
  }
}
