// Ported from ZT Calendar's test/recurrence_test.dart (also in
// zt_suite_items, which re-exports this package).
import 'dart:math';

import 'package:test/test.dart';
import 'package:zt_recurrence/zt_recurrence.dart';

List<DateTime> first(String rule, DateTime start, int n) =>
    RecurrenceRule.tryParse(rule)!.occurrences(start).take(n).toList();

void main() {
  test('parses and writes rules', () {
    final r = RecurrenceRule.tryParse(
        'RRULE:FREQ=WEEKLY;INTERVAL=2;BYDAY=MO,WE;COUNT=6')!;
    expect(r.frequency, Frequency.weekly);
    expect(r.interval, 2);
    expect(r.count, 6);
    expect(r.byDay, [const WeekdayNum(1), const WeekdayNum(3)]);
    expect(r.toString(), 'FREQ=WEEKLY;INTERVAL=2;COUNT=6;BYDAY=MO,WE');
    expect(RecurrenceRule.tryParse('FREQ=HOURLY'), isNull);
    expect(WeekdayNum.parse('-1FR'), const WeekdayNum(5, -1));
  });

  test('daily with count', () {
    final s = DateTime(2026, 11, 10, 9);
    expect(first('FREQ=DAILY;COUNT=3', s, 10), [
      DateTime(2026, 11, 10, 9),
      DateTime(2026, 11, 11, 9),
      DateTime(2026, 11, 12, 9),
    ]);
  });

  test('weekly on several days, every other week', () {
    final s = DateTime(2026, 11, 9, 10); // Monday
    expect(first('FREQ=WEEKLY;INTERVAL=2;BYDAY=MO,TH', s, 4), [
      DateTime(2026, 11, 9, 10),
      DateTime(2026, 11, 12, 10),
      DateTime(2026, 11, 23, 10),
      DateTime(2026, 11, 26, 10),
    ]);
  });

  test('every weekday', () {
    final s = DateTime(2026, 11, 13, 8); // Friday
    expect(first('FREQ=WEEKLY;BYDAY=MO,TU,WE,TH,FR', s, 3), [
      DateTime(2026, 11, 13, 8),
      DateTime(2026, 11, 16, 8),
      DateTime(2026, 11, 17, 8),
    ]);
  });

  test('monthly on the 31st skips short months', () {
    final s = DateTime(2026, 1, 31);
    expect(first('FREQ=MONTHLY', s, 3), [
      DateTime(2026, 1, 31),
      DateTime(2026, 3, 31),
      DateTime(2026, 5, 31),
    ]);
  });

  test('monthly on the second Tuesday and the last Friday', () {
    expect(first('FREQ=MONTHLY;BYDAY=2TU', DateTime(2026, 11, 10, 18), 3), [
      DateTime(2026, 11, 10, 18),
      DateTime(2026, 12, 8, 18),
      DateTime(2027, 1, 12, 18),
    ]);
    expect(first('FREQ=MONTHLY;BYDAY=-1FR', DateTime(2026, 11, 27), 3), [
      DateTime(2026, 11, 27),
      DateTime(2026, 12, 25),
      DateTime(2027, 1, 29),
    ]);
    // Outlook's form: BYDAY with BYSETPOS.
    expect(
        first('FREQ=MONTHLY;BYDAY=FR;BYSETPOS=-1', DateTime(2026, 11, 27), 2), [
      DateTime(2026, 11, 27),
      DateTime(2026, 12, 25),
    ]);
  });

  test('last day of the month', () {
    expect(first('FREQ=MONTHLY;BYMONTHDAY=-1', DateTime(2027, 1, 31), 3), [
      DateTime(2027, 1, 31),
      DateTime(2027, 2, 28),
      DateTime(2027, 3, 31),
    ]);
  });

  test('yearly, Feb 29 only in leap years', () {
    expect(first('FREQ=YEARLY', DateTime(2028, 2, 29), 2), [
      DateTime(2028, 2, 29),
      DateTime(2032, 2, 29),
    ]);
    expect(
        first('FREQ=YEARLY;BYMONTH=11;BYDAY=4TH', DateTime(2026, 11, 26), 2), [
      DateTime(2026, 11, 26),
      DateTime(2027, 11, 25),
    ]);
  });

  test('until is inclusive', () {
    final r = RecurrenceRule.tryParse('FREQ=DAILY;UNTIL=20261112')!;
    expect(r.occurrences(DateTime(2026, 11, 10, 9)).toList(), [
      DateTime(2026, 11, 10, 9),
      DateTime(2026, 11, 11, 9),
      DateTime(2026, 11, 12, 9),
    ]);
  });

  test('between skips exceptions and keeps local time across DST', () {
    final r = RecurrenceRule.tryParse('FREQ=WEEKLY')!;
    final s = DateTime(2026, 10, 19, 9);
    final got = r.between(
      s,
      DateTime(2026, 10, 1),
      DateTime(2026, 11, 10),
      exclude: {DateTime(2026, 10, 26, 9)},
    );
    expect(got, [
      DateTime(2026, 10, 19, 9),
      DateTime(2026, 11, 2, 9),
      DateTime(2026, 11, 9, 9),
    ]);
    expect(got.every((t) => t.hour == 9), isTrue);
  });

  test('a rule that never matches ends', () {
    final r = RecurrenceRule.tryParse('FREQ=YEARLY;BYMONTH=2;BYMONTHDAY=30')!;
    expect(r.occurrences(DateTime(2026, 2, 1)).take(5).toList(),
        [DateTime(2026, 2, 1)]);
  });

  test('a daily rule on the leap day reaches the next one, also past 2100', () {
    final r =
        RecurrenceRule.tryParse('FREQ=DAILY;BYMONTH=2;BYMONTHDAY=29;COUNT=3')!;
    expect(r.occurrences(DateTime(2024, 2, 29, 9)).toList(), [
      DateTime(2024, 2, 29, 9),
      DateTime(2028, 2, 29, 9),
      DateTime(2032, 2, 29, 9),
    ]);
    final late = RecurrenceRule.tryParse('FREQ=DAILY;BYMONTH=2;BYMONTHDAY=29')!;
    expect(late.occurrences(DateTime(2096, 2, 29)).take(2).toList(),
        [DateTime(2096, 2, 29), DateTime(2104, 2, 29)]);
    expect(
        late.between(
            DateTime(2024, 2, 29), DateTime(2027, 1, 1), DateTime(2029, 1, 1)),
        [DateTime(2028, 2, 29)]);
  });

  // Every view, widget and reminder pass expands every repeating event for
  // its own few weeks, on the UI thread. That has to cost those weeks, not
  // the years since the series began (ZT Calendar froze on open and Android
  // closed it).
  group('between starts near the range it is asked for', () {
    // What `between` must give: the whole series walked from its start.
    List<DateTime> walked(
            RecurrenceRule r, DateTime start, DateTime from, DateTime to) =>
        [
          for (final t in r.occurrences(start).takeWhile((t) => t.isBefore(to)))
            if (!t.isBefore(from)) t,
        ];

    test('an old series gives the same occurrences as walking it', () {
      final s = DateTime(2012, 1, 2, 9); // a Monday
      const rules = [
        'FREQ=DAILY',
        'FREQ=DAILY;INTERVAL=3',
        'FREQ=DAILY;BYDAY=SA,SU',
        'FREQ=WEEKLY',
        'FREQ=WEEKLY;INTERVAL=2;BYDAY=MO,TH',
        'FREQ=WEEKLY;BYDAY=SU,MO,TU,WE,TH;WKST=SU',
        'FREQ=WEEKLY;UNTIL=20261207T235959',
        'FREQ=WEEKLY;UNTIL=20150601T000000Z',
        'FREQ=MONTHLY',
        'FREQ=MONTHLY;INTERVAL=5',
        'FREQ=MONTHLY;BYDAY=2TU',
        'FREQ=MONTHLY;BYDAY=MO,TU,WE,TH,FR;BYSETPOS=-1',
        'FREQ=MONTHLY;BYMONTHDAY=-1',
        'FREQ=YEARLY',
        'FREQ=YEARLY;INTERVAL=4',
        'FREQ=YEARLY;BYMONTH=11;BYDAY=4TH',
        // COUNT has to be counted from the start: still right.
        'FREQ=WEEKLY;COUNT=800',
        'FREQ=DAILY;COUNT=10',
      ];
      for (final text in rules) {
        final r = RecurrenceRule.tryParse(text)!;
        for (final (from, to) in [
          (DateTime(2026, 11, 29), DateTime(2027, 1, 10)), // a month page
          (DateTime(2026, 12, 15, 16, 30), DateTime(2026, 12, 29, 16, 30)),
          (DateTime(2012, 1, 1), DateTime(2012, 2, 1)), // around the start
          (DateTime(2012, 1, 9, 9), DateTime(2012, 1, 23, 9)), // on occurrences
          (DateTime(2011, 6, 1), DateTime(2011, 7, 1)), // before the start
          (DateTime(2028, 2, 28), DateTime(2028, 3, 2)), // a leap day
        ]) {
          expect(
            r.between(s, from, to),
            walked(r, s, from, to),
            reason: '$text from $from to $to',
          );
        }
      }
    });

    test('random rules and ranges give the same occurrences as walking them',
        () {
      final rnd = Random(20261215);
      T pick<T>(List<T> of) => of[rnd.nextInt(of.length)];
      const days = ['MO', 'TU', 'WE', 'TH', 'FR', 'SA', 'SU'];
      for (var i = 0; i < 400; i++) {
        final freq = pick(Frequency.values);
        final parts = <String>[
          'FREQ=${freq.name.toUpperCase()}',
          if (rnd.nextBool())
            'INTERVAL=${1 + rnd.nextInt(freq == Frequency.yearly ? 3 : 6)}',
          if (rnd.nextInt(4) == 0) 'WKST=${pick(days)}',
        ];
        final byMonth = rnd.nextInt(5) == 0;
        if (byMonth) {
          parts.add('BYMONTH=${1 + rnd.nextInt(12)},${1 + rnd.nextInt(12)}');
        }
        switch (freq) {
          case Frequency.daily:
            if (rnd.nextInt(3) == 0) {
              parts.add('BYDAY=${pick(days)},${pick(days)}');
            }
            // With BYMONTH too this can leave gaps the walk gives up in.
            if (!byMonth && rnd.nextInt(4) == 0) {
              parts.add('BYMONTHDAY=${pick([1, 15, 31, -1])}');
            }
          case Frequency.weekly:
            if (rnd.nextBool()) {
              parts.add('BYDAY=${pick(days)},${pick(days)},${pick(days)}');
            }
          case Frequency.monthly:
            switch (rnd.nextInt(4)) {
              case 0:
                parts
                    .add('BYDAY=${pick([1, 2, 3, 4, 5, -1, -2])}${pick(days)}');
              case 1:
                parts.add('BYMONTHDAY=${pick([1, 10, 29, 30, 31, -1, -3])}');
              case 2:
                parts.add('BYDAY=MO,TU,WE,TH,FR;BYSETPOS=${pick([1, 2, -1])}');
            }
          case Frequency.yearly:
            if (byMonth && rnd.nextBool()) {
              parts.add('BYDAY=${pick([1, 2, -1])}${pick(days)}');
            }
        }
        switch (rnd.nextInt(6)) {
          case 0:
            parts.add('COUNT=${1 + rnd.nextInt(300)}');
          case 1:
            parts.add(
                'UNTIL=${2019 + rnd.nextInt(10)}0${1 + rnd.nextInt(9)}15T120000');
        }
        final text = parts.join(';');
        final r = RecurrenceRule.tryParse(text)!;
        final start = DateTime(
          2019 + rnd.nextInt(5),
          1 + rnd.nextInt(12),
          1 + rnd.nextInt(31),
          rnd.nextInt(24),
          pick([0, 30]),
        );
        // From before the start to years after it, a day to three months long.
        final from =
            start.add(Duration(hours: rnd.nextInt(24 * 365 * 8) - 24 * 200));
        final to = from.add(Duration(hours: 1 + rnd.nextInt(24 * 90)));
        expect(
          r.between(start, from, to),
          walked(r, start, from, to),
          reason: '$text, start $start, from $from to $to',
        );
      }
    });

    test('a daily event from 1990 is as quick as a new one', () {
      final r = RecurrenceRule.tryParse('FREQ=DAILY')!;
      final s = DateTime(1990, 3, 1, 7);
      final from = DateTime(2026, 11, 29);
      final to = DateTime(2027, 1, 10);
      expect(r.between(s, from, to), hasLength(42));
      // Walking from 1990 took about 30 ms a call here; this takes well
      // under one. The limit leaves a slow machine plenty of room.
      final watch = Stopwatch()..start();
      for (var i = 0; i < 200; i++) {
        r.between(s, from, to);
      }
      expect(watch.elapsed, lessThan(const Duration(seconds: 2)));
    });
  });
}
