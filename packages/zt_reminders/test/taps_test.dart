import 'package:flutter_test/flutter_test.dart';
import 'package:zt_reminders/src/reminder.dart' show ztMarkPayload;
import 'package:zt_reminders/zt_reminders.dart';

ZtReminderTap tapOn(String payload, {String? action}) =>
    ZtReminderTap.fromResponse(
      NotificationResponse(
        notificationResponseType: action == null
            ? NotificationResponseType.selectedNotification
            : NotificationResponseType.selectedNotificationAction,
        actionId: action,
        payload: ztMarkPayload(payload, 'at=1;ch=c'),
      ),
    );

void main() {
  late ZtMemoryNotifications phone;

  ZtReminders reminders({bool Function(ZtReminderTap)? handleTap}) =>
      ZtReminders(
        platform: phone,
        deviceZone: () async => 'UTC',
        handleTap: handleTap,
      );

  setUp(() => phone = ZtMemoryNotifications());

  group('taps (Meds, Wallet)', () {
    test('the one that launched the app is kept until taken', () async {
      phone.launchTap = tapOn('dose-1', action: 'given');
      final r = reminders();
      await r.initialize();
      phone.tap(tapOn('dose-2'));
      expect(r.takeTaps().map((t) => (t.payload, t.action)), [
        ('dose-1', 'given'),
        ('dose-2', null),
      ]);
      expect(r.takeTaps(), isEmpty);
    });

    test('put back to take again after unlocking', () async {
      final r = reminders();
      await r.initialize();
      phone.tap(tapOn('a'));
      final taken = r.takeTaps();
      phone.tap(tapOn('b'));
      r.putBack(taken);
      expect(r.takeTaps().map((t) => t.payload), ['a', 'b']);
    });

    test('tapped fires for each new tap', () async {
      final r = reminders();
      await r.initialize();
      var fired = 0;
      final sub = r.tapped.listen((_) => fired++);
      phone.tap(tapOn('a'));
      phone.tap(tapOn('b'));
      await Future<void>.delayed(Duration.zero);
      expect(fired, 2);
      await sub.cancel();
    });

    test('initialize starts the plugin once', () async {
      final r = reminders();
      await Future.wait([r.initialize(), r.initialize(), r.sync(const [])]);
      expect(phone.initializeCalls, 1);
    });
  });

  test('taps as a stream (Calendar, Notes, Contacts): kept ones first',
      () async {
    phone.launchTap = tapOn('note-1|2026-01-12T06:00:00.000Z');
    final r = reminders();
    final seen = <String?>[];
    final sub = r.taps.listen((t) => seen.add(t.payload));
    await Future<void>.delayed(Duration.zero);
    phone.tap(tapOn('note-2|2026-01-13T06:00:00.000Z'));
    await Future<void>.delayed(Duration.zero);
    expect(seen, [
      'note-1|2026-01-12T06:00:00.000Z',
      'note-2|2026-01-13T06:00:00.000Z',
    ]);
    await sub.cancel();
  });

  test('handleTap takes what the app deals with itself', () async {
    // Calendar's Snooze, Tasks' Complete: done at once, not kept.
    final handled = <String?>[];
    final r = reminders(
      handleTap: (t) {
        if (t.action != 'snooze') return false;
        handled.add(t.payload);
        return true;
      },
    );
    await r.initialize();
    phone.tap(tapOn('{"e":"e1"}', action: 'snooze'));
    phone.tap(tapOn('{"e":"e1"}', action: 'map'));
    expect(handled, ['{"e":"e1"}']);
    expect(r.takeTaps().single.action, 'map');
  });

  group('permission', () {
    test('notifications only, unless exact alarms are asked for', () async {
      phone.exactAllowed = false;
      final r = reminders();
      expect(await r.requestPermission(), isTrue);
      expect(phone.permissionAsks, 1);
      expect(phone.exactAlarmAsks, 0);
    });

    test('exact alarms when allowed to notify and they are off', () async {
      // Meds, Calendar, Notes, Tasks.
      phone.exactAllowed = false;
      final r = reminders();
      expect(await r.requestPermission(exactAlarms: true), isTrue);
      expect(phone.exactAlarmAsks, 1);
      phone.exactAllowed = true;
      await r.requestPermission(exactAlarms: true);
      expect(phone.exactAlarmAsks, 1);
    });

    test('nothing more when refused', () async {
      phone
        ..granted = false
        ..exactAllowed = false;
      final r = reminders();
      expect(await r.requestPermission(exactAlarms: true), isFalse);
      expect(phone.exactAlarmAsks, 0);
    });
  });
}
