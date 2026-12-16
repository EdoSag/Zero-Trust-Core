import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:timezone/timezone.dart' as tz;
import 'package:zt_reminders/src/reminders.dart' show nextOccurrence;
import 'package:zt_reminders/zt_reminders.dart';

const sleep = ZtReminderChannel(
  id: 'zt_health_sleep',
  name: 'Sleep reminders',
  description: 'Sleep reminders',
  importance: Importance.low,
  priority: Priority.low,
);

/// Saturday 28 March 2026, 09:00 in Berlin (CET, UTC+1). Summer time
/// starts the next night.
final saturday = DateTime.utc(2026, 3, 28, 8);

ZtReminder bedtime(int hour, {int minute = 0, int id = 1010}) =>
    ZtReminder.repeating(
      id: id,
      repeat: ZtRepeat.daily(hour, minute),
      title: 'Bedtime soon',
      body: 'Winding down now supports better sleep',
      channel: sleep,
    );

void main() {
  late ZtMemoryNotifications phone;

  ZtReminders on(String zone) =>
      ZtReminders(platform: phone, deviceZone: () async => zone);

  Future<void> sync(ZtReminders r, List<ZtReminder> list, [DateTime? at]) =>
      withClock(Clock.fixed(at ?? saturday), () => r.sync(list));

  setUp(() => phone = ZtMemoryNotifications());

  test('the time zone is the phone\'s, set once', () async {
    final reminders = on('Europe/Berlin');
    await reminders.initialize();
    expect(reminders.zone.name, 'Europe/Berlin');
    expect(tz.local.name, 'Europe/Berlin');
  });

  test('a zone the phone can\'t name leaves UTC', () async {
    tz.setLocalLocation(tz.UTC);
    final reminders = ZtReminders(
      platform: phone,
      deviceZone: () async => throw StateError('no plugin'),
    );
    await reminders.initialize();
    expect(reminders.zone, tz.UTC);
    final unknown = on('Mars/Olympus_Mons');
    await unknown.initialize();
    expect(unknown.zone, tz.UTC);
  });

  test('daily: the next wall-clock time in the phone\'s zone, every day',
      () async {
    final reminders = on('Europe/Berlin');
    await sync(reminders, [bedtime(9), bedtime(22, id: 1011)]);
    final morning = phone.scheduled[1010]!;
    // 09:00 today is now, so tomorrow: 09:00 summer time, 07:00 UTC.
    expect(morning.when!.location.name, 'Europe/Berlin');
    expect(morning.when!.hour, 9);
    expect(morning.when!.day, 29);
    expect(morning.when!.toUtc(), DateTime.utc(2026, 3, 29, 7));
    expect(morning.match, DateTimeComponents.time);
    final evening = phone.scheduled[1011]!;
    expect(evening.when!.toUtc(), DateTime.utc(2026, 3, 28, 21));
    expect(evening.exact, isFalse);
  });

  test('Fitness: the time zone gap is gone', () async {
    // Before, Fitness worked out 22:00 on the phone's clock and handed it
    // over as an instant in tz.local, which it never set (UTC). The repeat
    // then kept the UTC time and came an hour late in summer. Now the
    // phone gets the zone with the time, and repeats on its wall clock.
    final reminders = on('Asia/Jerusalem');
    await sync(reminders, [bedtime(22)], DateTime.utc(2026, 3, 20, 10));
    final r = phone.scheduled[1010]!;
    expect(r.when!.location.name, 'Asia/Jerusalem');
    expect(r.when!.hour, 22);
    expect(r.when!.minute, 0);
    expect(r.match, DateTimeComponents.time);
  });

  test('weekly: the next such weekday', () async {
    final reminders = on('Europe/Berlin');
    await sync(reminders, [
      for (final day in [DateTime.monday, DateTime.saturday])
        ZtReminder.repeating(
          id: 1002 + day,
          repeat: ZtRepeat.weekly(day, 7, 30),
          title: 'Workout time',
          channel: sleep,
        ),
    ]);
    final monday = phone.scheduled[1003]!;
    expect(monday.when!.weekday, DateTime.monday);
    expect(monday.when!.day, 30);
    expect(monday.when!.hour, 7);
    expect(monday.when!.minute, 30);
    expect(monday.match, DateTimeComponents.dayOfWeekAndTime);
    // Saturday 07:30 has passed: next week.
    final sat = phone.scheduled[1008]!;
    expect(sat.when!.day, 4);
    expect(sat.when!.month, 4);
  });

  test('unchanged repeats stay; a new time is set again under its id',
      () async {
    final reminders = on('Europe/Berlin');
    await sync(reminders, [bedtime(22)]);
    phone.log.clear();
    // A day later the next one is another instant, but the repeat is the
    // same: nothing to do.
    await sync(reminders, [bedtime(22)], saturday.add(const Duration(days: 1)));
    expect(phone.log, isEmpty);
    await sync(reminders, [bedtime(22, minute: 30)]);
    expect(phone.log, ['schedule 1010']);
    expect(phone.scheduled[1010]!.when!.minute, 30);
  });

  test('a new phone zone sets repeats again, in it', () async {
    await sync(on('Europe/Berlin'), [bedtime(22)]);
    phone.log.clear();
    await sync(on('Asia/Jerusalem'), [bedtime(22)]);
    expect(phone.log, ['schedule 1010']);
    expect(phone.scheduled[1010]!.when!.location.name, 'Asia/Jerusalem');
    expect(phone.scheduled[1010]!.when!.hour, 22);
  });

  test('one-time reminders are instants, whatever the zone', () async {
    final at = DateTime.utc(2026, 3, 29, 12);
    ZtReminder once() => ZtReminder.at(
          id: 1,
          at: at,
          title: 'Passport',
          channel: sleep,
        );
    await sync(on('Europe/Berlin'), [once()]);
    expect(phone.scheduled[1]!.when!.location, tz.UTC);
    expect(phone.scheduled[1]!.when!.toUtc(), at);
    phone.log.clear();
    await sync(on('Asia/Jerusalem'), [once()]);
    expect(phone.log, isEmpty);
  });

  group('nextOccurrence', () {
    late tz.Location berlin;
    setUp(() async {
      await ztSetUpLocalTimeZone(deviceZone: () async => 'UTC');
      berlin = tz.getLocation('Europe/Berlin');
    });

    test('later today, or tomorrow once passed', () {
      final now = tz.TZDateTime(berlin, 2026, 6, 1, 8, 59);
      expect(
        nextOccurrence(const ZtRepeat.daily(9, 0), now),
        tz.TZDateTime(berlin, 2026, 6, 1, 9),
      );
      expect(
        nextOccurrence(const ZtRepeat.daily(8, 59), now),
        tz.TZDateTime(berlin, 2026, 6, 2, 8, 59),
      );
    });

    test('over the end of a month and a year', () {
      final now = tz.TZDateTime(berlin, 2026, 12, 31, 23);
      expect(
        nextOccurrence(const ZtRepeat.daily(6, 0), now),
        tz.TZDateTime(berlin, 2027, 1, 1, 6),
      );
      // 31 December 2026 is a Thursday.
      expect(
        nextOccurrence(const ZtRepeat.weekly(DateTime.thursday, 22, 0), now),
        tz.TZDateTime(berlin, 2027, 1, 7, 22),
      );
    });

    test('keeps the wall-clock time across a daylight saving change', () {
      final now = tz.TZDateTime(berlin, 2026, 10, 24, 12);
      final next = nextOccurrence(const ZtRepeat.daily(9, 0), now);
      expect(next.day, 25);
      expect(next.hour, 9);
      expect(next.toUtc(), DateTime.utc(2026, 10, 25, 8)); // winter time
    });

    test('a time the clocks skip moves to the next day that has it', () {
      // 02:30 doesn't exist in Berlin on 29 March 2026. Set for 03:30 that
      // day, the phone would repeat at 03:30 every day after.
      final now = tz.TZDateTime(berlin, 2026, 3, 29, 1);
      final next = nextOccurrence(const ZtRepeat.daily(2, 30), now);
      expect(next, tz.TZDateTime(berlin, 2026, 3, 30, 2, 30));
      final weekly = nextOccurrence(
        const ZtRepeat.weekly(DateTime.sunday, 2, 30),
        tz.TZDateTime(berlin, 2026, 3, 28, 12),
      );
      expect(weekly, tz.TZDateTime(berlin, 2026, 4, 5, 2, 30));
    });
  });
}
