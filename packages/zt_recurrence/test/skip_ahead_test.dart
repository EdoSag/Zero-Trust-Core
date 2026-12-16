// Ported from ZT Phone's test/large_address_book_test.dart ("repeating
// events from years ago"): Phone expands the whole calendar on the screen
// thread, so `between` starts near the range asked for. These check that
// starting there finds exactly what walking from the first occurrence
// finds.
import 'package:test/test.dart';
import 'package:zt_recurrence/zt_recurrence.dart';

void main() {
  final now = DateTime(2026, 11, 23, 9);

  test(
      'starting near the window finds the same times as walking from '
      'the first one', () {
    const rules = [
      'FREQ=DAILY',
      'FREQ=DAILY;INTERVAL=3',
      'FREQ=DAILY;BYDAY=MO,TU,WE,TH,FR',
      'FREQ=WEEKLY',
      'FREQ=WEEKLY;BYDAY=SU,TU,TH;WKST=SU',
      'FREQ=WEEKLY;INTERVAL=2;BYDAY=MO,FR',
      'FREQ=WEEKLY;INTERVAL=5',
      'FREQ=MONTHLY',
      'FREQ=MONTHLY;BYMONTHDAY=31',
      'FREQ=MONTHLY;BYDAY=-1FR',
      'FREQ=MONTHLY;INTERVAL=3;BYDAY=2TU',
      'FREQ=MONTHLY;BYDAY=MO,TU,WE,TH,FR;BYSETPOS=-1',
      'FREQ=YEARLY',
      'FREQ=YEARLY;INTERVAL=4',
      'FREQ=YEARLY;BYMONTH=3,9;BYDAY=1SU',
      'FREQ=YEARLY;BYDAY=20MO',
      'FREQ=WEEKLY;COUNT=300',
      'FREQ=DAILY;UNTIL=20260115T000000Z',
      'FREQ=WEEKLY;UNTIL=20270101',
      'FREQ=MONTHLY;BYMONTHDAY=31;BYMONTH=2',
    ];
    final starts = [
      DateTime(2012, 2, 29, 9),
      DateTime(2019, 12, 31, 23, 30),
      DateTime(2026, 11, 20, 7),
      DateTime(2026, 11, 25, 12),
      DateTime(2031, 1, 1, 10),
    ];
    final windows = [
      (now, now.add(const Duration(days: 7))),
      (DateTime(2026, 3, 27, 1), DateTime(2026, 3, 30)),
      (DateTime(2026, 10, 24), DateTime(2026, 10, 26, 3)),
      (DateTime(2020), DateTime(2020, 1, 2)),
      (DateTime(2026, 12, 28), DateTime(2027, 1, 20)),
    ];
    var compared = 0;
    for (final text in rules) {
      final rule = RecurrenceRule.tryParse(text)!;
      for (final start in starts) {
        for (final (from, to) in windows) {
          // Every occurrence from the very first, the slow way.
          final slow = <DateTime>[];
          for (final t in rule.occurrences(start)) {
            if (!t.isBefore(to)) break;
            if (!t.isBefore(from)) slow.add(t);
          }
          expect(
            rule.between(start, from, to),
            slow,
            reason: '$text from $start in $from..$to',
          );
          compared += slow.length;
        }
      }
    }
    expect(compared, greaterThan(300));
  });

  test('a daily event since 1990 is found without walking 13,000 days', () {
    final rule = RecurrenceRule.tryParse('FREQ=DAILY')!;
    final watch = Stopwatch()..start();
    for (var i = 0; i < 2000; i++) {
      expect(
        rule.between(
          DateTime(1990, 1, 1, 8),
          now,
          now.add(const Duration(days: 2)),
        ),
        [DateTime(2026, 11, 24, 8), DateTime(2026, 11, 25, 8)],
      );
    }
    // 2,000 lookups walked 26 million days before, half a minute or more.
    expect(watch.elapsed, lessThan(const Duration(seconds: 10)));
  });

  // New with the shared copy: the parts of Phone's skip-ahead that make it
  // safer than Calendar's.
  test('a series older than the step cap still reaches today', () {
    // 1700 to 2026 is about 119,000 days, more than the 100,000 periods a
    // walk takes. Calendar's copy counted that cap from the first period,
    // so after skipping it gave nothing here; Phone's counts it from where
    // the skip lands.
    final rule = RecurrenceRule.tryParse('FREQ=DAILY')!;
    expect(
      rule.between(
        DateTime(1700, 1, 1, 8),
        DateTime(2026, 11, 23),
        DateTime(2026, 11, 26),
      ),
      [
        DateTime(2026, 11, 23, 8),
        DateTime(2026, 11, 24, 8),
        DateTime(2026, 11, 25, 8),
      ],
    );
  });

  test('every week start gives the same weeks as walking', () {
    // WEEKLY counts whole weeks from the start itself, so the week's first
    // day (WKST) can only make the skip shorter, never longer.
    const days = ['MO', 'TU', 'WE', 'TH', 'FR', 'SA', 'SU'];
    for (final wkst in days) {
      for (final byDay in ['SU', 'MO,SA', 'TU,WE,TH']) {
        for (final interval in [1, 2, 3]) {
          final rule = RecurrenceRule.tryParse(
            'FREQ=WEEKLY;INTERVAL=$interval;BYDAY=$byDay;WKST=$wkst',
          )!;
          for (var d = 0; d < 7; d++) {
            final start = DateTime(2019, 3, 3 + d, 18, 30);
            final from = DateTime(2026, 11, 22 + d);
            final to = from.add(const Duration(days: 22));
            final slow = [
              for (final t in rule.occurrences(start).takeWhile(
                    (t) => t.isBefore(to),
                  ))
                if (!t.isBefore(from)) t,
            ];
            expect(
              rule.between(start, from, to),
              slow,
              reason: '$rule from $start in $from..$to',
            );
          }
        }
      }
    }
  });
}
