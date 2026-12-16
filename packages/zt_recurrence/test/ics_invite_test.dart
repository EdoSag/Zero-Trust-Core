// Ported from ZT Mail's test/suite_test.dart ("invites"): an emailed
// invitation read with the shared reader.
import 'dart:convert';

import 'package:test/test.dart';
import 'package:zt_recurrence/zt_recurrence.dart';

/// Berlin's zone, as Google and Outlook describe it in an invite.
const berlin = '''BEGIN:VTIMEZONE
TZID:Europe/Berlin
BEGIN:DAYLIGHT
TZOFFSETFROM:+0100
TZOFFSETTO:+0200
DTSTART:19700329T020000
RRULE:FREQ=YEARLY;BYMONTH=3;BYDAY=-1SU
END:DAYLIGHT
BEGIN:STANDARD
TZOFFSETFROM:+0200
TZOFFSETTO:+0100
DTSTART:19701025T030000
RRULE:FREQ=YEARLY;BYMONTH=10;BYDAY=-1SU
END:STANDARD
END:VTIMEZONE''';

String invite({
  String method = 'REQUEST',
  String start = 'DTSTART;TZID=Europe/Berlin:20261210T100000',
  String end = 'DTEND;TZID=Europe/Berlin:20261210T113000',
  String partstat = 'NEEDS-ACTION',
  String zone = berlin,
}) =>
    '''BEGIN:VCALENDAR
PRODID:-//Google Inc//Google Calendar 70.9054//EN
VERSION:2.0
METHOD:$method
$zone
BEGIN:VEVENT
$start
$end
DTSTAMP:20261201T090000Z
ORGANIZER;CN=Noa Cohen:mailto:noa@example.com
UID:abc123@google.com
ATTENDEE;CUTYPE=INDIVIDUAL;ROLE=REQ-PARTICIPANT;PARTSTAT=ACCEPTED;CN=Noa
  Cohen:mailto:noa@example.com
ATTENDEE;CUTYPE=INDIVIDUAL;ROLE=REQ-PARTICIPANT;PARTSTAT=$partstat;CN=dana@
 example.com:mailto:dana@example.com
SEQUENCE:2
SUMMARY:Planning\\, part 2
LOCATION:Room 4\\; second floor
DESCRIPTION:Bring the numbers.\\nThanks!
BEGIN:VALARM
ACTION:DISPLAY
DESCRIPTION:Reminder
TRIGGER:-P0DT0H10M0S
END:VALARM
END:VEVENT
END:VCALENDAR
'''
        .replaceAll('\n', '\r\n');

IcsEvent only(String ics) => IcsFile.parse(ics).events.single;

