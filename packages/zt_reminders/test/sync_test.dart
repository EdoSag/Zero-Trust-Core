import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:zt_reminders/zt_reminders.dart';

const doses = ZtReminderChannel(
  id: 'dose_reminders',
  name: 'Dose reminders',
  importance: Importance.high,
  priority: Priority.high,
  category: AndroidNotificationCategory.reminder,
  visibility: NotificationVisibility.private,
);

final now = DateTime.utc(2026, 1, 12, 6);

ZtReminder dose(
  int id, {
  Duration inTime = const Duration(hours: 2),
  String title = 'Noa: Amoxicillin',
  String? body = '5 ml at 08:00',
  String? payload,
  ZtReminderChannel channel = doses,
  bool exact = true,
}) =>
    ZtReminder.at(
      id: id,
      at: now.add(inTime),
      title: title,
      body: body,
      payload: payload ?? 'dose-$id',
      channel: channel,
      exact: exact,
    );

void main() {
  late ZtMemoryNotifications phone;
  late ZtReminders reminders;

  setUp(() {
    phone = ZtMemoryNotifications();
    reminders = ZtReminders(platform: phone, deviceZone: () async => 'UTC');
  });

  Future<T> at<T>(Future<T> Function() body, [DateTime? time]) =>
      withClock(Clock.fixed(time ?? now), body);

  test('sets what is new, at the instant asked, in UTC', () async {
    await at(() => reminders.sync([dose(1), dose(2)]));
    expect(phone.scheduled.keys, {1, 2});
    final one = phone.scheduled[1]!;
    expect(one.when,
        tz.TZDateTime.from(now.add(const Duration(hours: 2)), tz.UTC));
    expect(one.when!.location, tz.UTC);
    expect(one.match, isNull);
    expect(one.title, 'Noa: Amoxicillin');
    expect(one.body, '5 ml at 08:00');
    expect(one.channel, doses);
    expect(ztReminderPayload(one.payload), 'dose-1');
  });

  test('syncing the same list again changes nothing', () async {
    // Meds: "Ids are stable between runs, so syncing again changes
    // nothing".
    await at(() => reminders.sync([dose(1), dose(2)]));
    phone.log.clear();
    await at(() => reminders.sync([dose(1), dose(2)]));
    expect(phone.log, isEmpty);
  });

  test('cancels what is no longer wanted and leaves the rest', () async {
    await at(() => reminders.sync([dose(1), dose(2), dose(3)]));
    phone.log.clear();
    await at(() => reminders.sync([dose(1), dose(3)]));
    expect(phone.log, ['cancel 2']);
    expect(phone.scheduled.keys, {1, 3});
  });

  test('sets again, under the same id, what changed', () async {
    await at(() => reminders.sync([dose(1), dose(2), dose(3), dose(4)]));
    phone.log.clear();
    await at(
      () => reminders.sync([
        dose(1, title: 'Medicine reminder'), // names hidden
        dose(2, body: '10 ml at 08:00'),
        dose(3, payload: 'dose-3b'),
        dose(4),
      ]),
    );
    expect(phone.log, ['schedule 1', 'schedule 2', 'schedule 3']);
    expect(phone.scheduled, hasLength(4));
    expect(phone.scheduled[1]!.title, 'Medicine reminder');
  });

  test('a new time is set again even when id, text and payload are the same',
      () async {
    // Contacts: "a new reminder time changes the payload, so it is set
    // again"; Wallet keeps the time on the phone for the same reason.
    // Fitness and Quests keep fixed ids with no payload at all.
    await at(() => reminders.sync([dose(1)]));
    phone.log.clear();
    await at(() => reminders.sync([dose(1, inTime: const Duration(hours: 3))]));
    expect(phone.log, ['schedule 1']);
    expect(
      phone.scheduled[1]!.when,
      tz.TZDateTime.from(now.add(const Duration(hours: 3)), tz.UTC),
    );
  });

  test('a new channel is set again', () async {
    await at(() => reminders.sync([dose(1)]));
    phone.log.clear();
    const quiet = ZtReminderChannel(id: 'quiet', name: 'Quiet');
    await at(() => reminders.sync([dose(1, channel: quiet)]));
    expect(phone.log, ['schedule 1']);
    expect(phone.scheduled[1]!.channel.id, 'quiet');
  });

  test('new buttons, quiet hours or exact alarms are set again', () async {
    ZtReminder reminder({
      bool silent = false,
      List<ZtReminderAction> actions = const [],
    }) =>
        ZtReminder.at(
          id: 1,
          at: now.add(const Duration(hours: 2)),
          title: 'Noa: Amoxicillin',
          payload: 'dose-1',
          channel: doses,
          silent: silent,
          actions: actions,
          exact: true,
        );
    const given = ZtReminderAction('given', 'Mark as given', opensApp: true);
    await at(() => reminders.sync([reminder()]));
    phone.log.clear();
    // Quiet hours started (Meds).
    await at(() => reminders.sync([reminder(silent: true)]));
    expect(phone.log, ['schedule 1']);
    expect(phone.scheduled[1]!.silent, isTrue);
    // A button added, then its label in another language.
    await at(() => reminders.sync([
          reminder(silent: true, actions: [given])
        ]));
    await at(
      () => reminders.sync([
        reminder(
          silent: true,
          actions: [const ZtReminderAction('given', 'ניתן', opensApp: true)],
        ),
      ]),
    );
    expect(phone.log, ['schedule 1', 'schedule 1', 'schedule 1']);
    expect(phone.scheduled[1]!.actions.single.label, 'ניתן');
    // Exact alarms taken away, then allowed again.
    phone.exactAllowed = false;
    final hebrew = reminder(
      silent: true,
      actions: [const ZtReminderAction('given', 'ניתן', opensApp: true)],
    );
    await at(() => reminders.sync([hebrew]));
    expect(phone.scheduled[1]!.exact, isFalse);
    phone.exactAllowed = true;
    await at(() => reminders.sync([hebrew]));
    expect(phone.scheduled[1]!.exact, isTrue);
    expect(phone.log, hasLength(5));
    // And nothing when nothing changed.
    await at(() => reminders.sync([hebrew]));
    expect(phone.log, hasLength(5));
  });

  test('a reminder the app set before moving is replaced, not doubled',
      () async {
    // What the app's own wrapper left on the phone: same id, its payload
    // without the sync's mark.
    phone.scheduled[1] = ZtScheduledReminder(
      id: 1,
      title: 'Noa: Amoxicillin',
      body: '5 ml at 08:00',
      payload: 'dose-1',
      channel: doses,
      when: tz.TZDateTime.from(now.add(const Duration(hours: 2)), tz.UTC),
    );
    await at(() => reminders.sync([dose(1)]));
    expect(phone.log, ['schedule 1']);
    expect(phone.scheduled, hasLength(1));
    expect(ztReminderPayload(phone.scheduled[1]!.payload), 'dose-1');
    // From then on it is left alone.
    phone.log.clear();
    await at(() => reminders.sync([dose(1)]));
    expect(phone.log, isEmpty);
  });

  test('a time already past is not set, and its old one is cancelled',
      () async {
    await at(() => reminders.sync([dose(1), dose(2)]));
    phone.log.clear();
    await at(
      () => reminders.sync([
        dose(1),
        dose(2, inTime: Duration.zero),
        dose(3, inTime: -const Duration(minutes: 1))
      ]),
    );
    expect(phone.log, ['cancel 2']);
    expect(phone.scheduled.keys, {1});
  });

  test('the last of two with the same id wins', () async {
    await at(() => reminders.sync([dose(1, title: 'a'), dose(1, title: 'b')]));
    expect(phone.scheduled[1]!.title, 'b');
  });

  test('keep leaves the app\'s own reminders alone', () async {
    // Calendar: a reminder snoozed from its notification is left to fire.
    phone.scheduled[9] = ZtScheduledReminder(
      id: 9,
      title: 'Lunch',
      payload: '{"e":"e1","s":1}',
      channel: doses,
      when: tz.TZDateTime.from(now.add(const Duration(minutes: 10)), tz.UTC),
    );
    // Fitness: the hourly one, set by the app itself.
    phone.scheduled[1001] = ZtScheduledReminder(
      id: 1001,
      title: 'Time to move',
      channel: doses,
      when: tz.TZDateTime.from(now, tz.UTC),
    );
    final seen = <ZtPendingReminder>[];
    await at(
      () => reminders.sync(
        [dose(1), dose(9, title: 'Lunch again')],
        keep: (p) {
          seen.add(p);
          return p.id == 1001 || (p.payload?.contains('"s":1') ?? false);
        },
      ),
    );
    expect(phone.log, ['schedule 1']);
    expect(phone.scheduled[9]!.title, 'Lunch');
    expect(phone.scheduled.keys, {1, 9, 1001});
    expect(seen.map((p) => p.id), containsAll([9, 1001]));
  });

  test('keep sees the payload as the app set it', () async {
    await at(() => reminders.sync([dose(1, payload: 'snoozed')]));
    String? payload;
    await at(
      () => reminders.sync(
        [dose(1, payload: 'snoozed')],
        keep: (p) {
          payload = p.payload;
          return false;
        },
      ),
    );
    expect(payload, 'snoozed');
  });

  group('one sync at a time (Meds, Wallet)', () {
    test('a second sync waits for the first and wins', () async {
      final hold = Completer<void>();
      var held = false;
      phone.onCall = () async {
        if (!held) {
          held = true;
          await hold.future;
        }
      };
      late Future<void> first, second;
      await at(() async {
        first = reminders.sync([dose(1), dose(2)]);
        second = reminders.sync([dose(3)]);
        await Future<void>.delayed(Duration.zero);
        // The first is held inside the plugin; the second hasn't started.
        expect(phone.log, isEmpty);
        hold.complete();
        await Future.wait([first, second]);
      });
      expect(phone.log,
          ['schedule 1', 'schedule 2', 'cancel 1', 'cancel 2', 'schedule 3']);
      expect(phone.scheduled.keys, {3});
    });

    test('sign-out stops a sync that is running', () async {
      final hold = Completer<void>();
      var calls = 0;
      phone.onCall = () async {
        // Hold the sync at its first schedule.
        if (++calls == 2) await hold.future;
      };
      await at(() async {
        final sync = reminders.sync([dose(1), dose(2), dose(3)]);
        await Future<void>.delayed(Duration.zero);
        final out = reminders.cancelAll();
        hold.complete();
        await Future.wait([sync, out]);
      });
      // The one being set when sign-out came finished; nothing after it.
      expect(phone.log, ['schedule 1', 'cancelAll']);
      expect(phone.scheduled, isEmpty);
    });

    test('a sync called before sign-out sets nothing after it', () async {
      await at(() async {
        final sync = reminders.sync([dose(1)]);
        final out = reminders.cancelAll();
        await Future.wait([sync, out]);
        // Signed in again: a new sync works.
        await reminders.sync([dose(2)]);
      });
      expect(phone.log, ['cancelAll', 'schedule 2']);
      expect(phone.scheduled.keys, {2});
    });

    test('a failed sync doesn\'t stop the next', () async {
      var fail = true;
      phone.onCall = () async {
        if (fail) {
          fail = false;
          throw StateError('plugin');
        }
      };
      await at(() async {
        await expectLater(reminders.sync([dose(1)]), throwsStateError);
        await reminders.sync([dose(2)]);
      });
      expect(phone.scheduled.keys, {2});
    });

    test('cancel runs in order with syncs', () async {
      await at(() async {
        final sync = reminders.sync([dose(1)]);
        final cancel = reminders.cancel(1);
        await Future.wait([sync, cancel]);
      });
      expect(phone.log, ['schedule 1', 'cancel 1']);
      expect(phone.scheduled, isEmpty);
    });
  });

  group('exact alarms', () {
    test('only for reminders that want them, when allowed', () async {
      await at(() => reminders.sync([dose(1), dose(2, exact: false)]));
      expect(phone.scheduled[1]!.exact, isTrue);
      expect(phone.scheduled[2]!.exact, isFalse);
    });

    test('a few minutes late rather than failing when not allowed', () async {
      phone.exactAllowed = false;
      await at(() => reminders.sync([dose(1)]));
      expect(phone.scheduled[1]!.exact, isFalse);
    });
  });

  test('show posts at once on its own channel', () async {
    const bookings = ZtReminderChannel(id: 'new_bookings', name: 'Bookings');
    await reminders.show(
      id: 5,
      title: 'Dana booked 10:00',
      channel: bookings,
      payload: '{"e":"b1"}',
    );
    expect(phone.shown.single.id, 5);
    expect(phone.shown.single.when, isNull);
    expect(phone.shown.single.payload, '{"e":"b1"}');
    expect(phone.scheduled, isEmpty);
  });

  test('channels are created once each, with the app\'s ids', () async {
    const water = ZtReminderChannel(id: 'zt_health_hydration', name: 'Water');
    await reminders.createChannels([doses, water, doses]);
    expect(phone.channels.keys, ['dose_reminders', 'zt_health_hydration']);
    // A new language renames it.
    await reminders.createChannels(
      [const ZtReminderChannel(id: 'zt_health_hydration', name: 'מים')],
    );
    expect(phone.channels['zt_health_hydration']!.name, 'מים');
  });
}
