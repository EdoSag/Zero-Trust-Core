// Ported from ZT Calendar's test/ics_test.dart: the file reading part of
// it (writing and the Takeout import plan stay in the app).
import 'package:test/test.dart';
import 'package:zt_recurrence/zt_recurrence.dart';

/// Shaped like Google Calendar's export (Takeout / "Export" in settings).
const googleIcs = '''BEGIN:VCALENDAR\r
PRODID:-//Google Inc//Google Calendar 70.9054//EN\r
VERSION:2.0\r
CALSCALE:GREGORIAN\r
X-WR-CALNAME:Work\r
X-WR-TIMEZONE:Europe/Berlin\r
BEGIN:VEVENT\r
DTSTART;TZID=Europe/Berlin:20261102T090000\r
DTEND;TZID=Europe/Berlin:20261102T093000\r
RRULE:FREQ=WEEKLY;BYDAY=MO\r
EXDATE;TZID=Europe/Berlin:20261109T090000\r
DTSTAMP:20261101T000000Z\r
UID:standup@google.com\r
SUMMARY:Stand-up\\, team\r
LOCATION:Room 4\r
DESCRIPTION:Line one\\nLine two that is quite long so the exporter folded i\r
 t onto the next line\r
BEGIN:VALARM\r
ACTION:DISPLAY\r
TRIGGER:-P0DT0H10M0S\r
END:VALARM\r
END:VEVENT\r
BEGIN:VEVENT\r
DTSTART;TZID=Europe/Berlin:20261116T100000\r
DTEND;TZID=Europe/Berlin:20261116T103000\r
RECURRENCE-ID;TZID=Europe/Berlin:20261116T090000\r
UID:standup@google.com\r
SUMMARY:Stand-up (moved)\r
END:VEVENT\r
BEGIN:VEVENT\r
DTSTART;VALUE=DATE:20261224\r
DTEND;VALUE=DATE:20261227\r
UID:holiday@google.com\r
SUMMARY:Holidays\r
END:VEVENT\r
BEGIN:VEVENT\r
DTSTART:20261201T120000Z\r
DTEND:20261201T130000Z\r
UID:cancelled@google.com\r
STATUS:CANCELLED\r
SUMMARY:Cancelled\r
END:VEVENT\r
END:VCALENDAR\r
''';

