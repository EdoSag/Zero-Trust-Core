// Where ZT Calendar's and ZT Tasks' readers disagreed, the shared reader
// takes the safer reading of the two; these pin each choice.
import 'package:test/test.dart';
import 'package:zt_quick_add/zt_quick_add.dart';

void main() {
  // Tuesday 10 November 2026, 10:00.
  final now = DateTime(2026, 11, 10, 10);
  QuickAdd p(String s, {bool dayFirst = true}) =>
      parseQuickAdd(s, now: now, dayFirst: dayFirst);

  test('a short weekday that is also a word needs on, next or this', () {
    // ZT Calendar read "sun" here; ZT Tasks didn't.
    expect(p('Lunch sun').title, 'Lunch sun');
    expect(p('Lunch sun').hasDate, isFalse);
    expect(p('Lunch on sun').start, DateTime(2026, 11, 15));
  });

  test('a weekday is never today, and "next" skips this week', () {
    // ZT Calendar read "Tue" on a Tuesday as today; ZT Tasks and ZT
    // Assist as next week.
    expect(p('Lunch Tue 1pm').start, DateTime(2026, 11, 17, 13));
    expect(p('Lunch next fri').start, DateTime(2026, 11, 20));
  });

  test('numbers with one dot stay text', () {
    // ZT Calendar read "2.10" as 2 October and "13.30" as a time.
    expect(p('Buy 2.10 kg').title, 'Buy 2.10 kg');
    expect(p('Buy 2.10 kg').hasDate, isFalse);
    expect(p('Meet 13.30').title, 'Meet 13.30');
    expect(p('Meet 13.30').hasTime, isFalse);
    expect(p('Party 25.12.').start, DateTime(2026, 12, 25));
  });

  test('a day that does not exist is not read', () {
    // ZT Tasks rolled 30 February over into March.
    expect(p('Party Feb 30').title, 'Party Feb 30');
    expect(p('Party 30/2').hasDate, isFalse);
  });

  test('a time given wins over the one a day implies', () {
    // ZT Tasks kept 20:00 and left "9pm" in the title.
    final q = p('Dinner tonight 9pm');
    expect(q.title, 'Dinner');
    expect(q.start, DateTime(2026, 11, 10, 21));
    // Neither app read "morning" with "at 7"; it is 07:00, not 19:00.
    final r = p('Run tomorrow morning at 7');
    expect(r.title, 'Run');
    expect(r.start, DateTime(2026, 11, 11, 7));
  });

  test('ranges, also past midnight', () {
    final q = p('Party 10pm-1am');
    expect(q.start, DateTime(2026, 11, 10, 22));
    expect(q.end, DateTime(2026, 11, 11, 1));
    expect(q.minutes, 180);
    expect(q.hasLength, isTrue);
    expect(p('Call 10-12').title, 'Call 10-12');
  });

  test('a range takes the end\'s am, and its "at" goes with it', () {
    // Review notes on this package: "12-1am" is a one-hour call at
    // midnight, and "at 1-2pm" leaves no "at" behind.
    final midnight = p('Call tomorrow 12-1am');
    expect(midnight.start, DateTime(2026, 11, 11));
    expect(midnight.end, DateTime(2026, 11, 11, 1));
    final at = p('Call tomorrow at 1-2pm');
    expect(at.title, 'Call');
    expect(at.start, DateTime(2026, 11, 11, 13));
    expect(at.end, DateTime(2026, 11, 11, 14));
    expect(at.location, isNull);
    final place = p('Call tomorrow at 1-2pm at Cafe Noir');
    expect(place.title, 'Call');
    expect(place.location, 'Cafe Noir');
    expect(p('Call tomorrow 9-11am').start, DateTime(2026, 11, 11, 9));
  });

  test('places, and month first', () {
    final q = p('Meet at Cafe Noir tomorrow');
    expect(q.title, 'Meet');
    expect(q.location, 'Cafe Noir');
    expect(q.start, DateTime(2026, 11, 11));
    expect(q.allDay, isTrue);
    expect(p('Party 3/12', dayFirst: false).start, DateTime(2027, 3, 12));
  });

  test('a task\'s due day is null when nothing dates it', () {
    expect(p('Buy milk').due, isNull);
    expect(p('Buy milk !high').due, isNull);
    expect(p('Buy milk !high').priority, Priority.high);
    expect(p('Buy milk every week').due, DateTime(2026, 11, 10));
  });
}
