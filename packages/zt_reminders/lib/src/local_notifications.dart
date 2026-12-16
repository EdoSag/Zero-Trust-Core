import 'package:flutter_local_notifications/flutter_local_notifications.dart';

import 'platform.dart';
import 'reminder.dart';

/// [ZtNotificationsPlatform] on flutter_local_notifications, set up the way
/// every Zero-Trust app sets it up: the launcher icon, and no permission
/// asked at launch (the app asks when the first reminder is set).
class ZtLocalNotifications implements ZtNotificationsPlatform {
  ZtLocalNotifications({
    FlutterLocalNotificationsPlugin? plugin,
    this.androidIcon = '@mipmap/ic_launcher',
    this.onBackgroundResponse,
  }) : _plugin = plugin ?? FlutterLocalNotificationsPlugin();

  final FlutterLocalNotificationsPlugin _plugin;

  /// The small icon, a drawable or mipmap resource.
  final String androidIcon;

  /// A button that doesn't open the app, pressed while the app isn't in
  /// front (its own isolate). A top-level `@pragma('vm:entry-point')`
  /// function; read the payload through [ztReminderPayload].
  final DidReceiveBackgroundNotificationResponseCallback? onBackgroundResponse;

  AndroidFlutterLocalNotificationsPlugin? get _android =>
      _plugin.resolvePlatformSpecificImplementation<
          AndroidFlutterLocalNotificationsPlugin>();

  IOSFlutterLocalNotificationsPlugin? get _ios =>
      _plugin.resolvePlatformSpecificImplementation<
          IOSFlutterLocalNotificationsPlugin>();

  @override
  Future<ZtReminderTap?> initialize(
    void Function(ZtReminderTap tap) onTap,
  ) async {
    await _plugin.initialize(
      settings: InitializationSettings(
        android: AndroidInitializationSettings(androidIcon),
        iOS: const DarwinInitializationSettings(
          requestAlertPermission: false,
          requestSoundPermission: false,
          requestBadgePermission: false,
        ),
      ),
      onDidReceiveNotificationResponse: (response) =>
          onTap(ZtReminderTap.fromResponse(response)),
      onDidReceiveBackgroundNotificationResponse: onBackgroundResponse,
    );
    final launch = await _plugin.getNotificationAppLaunchDetails();
    final response = launch?.notificationResponse;
    if ((launch?.didNotificationLaunchApp ?? false) && response != null) {
      return ZtReminderTap.fromResponse(response);
    }
    return null;
  }

  @override
  Future<void> createChannel(ZtReminderChannel channel) async {
    await _android?.createNotificationChannel(
      AndroidNotificationChannel(
        channel.id,
        channel.name,
        description: channel.description,
        importance: channel.importance,
      ),
    );
  }

  @override
  Future<bool> requestPermission() async {
    final android = _android;
    if (android != null) {
      // Null before Android 13, where nothing has to be asked.
      return await android.requestNotificationsPermission() ?? true;
    }
    final ios = _ios;
    if (ios != null) {
      return await ios.requestPermissions(alert: true, sound: true) ?? false;
    }
    return true;
  }

  @override
  Future<bool> canScheduleExact() async =>
      await _android?.canScheduleExactNotifications() ?? true;

  @override
  Future<void> requestExactAlarms() async {
    await _android?.requestExactAlarmsPermission();
  }

  @override
  Future<List<ZtPendingReminder>> pending() async => [
        for (final p in await _plugin.pendingNotificationRequests())
          ZtPendingReminder(
            id: p.id,
            title: p.title,
            body: p.body,
            payload: p.payload,
          ),
      ];

  @override
  Future<void> schedule(ZtScheduledReminder reminder) async {
    final details = detailsFor(reminder);
    final when = reminder.when;
    if (when == null) {
      await _plugin.show(
        id: reminder.id,
        title: reminder.title,
        body: reminder.body,
        payload: reminder.payload,
        notificationDetails: details,
      );
      return;
    }
    await _plugin.zonedSchedule(
      id: reminder.id,
      title: reminder.title,
      body: reminder.body,
      payload: reminder.payload,
      scheduledDate: when,
      notificationDetails: details,
      androidScheduleMode: reminder.exact
          ? AndroidScheduleMode.exactAllowWhileIdle
          : AndroidScheduleMode.inexactAllowWhileIdle,
      matchDateTimeComponents: reminder.match,
    );
  }

  @override
  Future<void> cancel(int id) => _plugin.cancel(id: id);

  @override
  Future<void> cancelAll() => _plugin.cancelAll();

  /// What the phone is handed for [reminder]: its channel's settings, its
  /// buttons, and no sound when silent.
  static NotificationDetails detailsFor(ZtScheduledReminder reminder) {
    final c = reminder.channel;
    return NotificationDetails(
      android: AndroidNotificationDetails(
        c.id,
        c.name,
        channelDescription: c.description,
        importance: c.importance,
        priority: c.priority,
        category: c.category,
        visibility: c.visibility,
        silent: reminder.silent,
        actions: [
          for (final a in reminder.actions)
            AndroidNotificationAction(
              a.id,
              a.label,
              showsUserInterface: a.opensApp,
              cancelNotification: a.cancelsNotification,
            ),
        ],
      ),
      iOS: reminder.silent
          ? const DarwinNotificationDetails(presentSound: false)
          : const DarwinNotificationDetails(),
    );
  }
}