void main() {
  test('reads a Google Calendar export', () {
    final file = IcsFile.parse(googleIcs);
    expect(file.name, 'Work');
    expect(file.method, isNull);
    expect(file.events, hasLength(4));
    expect(file.series, hasLength(3));

    final standup =
        file.events.firstWhere((e) => e.summary == 'Stand-up, team');
    expect(standup.uid, 'standup@google.com');
    expect(standup.rrule, 'FREQ=WEEKLY;BYDAY=MO');
    expect(standup.rule, RecurrenceRule.tryParse('FREQ=WEEKLY;BYDAY=MO'));
    expect(standup.location, 'Room 4');
    expect(standup.description, contains('folded it onto'));
    expect(standup.description, startsWith('Line one\nLine two'));
    expect(standup.reminders, [10]);
    // 09:00 Berlin (CET, UTC+1) is 08:00 UTC.
    expect(standup.localStart!.toUtc(), DateTime.utc(2026, 11, 2, 8));
    expect(standup.localEnd!.toUtc(), DateTime.utc(2026, 11, 2, 8, 30));
    expect(standup.start!.zone, 'Europe/Berlin');
    expect(
      standup.localExdates.map((e) => e.toUtc()),
      [DateTime.utc(2026, 11, 9, 8)],
    );

    final moved = file.occurrencesOf('standup@google.com').single;
    expect(moved.summary, 'Stand-up (moved)');
    expect(moved.recurrenceId!.instant(), DateTime.utc(2026, 11, 16, 8));
    expect(moved.localStart!.toUtc(), DateTime.utc(2026, 11, 16, 9));

    final holiday = file.events.firstWhere((e) => e.summary == 'Holidays');
    expect(holiday.allDay, isTrue);
    expect(holiday.localStart, DateTime(2026, 12, 24));
    expect(holiday.localEnd, DateTime(2026, 12, 27));

    final cancelled = file.events.singleWhere((e) => e.cancelled);
    expect(cancelled.uid, 'cancelled@google.com');
  });

  test('repeating events keep their own time zone across DST', () {
    const text = 'BEGIN:VCALENDAR\r\nBEGIN:VEVENT\r\n'
        'DTSTART;TZID=America/New_York:20261026T090000\r\n'
        'DURATION:PT45M\r\nRRULE:FREQ=WEEKLY;COUNT=3\r\n'
        'UID:ny\r\nSUMMARY:NY call\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n';
    final e = IcsFile.parse(text).events.single;
    expect(e.start!.zone, 'America/New_York');
    expect(e.localEnd!.difference(e.localStart!), const Duration(minutes: 45));
    // Expanded on New York's wall clock (UTC fields), then made instants.
    final starts = [
      for (final w in e.rule!.between(
        e.start!.wall,
        DateTime.utc(2026, 10, 1),
        DateTime.utc(2026, 12, 1),
      ))
        IcsTime(w, tzid: e.start!.tzid).instant(),
    ];
    // 09:00 New York: EDT (UTC-4) until Nov 1, then EST (UTC-5).
    expect(starts, [
      DateTime.utc(2026, 10, 26, 13),
      DateTime.utc(2026, 11, 2, 14),
      DateTime.utc(2026, 11, 9, 14),
    ]);
  });

  test('DURATION sets the end, also for all-day events', () {
    const text = 'BEGIN:VCALENDAR\r\nBEGIN:VEVENT\r\n'
        'DTSTART;VALUE=DATE:20261201\r\nDURATION:P2D\r\n'
        'UID:trip\r\nSUMMARY:Trip\r\nEND:VEVENT\r\n'
        'BEGIN:VEVENT\r\nDTSTART:20261201T100000Z\r\nDURATION:P1DT30M\r\n'
        'UID:long\r\nSUMMARY:Long\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n';
    final events = IcsFile.parse(text).events;
    final trip = events.firstWhere((e) => e.summary == 'Trip');
    expect(trip.localEnd, DateTime(2026, 12, 3));
    final long = events.firstWhere((e) => e.summary == 'Long');
    expect(
      long.localEnd!.difference(long.localStart!),
      const Duration(days: 1, minutes: 30),
    );
  });

  test('an end before the start: a day for all-day, none for timed', () {
    const text = 'BEGIN:VCALENDAR\r\n'
        'BEGIN:VEVENT\r\nDTSTART;VALUE=DATE:20261201\r\n'
        'DTEND;VALUE=DATE:20261201\r\nSUMMARY:Day\r\nEND:VEVENT\r\n'
        'BEGIN:VEVENT\r\nDTSTART:20261201T100000Z\r\n'
        'DTEND:20261201T090000Z\r\nSUMMARY:Timed\r\nEND:VEVENT\r\n'
        'END:VCALENDAR\r\n';
    final events = IcsFile.parse(text).events;
    expect(events.first.localEnd, DateTime(2026, 12, 2));
    expect(events.last.localEnd, events.last.localStart);
  });

  test('a meeting link: the event\'s own, else one in its text', () {
    const text = 'BEGIN:VCALENDAR\r\nBEGIN:VEVENT\r\n'
        'DTSTART:20261201T100000Z\r\n'
        'X-GOOGLE-CONFERENCE:https://meet.google.com/abc-defg-hij\r\n'
        'DESCRIPTION:Join https://us02web.zoom.us/j/123\r\n'
        'END:VEVENT\r\nEND:VCALENDAR\r\n';
    final e = IcsFile.parse(text).events.single;
    expect(e.conference, 'https://meet.google.com/abc-defg-hij');
    expect(findMeetingLink(e.description), 'https://us02web.zoom.us/j/123');
    expect(findMeetingLink('no link here'), isNull);
  });
}
