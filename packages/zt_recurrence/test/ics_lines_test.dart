// The line layer and malformed input: the strictest handling found in ZT
// Calendar, Mail and Clock's readers, and a few cases none of them handled.
import 'package:test/test.dart';
import 'package:zt_recurrence/zt_recurrence.dart';

void main() {
  group('lines', () {
    test('CRLF, LF and CR all end a line; a byte order mark is dropped', () {
      final lines = icsLines(
          '\uFEFFBEGIN:VCALENDAR\r\nVERSION:2.0\nX-A:1\rEND:VCALENDAR');
      expect(
          [for (final l in lines) l.name], ['BEGIN', 'VERSION', 'X-A', 'END']);
    });

    test('a space or a tab continues a line, without that one character', () {
      final lines = icsLines('SUMMARY:one\r\n two\r\n\tthree\r\n  four');
      expect(lines.single.value, 'onetwothree four');
    });

    test('quoted parameters keep their ; and :', () {
      final l = icsLines(
        'ATTENDEE;cn="Cohen; Noa: PhD";PARTSTAT=accepted:mailto:n@example.com',
      ).single;
      expect(l.name, 'ATTENDEE');
      expect(l.params['CN'], 'Cohen; Noa: PhD');
      expect(l.param('partstat'), 'accepted');
      expect(l.value, 'mailto:n@example.com');
      final p = IcsPerson.of(l);
      expect(p.name, 'Cohen; Noa: PhD');
      expect(p.partstat, 'ACCEPTED');
      expect(p.email, 'n@example.com');
      expect(const IcsPerson('urn:uuid:1').email, isNull);
      expect(const IcsPerson('urn:uuid:1').label, 'urn:uuid:1');
    });

    test('lines with no name or no colon are skipped', () {
      final lines = icsLines('no colon here\r\n:no name\r\n\r\nX-OK:1\r\n');
      expect(lines.single.name, 'X-OK');
    });
  });

  group('text', () {
    test('escapes are read in one pass', () {
      expect(icsText(r'C:\\new'), r'C:\new');
      expect(
        icsText(r'a\nb\Nc\,d\;e\\f\x'),
        'a\nb\nc,d;e\\f\\x',
      );
      expect(icsText(r'ends with \'), r'ends with \');
    });

    test('escaping reads back the same', () {
      const s = 'Line one\r\nLine; two, with \\ and\nthree\rfour';
      expect(icsEscape(s), r'Line one\nLine\; two\, with \\ and\nthree\nfour');
      expect(icsText(icsEscape(s)),
          'Line one\nLine; two, with \\ and\nthree\nfour');
      expect(icsParam('Noa Cohen'), 'Noa Cohen');
      expect(icsParam('Cohen, Noa "N"'), '"Cohen, Noa \'N\'"');
    });

    test('folding: 75 octets, never inside a character', () {
      final long = 'DESCRIPTION:${'שלום עולם ' * 20}';
      final folded = icsFold(long);
      expect(folded.contains('\r\n '), isTrue);
      expect(icsLines(folded).single.raw, long);
      expect(icsFold('SUMMARY:short'), 'SUMMARY:short');
    });
  });

  group('times', () {
    test('dates, UTC, zones and floating times', () {
      final date = IcsTime.parse('20261224')!;
      expect(date.isDate, isTrue);
      expect(date.toLocal(), DateTime(2026, 12, 24));
      expect(date.toString(), '20261224');
      // VALUE=DATE with a time after it still reads as the date.
      expect(
        IcsTime.parse('20261224T000000', params: {'VALUE': 'DATE'}),
        date,
      );
      final utc = IcsTime.parse('20261210T100000z')!;
      expect(utc.isUtc, isTrue);
      expect(utc.instant(), DateTime.utc(2026, 12, 10, 10));
      // Seconds may be left out.
      expect(IcsTime.parse('20261210T1000Z'), utc);
      final floating = IcsTime.parse('20261210T100000')!;
      expect(floating.isFloating, isTrue);
      expect(floating.toLocal(), DateTime(2026, 12, 10, 10));
      expect(floating.instant(), DateTime(2026, 12, 10, 10).toUtc());
    });

    test('days and times that don\'t exist are not read', () {
      expect(IcsTime.parse('20260230'), isNull);
      expect(IcsTime.parse('20261310T100000Z'), isNull);
      expect(IcsTime.parse('20261210T250000Z'), isNull);
      expect(IcsTime.parse('20261210T106000Z'), isNull);
      expect(IcsTime.parse('2026-12-10'), isNull);
      expect(IcsTime.parse(''), isNull);
      // A leap second is the second before.
      expect(
        IcsTime.parse('20261231T235960Z')!.wall,
        DateTime.utc(2026, 12, 31, 23, 59, 59),
      );
    });

    test('zone names as Outlook and Thunderbird write them', () {
      expect(IcsTime.ianaZone('W. Europe Standard Time'), 'Europe/Berlin');
      expect(IcsTime.ianaZone('Israel Standard Time'), 'Asia/Jerusalem');
      expect(
        IcsTime.ianaZone('/mozilla.org/20050126_1/Europe/Berlin'),
        'Europe/Berlin',
      );
      expect(IcsTime.ianaZone('/Europe/Berlin'), 'Europe/Berlin');
      expect(IcsTime.ianaZone('Mars/Olympus'), isNull);
      expect(IcsTime.ianaZone(null), isNull);
      final t = IcsTime.parse(
        '20260710T100000',
        params: {'TZID': 'W. Europe Standard Time'},
      )!;
      expect(t.zone, 'Europe/Berlin');
      expect(t.instant(), DateTime.utc(2026, 7, 10, 8));
    });

    test('durations', () {
      expect(icsDuration('PT15M'), const Duration(minutes: 15));
      expect(icsDuration('-PT15M'), const Duration(minutes: -15));
      expect(icsDuration('+P1W'), const Duration(days: 7));
      expect(icsDuration('P1DT2H30M5S'),
          const Duration(days: 1, hours: 2, minutes: 30, seconds: 5));
      expect(icsDuration('pt1h'), const Duration(hours: 1));
      expect(icsDuration('P'), isNull);
      expect(icsDuration('PT'), isNull);
      expect(icsDuration('15M'), isNull);
      expect(icsDuration(''), isNull);
    });
  });

  group('malformed files', () {
    const event = 'BEGIN:VEVENT\r\nUID:a\r\nDTSTART:20261210T100000Z\r\n'
        'SUMMARY:A\r\n';

    test('an event cut off by the end of the text is left out', () {
      expect(IcsFile.parse('BEGIN:VCALENDAR\r\n$event').events, isEmpty);
    });

    test('an event whose calendar ends is kept', () {
      final file =
          IcsFile.parse('BEGIN:VCALENDAR\r\n${event}END:VCALENDAR\r\n');
      expect(file.events.single.summary, 'A');
    });

    test('an END with no BEGIN, and an event with no start', () {
      final file = IcsFile.parse(
        'END:VTODO\r\nBEGIN:VCALENDAR\r\nBEGIN:VEVENT\r\nUID:b\r\n'
        'SUMMARY:No start\r\nEND:VEVENT\r\n${event}END:VEVENT\r\n'
        'END:VCALENDAR\r\n',
      );
      expect(file.events, hasLength(2));
      expect(file.events.first.start, isNull);
      expect(file.events.first.localStart, isNull);
      expect(file.events.first.localEnd, isNull);
      expect(file.events.last.uid, 'a');
    });

    test('a start that isn\'t a time, and the first of a repeated property',
        () {
      final e = IcsFile.parse(
        'BEGIN:VEVENT\r\nDTSTART:20260230T100000Z\r\nSUMMARY:First\r\n'
        'SUMMARY:Second\r\nUID: \r\nEND:VEVENT\r\n',
      ).events.single;
      expect(e.start, isNull);
      expect(e.summary, 'First');
      expect(e.uid, isNull);
    });

    test('the calendar\'s name and method are its own, not an event\'s', () {
      final file = IcsFile.parse(
        'BEGIN:VCALENDAR\r\nX-WR-CALNAME:Home\\, family\r\nMETHOD:publish\r\n'
        'BEGIN:VEVENT\r\nX-WR-CALNAME:Not this\r\nMETHOD:CANCEL\r\n'
        'DTSTART:20261210T100000Z\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n',
      );
      expect(file.name, 'Home, family');
      expect(file.method, 'PUBLISH');
    });

    test('an unsupported or broken RRULE shows the event once', () {
      final e = IcsFile.parse(
        'BEGIN:VEVENT\r\nDTSTART:20261210T100000Z\r\nRRULE:FREQ=HOURLY\r\n'
        'END:VEVENT\r\n',
      ).events.single;
      expect(e.rrule, 'FREQ=HOURLY');
      expect(e.rule, isNull);
    });
  });

  group('repeats and reminders', () {
    test('every EXDATE, comma lists included, each with its own zone', () {
      final e = IcsFile.parse(
        'BEGIN:VEVENT\r\nDTSTART;TZID=Europe/Berlin:20261102T090000\r\n'
        'RRULE:FREQ=DAILY\r\n'
        'EXDATE;TZID=Europe/Berlin:20261103T090000,20261104T090000\r\n'
        'EXDATE:20261105T080000Z\r\nEXDATE;VALUE=DATE:20261106\r\n'
        'EXDATE:not-a-date\r\nEND:VEVENT\r\n',
      ).events.single;
      expect(e.exdates, hasLength(4));
      expect(e.localExdates.take(3).map((t) => t.toUtc()), [
        DateTime.utc(2026, 11, 3, 8),
        DateTime.utc(2026, 11, 4, 8),
        DateTime.utc(2026, 11, 5, 8),
      ]);
      expect(e.exdates.last.isDate, isTrue);
    });

    test('alarms before the start, from the end, at a time and after', () {
      final e = IcsFile.parse(
        'BEGIN:VEVENT\r\nDTSTART:20261210T100000Z\r\n'
        'DTEND:20261210T110000Z\r\n'
        'BEGIN:VALARM\r\nTRIGGER:-PT15M\r\nEND:VALARM\r\n'
        'BEGIN:VALARM\r\nTRIGGER:-PT15M\r\nEND:VALARM\r\n'
        'BEGIN:VALARM\r\nTRIGGER:PT0S\r\nEND:VALARM\r\n'
        'BEGIN:VALARM\r\nTRIGGER;RELATED=END:-PT90M\r\nEND:VALARM\r\n'
        'BEGIN:VALARM\r\nTRIGGER;RELATED=END:-PT15M\r\nEND:VALARM\r\n'
        'BEGIN:VALARM\r\nTRIGGER:PT5M\r\nEND:VALARM\r\n'
        'BEGIN:VALARM\r\nACTION:EMAIL\r\n'
        'TRIGGER;VALUE=DATE-TIME:20261209T090000Z\r\nEND:VALARM\r\n'
        'END:VEVENT\r\n',
      ).events.single;
      // 15 before, at the start, and 90 before an end an hour after the
      // start (30 before the start); the rest go off after it, or at a
      // fixed time.
      expect(e.reminders, [0, 15, 30]);
      expect(e.alarms, hasLength(7));
      expect(e.alarms.last.action, 'EMAIL');
      expect(e.alarms.last.offset, isNull);
      expect(e.alarms.last.at!.instant(), DateTime.utc(2026, 12, 9, 9));
      expect(e.alarms[3].fromEnd, isTrue);
    });
  });
}