void main() {
  test('what, when, where and who, in UTC', () {
    final file = IcsFile.parse(invite());
    expect(file.method, 'REQUEST');
    final i = file.events.single;
    expect(i.uid, 'abc123@google.com');
    expect(i.summary, 'Planning, part 2');
    expect(i.location, 'Room 4; second floor');
    // The alarm's DESCRIPTION is the alarm's, not the event's.
    expect(i.description, 'Bring the numbers.\nThanks!');
    // Winter in Berlin: UTC+1.
    expect(i.start!.instant(file.zones), DateTime.utc(2026, 12, 10, 9));
    expect(i.end!.instant(file.zones), DateTime.utc(2026, 12, 10, 10, 30));
    expect(i.organizer!.label, 'Noa Cohen');
    expect(i.organizer!.email, 'noa@example.com');
    expect(i.attendees, hasLength(2));
    expect(i.attendees.first.name, 'Noa Cohen');
    final dana = i.attendees.firstWhere(
      (a) => a.email?.toLowerCase() == 'DANA@example.com'.toLowerCase(),
    );
    expect(dana.partstat, 'NEEDS-ACTION');
    expect(dana.role, 'REQ-PARTICIPANT');
    expect(i.sequence, 2);
    expect(i.reminders, [10]);
  });

  test('summer time, UTC, all-day and a length instead of an end', () {
    final summer = only(
      invite(
        start: 'DTSTART;TZID=Europe/Berlin:20260710T100000',
        end: 'DURATION:PT45M',
      ),
    );
    expect(summer.start!.instant(summer.zones), DateTime.utc(2026, 7, 10, 8));
    expect(summer.end, isNull);
    expect(summer.duration, const Duration(minutes: 45));
    expect(summer.localEnd!.toUtc(), DateTime.utc(2026, 7, 10, 8, 45));
    final utc = only(
      invite(start: 'DTSTART:20261210T100000Z', end: 'DTEND:20261210T110000Z'),
    );
    expect(utc.start!.isUtc, isTrue);
    expect(utc.start!.instant(), DateTime.utc(2026, 12, 10, 10));
    final day = only(
      invite(
        start: 'DTSTART;VALUE=DATE:20261224',
        end: 'DTEND;VALUE=DATE:20261225',
      ),
    );
    expect(day.start!.isDate, isTrue);
    expect(day.start!.wall, DateTime.utc(2026, 12, 24));
    expect(day.start!.instant(), isNull);
    expect(IcsFile.parse('BEGIN:VCALENDAR\r\nEND:VCALENDAR').events, isEmpty);
  });

  test('a zone only the file describes is read by its own rules', () {
    // Outlook names its zones as it likes; the VTIMEZONE says what they
    // are.
    String custom(String start) => invite(
          start: start,
          end: 'DTEND:20261210T120000Z',
          zone: berlin.replaceFirst(
            'TZID:Europe/Berlin',
            'TZID:Customized Time Zone',
          ),
        );
    final winter = IcsFile.parse(
      custom('DTSTART;TZID=Customized Time Zone:20261210T100000'),
    );
    final w = winter.events.single.start!;
    expect(w.zone, isNull);
    expect(w.instant(winter.zones), DateTime.utc(2026, 12, 10, 9));
    final summer = IcsFile.parse(
      custom('DTSTART;TZID=Customized Time Zone:20260710T100000'),
    );
    expect(
      summer.events.single.start!.instant(summer.zones),
      DateTime.utc(2026, 7, 10, 8),
    );
    expect(winter.zones['Customized Time Zone']!.rules, hasLength(2));
  });

  test('a zone the file doesn\'t describe', () {
    // ZT Mail kept 10:00 and the name for this; the time-zone database
    // knows Jerusalem, so it is read there (UTC+2 in December).
    final named = only(
      invite(
        start: 'DTSTART;TZID=Asia/Jerusalem:20261210T100000',
        end: 'DTEND;TZID=Asia/Jerusalem:20261210T110000',
      ),
    );
    expect(named.start!.zone, 'Asia/Jerusalem');
    expect(named.start!.instant(), DateTime.utc(2026, 12, 10, 8));
    // A zone nobody knows keeps its own clock and name, with no instant.
    final unknown = only(
      invite(
        start: 'DTSTART;TZID=Mars/Olympus:20261210T100000',
        end: 'DTEND;TZID=Mars/Olympus:20261210T110000',
      ),
    );
    expect(unknown.start!.tzid, 'Mars/Olympus');
    expect(unknown.start!.wall, DateTime.utc(2026, 12, 10, 10));
    expect(unknown.start!.instant(unknown.zones), isNull);
    // ZT Calendar shows it on the phone's clock, like a floating time.
    expect(unknown.localStart, DateTime(2026, 12, 10, 10));
  });

  test('the lines a reply copies, and folding for one', () {
    final i = only(invite());
    expect(
      i.line('DTSTART')!.raw,
      'DTSTART;TZID=Europe/Berlin:20261210T100000',
    );
    expect(i.line('DTEND')!.raw, 'DTEND;TZID=Europe/Berlin:20261210T113000');
    expect(i.line('RECURRENCE-ID'), isNull);
    // A reply's attendee line, with a name past the fold.
    final attendee = 'ATTENDEE;PARTSTAT=ACCEPTED;'
        'CN=${icsParam('Dana Levi, דנה לוי, the planning lead')}'
        ':mailto:dana@example.com';
    final folded = icsFold(attendee);
    for (final l in folded.split('\r\n')) {
      expect(utf8.encode(l).length, lessThanOrEqualTo(75));
    }
    final back = icsLines('$folded\r\n').single;
    expect(back.raw, attendee);
    expect(back.params['CN'], 'Dana Levi, דנה לוי, the planning lead');
    expect(IcsPerson.of(back).email, 'dana@example.com');
  });
}
