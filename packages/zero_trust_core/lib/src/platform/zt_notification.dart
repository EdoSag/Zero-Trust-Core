import 'package:flutter/foundation.dart';

/// How loudly a notification's channel speaks. Android keeps what the
/// person set for an existing channel; this only counts for a new one.
enum ZtNotificationImportance {
  min('min'),
  low('low'),
  normal('default'),
  high('high'),
  max('max');

  const ZtNotificationImportance(this.wire);

  /// The name the Android side reads.
  final String wire;
}

/// What Android files the notification under (do-not-disturb and sorting).
enum ZtNotificationCategory { alarm, reminder, event, message, email, status }

/// A button on a notification. A press sends an explicit broadcast with
/// [action] to the app's own receiver [receiver] (its full class name),
/// with the alarm's id, payload, the notification id and the button's place
/// (`ZtAlarms.EXTRA_*` on the Android side).
@immutable
class ZtNotificationButton {
  const ZtNotificationButton({
    required this.label,
    required this.receiver,
    required this.action,
  });

  final String label;
  final String receiver;
  final String action;

  Map<String, Object?> toMap() => {
        'label': label,
        'receiver': receiver,
        'action': action,
      };
}

/// A notification the core posts for the app: when an alarm fires
/// ([ZtAlarmAction.notify]) or from Dart running in the background
/// ([ZtBackground.notify]).
///
/// The channel id, its name and the notification id are the app's own and
/// must stay what the app used before, so nothing changes on a phone when
/// an app moves its notifications here. Every notification is private on
/// the lock screen: only [publicTitle] (or nothing) shows there.
@immutable
class ZtNotification {
  const ZtNotification({
    required this.channelId,
    required this.channelName,
    required this.id,
    required this.title,
    this.text = '',
    this.channelDescription = '',
    this.importance = ZtNotificationImportance.normal,
    this.smallIcon,
    this.publicTitle,
    this.category,
    this.fullScreen = false,
    this.activity,
    this.openAction,
    this.buttons = const [],
  });

  final String channelId;
  final String channelName;
  final String channelDescription;
  final ZtNotificationImportance importance;

  /// The notification's id. A new one with the same id replaces it.
  final int id;
  final String title;
  final String text;

  /// A drawable (or mipmap) resource name of the app, such as
  /// `ic_notification`; the app's icon when null or missing. Keep it from
  /// being shrunk away (`tools:keep` in `res/raw/keep.xml`): only its name
  /// points at it.
  final String? smallIcon;

  /// What the lock screen shows instead of the title ("Call back
  /// reminder"). Nothing when null.
  final String? publicTitle;
  final ZtNotificationCategory? category;

  /// Over the lock screen, as an alarm clock rings. Needs the app's own
  /// `USE_FULL_SCREEN_INTENT` (and on Android 14+ the person's leave);
  /// without it a plain notification shows.
  final bool fullScreen;

  /// The app's activity (full class name) that a tap opens. The app's
  /// launch activity when null.
  final String? activity;

  /// The intent action of the tap (such as ZT Phone's
  /// `dev.sagron.zerotrustphone.SHOW_RECENTS`); the launch action when null.
  final String? openAction;

  /// Up to three buttons.
  final List<ZtNotificationButton> buttons;

  /// Throws [ArgumentError] where the Android side would refuse it.
  void check() {
    if (channelId.isEmpty) {
      throw ArgumentError.value(channelId, 'channelId', 'is empty');
    }
    if (channelName.isEmpty) {
      throw ArgumentError.value(channelName, 'channelName', 'is empty');
    }
    if (id < -0x80000000 || id > 0x7fffffff) {
      throw ArgumentError.value(id, 'id', 'is not a 32-bit int');
    }
    if (title.isEmpty) throw ArgumentError.value(title, 'title', 'is empty');
    final activity = this.activity;
    if (activity != null) ztCheckClassName(activity, 'activity');
    if (buttons.length > 3) {
      throw ArgumentError.value(buttons.length, 'buttons', 'at most 3');
    }
    for (final b in buttons) {
      if (b.label.isEmpty) {
        throw ArgumentError.value(b.label, 'buttons.label', 'is empty');
      }
      if (b.action.isEmpty) {
        throw ArgumentError.value(b.action, 'buttons.action', 'is empty');
      }
      ztCheckClassName(b.receiver, 'buttons.receiver');
    }
  }

  Map<String, Object?> toMap() => {
        'channelId': channelId,
        'channelName': channelName,
        'channelDescription': channelDescription,
        'importance': importance.wire,
        'id': id,
        'title': title,
        'text': text,
        'smallIcon': smallIcon ?? '',
        'publicTitle': publicTitle ?? '',
        'category': category?.name ?? '',
        'fullScreen': fullScreen,
        'activity': activity ?? '',
        'openAction': openAction ?? '',
        'buttons': [for (final b in buttons) b.toMap()],
      };
}

final _className = RegExp(
  r'^[A-Za-z_$][A-Za-z0-9_$]*(\.[A-Za-z_$][A-Za-z0-9_$]*)+$',
);
final _entrypoint = RegExp(r'^[A-Za-z_$][A-Za-z0-9_$]*$');

/// Throws unless [name] is a full Java class name (`dev.sagron.x.Receiver`):
/// the app's own receiver or activity, as the Android side looks it up.
void ztCheckClassName(String name, String what) {
  if (!_className.hasMatch(name)) {
    throw ArgumentError.value(name, what, 'is not a full class name');
  }
}

/// Throws unless [name] can be a top-level Dart function's name.
void ztCheckEntrypoint(String name) {
  if (!_entrypoint.hasMatch(name)) {
    throw ArgumentError.value(name, 'entrypoint', 'is not a function name');
  }
}

/// Android gives a job ten minutes; the core ends a run after at most nine.
const ztMaxBackgroundRun = Duration(minutes: 9);

/// Throws unless [timeout] is 1 second to [ztMaxBackgroundRun].
void ztCheckTimeout(Duration timeout) {
  if (timeout < const Duration(seconds: 1) || timeout > ztMaxBackgroundRun) {
    throw ArgumentError.value(timeout, 'timeout', '1 second to 9 minutes');
  }
}

/// The longest payload an alarm or job carries.
const ztMaxPayload = 4096;
