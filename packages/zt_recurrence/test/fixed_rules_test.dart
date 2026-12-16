// A fixed set of rules and the dates the apps' own tests expect from them,
// so a change here that moves any of them fails in one place. Each row
// names the app test the dates come from.
import 'package:test/test.dart';
import 'package:zt_recurrence/zt_recurrence.dart';

/// A rule, its first start, a range and what `between` gives for it.
typedef Row = ({
  String from,
  String rule,
  DateTime start,
  DateTime rangeStart,
  DateTime rangeEnd,
  Set<DateTime> exclude,
  List<DateTime> expected,
});

Row row(
  String from,
  String rule,
  DateTime start,
  DateTime rangeStart,
  DateTime rangeEnd,
  List<DateTime> expected, {
  Set<DateTime> exclude = const {},
}) =>
    (
      from: from,
      rule: rule,
      start: start,
      rangeStart: rangeStart,
      rangeEnd: rangeEnd,
      exclude: exclude,
      expected: expected,
    );

final rows = <Row>[
  row(
    'Calendar recurrence_test: daily with count',
    'FREQ=DAILY;COUNT=3',
    DateTime(2026, 11, 10, 9),
    DateTime(2026, 11, 1),
    DateTime(2027, 1, 1),
    [
      DateTime(2026, 11, 10, 9),
      DateTime(2026, 11, 11, 9),
      DateTime(2026, 11, 12, 9),
    ],
  ),
  row(
    'Calendar recurrence_test: every other week on two days',
    'FREQ=WEEKLY;INTERVAL=2;BYDAY=MO,TH',
    DateTime(2026, 11, 9, 10),
    DateTime(2026, 11, 9),
    DateTime(2026, 11, 27),
    [
      DateTime(2026, 11, 9, 10),
      DateTime(2026, 11, 12, 10),
      DateTime(2026, 11, 23, 10),
      DateTime(2026, 11, 26, 10),
    ],
  ),
  row(
    'Calendar recurrence_test: every weekday',
    'FREQ=WEEKLY;BYDAY=MO,TU,WE,TH,FR',
    DateTime(2026, 11, 13, 8),
    DateTime(2026, 11, 13),
    DateTime(2026, 11, 18),
    [
      DateTime(2026, 11, 13, 8),
      DateTime(2026, 11, 16, 8),
      DateTime(2026, 11, 17, 8),
    ],
  ),
  row(
    'Calendar recurrence_test: monthly on the 31st skips short months',
    'FREQ=MONTHLY',
    DateTime(2026, 1, 31),
    DateTime(2026, 1, 1),
    DateTime(2026, 6, 1),
    [DateTime(2026, 1, 31), DateTime(2026, 3, 31), DateTime(2026, 5, 31)],
  ),
  row(
    'Calendar recurrence_test: the second Tuesday',
    'FREQ=MONTHLY;BYDAY=2TU',
    DateTime(2026, 11, 10, 18),
    DateTime(2026, 11, 1),
    DateTime(2027, 2, 1),
    [
      DateTime(2026, 11, 10, 18),
      DateTime(2026, 12, 8, 18),
      DateTime(2027, 1, 12, 18),
    ],
  ),
  row(
    'Calendar recurrence_test: the last Friday',
    'FREQ=MONTHLY;BYDAY=-1FR',
    DateTime(2026, 11, 27),
    DateTime(2026, 11, 1),
    DateTime(2027, 2, 1),
    [DateTime(2026, 11, 27), DateTime(2026, 12, 25), DateTime(2027, 1, 29)],
  ),
  row(
    "Calendar recurrence_test: the last Friday, Outlook's form",
    'FREQ=MONTHLY;BYDAY=FR;BYSETPOS=-1',
    DateTime(2026, 11, 27),
    DateTime(2026, 11, 1),
    DateTime(2027, 1, 1),
    [DateTime(2026, 11, 27), DateTime(2026, 12, 25)],
  ),
  row(
    'Calendar recurrence_test: last day of the month',
    'FREQ=MONTHLY;BYMONTHDAY=-1',
    DateTime(2027, 1, 31),
    DateTime(2027, 1, 1),
    DateTime(2027, 4, 1),
    [DateTime(2027, 1, 31), DateTime(2027, 2, 28), DateTime(2027, 3, 31)],
  ),
  row(
    'Calendar recurrence_test: Feb 29 only in leap years',
    'FREQ=YEARLY',
    DateTime(2028, 2, 29),
    DateTime(2028, 1, 1),
    DateTime(2033, 1, 1),
    [DateTime(2028, 2, 29), DateTime(2032, 2, 29)],
  ),
  row(
    'Calendar recurrence_test: the fourth Thursday of November',
    'FREQ=YEARLY;BYMONTH=11;BYDAY=4TH',
    DateTime(2026, 11, 26),
    DateTime(2026, 11, 1),
    DateTime(2028, 1, 1),
    [DateTime(2026, 11, 26), DateTime(2027, 11, 25)],
  ),
  row(
    'Calendar recurrence_test: until is inclusive',
    'FREQ=DAILY;UNTIL=20261112',
    DateTime(2026, 11, 10, 9),
    DateTime(2026, 11, 1),
    DateTime(2026, 12, 1),
    [
      DateTime(2026, 11, 10, 9),
      DateTime(2026, 11, 11, 9),
      DateTime(2026, 11, 12, 9),
    ],
  ),
  row(
    'Calendar recurrence_test: exceptions, and 9:00 across a clock change',
    'FREQ=WEEKLY',
    DateTime(2026, 10, 19, 9),
    DateTime(2026, 10, 1),
    DateTime(2026, 11, 10),
    exclude: {DateTime(2026, 10, 26, 9)},
    [
      DateTime(2026, 10, 19, 9),
      DateTime(2026, 11, 2, 9),
      DateTime(2026, 11, 9, 9)
    ],
  ),
  row(
    'Calendar recurrence_test: a rule that never matches ends',
    'FREQ=YEARLY;BYMONTH=2;BYMONTHDAY=30',
    DateTime(2026, 2, 1),
    DateTime(2026, 1, 1),
    DateTime(2040, 1, 1),
    [DateTime(2026, 2, 1)],
  ),
  row(
    'Calendar model_test: a daily event that starts the evening before',
    'FREQ=DAILY',
    DateTime(2026, 11, 9, 23),
    DateTime(2026, 11, 9),
    DateTime(2026, 11, 11),
    [DateTime(2026, 11, 9, 23), DateTime(2026, 11, 10, 23)],
  ),
  row(
    'Calendar model_test: reminders for a weekly event',
    'FREQ=WEEKLY',
    DateTime(2026, 11, 3, 9),
    DateTime(2026, 11, 10, 8),
    DateTime(2026, 11, 18, 8),
    [DateTime(2026, 11, 10, 9), DateTime(2026, 11, 17, 9)],
  ),
  row(
    'Clock day_ahead_test: Monday and Wednesday, one Monday taken out',
    'FREQ=WEEKLY;BYDAY=MO,WE',
    DateTime(2026, 11, 2, 7, 30),
    DateTime(2026, 11, 18),
    DateTime(2026, 12, 2),
    exclude: {DateTime(2026, 11, 23, 7, 30)},
    [
      DateTime(2026, 11, 18, 7, 30),
      DateTime(2026, 11, 25, 7, 30),
      DateTime(2026, 11, 30, 7, 30),
    ],
  ),
  row(
    'Phone large_address_book_test: a daily event since 1990',
    'FREQ=DAILY',
    DateTime(1990, 1, 1, 8),
    DateTime(2026, 11, 23, 9),
    DateTime(2026, 11, 25, 9),
    [DateTime(2026, 11, 24, 8), DateTime(2026, 11, 25, 8)],
  ),
];

void main() {
  for (final r in rows) {
    test(r.from, () {
      final rule = RecurrenceRule.tryParse(r.rule)!;
      expect(
        rule.between(r.start, r.rangeStart, r.rangeEnd, exclude: r.exclude),
        r.expected,
        reason: r.rule,
      );
      // The same dates walking from the first occurrence, as Clock's copy
      // (which had no skip-ahead) always did.
      expect(
        [
          for (final t in rule
              .occurrences(r.start)
              .takeWhile((t) => t.isBefore(r.rangeEnd)))
            if (!t.isBefore(r.rangeStart) && !r.exclude.contains(t)) t,
        ],
        r.expected,
        reason: '${r.rule}, walked',
      );
      // And the rule reads back as it was written.
      expect(RecurrenceRule.tryParse(rule.toString()), rule);
    });
  }

  test('a daily event from 1990 over six weeks', () {
    // Calendar recurrence_test: 42 days from Nov 29 to Jan 10.
    expect(
      RecurrenceRule.tryParse('FREQ=DAILY')!.between(
        DateTime(1990, 3, 1, 7),
        DateTime(2026, 11, 29),
        DateTime(2027, 1, 10),
      ),
      hasLength(42),
    );
  });
}
