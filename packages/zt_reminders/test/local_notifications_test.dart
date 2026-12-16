import 'package:clock/clock.dart';
import 'package:flutter/services.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart'
    show AndroidFlutterLocalNotificationsPlugin;
import 'package:flutter_test/flutter_test.dart';
import 'package:zt_reminders/src/reminder.dart' show ztMarkPayload;
import 'package:zt_reminders/zt_reminders.dart';

/// What the plugin sends to Android, read off its method channel (as
/// Fitness' hydration test does).
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('dexterous.com/flutter/local_notifications');
  final calls = <MethodCall>[];
  var exactAllowed = true;
  var pending = <Map<String, Object?>>[];
  Map<String, Object?>? launch;

  setUpAll(AndroidFlutterLocalNotificationsPlugin.registerWith);

  setUp(() {
    calls.clear();
    exactAllowed = true;
    pending = [];
    launch = null;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      calls.add(call);
      return switch (call.method) {
        'initialize' => true,
        'canScheduleExactNotifications' => exactAllowed,
        'requestNotificationsPermission' => true,
        'pendingNotificationRequests' => pending,
        'getNotificationAppLaunchDetails' => launch,
        _ => null,
      };
    });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  const doses = ZtReminderChannel(
    id: 'dose_reminders',
    name: 'Dose reminders',
    description: 'When a dose is due',
    importance: Importance.high,
    priority: Priority.high,
    category: AndroidNotificationCategory.reminder,
    visibility: NotificationVisibility.private,
  );
  final now = DateTime.utc(2026, 1, 12, 6);

  ZtReminders reminders() => ZtReminders(
        platform: ZtLocalNotifications(),
        deviceZone: () async => 'Asia/Jerusalem',
      );

  Map<Object?, Object?> only(String method) =>
      calls.singleWhere((c) => c.method == method).arguments
          as Map<Object?, Object?>;

  test('a one-time reminder: an instant in UTC, exact when allowed', () async {
    await withClock(
      Clock.fixed(now),
      () => reminders().sync([
        ZtReminder.at(
          id: 42,
          at: DateTime.utc(2026, 1, 12, 8),
          title: 'Noa: Amoxicillin',
          body: '5 ml at 10:00',
          payload: 'dose-42',
          channel: doses,
          silent: true,
          exact: true,
          actions: const [
            ZtReminderAction('given', 'Mark as given', opensApp: true)
          ],
        ),
      ]),
    );
    final args = only('zonedSchedule');
    expect(args['id'], 42);
    expect(args['title'], 'Noa: Amoxicillin');
    expect(args['body'], '5 ml at 10:00');
    expect(ztReminderPayload(args['payload'] as String), 'dose-42');
    // The same zone the apps hand over today (tz.UTC is "Etc/UTC").
    expect(args['timeZoneName'], 'Etc/UTC');
    expect(args['scheduledDateTime'], '2026-01-12T08:00:00');
    expect(args.containsKey('matchDateTimeComponents'), isFalse);
    final android = args['platformSpecifics'] as Map<Object?, Object?>;
    expect(android['scheduleMode'], 'exactAllowWhileIdle');
    expect(android['channelId'], 'dose_reminders');
    expect(android['channelName'], 'Dose reminders');
    expect(android['channelDescription'], 'When a dose is due');
    expect(android['importance'], Importance.high.value);
    expect(android['priority'], Priority.high.value);
    expect(android['category'], 'reminder');
    expect(android['visibility'], NotificationVisibility.private.index);
    expect(android['silent'], isTrue);
    final action = (android['actions'] as List).single as Map;
    expect(action['id'], 'given');
    expect(action['title'], 'Mark as given');
    expect(action['showsUserInterface'], isTrue);
    expect(action['cancelNotification'], isTrue);
  });

  test('inexact when exact alarms are off', () async {
    exactAllowed = false;
    await withClock(
      Clock.fixed(now),
      () => reminders().sync([
        ZtReminder.at(
          id: 1,
          at: DateTime.utc(2026, 1, 12, 8),
          title: 'x',
          channel: doses,
          exact: true,
        ),
      ]),
    );
    final android =
        only('zonedSchedule')['platformSpecifics'] as Map<Object?, Object?>;
    expect(android['scheduleMode'], 'inexactAllowWhileIdle');
  });

  test('a daily reminder: the phone\'s zone and its wall-clock time', () async {
    await withClock(
      Clock.fixed(now),
      () => reminders().sync([
        const ZtReminder.repeating(
          id: 1010,
          repeat: ZtRepeat.daily(22, 0),
          title: 'Bedtime soon',
          channel: doses,
        ),
      ]),
    );
    final args = only('zonedSchedule');
    expect(args['timeZoneName'], 'Asia/Jerusalem');
    expect(args['scheduledDateTime'], '2026-01-12T22:00:00');
    expect(args['matchDateTimeComponents'], DateTimeComponents.time.index);
    final android = args['platformSpecifics'] as Map<Object?, Object?>;
    expect(android['scheduleMode'], 'inexactAllowWhileIdle');
  });

  test('reads what is pending and cancels what is not wanted', () async {
    pending = [
      {
        'id': 7,
        'title': 'Noa: Amoxicillin',
        'body': '5 ml at 10:00',
        'payload':
            ztMarkPayload('dose-7', 'at=1768212000000;ch=dose_reminders'),
      },
      {'id': 8, 'title': 'old', 'body': null, 'payload': 'dose-8'},
    ];
    await withClock(
      Clock.fixed(now),
      () => reminders().sync([
        ZtReminder.at(
          id: 7,
          at: DateTime.fromMillisecondsSinceEpoch(1768212000000, isUtc: true),
          title: 'Noa: Amoxicillin',
          body: '5 ml at 10:00',
          payload: 'dose-7',
          channel: doses,
        ),
      ]),
    );
    expect(
      calls.where((c) => c.method != 'initialize').map((c) => c.method),
      [
        'getNotificationAppLaunchDetails',
        'pendingNotificationRequests',
        'cancel'
      ],
    );
    expect(only('cancel')['id'], 8);
  });

  test('the tap that launched the app is kept, without the mark', () async {
    launch = {
      'notificationLaunchedApp': true,
      'notificationResponse': {
        'notificationId': 7,
        'actionId': 'given',
        'notificationResponseType':
            NotificationResponseType.selectedNotificationAction.index,
        'payload': ztMarkPayload('dose-7', 'at=1;ch=dose_reminders'),
      },
    };
    final r = reminders();
    await r.initialize();
    final tap = r.takeTaps().single;
    expect(tap.id, 7);
    expect(tap.action, 'given');
    expect(tap.payload, 'dose-7');
    final init = only('initialize');
    expect(init['defaultIcon'], '@mipmap/ic_launcher');
  });

  test('channels are created with the app\'s id, name and importance',
      () async {
    await reminders().createChannels([doses]);
    final args = only('createNotificationChannel');
    expect(args['id'], 'dose_reminders');
    expect(args['name'], 'Dose reminders');
    expect(args['description'], 'When a dose is due');
    expect(args['importance'], Importance.high.value);
  });

  test('cancel and cancelAll reach the plugin', () async {
    final r = reminders();
    await r.cancel(3);
    await r.cancelAll();
    expect(only('cancel')['id'], 3);
    expect(calls.where((c) => c.method == 'cancelAll'), hasLength(1));
  });
}
